import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

// Real portable enrollment/session crypto; injected memory-port release faults,
// not failed native allocator/Keystore/power-loss evidence.
final class FaultPort implements ExperimentalEnrollmentRootPort {
  FaultPort(this.memory);
  final MemoryPort memory;
  bool failLoad = false,
      failOpen = false,
      failRead = false,
      failStoreClose = false,
      failClose = false;
  int closes = 0, storeCloses = 0, storeOpens = 0;
  Completer<void>? loadStarted, allowLoad, closeStarted, allowClose;
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<Uint8List> loadEnrollment(String locator) async {
    loadStarted?.complete();
    if (allowLoad != null) await allowLoad!.future;
    if (failLoad) throw StateError('Generated load failure');
    return memory.loadEnrollment(locator);
  }

  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async {
    storeOpens++;
    if (failOpen) throw StateError('Generated store-open failure');
    return FaultStore(await memory.openStore(create: create), this);
  }

  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) =>
      memory.wrap(root, vault);
  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) =>
      memory.unwrap(envelope, vault);
  @override
  Future<void> publishEnrollment(Uint8List record) =>
      memory.publishEnrollment(record);
  @override
  Future<void> cancel() => memory.cancel();
  @override
  Future<void> close() async {
    closes++;
    if (closeStarted?.isCompleted == false) closeStarted!.complete();
    if (allowClose != null) await allowClose!.future;
    if (failClose) throw StateError('Generated port-release failure');
    await memory.close();
  }
}

final class FaultStore implements ExperimentalSyntheticCiphertextStore {
  FaultStore(this.inner, this.port);
  final ExperimentalSyntheticCiphertextStore inner;
  final FaultPort port;
  @override
  String get fixtureId => inner.fixtureId;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? callback) => inner.onRevoked = callback;
  @override
  Future<Uint8List?> readHead() {
    if (port.failRead) throw StateError('Generated initial read failure');
    return inner.readHead();
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) => inner.readObject(id);
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      inner.installObject(id, bytes);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) =>
      inner.commitHead(expected, next);
  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() async {
    port.storeCloses++;
    if (port.failStoreClose)
      throw StateError('Generated store-release failure');
    await inner.close();
  }
}

