// Public synthetic one-document fixture only. Not a product catalog or kit.
import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

Uint8List fixtureId(int value) => Uint8List(16)..[15] = value;
String hex(Uint8List bytes) =>
    bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
SecureKey _derive(SodiumSumo sodium, SecureKey root, String purpose) =>
    sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: purpose,
      subkeyId: BigInt.one,
      subkeyLen: 32,
    );

Future<
  ({List<Uint8List> archive, Map<String, Object> kit, String digest, int size})
>
createSyntheticArchive(SodiumSumo sodium) async {
  final root = sodium.secureRandom(32),
      content = sodium.secureRandom(32),
      recovery = sodium.secureRandom(32);
  SecureKey? catalogKey, inventoryKey;
  final vault = fixtureId(10),
      snapshot = fixtureId(11),
      envelopeId = fixtureId(1),
      catalogId = fixtureId(2),
      payloadId = fixtureId(3),
      documentId = fixtureId(4);
  try {
    final plain = Uint8List.fromList(List.generate(196613, (i) => i % 251));
    final originalDigest = sodium.crypto.genericHash.call(
      message: plain,
      outLen: 32,
    );
    Stream<Uint8List> input() async* {
      for (var i = 0; i < plain.length; i += 65536) {
        yield Uint8List.fromList(
          plain.sublist(i, (i + 65536).clamp(0, plain.length)),
        );
      }
    }

    final ciphertext = await ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: content,
      context: ExperimentalPayloadContext(
        vaultId: vault,
        documentId: documentId,
        payloadId: payloadId,
      ),
      plaintext: input(),
      checkActive: () {},
    ).toList();
    // The archive source contract uses transport chunks <=64 KiB.
    final payload = Uint8List.fromList(ciphertext.expand((x) => x).toList());
    final envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: root,
      vaultId: vault,
      envelopeId: envelopeId,
    );
    catalogKey = _derive(sodium, root, 'DSINDEX1');
    inventoryKey = _derive(sodium, root, 'DSINV001');
    final name = utf8.encode('Synthetic family document');
    final catalogPlain = Uint8List(66 + name.length);
    catalogPlain.setRange(0, 16, documentId);
    catalogPlain.setRange(16, 32, payloadId);
    content.runUnlockedSync((bytes) => catalogPlain.setRange(32, 64, bytes));
    ByteData.sublistView(catalogPlain).setUint16(64, name.length, Endian.big);
    catalogPlain.setRange(66, catalogPlain.length, name);
    final nonce = sodium.randombytes.buf(24);
    final header = Uint8List.fromList([
      0x44,
      0x53,
      0x46,
      0x43,
      1,
      ...vault,
      ...snapshot,
      ...catalogId,
      ...nonce,
    ]);
    late Uint8List catalog;
    try {
      catalog = Uint8List.fromList([
        ...header,
        ...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: catalogPlain,
          nonce: nonce,
          key: catalogKey,
          additionalData: header,
        ),
      ]);
    } finally {
      catalogPlain.fillRange(0, catalogPlain.length, 0);
    }
    final data = [envelope, catalog, payload];
    final entries = List.generate(
      3,
      (i) => ExperimentalBackupEntry(
        id: fixtureId(i + 1),
        kind: i + 1,
        length: data[i].length,
        digest: sodium.crypto.genericHash.call(message: data[i], outLen: 32),
      ),
    );
    final inventory = ExperimentalBackupInventory.seal(
      sodium: sodium,
      inventoryKey: inventoryKey,
      vaultId: vault,
      snapshotId: snapshot,
      envelopeId: envelopeId,
      entries: entries,
    );
    Stream<Uint8List> chunks(Uint8List bytes) async* {
      for (var i = 0; i < bytes.length; i += 65536) {
        yield Uint8List.fromList(
          bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
        );
      }
    }

    final archive = await ExperimentalBackupArchive.write(
      sodium: sodium,
      vaultId: vault,
      snapshotId: snapshot,
      envelopeId: envelopeId,
      envelope: envelope,
      inventory: inventory,
      objects: [
        for (var i = 1; i < 3; i++)
          ExperimentalArchiveObject(
            entry: entries[i],
            openRead: () => chunks(data[i]),
          ),
      ],
      checkActive: () {},
    ).toList();
    return (
      archive: archive,
      kit: {
        'vault': vault.toList(),
        'snapshot': snapshot.toList(),
        'envelope': envelopeId.toList(),
        'secret': recovery.runUnlockedSync((b) => b.toList()),
      },
      digest: hex(originalDigest),
      size: plain.length,
    );
  } finally {
    inventoryKey?.dispose();
    catalogKey?.dispose();
    content.dispose();
    root.dispose();
    recovery.dispose();
  }
}

final class _HashQuarantine implements ExperimentalPlaintextQuarantine {
  _HashQuarantine(this.sodium)
    : _hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
  final SodiumSumo sodium;
  final GenericHashConsumer _hash;
  int bytes = 0;
  Uint8List? digest;
  bool _closed = false, discarded = false;
  @override
  Future<void> append(Uint8List chunk) async {
    if (_closed || discarded) throw StateError('Closed synthetic quarantine');
    bytes += chunk.length;
    _hash.add(chunk);
  }

  Future<void> finish() async {
    digest = await _hash.close();
    _closed = true;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    bytes = 0;
    if (!_closed) {
      await _hash.close();
      _closed = true;
    }
    digest = null;
  }
}

