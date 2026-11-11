import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'support/enrollment_memory_port.dart';

final class FaultPort implements ExperimentalEnrollmentRootPort {
  FaultPort(this.memory);
  final MemoryPort memory;
  String? fault;
  int commits = 0;
  int installs = 0;
  Future<void> Function(Uint8List)? beforeRead;
  Future<void> Function()? beforeHead;
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<Uint8List> loadEnrollment(String id) => memory.loadEnrollment(id);
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) =>
      memory.wrap(root, vault);
  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) =>
      memory.unwrap(envelope, vault);
  @override
  Future<void> publishEnrollment(Uint8List bytes) =>
      memory.publishEnrollment(bytes);
  @override
  Future<void> cancel() => memory.cancel();
  @override
  Future<void> close() => memory.close();
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async => FaultStore(await memory.openStore(create: create), this);
}

final class FaultStore implements ExperimentalSyntheticCiphertextStore {
  FaultStore(this.delegate, this.port);
  final ExperimentalSyntheticCiphertextStore delegate;
  final FaultPort port;
  bool committed = false;
  @override
  String get fixtureId => delegate.fixtureId;
  @override
  void Function()? get onRevoked => delegate.onRevoked;
  @override
  set onRevoked(void Function()? callback) {
    delegate.onRevoked = callback;
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    await port.beforeRead?.call(id);
    yield* delegate.readObject(id);
  }

  @override
  Future<Uint8List?> readHead() async {
    await port.beforeHead?.call();
    final result = await delegate.readHead();
    if (committed && port.fault == 'head-readback' && result != null)
      return Uint8List.fromList(result)..[0] ^= 1;
    return result;
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    port.installs++;
    final bytes = BytesBuilder();
    await for (final chunk in ciphertext) {
      bytes.add(chunk);
    }
    final value = bytes.takeBytes();
    if (port.fault == 'corrupt-install') value[value.length - 1] ^= 1;
    await delegate.installObject(id, Stream.value(value));
    if (port.fault == 'cache-lost-reply')
      throw StateError('Generated lost cache acknowledgement');
    if (port.fault == 'revoke-install') onRevoked?.call();
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    port.commits++;
    if (port.fault == 'before-commit')
      throw StateError('Generated denied publication');
    await delegate.commitHead(expected, next);
    committed = true;
    if (port.fault == 'after-commit')
      throw StateError('Generated lost acknowledgement');
  }

  @override
  Future<void> cancel() => delegate.cancel();
  @override
  Future<void> close() => delegate.close();
}

void main() {
  late MemoryPort memory;
  late FaultPort port;
  ExperimentalEnrolledWalletSession? session;
  Uint8List? saved;
  setUp(() async {
    memory = MemoryPort();
    port = FaultPort(memory);
    session = null;
    saved = null;
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
  });
  tearDown(() async {
    saved?.fillRange(0, saved!.length, 0);
    await session?.close();
    memory.dispose();
  });
  Future<ExperimentalEnrolledWalletSession> open() async =>
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );

  for (final fault in [
    'corrupt-install',
    'revoke-install',
    'before-commit',
    'after-commit',
    'head-readback',
  ]) {
    test(
      'registration $fault retains original objects and reconciles without retry',
      () async {
        var wallet = await open();
        final original = (await wallet.documents()).head;
        final prior = {
          for (final entry in memory.data!.files.entries)
            entry.key: Uint8List.fromList(entry.value),
        };
        final kit = await wallet.createRecoveryKitCandidate(
          reviewedHead: original,
        );
        saved = kit.encodeForSave();
        kit.checkSavedCopy(saved!);
        kit.checkEnvelopeReadback(kit.recoveryEnvelope);
        port.fault = fault;
        final publicationMayHaveRun = {
          'before-commit',
          'after-commit',
          'head-readback',
        }.contains(fault);
        await expectLater(
          wallet.registerRecoveryKitCandidate(kit),
          publicationMayHaveRun
              ? throwsA(isA<ExperimentalCommitOutcomeUnknown>())
              : throwsA(anything),
        );
        expect(kit.isDisposed, isTrue);
        for (final entry in prior.entries)
          expect(memory.data!.files[entry.key], entry.value);
        expect(port.commits, publicationMayHaveRun ? 1 : 0);
        final changed = {'after-commit', 'head-readback'}.contains(fault);
        expect(memory.data!.head, changed ? isNot(original) : original);
        await wallet.close();
        port.fault = null;
        wallet = await open();
        expect(
          (await wallet.documents()).recovery?.entries.length ?? 0,
          changed ? 1 : 0,
        );
        expect(
          port.commits,
          publicationMayHaveRun ? 1 : 0,
          reason: 'No automatic publication retry',
        );
      },
    );
  }

  test('uncertain public envelope creation retries readback without a second write', () async {
    final wallet = await open(), head = (await wallet.documents()).head;
    final kit = await wallet.createRecoveryKitCandidate(reviewedHead: head);
    saved = kit.encodeForSave();
    kit.checkSavedCopy(saved!);
    port.fault = 'cache-lost-reply';
    await expectLater(wallet.stageRecoveryKitCandidate(kit), throwsStateError);
    expect(port.installs, 1);
    expect(kit.envelopeReadbackChecked, isFalse);
    expect(memory.data!.head, head);
    port.fault = null;
    await wallet.stageRecoveryKitCandidate(kit);
    expect(port.installs, 1);
    expect(kit.envelopeReadbackChecked, isTrue);
    await wallet.registerRecoveryKitCandidate(kit);
    expect(
      port.installs,
      2,
      reason: 'One envelope and one catalog, no overwritten envelope',
    );
    expect((await wallet.documents()).recovery!.entries, hasLength(1));
  });

  test(
    'corrupt public envelope is retained and never repaired by overwrite',
    () async {
      final wallet = await open(), head = (await wallet.documents()).head;
      final kit = await wallet.createRecoveryKitCandidate(reviewedHead: head);
      saved = kit.encodeForSave();
      kit.checkSavedCopy(saved!);
      port.fault = 'corrupt-install';
      await expectLater(
        wallet.stageRecoveryKitCandidate(kit),
        throwsFormatException,
      );
      port.fault = null;
      await expectLater(
        wallet.stageRecoveryKitCandidate(kit),
        throwsFormatException,
      );
      expect(port.installs, 1);
      expect(port.commits, 0);
      expect(memory.data!.head, head);
      expect(kit.envelopeReadbackChecked, isFalse);
    },
  );
}
