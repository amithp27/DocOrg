import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

final class KitSource implements ExperimentalKitSource {
  KitSource(this.file);
  final Uint8List file;
  Uint8List? reply;
  bool failClose = false,
      failInterrupt = false,
      closed = false,
      interrupted = false;
  int reads = 0, closes = 0;
  Completer<void>? entered, allow;
  @override
  Future<Uint8List> read() async {
    reads++;
    reply = Uint8List.fromList(file);
    entered?.complete();
    await allow?.future;
    if (closed || interrupted) throw StateError('Generated source revoked');
    return reply!;
  }

  @override
  Future<void> interrupt() async {
    if (failInterrupt) throw StateError('Generated pending cancellation');
    interrupted = true;
    reply?.fillRange(0, reply!.length, 0);
    if (allow?.isCompleted == false) allow!.complete();
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Generated failed close');
    closed = true;
  }
}

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late KitSource source;
  ExperimentalRecoveryCheck? operation;
  late Uint8List saved, originalHead;
  var unlocks = 0;
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
    final action = wallet.beginAction();
    final candidate = await wallet.createRecoveryKitCandidate(
      reviewedHead: wallet.reviewedListing!.head,
      action: action,
    );
    saved = candidate.encodeForSave();
    candidate.checkSavedCopy(saved);
    await wallet.registerRecoveryKitCandidate(
      candidate: candidate,
      action: action,
    );
    originalHead = Uint8List.fromList(memory.data!.head!);
    source = KitSource(Uint8List.fromList(saved));
    operation = null;
    unlocks = 0;
    memory.onUnwrap = () {
      unlocks++;
    };
  });
  tearDown(() async {
    source.failClose = false;
    source.failInterrupt = false;
    await operation?.dispose();
    await wallet.dispose();
    saved.fillRange(0, saved.length, 0);
    source.file.fillRange(0, source.file.length, 0);
    memory.dispose();
  });
  ExperimentalRecoveryCheck create({
    Future<ExperimentalKitSource?> Function()? choose,
    Future<void> Function()? cancel,
    Future<void> Function()? foreground,
    void Function()? changed,
  }) => operation = ExperimentalRecoveryCheck(
    wallet: wallet,
    chooseSource:
        choose ??
        () async {
          expect(wallet.phase, ExperimentalWalletPhase.locked);
          expect(wallet.reviewedListing, isNull);
          expect(source.reads, 0);
          return source;
        },
    cancelSelection: cancel ?? () async {},
    waitForForeground: foreground ?? () async {},
    onChanged: changed,
  );

  test('chooses while locked then freshly authenticates and verifies without rewriting', () async {
    final files = {
      for (final entry in memory.data!.files.entries)
        entry.key: entry.value.toList(),
    };
    final check = create();
    expect(await check.start(), isTrue);
    expect(unlocks, 1);
    expect(check.phase, ExperimentalRecoveryCheckPhase.complete);
    expect(check.isBusy, isFalse);
    expect(source.closed, isTrue);
    expect(source.reads, 1);
    expect(source.reply, everyElement(0));
    expect(source.file, saved);
    expect(memory.data!.head, originalHead);
    expect(memory.data!.files, files);
  });
  test('cancelled chooser does not unlock or read', () async {
    final check = create(choose: () async => null);
    expect(await check.start(), isFalse);
    expect(unlocks, 0);
    expect(source.reads, 0);
    expect(check.phase, ExperimentalRecoveryCheckPhase.cancelled);
  });
  test('corrupt key refuses, wipes owned readback and leaves original wallet untouched', () async {
    source.file[20] ^= 1;
    final check = create();
    await expectLater(check.start(), throwsA(anything));
    expect(check.phase, ExperimentalRecoveryCheckPhase.failed);
    expect(source.reply, everyElement(0));
    expect(source.closed, isTrue);
    expect(memory.data!.head, originalHead);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
  });
  test('cancellation joins late chooser and closes without reading', () async {
    final entered = Completer<void>(),
        selected = Completer<ExperimentalKitSource?>();
    var signal = false;
    final check = create(
      choose: () {
        entered.complete();
        return selected.future;
      },
      cancel: () async {
        signal = true;
        if (!selected.isCompleted) selected.complete(source);
      },
    );
    final running = check.start();
    await entered.future;
    await check.cancel();
    expect(await running, isFalse);
    expect(signal, isTrue);
    expect(source.reads, 0);
    expect(source.closed, isTrue);
    expect(check.isBusy, isFalse);
  });
  test('held read is interrupted and joined without late success', () async {
    source.entered = Completer<void>();
    source.allow = Completer<void>();
    final check = create(), running = check.start();
    await source.entered!.future;
    await check.cancel();
    expect(await running, isFalse);
    expect(source.reply, everyElement(0));
    expect(source.closed, isTrue);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(memory.data!.head, originalHead);
  });
  test(
    'external wallet lock discards pending source and refuses success',
    () async {
      source.entered = Completer<void>();
      source.allow = Completer<void>();
      final check = create(), running = check.start();
      final failed = expectLater(running, throwsA(anything));
      await source.entered!.future;
      await wallet.lock();
      await failed;
      expect(source.reply, everyElement(0));
      expect(source.closed, isTrue);
      expect(memory.data!.head, originalHead);
    },
  );
  test(
    'failed source close remains busy until explicit cleanup retry',
    () async {
      source.failClose = true;
      final check = create();
      await expectLater(
        check.start(),
        throwsA(isA<ExperimentalRecoveryCheckCleanupRequired>()),
      );
      expect(check.isBusy, isTrue);
      expect(check.phase, ExperimentalRecoveryCheckPhase.cleanupRequired);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      source.failClose = false;
      await check.cancel();
      expect(check.isBusy, isFalse);
      expect(source.reads, 1);
      expect(source.closed, isTrue);
    },
  );
  test('failed interrupt remains owned until exact retry joins', () async {
    source.file[20] ^= 1;
    source.failInterrupt = true;
    final check = create();
    await expectLater(
      check.start(),
      throwsA(isA<ExperimentalRecoveryCheckCleanupRequired>()),
    );
    expect(check.isBusy, isTrue);
    source.failInterrupt = false;
    await check.cancel();
    expect(check.isBusy, isFalse);
    expect(source.reads, 1);
  });
  test('cancelling held foreground never reads or unlocks', () async {
    final entered = Completer<void>(), foreground = Completer<void>();
    final check = create(
      foreground: () {
        entered.complete();
        return foreground.future;
      },
    );
    final running = check.start();
    await entered.future;
    await check.cancel();
    expect(await running, isFalse);
    expect(unlocks, 0);
    expect(source.reads, 0);
    foreground.complete();
  });
  test('observer exceptions do not defeat cleanup or valid proof', () async {
    final check = create(changed: () => throw StateError('Generated observer'));
    expect(await check.start(), isTrue);
    expect(source.closed, isTrue);
    expect(source.reply, everyElement(0));
  });
  test('observer cancellation at completion cannot report success', () async {
    final check = create(
      changed: () {
        if (operation?.phase == ExperimentalRecoveryCheckPhase.complete)
          unawaited(operation!.cancel());
      },
    );
    expect(await check.start(), isFalse);
    await check.cancel();
    expect(check.phase, ExperimentalRecoveryCheckPhase.cancelled);
    expect(source.closed, isTrue);
  });
}
