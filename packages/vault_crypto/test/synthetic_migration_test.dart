/// Bounded synthetic migration proof; NOT a backup format or restore feature.
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

final class _SyntheticQuarantine implements ExperimentalPlaintextQuarantine {
  final List<int> _bytes = [];
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async => _bytes.addAll(chunk);
  @override
  Future<void> discard() async {
    _bytes.clear();
    discarded = true;
  }
}

void main() {
  test('synthetic clean-session migration requires kit, authenticated inventory and complete ciphertext', () async {
    final sodium = await SodiumSumoInit.init();
    final recovery = sodium.secureRandom(32);
    final root = sodium.secureRandom(32);
    final contentKey = sodium.secureRandom(32);
    addTearDown(recovery.dispose);
    final vaultId = Uint8List.fromList(List.generate(16, (i) => i));
    final envelopeId = Uint8List.fromList(List.generate(16, (i) => i + 16));
    final catalogId = Uint8List.fromList(List.generate(16, (i) => i + 80));
    final documentId = Uint8List.fromList(List.generate(16, (i) => i + 32));
    final payloadId = Uint8List.fromList(List.generate(16, (i) => i + 48));
    final archiveId = Uint8List.fromList(List.generate(16, (i) => i + 64));
    final context = ExperimentalPayloadContext(
      vaultId: vaultId,
      documentId: documentId,
      payloadId: payloadId,
    );
    final original = Uint8List.fromList(List.generate(131073, (i) => i % 251));
    Stream<Uint8List> input() async* {
      for (var i = 0; i < original.length; i += 65536) {
        yield Uint8List.fromList(
          original.sublist(i, (i + 65536).clamp(0, original.length)),
        );
      }
    }

    final ciphertext = await ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: contentKey,
      context: context,
      plaintext: input(),
      checkActive: () {},
    ).toList();
    final digest = await sodium.crypto.genericHash.stream(
      messages: Stream.fromIterable(ciphertext),
      outLen: 32,
    );
    final envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: root,
      vaultId: vaultId,
      envelopeId: envelopeId,
    );
    final manifestKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'DSINDEX1',
      subkeyId: BigInt.one,
      subkeyLen: 32,
    );
    final nonce = sodium.randombytes.buf(24);
    final aad = Uint8List.fromList([
      0x44,
      0x53,
      0x42,
      0x4d,
      1,
      ...vaultId,
      ...archiveId,
      ...nonce,
    ]);
    final manifest = Uint8List(96);
    manifest.setRange(0, 16, documentId);
    manifest.setRange(16, 32, payloadId);
    contentKey.runUnlockedSync((bytes) => manifest.setRange(32, 64, bytes));
    manifest.setRange(64, 96, digest);
    final protectedManifest = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
      message: manifest,
      nonce: nonce,
      key: manifestKey,
      additionalData: aad,
    );
    manifest.fillRange(0, manifest.length, 0);
    final inventoryKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'DSINV001',
      subkeyId: BigInt.one,
      subkeyLen: 32,
    );
    final envelopeDigest = sodium.crypto.genericHash.call(
      message: envelope,
      outLen: 32,
    );
    final catalogDigest = sodium.crypto.genericHash.call(
      message: protectedManifest,
      outLen: 32,
    );
    final ciphertextLength = ciphertext.fold<int>(
      0,
      (total, chunk) => total + chunk.length,
    );
    final inventory = ExperimentalBackupInventory.seal(
      sodium: sodium,
      inventoryKey: inventoryKey,
      vaultId: vaultId,
      snapshotId: archiveId,
      envelopeId: envelopeId,
      entries: [
        ExperimentalBackupEntry(
          id: envelopeId,
          kind: 1,
          length: envelope.length,
          digest: envelopeDigest,
        ),
        ExperimentalBackupEntry(
          id: catalogId,
          kind: 2,
          length: protectedManifest.length,
          digest: catalogDigest,
        ),
        ExperimentalBackupEntry(
          id: payloadId,
          kind: 3,
          length: ciphertextLength,
          digest: digest,
        ),
      ],
    );
    inventoryKey.dispose();
    manifestKey.dispose();
    contentKey.dispose();
    root.dispose(); // No surviving original-device vault or content keys.

    final wrongRecovery = sodium.secureRandom(32);
    addTearDown(wrongRecovery.dispose);
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: wrongRecovery,
        expectedVaultId: vaultId,
        expectedEnvelopeId: envelopeId,
        encoded: envelope,
      ),
      throwsA(anything),
    );
    final restoredRoot = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: vaultId,
      expectedEnvelopeId: envelopeId,
      encoded: envelope,
    );
    addTearDown(restoredRoot.dispose);
    final restoredInventoryKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: restoredRoot,
      context: 'DSINV001',
      subkeyId: BigInt.one,
      subkeyLen: 32,
    );
    addTearDown(restoredInventoryKey.dispose);
    final session = ExperimentalInventorySession();
    final openedInventory = ExperimentalBackupInventory.open(
      sodium: sodium,
      inventoryKey: restoredInventoryKey,
      expectedVaultId: vaultId,
      expectedSnapshotId: archiveId,
      expectedEnvelopeId: envelopeId,
      encoded: inventory,
      session: session,
    );
    expect(
      () => ExperimentalBackupInventory.open(
        sodium: sodium,
        inventoryKey: restoredInventoryKey,
        expectedVaultId: vaultId,
        expectedSnapshotId: Uint8List(16),
        expectedEnvelopeId: envelopeId,
        encoded: inventory,
        session: session,
      ),
      throwsFormatException,
    );
    final alteredCatalog = Uint8List.fromList(protectedManifest)..[0] ^= 1;
    await expectLater(
      openedInventory.verifyObject(
        id: catalogId,
        ciphertext: Stream.value(alteredCatalog),
      ),
      throwsFormatException,
    );
    final envelopeToken = await openedInventory.verifyObject(
      id: envelopeId,
      ciphertext: Stream.value(envelope),
    );
    final catalogToken = await openedInventory.verifyObject(
      id: catalogId,
      ciphertext: Stream.value(protectedManifest),
    );
    expect(
      () => openedInventory.requireComplete([envelopeToken, catalogToken]),
      throwsFormatException,
    );
    final restoredManifestKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: restoredRoot,
      context: 'DSINDEX1',
      subkeyId: BigInt.one,
      subkeyLen: 32,
    );
    addTearDown(restoredManifestKey.dispose);
    final badManifest = Uint8List.fromList(protectedManifest)..[0] ^= 1;
    expect(
      () => sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: badManifest,
        nonce: nonce,
        key: restoredManifestKey,
        additionalData: aad,
      ),
      throwsA(anything),
    );
    final wrongArchive = Uint8List.fromList(aad)..[21] ^= 1;
    expect(
      () => sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: protectedManifest,
        nonce: nonce,
        key: restoredManifestKey,
        additionalData: wrongArchive,
      ),
      throwsA(anything),
    );
    final plainManifest = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: protectedManifest,
      nonce: nonce,
      key: restoredManifestKey,
      additionalData: aad,
    );
    addTearDown(() => plainManifest.fillRange(0, plainManifest.length, 0));
    expect(plainManifest.length, 96);
    final restoredDocId = Uint8List.fromList(
      Uint8List.sublistView(plainManifest, 0, 16),
    );
    final restoredPayloadId = Uint8List.fromList(
      Uint8List.sublistView(plainManifest, 16, 32),
    );
    final restoredContentKey = sodium.secureCopy(
      Uint8List.sublistView(plainManifest, 32, 64),
    );
    addTearDown(restoredContentKey.dispose);
    final expectedDigest = Uint8List.fromList(
      Uint8List.sublistView(plainManifest, 64, 96),
    );
    final actualDigest = await sodium.crypto.genericHash.stream(
      messages: Stream.fromIterable(ciphertext),
      outLen: 32,
    );
    expect(sodium.memcmp(actualDigest, expectedDigest), isTrue);
    final missingDigest = await sodium.crypto.genericHash.stream(
      messages: Stream.fromIterable(
        ciphertext.sublist(0, ciphertext.length - 1),
      ),
      outLen: 32,
    );
    expect(sodium.memcmp(missingDigest, expectedDigest), isFalse);
    final restoredContext = ExperimentalPayloadContext(
      vaultId: vaultId,
      documentId: restoredDocId,
      payloadId: restoredPayloadId,
    );
    final quarantine = _SyntheticQuarantine();
    final incompleteStage = _SyntheticQuarantine();
    await expectLater(
      openedInventory.verifyAndDecryptPayload(
        id: restoredPayloadId,
        contentKey: restoredContentKey,
        context: restoredContext,
        ciphertext: Stream.fromIterable(ciphertext.take(ciphertext.length - 1)),
        quarantine: incompleteStage,
      ),
      throwsA(anything),
    );
    expect(incompleteStage.discarded, isTrue);
    expect(incompleteStage._bytes, isEmpty);
    final payloadToken = await openedInventory.verifyAndDecryptPayload(
      id: restoredPayloadId,
      contentKey: restoredContentKey,
      context: restoredContext,
      ciphertext: Stream.fromIterable(ciphertext),
      quarantine: quarantine,
    );
    openedInventory.requireComplete([
      envelopeToken,
      catalogToken,
      payloadToken,
    ]);
    session.invalidate();
    expect(
      () => openedInventory.requireComplete([
        envelopeToken,
        catalogToken,
        payloadToken,
      ]),
      throwsStateError,
    );
    expect(quarantine._bytes, original);
    expect(quarantine.discarded, isFalse);
  });
}