void main() {
  late MemoryPort memory;
  late FaultPort port;
  late Uint8List head, record;
  late Map<String, Uint8List> files;
  void Function()? registered;
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    port = FaultPort(memory);
    head = Uint8List.fromList(memory.data!.head!);
    record = Uint8List.fromList(memory.record!);
    files = Map.of(memory.data!.files);
    registered = null;
  });
  tearDown(() => memory.dispose());
  Future<ExperimentalWalletOpenCleanupRequired> rejected({
    void Function(void Function()?)? register,
  }) async {
    try {
      final opened = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: memory.enrollmentId!,
        registerKeyRevocation: register ?? (callback) => registered = callback,
      );
      await opened.close();
      fail('Expected retained opening failure');
    } on ExperimentalWalletOpenCleanupRequired catch (error) {
      return error;
    }
  }

  void unchanged() {
    expect(memory.data!.head, head);
    expect(memory.record, record);
    expect(memory.data!.files, files);
    expect(memory.wraps, 1);
  }

  test('failure before session creation retains port and original error for stable explicit cleanup', () async {
    port
      ..failLoad = true
      ..failClose = true;
    final error = await rejected();
    expect(error.cause, isA<StateError>());
    expect(error.cleanupError, isA<StateError>());
    expect(registered, isNotNull);
    expect(port.storeOpens, 0);
    unchanged();
    port.failClose = false;
    final first = error.cleanup.close(), second = error.cleanup.close();
    expect(second, same(first));
    await first;
    expect(registered, isNull);
    expect(port.closes, 2);
    error.cleanup.revoke();
    await error.cleanup.close();
    expect(port.closes, 2);
    unchanged();
  });
  test(
    'original read error is preserved when all opening cleanup succeeds',
    () async {
      port.failRead = true;
      await expectLater(
        ExperimentalEnrolledWalletSession.unlock(
          port: port,
          locator: memory.enrollmentId!,
          registerKeyRevocation: (callback) => registered = callback,
        ),
        throwsStateError,
      );
      expect(registered, isNull);
      expect(port.closes, 1);
      expect(port.storeCloses, 1);
      expect(memory.recovered!.every((b) => b == 0), isTrue);
      unchanged();
    },
  );
  test('failed lifecycle handoff after construction retains the exact partial session owner', () async {
    port.failClose = true;
    var registrations = 0;
    final error = await rejected(
      register: (callback) {
        if (++registrations == 2)
          throw StateError('Generated session handoff failure');
        registered = callback;
      },
    );
    expect(error.cause, isA<StateError>());
    expect(port.storeCloses, 1);
    expect(port.closes, 1);
    port.failClose = false;
    await error.cleanup.close();
    expect(registered, isNull);
    expect(port.storeCloses, 1);
    expect(port.closes, 2);
    unchanged();
  });
  test('failure after root transfer but before store construction clears transfer and retains release retry', () async {
    port
      ..failOpen = true
      ..failClose = true;
    final error = await rejected();
    expect(memory.recovered!.every((b) => b == 0), isTrue);
    port.failClose = false;
    await error.cleanup.close();
    expect(port.closes, 2);
    expect(port.storeOpens, 1);
    unchanged();
  });
  test('partial session store failure retains session and skips successfully released port on retry', () async {
    port
      ..failRead = true
      ..failStoreClose = true;
    final error = await rejected();
    expect(port.closes, 1);
    expect(port.storeCloses, 1);
    unchanged();
    port.failStoreClose = false;
    await error.cleanup.close();
    expect(port.closes, 1);
    expect(port.storeCloses, 2);
    await error.cleanup.close();
    expect(port.storeCloses, 2);
    unchanged();
  });
  test('partial session port failure never closes the successfully released store twice', () async {
    port
      ..failRead = true
      ..failClose = true;
    final error = await rejected();
    expect(port.storeCloses, 1);
    expect(port.closes, 1);
    port.failClose = false;
    await error.cleanup.close();
    expect(port.storeCloses, 1);
    expect(port.closes, 2);
    unchanged();
  });
  test('independent store and port failures are both attempted and failed owners retained', () async {
    port
      ..failRead = true
      ..failStoreClose = true
      ..failClose = true;
    final error = await rejected();
    expect(port.storeCloses, 1);
    expect(port.closes, 1);
    port.failClose = false;
    await expectLater(error.cleanup.close(), throwsStateError);
    expect(port.storeCloses, 2);
    expect(port.closes, 2);
    port.failStoreClose = false;
    await error.cleanup.close();
    expect(port.storeCloses, 3);
    expect(port.closes, 2);
    unchanged();
  });
  test('failed lifecycle unregister keeps a cleanup owner without repeating successful port release', () async {
    port.failLoad = true;
    var failUnregister = true;
    final error = await rejected(
      register: (callback) {
        if (callback == null && failUnregister)
          throw StateError('Generated unregister failure');
        registered = callback;
      },
    );
    expect(registered, isNotNull);
    expect(port.closes, 1);
    failUnregister = false;
    await error.cleanup.close();
    expect(registered, isNull);
    expect(port.closes, 1);
    unchanged();
  });
  test('cleanup capability joins held close and repeated callers without an additional owner', () async {
    port
      ..failLoad = true
      ..failClose = true;
    final error = await rejected();
    port
      ..failClose = false
      ..closeStarted = Completer<void>()
      ..allowClose = Completer<void>();
    final pending = error.cleanup.close();
    await port.closeStarted!.future;
    expect(error.cleanup.close(), same(pending));
    expect(registered, isNotNull);
    error.cleanup.revoke();
    unchanged();
    port.allowClose!.complete();
    await pending;
    expect(registered, isNull);
    expect(port.closes, 2);
    unchanged();
  });
  test('revoked late load with cleanup failure retains exact opening instead of creating a store', () async {
    port
      ..loadStarted = Completer<void>()
      ..allowLoad = Completer<void>()
      ..failClose = true;
    final pending = rejected();
    await port.loadStarted!.future;
    registered!();
    port.allowLoad!.complete();
    final error = await pending;
    expect(port.storeOpens, 0);
    expect(memory.recovered, isNull);
    port.failClose = false;
    await error.cleanup.close();
    unchanged();
  });
  for (final afterSession in [false, true]) {
    test(
      'controller retains ${afterSession ? 'late partial session' : 'pre-session'} owner and blocks new port until release retry',
      () async {
        port
          ..failLoad = !afterSession
          ..failRead = afterSession
          ..failClose = true;
        var factories = 0;
        final controller = ExperimentalWalletController(
          locator: memory.enrollmentId!,
          createPort: () {
            factories++;
            return factories == 1 ? port : FaultPort(memory);
          },
        );
        try {
          await expectLater(
            controller.unlock(),
            throwsA(isA<ExperimentalWalletOpenCleanupRequired>()),
          );
          await expectLater(controller.lock(), throwsA(anything));
          expect(controller.phase, ExperimentalWalletPhase.blocked);
          expect(controller.problem, ExperimentalWalletProblem.cleanupFailed);
          await expectLater(controller.unlock(), throwsA(anything));
          expect(factories, 1);
          port.failClose = false;
          await controller.lock();
          expect(controller.phase, ExperimentalWalletPhase.locked);
          await controller.unlock();
          expect(factories, 2);
          expect(controller.phase, ExperimentalWalletPhase.ready);
          unchanged();
          if (afterSession) expect(port.storeCloses, 1);
        } finally {
          port
            ..failClose = false
            ..failStoreClose = false;
          await controller.dispose();
        }
      },
    );
  }
  test('controller joins an opening failure arriving after its close barrier began', () async {
    port
      ..failRead = true
      ..failClose = true
      ..closeStarted = Completer<void>()
      ..allowClose = Completer<void>();
    var factories = 0;
    final controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () {
        factories++;
        return port;
      },
    );
    try {
      final opening = controller.unlock();
      final rejectedOpening = expectLater(
        opening,
        throwsA(isA<ExperimentalWalletOpenCleanupRequired>()),
      );
      await port.closeStarted!.future;
      expect(controller.phase, ExperimentalWalletPhase.locking);
      final waiting = controller.unlock(),
          rejectedReplacement = expectLater(
            controller.unlock(),
            throwsA(anything),
          );
      final rejectedWaiting = expectLater(waiting, throwsA(anything));
      expect(factories, 1);
      port.allowClose!.complete();
      await rejectedOpening;
      await rejectedWaiting;
      await rejectedReplacement;
      expect(controller.phase, ExperimentalWalletPhase.blocked);
      expect(factories, 1);
      port.failClose = false;
      await controller.lock();
      unchanged();
    } finally {
      port.failClose = false;
      if (!port.allowClose!.isCompleted) port.allowClose!.complete();
      await controller.dispose();
    }
  });
  test('dispose retains late failed opening cleanup until explicit retry and never permits new unlock', () async {
    port
      ..failRead = true
      ..failClose = true
      ..closeStarted = Completer<void>()
      ..allowClose = Completer<void>();
    final controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => port,
    );
    final opening = controller.unlock(),
        rejectedOpening = expectLater(controller.unlock(), throwsA(anything));
    final firstRejected = expectLater(
      opening,
      throwsA(isA<ExperimentalWalletOpenCleanupRequired>()),
    );
    await port.closeStarted!.future;
    final disposing = controller.dispose(),
        rejectedDispose = expectLater(disposing, throwsA(anything));
    port.allowClose!.complete();
    await firstRejected;
    await rejectedOpening;
    await rejectedDispose;
    expect(controller.phase, ExperimentalWalletPhase.blocked);
    port.failClose = false;
    await controller.lock();
    await expectLater(controller.unlock(), throwsStateError);
    unchanged();
  });
}