Future<({String name, String digest, int bytes})> restoreSyntheticArchive(
  SodiumSumo sodium,
  Stream<Uint8List> archive,
  Map<String, dynamic> kit, {
  void Function()? onDiscard,
}) async {
  Uint8List field(String name, int length) {
    final value = kit[name];
    if (value is! List ||
        value.length != length ||
        value.any((x) => x is! int || x < 0 || x > 255)) {
      throw const FormatException('Invalid synthetic kit');
    }
    return Uint8List.fromList(value.cast<int>());
  }

  final vault = field('vault', 16),
      snapshot = field('snapshot', 16),
      envelopeId = field('envelope', 16);
  final secretBytes = field('secret', 32);
  final recovery = sodium.secureCopy(secretBytes);
  secretBytes.fillRange(0, secretBytes.length, 0);
  SecureKey? root, inventoryKey, catalogKey, content;
  ExperimentalBackupInventory? inventory;
  ExperimentalPayloadContext? context;
  final session = ExperimentalInventorySession();
  final verified = <ExperimentalVerifiedObject>[];
  final quarantine = _HashQuarantine(sodium);
  String? name;
  Uint8List? payloadId;
  var active = true, catalogs = 0, payloads = 0;
  void check() {
    if (!active) throw StateError('Synthetic restore closed');
  }

  try {
    await ExperimentalBackupArchive.read(
      archive: archive,
      checkActive: check,
      bootstrap: (bootstrap) async {
        if (!sodium.memcmp(vault, bootstrap.vaultId) ||
            !sodium.memcmp(snapshot, bootstrap.snapshotId) ||
            !sodium.memcmp(envelopeId, bootstrap.envelopeId))
          throw const FormatException('Wrong kit identities');
        root = ExperimentalRecoveryEnvelope.unwrap(
          sodium: sodium,
          recoveryKey: recovery,
          expectedVaultId: vault,
          expectedEnvelopeId: envelopeId,
          encoded: bootstrap.envelope,
        );
        inventoryKey = _derive(sodium, root!, 'DSINV001');
        catalogKey = _derive(sodium, root!, 'DSINDEX1');
        inventory = ExperimentalBackupInventory.open(
          sodium: sodium,
          inventoryKey: inventoryKey!,
          expectedVaultId: vault,
          expectedSnapshotId: snapshot,
          expectedEnvelopeId: envelopeId,
          encoded: bootstrap.inventory,
          session: session,
        );
        verified.add(
          await inventory!.verifyObject(
            id: envelopeId,
            ciphertext: Stream.value(bootstrap.envelope),
          ),
        );
        return (ExperimentalBackupEntry entry, Stream<Uint8List> stream) async {
          inventory!.requireMatchingEntry(entry);
          if (entry.kind == 2) {
            if (++catalogs != 1 || payloads != 0 || entry.length > 512)
              throw const FormatException('Invalid fixture catalog');
            final encoded = Uint8List.fromList(
              (await stream.toList()).expand((x) => x).toList(),
            );
            verified.add(
              await inventory!.verifyObject(
                id: entry.id,
                ciphertext: Stream.value(encoded),
              ),
            );
            if (encoded.length < 77 + 16 + 66)
              throw const FormatException('Truncated fixture catalog');
            final header = Uint8List.sublistView(encoded, 0, 77);
            final expected = [
              0x44,
              0x53,
              0x46,
              0x43,
              1,
              ...vault,
              ...snapshot,
              ...entry.id,
            ];
            for (var i = 0; i < expected.length; i++) {
              if (header[i] != expected[i])
                throw const FormatException('Wrong fixture catalog context');
            }
            final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
              cipherText: Uint8List.sublistView(encoded, 77),
              nonce: Uint8List.sublistView(header, 53),
              key: catalogKey!,
              additionalData: header,
            );
            try {
              if (plain.length < 66)
                throw const FormatException('Truncated fixture fields');
              final length = ByteData.sublistView(plain)
                  .getUint16(64, Endian.big);
              if (length < 1 || length > 256 || plain.length != 66 + length)
                throw const FormatException('Fixture name bounds');
              payloadId = Uint8List.fromList(plain.sublist(16, 32));
              context = ExperimentalPayloadContext(
                vaultId: vault,
                documentId: Uint8List.fromList(plain.sublist(0, 16)),
                payloadId: payloadId!,
              );
              content = sodium.secureCopy(Uint8List.sublistView(plain, 32, 64));
              name = utf8.decode(plain.sublist(66), allowMalformed: false);
            } finally {
              plain.fillRange(0, plain.length, 0);
            }
          } else {
            if (++payloads != 1 ||
                content == null ||
                payloadId == null ||
                !sodium.memcmp(entry.id, payloadId!))
              throw const FormatException('Invalid fixture dependency');
            verified.add(
              await inventory!.verifyAndDecryptPayload(
                id: entry.id,
                contentKey: content!,
                context: context!,
                ciphertext: stream,
                quarantine: quarantine,
              ),
            );
          }
        };
      },
    );
    if (catalogs != 1 || payloads != 1 || name == null)
      throw const FormatException('Incomplete fixture archive');
    inventory!.requireComplete(verified);
    await quarantine.finish();
    check();
    return (
      name: name!,
      digest: hex(quarantine.digest!),
      bytes: quarantine.bytes,
    );
  } catch (_) {
    await quarantine.discard();
    onDiscard?.call();
    rethrow;
  } finally {
    active = false;
    session.invalidate();
    content?.dispose();
    catalogKey?.dispose();
    inventoryKey?.dispose();
    root?.dispose();
    recovery.dispose();
  }
}
