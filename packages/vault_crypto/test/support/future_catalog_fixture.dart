// Generated refusal fixture, not a supported future catalog encoder. Its actual
// current-version authenticated head points at unknown-version opaque bytes;
// the catalog body is deliberately NOT claimed valid under a future format.
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'enrollment_memory_port.dart';

final class FutureCatalogFixture {
  static ({Uint8List head, Uint8List catalog}) pointAtVersion({
    required SodiumSumo sodium,
    required SecureKey root,
    required Uint8List head,
    required Uint8List catalog,
    int version = ExperimentalWalletCatalogSession.maximumCatalogVersion + 1,
  }) {
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'DSHEAD01',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    Uint8List? plain;
    try {
      plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: Uint8List.sublistView(head, 45),
        nonce: Uint8List.sublistView(head, 21, 45),
        key: key,
        additionalData: Uint8List.sublistView(head, 0, 45),
      );
      final future = Uint8List.fromList(catalog)..[4] = version;
      plain.setRange(
        36,
        68,
        sodium.crypto.genericHash(message: future, outLen: 32),
      );
      final nonce = sodium.randombytes.buf(24),
          header = Uint8List.fromList(head.sublist(0, 45))
            ..setRange(21, 45, nonce);
      final body = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: nonce,
        key: key,
        additionalData: header,
      );
      return (head: Uint8List.fromList([...header, ...body]), catalog: future);
    } finally {
      try {
        plain?.fillRange(0, plain.length, 0);
      } finally {
        key.dispose();
      }
    }
  }

  // Keeps sodium setup in the crypto test boundary, rather than adding a direct
  // sodium dependency to app widget tests merely to build generated fixtures.
  static Future<void> installOnMemory(MemoryPort memory) async {
    final sodium = await SodiumSumoInit.init(),
        root = sodium.secureCopy(memory.root!);
    try {
      final head = memory.data!.head!;
      // Fixture enrollment starts with exactly one catalog; no actual files/keys.
      final entry = memory.data!.files.entries.single;
      final future = pointAtVersion(
        sodium: sodium,
        root: root,
        head: head,
        catalog: entry.value,
      );
      memory.data!.files[entry.key] = future.catalog;
      memory.data!.head = future.head;
    } finally {
      root.dispose();
    }
  }
}
