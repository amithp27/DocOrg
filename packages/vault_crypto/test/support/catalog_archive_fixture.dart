// Generated bounded multi-document archive; no real user data.
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class Fixture {
  Fixture(this.archive, this.recovery, this.envelope, this.head, this.payloads);
  final List<Uint8List> archive;
  final SecureKey recovery;
  final Uint8List envelope, head;
  final Map<String, Uint8List> payloads;
}

Future<Fixture> fixture(
  SodiumSumo sodium, {
  bool extra = false,
  bool omit = false,
}) async {
  final root = sodium.secureRandom(32),
      recovery = sodium.secureRandom(32),
      content = sodium.secureRandom(32);
  final inventoryKey = sodium.crypto.kdf.deriveFromKey(
    masterKey: root,
    context: 'DSINV001',
    subkeyId: BigInt.one,
    subkeyLen: 32,
  );
  final keys = ExperimentalWalletCatalogSession.open(
    sodium: sodium,
    rootKey: root,
    vaultId: id(20),
  );
  try {
    final payloads = <String, Uint8List>{};
    final assets = <ExperimentalCatalogAsset>[];
    for (var n = 3; n <= (extra ? 6 : 5); n++) {
      final wire = await ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: content,
        context: ExperimentalPayloadContext(
          vaultId: id(20),
          documentId: id(n == 5 ? 11 : 10),
          payloadId: id(n),
        ),
        plaintext: Stream.value(Uint8List(100 + n)..fillRange(0, 100 + n, n)),
        checkActive: () {},
      ).toList();
      final bytes = Uint8List.fromList(wire.expand((b) => b).toList());
      payloads[hex(id(n))] = bytes;
      if (n <= 5)
        assets.add(
          ExperimentalCatalogAsset(
            payloadId: id(n),
            ciphertextBytes: bytes.length,
            digest: sodium.crypto.genericHash.call(message: bytes, outLen: 32),
            contentKey: content,
          ),
        );
    }
    final sealed = keys.seal(
      snapshotId: id(21),
      catalogId: id(2),
      documents: [
        ExperimentalCatalogDocument(
          documentId: id(10),
          name: 'Synthetic shared policy',
          kind: ExperimentalDocumentKind.insurance,
          createdAtUtc: DateTime.utc(2026),
          personIds: {'self', 'family'},
          assets: assets.sublist(0, 2),
        ),
        ExperimentalCatalogDocument(
          documentId: id(11),
          name: 'Synthetic passport',
          kind: ExperimentalDocumentKind.passport,
          createdAtUtc: DateTime.utc(2026, 2),
          personIds: {'family'},
          assets: [assets[2]],
        ),
      ],
    );
    final envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: root,
      vaultId: id(20),
      envelopeId: id(1),
    );
    final objects = <int, Uint8List>{
      1: envelope,
      2: ExperimentalRestoreCatalogBundle.encode(sealed.head, sealed.catalog),
      for (var n = 3; n <= (extra ? 6 : 5); n++) n: payloads[hex(id(n))]!,
    };
    final entries = [
      for (final entry in objects.entries)
        ExperimentalBackupEntry(
          id: id(entry.key),
          kind: entry.key <= 2 ? entry.key : 3,
          length: entry.value.length,
          digest: sodium.crypto.genericHash.call(
            message: entry.value,
            outLen: 32,
          ),
        ),
    ];
    final inventory = ExperimentalBackupInventory.seal(
      sodium: sodium,
      inventoryKey: inventoryKey,
      vaultId: id(20),
      snapshotId: id(21),
      envelopeId: id(1),
      entries: entries,
    );
    final archive = await ExperimentalBackupArchive.write(
      sodium: sodium,
      vaultId: id(20),
      snapshotId: id(21),
      envelopeId: id(1),
      envelope: envelope,
      inventory: inventory,
      objects: [
        for (final entry in entries.where(
          (e) => e.kind != 1 && !(omit && e.id.last == 5),
        ))
          ExperimentalArchiveObject(
            entry: entry,
            openRead: () => Stream.value(objects[entry.id.last]!),
          ),
      ],
      checkActive: () {},
    ).toList();
    return Fixture(archive, recovery, envelope, sealed.head, payloads);
  } catch (_) {
    recovery.dispose();
    rethrow;
  } finally {
    keys.close();
    inventoryKey.dispose();
    root.dispose();
    content.dispose();
  }
}
