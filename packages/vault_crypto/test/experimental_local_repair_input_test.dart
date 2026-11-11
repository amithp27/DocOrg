import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_local_repair_input.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_user_restore.dart';

import 'experimental_local_repair_test.dart' show Fixture, FaultSodium, id, hex;
import 'experimental_recovery_check_test.dart' show KitSource;
import 'experimental_user_restore_test.dart' show FreshPort;

void main() {
  late SodiumSumo sodium;
  late Fixture fixture;
  late FreshPort port;
  late KitSource key;
  late ExperimentalLocalRepairArchiveInput input;
  ExperimentalUserRestore? operation;
  var current = true,
      nativeClosed = false,
      locked = false,
      failClose = false,
      failInterrupt = false,
      preparations = 0,
      creates = 0;
  Completer<void>? heldRead, closeWait;
  late Completer<void> closing;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    fixture = Fixture();
    await fixture.build(sodium);
    port = FreshPort();
    key = KitSource(
      ExperimentalRecoveryKitCodec.encode(
        sodium: sodium,
        recoveryKey: fixture.recovery,
        vaultId: id(1),
        envelopeId: id(9),
      ),
    );
    current = true;
    nativeClosed = locked = failClose = failInterrupt = false;
    preparations = creates = 0;
    heldRead = closeWait = null;
    closing = Completer<void>();
    operation = null;
    input = ExperimentalLocalRepairArchiveInput(
      source: fixture.source,
      selection: fixture.selection,
      isCurrent: () => current,
      cancelSource: () async {
        if (failInterrupt) throw StateError('Generated interrupt failure');
        if (heldRead?.isCompleted == false) heldRead!.complete();
        fixture.source.onRevoked?.call();
      },
      closeSource: () async {
        if (!closing.isCompleted) closing.complete();
        await closeWait?.future;
        if (failClose) throw StateError('Generated release failure');
        fixture.source.onRevoked?.call();
        nativeClosed = true;
      },
    );
  });
  tearDown(() async {
    current = true;
    failClose = failInterrupt = false;
    if (heldRead?.isCompleted == false) heldRead!.complete();
    if (closeWait?.isCompleted == false) closeWait!.complete();
    await operation?.dispose();
    await input.close();
    fixture.recovery.dispose();
    port.memory.dispose();
  });
  void prepare({SodiumSumo? adapter}) => input.prepare(
    sodium: adapter ?? sodium,
    recoveryKey: fixture.recovery,
    vaultId: id(1),
    envelopeId: id(9),
  );
  ExperimentalUserRestore workflow({
    bool throwPrepare = false,
    bool cancelPrepare = false,
    Completer<void>? selectionWait,
    Completer<void>? selectionEntered,
  }) => operation = ExperimentalUserRestore(
    lockExistingWallet: () async => locked = true,
    chooseKey: () async {
      expect(locked, isTrue);
      return key;
    },
    chooseArchive: () async {
      expect(key.reads, 0);
      selectionEntered?.complete();
      await selectionWait?.future;
      return input;
    },
    cancelKeySelection: () async {},
    cancelArchiveSelection: () async {
      if (selectionWait?.isCompleted == false) selectionWait!.complete();
      await input.close();
    },
    waitForForeground: () async {},
    isCurrent: () => current,
    archiveSelectionIsExternal: false,
    createFreshPort: () {
      creates++;
      return port;
    },
    prepareArchive: (selected, engine, secret, vault, envelope) {
      preparations++;
      expect(selected, same(input));
      expect(key.closed, isTrue);
      expect(key.reply!.every((b) => b == 0), isTrue);
      if (throwPrepare) throw StateError('Generated preparation failure');
      input.prepare(
        sodium: engine,
        recoveryKey: secret,
        vaultId: vault,
        envelopeId: envelope,
      );
      if (cancelPrepare) current = false;
    },
  );

  test('owned repair reuses restore and releases source before final root cancellation', () async {
    final before = Map.of(fixture.store.files),
        originalHead = fixture.store.head;
    port.onCancel = () => expect(nativeClosed, isTrue);
    final job = workflow();
    expect(await job.start(), port.enrollmentId);
    expect(job.phase, ExperimentalUserRestorePhase.complete);
    expect(preparations, 1);
    expect(creates, 1);
    expect(port.memory.record, isNotNull);
    expect(input.isClosed, isTrue);
    expect(nativeClosed, isTrue);
    expect(fixture.store.files, before);
    expect(fixture.store.head, originalHead);
  });
  test(
    'local input copies key and never disposes the caller borrowed handle',
    () async {
      prepare();
      expect(await input.read().toList(), isNotEmpty);
      expect(nativeClosed, isTrue);
      expect(fixture.recovery.runUnlockedSync((bytes) => bytes.length), 32);
    },
  );
  test(
    'read before preparation and duplicate preparation cannot perform IO',
    () async {
      fixture.store.reads.clear();
      expect(input.read, throwsStateError);
      expect(fixture.store.reads, isEmpty);
      prepare();
      expect(prepare, throwsStateError);
      await input.close();
      expect(input.read, throwsStateError);
    },
  );
  test(
    'input admits one stream and releases exact source at complete EOF',
    () async {
      prepare();
      final stream = input.read();
      expect(input.read, throwsStateError);
      expect(await stream.toList(), isNotEmpty);
      expect(nativeClosed, isTrue);
    },
  );
  test('preparation hook failure creates no destination and cleans selected source', () async {
    final job = workflow(throwPrepare: true);
    await expectLater(
      job.start(),
      throwsA(isA<ExperimentalUserRestoreFailure>()),
    );
    expect(creates, 0);
    expect(port.reserved, isFalse);
    expect(nativeClosed, isTrue);
    expect(job.phase, ExperimentalUserRestorePhase.failed);
  });
  test(
    'revocation in preparation prevents local proof and fresh port allocation',
    () async {
      final job = workflow(cancelPrepare: true);
      await expectLater(
        job.start(),
        throwsA(isA<ExperimentalUserRestoreFailure>()),
      );
      expect(creates, 0);
      expect(nativeClosed, isTrue);
    },
  );
  test(
    'wrong matching-checksum key refuses before fresh destination creation',
    () async {
      final wrong = sodium.secureRandom(32);
      try {
        final changed = ExperimentalRecoveryKitCodec.encode(
          sodium: sodium,
          recoveryKey: wrong,
          vaultId: id(1),
          envelopeId: id(9),
        );
        key.file.setAll(0, changed);
        changed.fillRange(0, changed.length, 0);
        final job = workflow();
        await expectLater(
          job.start(),
          throwsA(isA<ExperimentalUserRestoreFailure>()),
        );
        expect(creates, 0);
        expect(port.reserved, isFalse);
        expect(nativeClosed, isTrue);
      } finally {
        wrong.dispose();
      }
    },
  );
  test(
    'historical corruption creates no new enrollment and retains original',
    () async {
      final payload = fixture.store.files[hex(fixture.deletedPayload)]!;
      fixture.store.files[hex(fixture.deletedPayload)] = Uint8List.fromList(
        payload,
      )..[payload.length - 1] ^= 1;
      final before = Map.of(fixture.store.files), job = workflow();
      await expectLater(
        job.start(),
        throwsA(isA<ExperimentalUserRestoreFailure>()),
      );
      expect(creates, 0);
      expect(fixture.store.files, before);
      expect(nativeClosed, isTrue);
    },
  );
  test(
    'source release must join before EOF can authorize publication',
    () async {
      closeWait = Completer<void>();
      final job = workflow(), running = job.start();
      await closing.future;
      expect(port.memory.record, isNull);
      expect(port.memory.data?.head, isNull);
      expect(nativeClosed, isFalse);
      closeWait!.complete();
      expect(await running, port.enrollmentId);
      expect(job.phase, ExperimentalUserRestorePhase.complete);
    },
  );
  test(
    'failed source release refuses publication and retains cleanup for retry',
    () async {
      failClose = true;
      final job = workflow();
      await expectLater(
        job.start(),
        throwsA(
          isA<ExperimentalUserRestoreFailure>().having(
            (e) => e.cleanupRequired,
            'cleanup',
            isTrue,
          ),
        ),
      );
      expect(port.memory.record, isNull);
      expect(port.memory.data?.head, isNull);
      expect(job.phase, ExperimentalUserRestorePhase.cleanupRequired);
      expect(input.isClosed, isFalse);
      failClose = false;
      await job.cancel();
      expect(nativeClosed, isTrue);
      expect(port.memory.record, isNull);
      expect(job.phase, ExperimentalUserRestorePhase.reconciliationRequired);
    },
  );
  test(
    'cancellation interrupts held local wrapper read and creates no port',
    () async {
      heldRead = Completer<void>();
      final entered = Completer<void>();
      fixture.source.read = (identity) async* {
        if (hex(identity) == hex(id(9))) {
          entered.complete();
          await heldRead!.future;
        }
        yield* fixture.store.readObject(identity);
      };
      final job = workflow(),
          running = job.start(),
          rejected = expectLater(
            running,
            anyOf(completes, throwsA(isA<ExperimentalUserRestoreFailure>())),
          );
      await entered.future;
      await job.cancel();
      await rejected;
      expect(creates, 0);
      expect(nativeClosed, isTrue);
      expect(input.isClosed, isTrue);
    },
  );
  test(
    'failed input interrupt retains close owner and can be retried',
    () async {
      prepare();
      failInterrupt = true;
      await expectLater(input.close(), throwsStateError);
      expect(input.isClosed, isFalse);
      expect(nativeClosed, isFalse);
      expect(input.read, throwsStateError);
      failInterrupt = false;
      await input.close();
      expect(input.isClosed, isTrue);
    },
  );
  test(
    'consumer cancellation closes source without draining all ciphertext',
    () async {
      prepare();
      expect(await input.read().take(1).toList(), hasLength(1));
      expect(nativeClosed, isTrue);
    },
  );
  test('key-consumed callback wipes copied secret before long history reads', () async {
    fixture.store.reads.clear();
    final fault = FaultSodium(sodium);
    prepare(adapter: fault);
    await expectLater(input.read().toList(), throwsStateError);
    expect(fault.owned!.disposed, isTrue);
    expect(fault.owned!.attempts, 2);
    expect(nativeClosed, isTrue);
    // First copy is the owned kit; injected disposal failure cannot become EOF.
    expect(fixture.store.reads.where((value) => value != hex(id(9))), isEmpty);
  });
  test('local acquisition has no external-picker lifecycle grace', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final job = workflow(selectionWait: release, selectionEntered: entered);
    final running = job.start();
    await entered.future;
    expect(job.phase, ExperimentalUserRestorePhase.choosingArchive);
    expect(job.awaitingExternalSelection, isFalse);
    await job.cancel();
    await running;
    expect(creates, 0);
    expect(nativeClosed, isTrue);
  });
  test(
    'cancellation during fresh wrapping joins local input and wipes transfer',
    () async {
      port.wrapEntered = Completer<void>();
      port.wrapReply = Completer<Uint8List>();
      port.hideReservation = true;
      final job = workflow(), running = job.start();
      final rejected = expectLater(
        running,
        throwsA(isA<ExperimentalUserRestoreFailure>()),
      );
      await port.wrapEntered!.future;
      await job.cancel();
      await rejected;
      expect(port.received, everyElement(0));
      expect(port.memory.record, isNull);
      expect(nativeClosed, isTrue);
      expect(job.phase, ExperimentalUserRestorePhase.reconciliationRequired);
    },
  );
  test(
    'legacy ancestry reports storage upgrade rather than a wrong key',
    () async {
      fixture.recovery.dispose();
      fixture = Fixture();
      await fixture.build(sodium, legacy: true, registered: false);
      input = ExperimentalLocalRepairArchiveInput(
        source: fixture.source,
        selection: fixture.selection,
        cancelSource: () async {},
        closeSource: () async => nativeClosed = true,
        isCurrent: () => true,
      );
      key = KitSource(
        ExperimentalRecoveryKitCodec.encode(
          sodium: sodium,
          recoveryKey: fixture.recovery,
          vaultId: id(1),
          envelopeId: id(9),
        ),
      );
      final before = Map.of(fixture.store.files), job = workflow();
      await expectLater(
        job.start(),
        throwsA(
          isA<ExperimentalUserRestoreFailure>().having(
            (error) => error.sourceNeedsUpgrade,
            'upgrade',
            isTrue,
          ),
        ),
      );
      expect(job.sourceNeedsUpgrade, isTrue);
      expect(creates, 0);
      expect(nativeClosed, isTrue);
      expect(fixture.store.files, before);
    },
  );
}
