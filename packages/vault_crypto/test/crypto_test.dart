import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/vault_crypto.dart';
import 'package:vault_crypto/experimental_context.dart';

import 'vectors.dart';
import 'interop_vectors.dart';

Uint8List hex(String value) => Uint8List.fromList([
  for (var i = 0; i < value.length; i += 2)
    int.parse(value.substring(i, i + 2), radix: 16),
]);
String asHex(Uint8List bytes) =>
    bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
Uint8List offsetView(Uint8List value) {
  final buffer = Uint8List(value.length + 10)
    ..setRange(5, value.length + 5, value);
  return Uint8List.sublistView(buffer, 5, value.length + 5);
}

void main() {
  late SodiumSumo sodium;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });

  test(
    'payload context rejects vault, document and payload substitution',
    () async {
      final crypto = VaultCrypto(sodium);
      addTearDown(crypto.dispose);
      final key = crypto.newKey();
      final ids = List.generate(3, (_) => Uint8List(16));
      Uint8List context() => ExperimentalPayloadContext(
        vaultId: ids[0],
        documentId: ids[1],
        payloadId: ids[2],
      ).encode();
      final plaintext = Uint8List.fromList([1, 2, 3, 4]);
      final frames = await crypto.encryptComplete(
        plaintext,
        key: key,
        context: context(),
      );
      expect(
        await crypto.decryptComplete(frames, key: key, context: context()),
        plaintext,
      );
      for (final id in ids) {
        id[0] = 1;
        await expectLater(
          crypto.decryptComplete(frames, key: key, context: context()),
          throwsA(anything),
        );
        id[0] = 0;
      }
      for (final index in [0, 4, 5, 6]) {
        final altered = context()..[index] ^= 1;
        await expectLater(
          crypto.decryptComplete(frames, key: key, context: altered),
          throwsA(anything),
        );
      }
    },
  );

  test('upstream XChaCha vector with offset byte views and binary AAD', () {
    final key = sodium.secureCopy(
      Uint8List.fromList(List.generate(32, (i) => 128 + i)),
    );
    addTearDown(key.dispose);
    final nonce = hex('07000000404142434445464748494a4b4c4d4e4f50515253');
    final aad = hex('50515253c0c1c2c3c4c5c6c7');
    final message = Uint8List.fromList(
      utf8.encode(
        "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.",
      ),
    );
    final aead = sodium.crypto.aeadXChaCha20Poly1305IETF;
    final cipher = aead.encrypt(
      message: offsetView(message),
      nonce: offsetView(nonce),
      key: key,
      additionalData: offsetView(aad),
    );
    expect(asHex(cipher), aeadExpected);
    expect(
      aead.decrypt(
        cipherText: offsetView(hex(aeadExpected)),
        nonce: nonce,
        key: key,
        additionalData: aad,
      ),
      message,
    );
    for (final index in [0, 50, cipher.length - 1]) {
      final bad = Uint8List.fromList(cipher);
      bad[index] ^= 1;
      expect(
        () => aead.decrypt(
          cipherText: bad,
          nonce: nonce,
          key: key,
          additionalData: aad,
        ),
        throwsA(anything),
      );
    }
    expect(
      () => aead.decrypt(
        cipherText: cipher,
        nonce: nonce,
        key: key,
        additionalData: Uint8List.fromList([0]),
      ),
      throwsA(anything),
    );
  });

  test('upstream purpose KDF vector and exact uint64 key IDs', () {
    final root = sodium.secureCopy(
      Uint8List.fromList(List.generate(32, (i) => i)),
    );
    addTearDown(root.dispose);
    final derived = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'KDF test',
      subkeyId: BigInt.zero,
      subkeyLen: 64,
    );
    try {
      expect(asHex(derived.extractBytes()), kdfExpected);
    } finally {
      derived.dispose();
    }
    final high = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'KDF test',
      subkeyId: BigInt.parse('9007199254740993'),
      subkeyLen: 32,
    );
    final neighbor = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'KDF test',
      subkeyId: BigInt.parse('9007199254740992'),
      subkeyLen: 32,
    );
    try {
      expect(asHex(high.extractBytes()), highKdfExpected);
      expect(
        sodium.memcmp(high.extractBytes(), neighbor.extractBytes()),
        isFalse,
      );
    } finally {
      high.dispose();
      neighbor.dispose();
    }
  });

  test('upstream Argon2id13 binary password and exact memory-unit vector', () {
    final password = hex(pwhashPasswordHex);
    final key = sodium.crypto.pwhash.callRaw(
      outLen: 155,
      password: Int8List.view(
        password.buffer,
        password.offsetInBytes,
        password.length,
      ),
      salt: hex(pwhashSaltHex),
      opsLimit: 5,
      memLimit: 7256678,
      alg: CryptoPwhashAlgorithm.argon2id13,
    );
    try {
      expect(asHex(key.extractBytes()), pwhashExpected);
    } finally {
      key.dispose();
    }
  });

  test(
    'native C-generated stream decrypts with identical binary context',
    () async {
      final key = sodium.secureCopy(
        Uint8List.fromList(List.generate(32, (i) => i)),
      );
      addTearDown(key.dispose);
      final parts = await sodium.crypto.secretStream
          .pullEx(
            cipherStream: Stream.fromIterable(
              nativeStreamFrames.map(
                (x) => SecretStreamCipherMessage(
                  base64Decode(x),
                  additionalData: Uint8List.fromList([0, 255, 128, 2]),
                ),
              ),
            ),
            key: key,
          )
          .toList();
      expect(
        utf8.decode(parts.expand((x) => x.message).toList()),
        'Fictional — नमूना\x00',
      );
      expect(parts.last.tag, SecretStreamMessageTag.finalPush);
    },
  );

  test('export public browser stream for independent native C decode', () async {
    final key = sodium.secureCopy(
      Uint8List.fromList(List.generate(32, (i) => i)),
    );
    addTearDown(key.dispose);
    final plain = Uint8List.fromList(utf8.encode('Fictional — नमूना\x00'));
    final chunks = [
      Uint8List.sublistView(plain, 0, 5),
      Uint8List.sublistView(plain, 5, 13),
      Uint8List.sublistView(plain, 13),
    ];
    final frames = await sodium.crypto.secretStream
        .pushEx(
          messageStream: Stream.fromIterable([
            for (var i = 0; i < 3; i++)
              SecretStreamPlainMessage(
                chunks[i],
                additionalData: Uint8List.fromList([0, 255, 128, 2]),
                tag: i == 2
                    ? SecretStreamMessageTag.finalPush
                    : SecretStreamMessageTag.message,
              ),
          ]),
          key: key,
        )
        .toList();
    // All material in this test is public, fixed synthetic data, not vault data.
    print(
      'PUBLIC_BROWSER_STREAM:${jsonEncode(frames.map((x) => base64Encode(x.message)).toList())}',
    );
    expect(frames.length, 4);
  });

  group('complete-file acceptance', () {
    late VaultCrypto crypto;
    late CryptoKey key;
    final context = Uint8List.fromList([0, 255, 10, 128]);
    setUp(() {
      crypto = VaultCrypto(sodium);
      key = crypto.newKey();
    });
    tearDown(() {
      crypto.dispose();
    });

    test('roundtrip multiple chunks and empty document', () async {
      for (final size in [0, 1, 65536, 131073]) {
        final input = Uint8List.fromList(List.generate(size, (i) => i % 251));
        final frames = await crypto.encryptComplete(
          input,
          key: key,
          context: context,
        );
        expect(
          await crypto.decryptComplete(frames, key: key, context: context),
          input,
        );
      }
    });

    test(
      'empty/header-only/truncated/reordered/duplicate/trailing input fails',
      () async {
        final input = Uint8List(131073)..fillRange(0, 131073, 42);
        final frames = await crypto.encryptComplete(
          input,
          key: key,
          context: context,
        );
        final cases = <List<Uint8List>>[
          [],
          [frames.first],
          frames.sublist(0, frames.length - 1),
          [frames[0], frames[2], frames[1], frames[3]],
          [frames[0], frames[1], frames[1], ...frames.skip(2)],
          [...frames, frames.last],
        ];
        for (final bad in cases) {
          await expectLater(
            crypto.decryptComplete(bad, key: key, context: context),
            throwsA(anything),
          );
        }
      },
    );

    test(
      'wrong context/key, corrupted header/chunk and short ciphertext fail',
      () async {
        final frames = await crypto.encryptComplete(
          Uint8List(100),
          key: key,
          context: context,
        );
        await expectLater(
          crypto.decryptComplete(
            frames,
            key: crypto.newKey(),
            context: context,
          ),
          throwsA(anything),
        );
        await expectLater(
          crypto.decryptComplete(
            frames,
            key: key,
            context: Uint8List.fromList([1]),
          ),
          throwsA(anything),
        );
        for (final index in [0, 1]) {
          final bad = frames.map(Uint8List.fromList).toList();
          bad[index][0] ^= 1;
          await expectLater(
            crypto.decryptComplete(bad, key: key, context: context),
            throwsA(anything),
          );
        }
        await expectLater(
          crypto.decryptComplete(
            [frames.first, Uint8List(1)],
            key: key,
            context: context,
          ),
          throwsA(anything),
        );
      },
    );

    test('disposed, foreign-session and closed keys are unusable', () async {
      final foreign = VaultCrypto(sodium);
      addTearDown(foreign.dispose);
      await expectLater(
        crypto.encryptComplete(
          Uint8List(0),
          key: foreign.newKey(),
          context: context,
        ),
        throwsStateError,
      );
      key.dispose();
      key.dispose();
      await expectLater(
        crypto.encryptComplete(Uint8List(0), key: key, context: context),
        throwsStateError,
      );
      crypto.dispose();
      expect(crypto.newKey, throwsStateError);
    });

    test(
      'closing a session while encryption is pending discards its result',
      () async {
        final pending = crypto.encryptComplete(
          Uint8List(65537),
          key: key,
          context: context,
        );
        crypto.dispose();
        await expectLater(pending, throwsStateError);
      },
    );

    test(
      'oversized inputs, frames and authentication context fail before crypto',
      () async {
        await expectLater(
          crypto.encryptComplete(
            Uint8List(VaultCrypto.maxFileBytes + 1),
            key: key,
            context: context,
          ),
          throwsArgumentError,
        );
        await expectLater(
          crypto.encryptComplete(Uint8List(0), key: key, context: Uint8List(0)),
          throwsArgumentError,
        );
        await expectLater(
          crypto.decryptComplete(
            [Uint8List(24), Uint8List(65536 + 18)],
            key: key,
            context: context,
          ),
          throwsFormatException,
        );
      },
    );
  });
}
