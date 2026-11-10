import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_import_operation.dart';
import 'package:vault_core/experimental_operation_record.dart';
import 'package:vault_crypto/experimental_operation_envelope.dart';
import 'package:vault_crypto/experimental_operation_payload.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

final class _Sink implements ExperimentalPlaintextQuarantine {
  final bytes = <int>[];
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async => bytes.addAll(chunk);
  @override
  Future<void> discard() async {
    discarded = true;
    bytes.clear();
  }
}

Uint8List id(int value) => Uint8List(16)..[15] = value;

void main() {
  late SodiumSumo sodium;
  late SecureKey key, wrongKey;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    key = sodium.secureRandom(32);
    wrongKey = sodium.secureRandom(32);
  });
  tearDown(() {
    key.dispose();
    wrongKey.dispose();
  });

  test('operation payload rejects a different valid ciphertext and discards plaintext', () async {
    final context = ExperimentalPayloadContext(
      vaultId: id(1),
      documentId: id(2),
      payloadId: id(3),
    );
    Future<List<Uint8List>> encrypt(int value) =>
        ExperimentalStreamPipeline.encrypt(
          sodium: sodium,
          key: key,
          context: context,
          plaintext: Stream.value(Uint8List.fromList([value, 2, 3])),
          checkActive: () {},
        ).toList();
    final expected = await encrypt(1), substitute = await encrypt(9);
    final digest = await sodium.crypto.genericHash.stream(
      messages: Stream.fromIterable(expected),
      outLen: 32,
    );
    final record = ExperimentalOperationRecord(
      operationId: id(4),
      payloadId: id(3),
      state: ExperimentalImportState.verified,
      ciphertextBytes: expected.fold<int>(
        0,
        (sum, chunk) => sum + chunk.length,
      ),
      ciphertextDigest: digest,
    );
    final sealed = ExperimentalOperationEnvelope.seal(
      sodium: sodium,
      journalKey: key,
      vaultId: id(1),
      record: record,
      checkActive: () {},
    );
    var proofActive = true;
    final proof = ExperimentalOperationEnvelope.openCurrent(
      sodium: sodium,
      journalKey: key,
      expectedVaultId: id(1),
      expectedOperationId: id(4),
      expectedPayloadId: id(3),
      expectedCurrentDigest: ExperimentalOperationEnvelope.digest(
        sodium,
        sealed,
      ),
      encoded: sealed,
      checkActive: () {
        if (!proofActive) throw StateError('Locked');
      },
    );
    Future<void> verify(List<Uint8List> wire, _Sink sink) =>
        ExperimentalOperationPayload.verifyToQuarantine(
          sodium: sodium,
          contentKey: key,
          operation: proof,
          context: context,
          ciphertext: Stream.fromIterable(wire),
          quarantine: sink,
          checkActive: () {},
        );
    final valid = _Sink();
    await verify(expected, valid);
    expect(valid.bytes, [1, 2, 3]);
    final rejected = _Sink();
    await expectLater(verify(substitute, rejected), throwsFormatException);
    expect(rejected.discarded, isTrue);
    expect(rejected.bytes, isEmpty);

    final wrongContext = _Sink();
    await expectLater(
      ExperimentalOperationPayload.verifyToQuarantine(
        sodium: sodium,
        contentKey: key,
        operation: proof,
        context: ExperimentalPayloadContext(
          vaultId: id(1),
          documentId: id(2),
          payloadId: id(8),
        ),
        ciphertext: Stream.fromIterable(expected),
        quarantine: wrongContext,
        checkActive: () {},
      ),
      throwsFormatException,
    );
    expect(wrongContext.discarded, isTrue);

    final wrongVault = _Sink();
    await expectLater(
      ExperimentalOperationPayload.verifyToQuarantine(
        sodium: sodium,
        contentKey: key,
        operation: proof,
        context: ExperimentalPayloadContext(
          vaultId: id(9),
          documentId: id(2),
          payloadId: id(3),
        ),
        ciphertext: Stream.fromIterable(expected),
        quarantine: wrongVault,
        checkActive: () {},
      ),
      throwsFormatException,
    );
    expect(wrongVault.discarded, isTrue);

    var active = true;
    Stream<Uint8List> interrupted() async* {
      yield expected.first;
      active = false;
      yield* Stream.fromIterable(expected.skip(1));
    }

    final locked = _Sink();
    await expectLater(
      ExperimentalOperationPayload.verifyToQuarantine(
        sodium: sodium,
        contentKey: key,
        operation: proof,
        context: context,
        ciphertext: interrupted(),
        quarantine: locked,
        checkActive: () {
          if (!active) throw StateError('Locked');
        },
      ),
      throwsStateError,
    );
    expect(locked.discarded, isTrue);
    proofActive = false;
    final staleProof = _Sink();
    await expectLater(verify(expected, staleProof), throwsStateError);
    expect(staleProof.discarded, isTrue);
  });

  test(
    'synthetic journal key is purpose separated and rejects a stale derivation',
    () {
      final derived = ExperimentalOperationEnvelope.deriveSyntheticJournalKey(
        sodium: sodium,
        rootKey: key,
        checkActive: () {},
      );
      final again = ExperimentalOperationEnvelope.deriveSyntheticJournalKey(
        sodium: sodium,
        rootKey: key,
        checkActive: () {},
      );
      final otherPurpose = sodium.crypto.kdf.deriveFromKey(
        masterKey: key,
        context: 'DSOTHER1',
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      try {
        expect(
          derived.runUnlockedSync(
            (a) => again.runUnlockedSync((b) => sodium.memcmp(a, b)),
          ),
          isTrue,
        );
        expect(
          derived.runUnlockedSync(
            (a) => otherPurpose.runUnlockedSync((b) => sodium.memcmp(a, b)),
          ),
          isFalse,
        );
        var checks = 0;
        expect(
          () => ExperimentalOperationEnvelope.deriveSyntheticJournalKey(
            sodium: sodium,
            rootKey: key,
            checkActive: () {
              if (++checks == 2) throw StateError('Locked');
            },
          ),
          throwsStateError,
        );
      } finally {
        derived.dispose();
        again.dispose();
        otherPurpose.dispose();
      }
    },
  );

  test('synthetic operation envelope authenticates all bytes and trusted identities', () {
    final record = ExperimentalOperationRecord(
      operationId: id(2),
      payloadId: id(3),
      state: ExperimentalImportState.verified,
      ciphertextBytes: 123,
      ciphertextDigest: Uint8List(32),
    );
    final encoded = ExperimentalOperationEnvelope.seal(
      sodium: sodium,
      journalKey: key,
      vaultId: id(1),
      record: record,
      checkActive: () {},
    );
    ExperimentalOperationRecord open(
      Uint8List bytes, {
      SecureKey? usingKey,
      int vault = 1,
      int operation = 2,
      int payload = 3,
    }) => ExperimentalOperationEnvelope.open(
      sodium: sodium,
      journalKey: usingKey ?? key,
      expectedVaultId: id(vault),
      expectedOperationId: id(operation),
      expectedPayloadId: id(payload),
      encoded: bytes,
      checkActive: () {},
    );
    expect(open(encoded).ciphertextBytes, 123);
    for (var i = 0; i < encoded.length; i++) {
      final changed = Uint8List.fromList(encoded)..[i] ^= 1;
      expect(() => open(changed), throwsA(anything), reason: 'Changed byte $i');
    }
    expect(() => open(encoded, usingKey: wrongKey), throwsA(anything));
    expect(() => open(encoded, vault: 4), throwsFormatException);
    expect(() => open(encoded, operation: 4), throwsFormatException);
    expect(() => open(encoded, payload: 4), throwsFormatException);
    expect(
      () => open(Uint8List.sublistView(encoded, 0, encoded.length - 1)),
      throwsFormatException,
    );
  });

  test('synthetic operation envelope rejects lock before or after crypto', () {
    final record = ExperimentalOperationRecord(
      operationId: id(2),
      payloadId: id(3),
      state: ExperimentalImportState.verified,
      ciphertextBytes: 123,
      ciphertextDigest: Uint8List(32),
    );
    final encoded = ExperimentalOperationEnvelope.seal(
      sodium: sodium,
      journalKey: key,
      vaultId: id(1),
      record: record,
      checkActive: () {},
    );
    for (final failOn in [1, 2]) {
      var checks = 0;
      void check() {
        if (++checks == failOn) throw StateError('Locked');
      }

      expect(
        () => ExperimentalOperationEnvelope.open(
          sodium: sodium,
          journalKey: key,
          expectedVaultId: id(1),
          expectedOperationId: id(2),
          expectedPayloadId: id(3),
          encoded: encoded,
          checkActive: check,
        ),
        throwsStateError,
      );
      checks = 0;
      expect(
        () => ExperimentalOperationEnvelope.seal(
          sodium: sodium,
          journalKey: key,
          vaultId: id(1),
          record: record,
          checkActive: check,
        ),
        throwsStateError,
      );
    }
  });

  test('trusted current digest rejects an older valid synthetic record', () {
    Uint8List seal(ExperimentalImportState state) =>
        ExperimentalOperationEnvelope.seal(
          sodium: sodium,
          journalKey: key,
          vaultId: id(1),
          record: ExperimentalOperationRecord(
            operationId: id(2),
            payloadId: id(3),
            state: state,
            ciphertextBytes: 123,
            ciphertextDigest: Uint8List(32),
          ),
          checkActive: () {},
        );
    final old = seal(ExperimentalImportState.verified);
    final current = seal(ExperimentalImportState.published);
    final currentDigest = ExperimentalOperationEnvelope.digest(sodium, current);
    ExperimentalOperationRecord open(
      Uint8List bytes,
      Uint8List expected, {
      void Function()? check,
    }) => ExperimentalOperationEnvelope.openIfDigestMatches(
      sodium: sodium,
      journalKey: key,
      expectedVaultId: id(1),
      expectedOperationId: id(2),
      expectedPayloadId: id(3),
      expectedCurrentDigest: expected,
      encoded: bytes,
      checkActive: check ?? () {},
    );
    expect(() => open(old, currentDigest), throwsFormatException);
    expect(
      open(current, currentDigest).state,
      ExperimentalImportState.published,
    );
    // Rolling back the trusted digest as well remains undetectable here.
    expect(
      open(old, ExperimentalOperationEnvelope.digest(sodium, old)).state,
      ExperimentalImportState.verified,
    );
    final mutable = Uint8List.fromList(current);
    var checks = 0;
    final result = open(
      mutable,
      currentDigest,
      check: () {
        if (++checks == 2) mutable.setAll(0, old);
      },
    );
    expect(result.state, ExperimentalImportState.published);
  });
}
