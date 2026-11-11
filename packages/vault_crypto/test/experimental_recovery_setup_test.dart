import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

final class KitDestination implements ExperimentalKitDestination {
  Uint8List? file, input, reply;
  final oldGoodFile = Uint8List.fromList([42, 43, 44]);
  String? fail;
  bool interrupted = false, closed = false;
  int writes = 0, interrupts = 0, closes = 0;
  Completer<void>? saveStarted, allowSave;
  @override
  Future<void> save(Uint8List bytes) async {
    writes++;
    input = bytes;
    file = Uint8List.fromList(bytes);
    saveStarted?.complete();
    if (allowSave != null) await allowSave!.future;
    if (fail == 'save' || interrupted)
      throw StateError('Generated interrupted save');
  }

  @override
  Future<Uint8List> readback() async {
    if (fail == 'readback') throw StateError('Generated readback failure');
    reply = Uint8List.fromList(file!);
    if (fail == 'corrupt') reply![20] ^= 1;
    return reply!;
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    interrupted = true;
    if (allowSave?.isCompleted == false) allowSave!.complete();
    if (fail == 'interrupt') throw StateError('Generated unjoined interrupt');
  }

  @override
  Future<void> close() async {
    closes++;
    if (fail == 'close') throw StateError('Generated unjoined close');
    closed = true;
  }
}

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late KitDestination destination;
  ExperimentalRecoverySetup? setup;
  int unwraps = 0;
  setUp(() async {
    memory = MemoryPort();
    setup = null;
    unwraps = 0;
    destination = KitDestination();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    memory.onUnwrap = () {
      unwraps++;
    };
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
  });
  tearDown(() async {
    destination.fail = null;
    await setup?.dispose();
    await wallet.dispose();
    destination.file?.fillRange(0, destination.file!.length, 0);
    memory.dispose();
  });
  ExperimentalRecoverySetup create({
    Future<ExperimentalKitDestination?> Function()? choose,
    Future<void> Function()? cancel,
    Future<void> Function()? foreground,
    void Function()? changed,
  }) => setup = ExperimentalRecoverySetup(
    wallet: wallet,
    chooseDestination:
        choose ??
        () async {
          expect(wallet.phase, ExperimentalWalletPhase.locked);
          expect(wallet.reviewedListing, isNull);
          expect(destination.writes, 0);
          return destination;
        },
    cancelSelection: cancel ?? () async {},
    waitForForeground: foreground ?? () async {},
    onChanged: changed,
  );

  test('setup chooses while locked then saves reimports registers and wipes owned copies', () async {
    final operation = create();
    expect(await operation.start(), ExperimentalRecoverySetupOutcome.saved);
    expect(
      unwraps,
      2,
      reason: 'Initial unlock plus fresh authentication after picker',
    );
    expect(operation.phase, ExperimentalRecoverySetupPhase.complete);
    expect(operation.isBusy, isFalse);
    expect(destination.closed, isTrue);
    expect(destination.writes, 1);
    expect(destination.input!.every((b) => b == 0), isTrue);
    expect(destination.reply!.every((b) => b == 0), isTrue);
    expect(wallet.reviewedListing!.recovery!.entries, hasLength(1));
    expect(destination.oldGoodFile, [42, 43, 44]);
  });

  test('cancelled picker never generates or writes a new kit', () async {
    final operation = create(choose: () async => null);
    expect(await operation.start(), ExperimentalRecoverySetupOutcome.cancelled);
    expect(unwraps, 1);
    expect(destination.writes, 0);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(operation.isBusy, isFalse);
  });

  test(
    'late picker result remains owned until cancellation joins its close',
    () async {
      final picked = Completer<ExperimentalKitDestination?>(),
          started = Completer<void>();
      final operation = create(
        choose: () {
          started.complete();
          return picked.future;
        },
      );
      final running = operation.start();
      await started.future;
      var cancelled = false;
      final closing = operation.cancel().then((_) => cancelled = true);
      await Future<void>.delayed(Duration.zero);
      expect(cancelled, isFalse);
      picked.complete(destination);
      expect(await running, ExperimentalRecoverySetupOutcome.cancelled);
      await closing;
      expect(destination.closed, isTrue);
      expect(destination.writes, 0);
      expect(operation.isBusy, isFalse);
    },
  );

  test('cancel while waiting for foreground never unlocks or saves', () async {
    final waiting = Completer<void>(), started = Completer<void>();
    final operation = create(
      foreground: () {
        started.complete();
        return waiting.future;
      },
    );
    final running = operation.start();
    await started.future;
    await operation.cancel();
    expect(await running, ExperimentalRecoverySetupOutcome.cancelled);
    expect(unwraps, 1);
    expect(destination.writes, 0);
    expect(destination.closed, isTrue);
    waiting.complete();
  });

  test('cancelling a held save interrupts IO and disposes the kit before replacement', () async {
    destination.saveStarted = Completer<void>();
    destination.allowSave = Completer<void>();
    final operation = create(), running = operation.start();
    await destination.saveStarted!.future;
    await operation.cancel();
    expect(await running, ExperimentalRecoverySetupOutcome.cancelled);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(destination.input!.every((b) => b == 0), isTrue);
    expect(destination.closed, isTrue);
    expect(destination.interrupts, 1);
    await wallet.unlock();
    expect(wallet.reviewedListing!.recovery, isNull);
  });

  test(
    'corrupt saved copy cannot register and retains original wallet state',
    () async {
      final original = Uint8List.fromList(memory.data!.head!);
      destination.fail = 'corrupt';
      final operation = create();
      await expectLater(operation.start(), throwsFormatException);
      expect(memory.data!.head, original);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(destination.closed, isTrue);
      expect(destination.reply!.every((b) => b == 0), isTrue);
      expect(destination.oldGoodFile, [42, 43, 44]);
    },
  );

  test('failed close after registration locks wallet and retains cleanup for explicit retry', () async {
    destination.fail = 'close';
    final operation = create();
    await expectLater(
      operation.start(),
      throwsA(isA<ExperimentalRecoverySetupCleanupRequired>()),
    );
    expect(operation.phase, ExperimentalRecoverySetupPhase.cleanupRequired);
    expect(operation.isBusy, isTrue);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(destination.writes, 1);
    destination.fail = null;
    await operation.cancel();
    expect(operation.isBusy, isFalse);
    expect(destination.closed, isTrue);
    expect(
      operation.phase,
      ExperimentalRecoverySetupPhase.reconciliationRequired,
    );
    await wallet.unlock();
    expect(wallet.reviewedListing!.recovery!.entries, hasLength(1));
    expect(
      destination.writes,
      1,
      reason: 'Cleanup cannot create another key file',
    );
  });

  test(
    'phase observer failure does not interrupt verified setup or cleanup',
    () async {
      final operation = create(
        changed: () {
          throw StateError('Generated rendering failure');
        },
      );
      expect(await operation.start(), ExperimentalRecoverySetupOutcome.saved);
      expect(destination.closed, isTrue);
      expect(wallet.reviewedListing!.recovery!.entries, hasLength(1));
    },
  );

  test('lock at registration delivery preserves reconciliation and conceals metadata', () async {
    final operation = create();
    Future<void>? cancelled;
    wallet.onChanged = () {
      if (wallet.phase == ExperimentalWalletPhase.ready &&
          wallet.reviewedListing?.recovery != null) {
        cancelled = operation.cancel();
        cancelled!.ignore();
      }
    };
    await expectLater(
      operation.start(),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    await cancelled;
    expect(wallet.reviewedListing, isNull);
    expect(destination.closed, isTrue);
    expect(
      operation.phase,
      ExperimentalRecoverySetupPhase.reconciliationRequired,
    );
    wallet.onChanged = null;
  });

  test(
    'external wallet lock synchronously wipes an in-flight kit copy',
    () async {
      destination.saveStarted = Completer<void>();
      destination.allowSave = Completer<void>();
      final operation = create(), running = operation.start();
      final rejected = expectLater(running, throwsStateError);
      await destination.saveStarted!.future;
      final closing = wallet.lock();
      expect(destination.input!.every((b) => b == 0), isTrue);
      expect(wallet.reviewedListing, isNull);
      await closing;
      await rejected;
      expect(destination.closed, isTrue);
      expect(destination.interrupts, 1);
    },
  );
}
