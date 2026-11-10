import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/vault_crypto.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_framing.dart';
import 'package:vault_crypto/experimental_stream_encryption.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_framing.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_passphrase_envelope.dart';
import 'package:vault_crypto/experimental_passphrase_worker.dart';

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

class _TestQuarantine implements ExperimentalPlaintextQuarantine {
  int bytes = 0;
  bool discarded = false;
  bool failAppend = false;
  final bool expectZero;
  _TestQuarantine({this.expectZero = false});
  @override
  Future<void> append(Uint8List chunk) async {
    if (failAppend) throw StateError('synthetic write failure');
    if (expectZero && chunk.any((b) => b != 0))
      throw StateError('corrupted output');
    bytes += chunk.length;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    bytes = 0;
  }
}

class _SlowQuarantine implements ExperimentalPlaintextQuarantine {
  int consumedBytes = 0;
  @override
  Future<void> append(Uint8List chunk) async {
    await Future<void>.delayed(const Duration(milliseconds: 1));
    consumedBytes += chunk.length;
  }

  @override
  Future<void> discard() async {}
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

  test(
    'framed ciphertext requires complete authentication before release',
    () async {
      final crypto = VaultCrypto(sodium);
      addTearDown(crypto.dispose);
      final key = crypto.newKey();
      final context = Uint8List.fromList([1, 2, 3]);
      final plaintext = Uint8List.fromList(
        List.generate(70000, (i) => i % 256),
      );
      final encrypted = await crypto.encryptComplete(
        plaintext,
        key: key,
        context: context,
      );
      final encoded = ExperimentalCiphertextFraming.encode(encrypted);
      final decoded = ExperimentalCiphertextFraming.decode(encoded);
      expect(
        await crypto.decryptComplete(decoded, key: key, context: context),
        plaintext,
      );
      for (final index in [11, 39, encoded.length - 1]) {
        final changed = Uint8List.fromList(encoded)..[index] ^= 1;
        final frames = ExperimentalCiphertextFraming.decode(changed);
        await expectLater(
          crypto.decryptComplete(frames, key: key, context: context),
          throwsA(anything),
        );
      }
      final reordered = [decoded[0], decoded[2], decoded[1]];
      final swapped = ExperimentalCiphertextFraming.decode(
        ExperimentalCiphertextFraming.encode(reordered),
      );
      await expectLater(
        crypto.decryptComplete(swapped, key: key, context: context),
        throwsA(anything),
      );
      final withoutFinal = ExperimentalCiphertextFraming.decode(
        ExperimentalCiphertextFraming.encode([decoded[0], decoded[1]]),
      );
      await expectLater(
        crypto.decryptComplete(withoutFinal, key: key, context: context),
        throwsA(anything),
      );
    },
  );

  test(
    'synthetic streaming encryption interoperates with complete decryption',
    () async {
      final key = sodium.secureRandom(32);
      addTearDown(key.dispose);
      final context = Uint8List.fromList([7, 8, 9]);
      for (final size in [0, 1, 65536, 65537, 196608]) {
        final original = Uint8List.fromList(
          List.generate(size, (i) => i % 251),
        );
        Stream<Uint8List> input() async* {
          for (var i = 0; i < size; i += 65536) {
            yield Uint8List.fromList(
              original.sublist(i, (i + 65536).clamp(0, size)),
            );
          }
        }

        final frames = await ExperimentalStreamEncryption.encrypt(
          sodium: sodium,
          key: key,
          context: context,
          plaintext: input(),
        ).toList();
        final parts = await sodium.crypto.secretStream
            .pullEx(
              cipherStream: Stream.fromIterable(
                frames.map(
                  (f) => SecretStreamCipherMessage(f, additionalData: context),
                ),
              ),
              key: key,
            )
            .toList();
        expect(parts.last.tag, SecretStreamMessageTag.finalPush);
        expect(parts.expand((part) => part.message).toList(), original);
        for (final part in parts) {
          part.message.fillRange(0, part.message.length, 0);
        }
      }
    },
  );

  test(
    'synthetic streaming encryption enforces chunk and 100 MiB bounds',
    () async {
      final key = sodium.secureRandom(32);
      addTearDown(key.dispose);
      final aad = Uint8List.fromList([1]);
      Stream<Uint8List> chunks(int count) async* {
        final chunk = Uint8List(65536);
        for (var i = 0; i < count; i++) {
          yield chunk;
        }
      }

      var frameCount = 0;
      await for (final _ in ExperimentalStreamEncryption.encrypt(
        sodium: sodium,
        key: key,
        context: aad,
        plaintext: chunks(1600),
      )) {
        frameCount++;
      }
      expect(frameCount, 1601);
      await expectLater(
        ExperimentalStreamEncryption.encrypt(
          sodium: sodium,
          key: key,
          context: aad,
          plaintext: chunks(1601),
        ).drain<void>(),
        throwsArgumentError,
      );
      for (final invalid in [Uint8List(0), Uint8List(65537)]) {
        await expectLater(
          ExperimentalStreamEncryption.encrypt(
            sodium: sodium,
            key: key,
            context: aad,
            plaintext: Stream.value(invalid),
          ).drain<void>(),
          throwsArgumentError,
        );
      }
    },
  );

  test('stream decryption quarantines until final authentication and rejects failure cases', () async {
    final key = sodium.secureRandom(32);
    final otherKey = sodium.secureRandom(32);
    addTearDown(key.dispose);
    addTearDown(otherKey.dispose);
    final aad = Uint8List.fromList([4, 5, 6]);
    Stream<Uint8List> plaintext() async* {
      yield Uint8List(65536);
      yield Uint8List(11);
    }

    final encrypted = await ExperimentalStreamEncryption.encrypt(
      sodium: sodium,
      key: key,
      context: aad,
      plaintext: plaintext(),
    ).toList();
    final good = _TestQuarantine(expectZero: true);
    await ExperimentalStreamDecryption.decryptToQuarantine(
      sodium: sodium,
      key: key,
      context: aad,
      frames: Stream.fromIterable(encrypted),
      quarantine: good,
      checkActive: () {},
    );
    expect(good.bytes, 65547);
    expect(good.discarded, isFalse);
    final corrupt = encrypted.map(Uint8List.fromList).toList();
    corrupt.last[0] ^= 1;
    final cases = <List<Uint8List>>[
      [],
      [encrypted.first],
      encrypted.sublist(0, encrypted.length - 1),
      corrupt,
      [encrypted[0], encrypted[2], encrypted[1]],
      [...encrypted, encrypted.last],
      [Uint8List(23), encrypted.last],
    ];
    for (final bad in cases) {
      final quarantine = _TestQuarantine();
      await expectLater(
        ExperimentalStreamDecryption.decryptToQuarantine(
          sodium: sodium,
          key: key,
          context: aad,
          frames: Stream.fromIterable(bad),
          quarantine: quarantine,
          checkActive: () {},
        ),
        throwsA(anything),
      );
      expect(quarantine.discarded, isTrue);
      expect(quarantine.bytes, 0);
    }
    for (final invalidKeyOrContext in [true, false]) {
      final quarantine = _TestQuarantine();
      await expectLater(
        ExperimentalStreamDecryption.decryptToQuarantine(
          sodium: sodium,
          key: invalidKeyOrContext ? otherKey : key,
          context: invalidKeyOrContext ? aad : Uint8List.fromList([9]),
          frames: Stream.fromIterable(encrypted),
          quarantine: quarantine,
          checkActive: () {},
        ),
        throwsA(anything),
      );
      expect(quarantine.discarded, isTrue);
    }
    final failedWrite = _TestQuarantine()..failAppend = true;
    await expectLater(
      ExperimentalStreamDecryption.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: aad,
        frames: Stream.fromIterable(encrypted),
        quarantine: failedWrite,
        checkActive: () {},
      ),
      throwsStateError,
    );
    expect(failedWrite.discarded, isTrue);
    final cancelled = _TestQuarantine();
    var checks = 0;
    await expectLater(
      ExperimentalStreamDecryption.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: aad,
        frames: Stream.fromIterable(encrypted),
        quarantine: cancelled,
        checkActive: () {
          if (++checks > 3) throw StateError('session closed');
        },
      ),
      throwsStateError,
    );
    expect(cancelled.discarded, isTrue);
  });

  test('synthetic streaming roundtrip reaches 100 MiB without collecting ciphertext', () async {
    final key = sodium.secureRandom(32);
    addTearDown(key.dispose);
    final context = ExperimentalPayloadContext(
      vaultId: Uint8List(16),
      documentId: Uint8List(16),
      payloadId: Uint8List(16),
    );
    Stream<Uint8List> input() async* {
      final chunk = Uint8List(65536);
      for (var i = 0; i < 1600; i++) {
        yield chunk;
      }
    }

    final quarantine = _TestQuarantine(expectZero: true);
    final ciphertext = ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: input(),
      checkActive: () {},
    );
    await ExperimentalStreamPipeline.decryptToQuarantine(
      sodium: sodium,
      key: key,
      context: context,
      ciphertext: ciphertext,
      quarantine: quarantine,
      checkActive: () {},
    );
    expect(quarantine.bytes, 100 * 1024 * 1024);
    expect(quarantine.discarded, isFalse);
  });

  test(
    'stream failures and excess frame counts abort synthetic output',
    () async {
      final key = sodium.secureRandom(32);
      addTearDown(key.dispose);
      final aad = Uint8List.fromList([1]);
      Stream<Uint8List> brokenInput() async* {
        yield Uint8List(8);
        throw StateError('synthetic source error');
      }

      await expectLater(
        ExperimentalStreamEncryption.encrypt(
          sodium: sodium,
          key: key,
          context: aad,
          plaintext: brokenInput(),
        ).drain<void>(),
        throwsStateError,
      );
      Stream<Uint8List> tinyChunks() async* {
        for (
          var i = 0;
          i < ExperimentalStreamEncryption.maxDataFrames + 1;
          i++
        ) {
          yield Uint8List(1);
        }
      }

      await expectLater(
        ExperimentalStreamEncryption.encrypt(
          sodium: sodium,
          key: key,
          context: aad,
          plaintext: tinyChunks(),
        ).drain<void>(),
        throwsArgumentError,
      );
      Stream<Uint8List> brokenFrames() async* {
        yield Uint8List(24);
        throw StateError('synthetic frame source error');
      }

      final quarantine = _TestQuarantine();
      await expectLater(
        ExperimentalStreamDecryption.decryptToQuarantine(
          sodium: sodium,
          key: key,
          context: aad,
          frames: brokenFrames(),
          quarantine: quarantine,
          checkActive: () {},
        ),
        throwsA(anything),
      );
      expect(quarantine.discarded, isTrue);
    },
  );

  test(
    'stream file parsing never accepts tampered or incomplete input',
    () async {
      final key = sodium.secureRandom(32);
      addTearDown(key.dispose);
      final aad = ExperimentalStreamFraming.bindContext(
        Uint8List.fromList([7]),
      );
      Stream<Uint8List> plaintext() async* {
        yield Uint8List(65536);
        yield Uint8List(50);
      }

      final wireChunks = await ExperimentalStreamFraming.encode(
        ExperimentalStreamEncryption.encrypt(
          sodium: sodium,
          key: key,
          context: aad,
          plaintext: plaintext(),
        ),
      ).toList();
      final wire = Uint8List.fromList(wireChunks.expand((x) => x).toList());
      Stream<Uint8List> split(Uint8List input) async* {
        for (var i = 0; i < input.length; i += 4096) {
          yield Uint8List.sublistView(
            input,
            i,
            (i + 4096).clamp(0, input.length),
          );
        }
      }

      Future<void> run(
        Uint8List input,
        Uint8List context,
        _TestQuarantine destination,
      ) => ExperimentalStreamDecryption.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: context,
        frames: ExperimentalStreamFraming.decode(split(input)),
        quarantine: destination,
        checkActive: () {},
      );
      final good = _TestQuarantine(expectZero: true);
      await run(wire, aad, good);
      expect(good.bytes, 65586);
      final corruptHeader = Uint8List.fromList(wire)..[0] ^= 1;
      final corruptCryptoHeader = Uint8List.fromList(wire)..[9] ^= 1;
      final corruptCiphertext = Uint8List.fromList(wire)..[37] ^= 1;
      final corruptEnd = Uint8List.fromList(wire)..[wire.length - 5] ^= 1;
      final truncated = Uint8List.fromList(wire.sublist(0, wire.length - 1));
      final trailing = Uint8List.fromList([...wire, 1]);
      for (final invalid in [
        corruptHeader,
        corruptCryptoHeader,
        corruptCiphertext,
        corruptEnd,
        truncated,
        trailing,
      ]) {
        final dest = _TestQuarantine();
        await expectLater(run(invalid, aad, dest), throwsA(anything));
        expect(dest.discarded, isTrue);
        expect(dest.bytes, 0);
      }
      final dest = _TestQuarantine();
      await expectLater(
        run(
          wire,
          ExperimentalStreamFraming.bindContext(Uint8List.fromList([8])),
          dest,
        ),
        throwsA(anything),
      );
      expect(dest.discarded, isTrue);
    },
  );

  test('pipeline binds identities and aborts staged output on lock', () async {
    final key = sodium.secureRandom(32);
    addTearDown(key.dispose);
    ExperimentalPayloadContext context(int id) => ExperimentalPayloadContext(
      vaultId: Uint8List(16),
      documentId: Uint8List(16)..[0] = id,
      payloadId: Uint8List(16),
    );
    final encrypted = await ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: key,
      context: context(1),
      plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
      checkActive: () {},
    ).toList();
    final wrong = _TestQuarantine();
    await expectLater(
      ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: context(2),
        ciphertext: Stream.fromIterable(encrypted),
        quarantine: wrong,
        checkActive: () {},
      ),
      throwsA(anything),
    );
    expect(wrong.discarded, isTrue);
    final cancelled = _TestQuarantine();
    var checks = 0;
    await expectLater(
      ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: context(1),
        ciphertext: Stream.fromIterable(encrypted),
        quarantine: cancelled,
        checkActive: () {
          if (++checks > 3) throw StateError('locked');
        },
      ),
      throwsStateError,
    );
    expect(cancelled.discarded, isTrue);
    checks = 0;
    await expectLater(
      ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: context(1),
        plaintext: Stream.value(Uint8List(5)),
        checkActive: () {
          if (++checks > 2) throw StateError('locked');
        },
      ).drain<void>(),
      throwsStateError,
    );
  });

  test('stream pipeline applies backpressure to a slow destination', () async {
    final key = sodium.secureRandom(32);
    addTearDown(key.dispose);
    final context = ExperimentalPayloadContext(
      vaultId: Uint8List(16),
      documentId: Uint8List(16),
      payloadId: Uint8List(16),
    );
    final quarantine = _SlowQuarantine();
    const fragmentBytes = 4096, fragmentCount = 2000;
    var producedBytes = 0;
    var maxAhead = 0;
    Stream<Uint8List> input() async* {
      for (var i = 0; i < fragmentCount; i++) {
        producedBytes += fragmentBytes;
        final ahead = producedBytes - quarantine.consumedBytes;
        if (ahead > maxAhead) maxAhead = ahead;
        yield Uint8List(fragmentBytes);
      }
    }

    final file = ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: input(),
      checkActive: () {},
    );
    await ExperimentalStreamPipeline.decryptToQuarantine(
      sodium: sodium,
      key: key,
      context: context,
      ciphertext: file,
      quarantine: quarantine,
      checkActive: () {},
    );
    expect(quarantine.consumedBytes, fragmentCount * fragmentBytes);
    expect(
      maxAhead,
      lessThanOrEqualTo(4 * 65536),
      reason: 'producer must not buffer the entire file when the destination is slow',
    );
  });

  test(
    'recovery envelope unwraps independent native C vector on both runtimes',
    () {
      final recovery = sodium.secureCopy(
        Uint8List.fromList(List.generate(32, (i) => i)),
      );
      addTearDown(recovery.dispose);
      final vault = Uint8List.fromList(List.generate(16, (i) => i));
      final envelope = Uint8List.fromList(List.generate(16, (i) => i + 16));
      final fixture = hex(
        '44535245010101000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f202122232425262728292a2b2c2d2e2f30313233343536375d180f883f7252cc70f71af6040a4f9e6d04836f8bc650e2b93806725364b45d24b490d2ec09fe14773b621c0e5e2c3d',
      );
      final root = ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedEnvelopeId: envelope,
        encoded: fixture,
      );
      addTearDown(root.dispose);
      final bytes = root.extractBytes();
      try {
        expect(bytes, Uint8List.fromList(List.generate(32, (i) => i + 64)));
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
    },
  );

  test('recovery envelope rejects every changed byte and incorrect identities or secret', () {
    final recovery = sodium.secureRandom(32);
    final other = sodium.secureRandom(32);
    final root = sodium.secureRandom(32);
    addTearDown(recovery.dispose);
    addTearDown(other.dispose);
    addTearDown(root.dispose);
    final vault = Uint8List(16)..[0] = 1;
    final id = Uint8List(16)..[0] = 2;
    expect(
      () => ExperimentalRecoveryEnvelope.wrap(
        sodium: sodium,
        recoveryKey: root,
        rootKey: root,
        vaultId: vault,
        envelopeId: id,
      ),
      throwsArgumentError,
    );
    final duplicateRoot = root.copy();
    addTearDown(duplicateRoot.dispose);
    expect(
      () => ExperimentalRecoveryEnvelope.wrap(
        sodium: sodium,
        recoveryKey: duplicateRoot,
        rootKey: root,
        vaultId: vault,
        envelopeId: id,
      ),
      throwsArgumentError,
    );
    final encoded = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: root,
      vaultId: vault,
      envelopeId: id,
    );
    expect(encoded.length, ExperimentalRecoveryEnvelope.encodedBytes);
    final restored = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: vault,
      expectedEnvelopeId: id,
      encoded: encoded,
    );
    addTearDown(restored.dispose);
    final a = root.extractBytes(), b = restored.extractBytes();
    try {
      expect(sodium.memcmp(a, b), isTrue);
    } finally {
      a.fillRange(0, a.length, 0);
      b.fillRange(0, b.length, 0);
    }
    for (var i = 0; i < encoded.length; i++) {
      final altered = Uint8List.fromList(encoded)..[i] ^= 1;
      expect(
        () => ExperimentalRecoveryEnvelope.unwrap(
          sodium: sodium,
          recoveryKey: recovery,
          expectedVaultId: vault,
          expectedEnvelopeId: id,
          encoded: altered,
        ),
        throwsA(anything),
        reason: 'byte $i',
      );
    }
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: other,
        expectedVaultId: vault,
        expectedEnvelopeId: id,
        encoded: encoded,
      ),
      throwsA(anything),
    );
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: Uint8List(16),
        expectedEnvelopeId: id,
        encoded: encoded,
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedEnvelopeId: Uint8List(16),
        encoded: encoded,
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedEnvelopeId: id,
        encoded: Uint8List.sublistView(encoded, 0, encoded.length - 1),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedEnvelopeId: id,
        encoded: Uint8List.fromList([...encoded, 0]),
      ),
      throwsFormatException,
    );
  });

  test('replacement recovery secret does not open an old envelope', () {
    final old = sodium.secureRandom(32),
        replacement = sodium.secureRandom(32),
        root = sodium.secureRandom(32);
    addTearDown(old.dispose);
    addTearDown(replacement.dispose);
    addTearDown(root.dispose);
    final vault = Uint8List(16),
        firstId = Uint8List(16)..[0] = 1,
        secondId = Uint8List(16)..[0] = 2;
    final first = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: old,
      rootKey: root,
      vaultId: vault,
      envelopeId: firstId,
    );
    final second = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: replacement,
      rootKey: root,
      vaultId: vault,
      envelopeId: secondId,
    );
    expect(
      () => ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: replacement,
        expectedVaultId: vault,
        expectedEnvelopeId: firstId,
        encoded: first,
      ),
      throwsA(anything),
    );
    final restored = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: replacement,
      expectedVaultId: vault,
      expectedEnvelopeId: secondId,
      encoded: second,
    );
    addTearDown(restored.dispose);
    final a = root.extractBytes(), b = restored.extractBytes();
    try {
      expect(sodium.memcmp(a, b), isTrue);
    } finally {
      a.fillRange(0, a.length, 0);
      b.fillRange(0, b.length, 0);
    }
  });

  test('passphrase envelope unwraps independent C vector byte-exactly', () {
    final pass = Uint8List.fromList(utf8.encode('public test passphrase'));
    final vault = Uint8List.fromList(List.generate(16, (i) => i));
    final wrapper = Uint8List.fromList(List.generate(16, (i) => i + 16));
    final fixture = hex(
      '4453504501010101000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f000102030405060708090a0b0c0d0e0f202122232425262728292a2b2c2d2e2f30313233343536372de63ddab8597c4ddc205b648b0ec160b40afa6cde50c0a804049eb7c0b81f934898c3c393ae15ed2e035ff3c52cde60',
    );
    final root = ExperimentalPassphraseEnvelope.unwrap(
      sodium: sodium,
      password: offsetView(pass),
      expectedVaultId: vault,
      expectedWrapperId: wrapper,
      encoded: fixture,
    );
    addTearDown(root.dispose);
    final bytes = root.extractBytes();
    try {
      expect(bytes, Uint8List.fromList(List.generate(32, (i) => 64 + i)));
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  });

  test('passphrase envelope rejects invalid profiles, tampering and wrong password', () {
    final root = sodium.secureRandom(32);
    addTearDown(root.dispose);
    final pass = Uint8List.fromList(utf8.encode('test only'));
    final vault = Uint8List(16)..[0] = 1;
    final id = Uint8List(16)..[0] = 2;
    final encoded = ExperimentalPassphraseEnvelope.wrap(
      sodium: sodium,
      password: pass,
      rootKey: root,
      vaultId: vault,
      wrapperId: id,
    );
    expect(encoded.length, ExperimentalPassphraseEnvelope.encodedBytes);
    final restored = ExperimentalPassphraseEnvelope.unwrap(
      sodium: sodium,
      password: pass,
      expectedVaultId: vault,
      expectedWrapperId: id,
      encoded: encoded,
    );
    addTearDown(restored.dispose);
    final a = root.extractBytes(), b = restored.extractBytes();
    try {
      expect(sodium.memcmp(a, b), isTrue);
    } finally {
      a.fillRange(0, a.length, 0);
      b.fillRange(0, b.length, 0);
    }
    for (final i in [0, 4, 5, 6, 7, 8, 24]) {
      final changed = Uint8List.fromList(encoded)..[i] ^= 1;
      expect(
        () => ExperimentalPassphraseEnvelope.unwrap(
          sodium: sodium,
          password: pass,
          expectedVaultId: vault,
          expectedWrapperId: id,
          encoded: changed,
        ),
        throwsFormatException,
      );
    }
    for (final i in [40, 56, 80, encoded.length - 1]) {
      final changed = Uint8List.fromList(encoded)..[i] ^= 1;
      expect(
        () => ExperimentalPassphraseEnvelope.unwrap(
          sodium: sodium,
          password: pass,
          expectedVaultId: vault,
          expectedWrapperId: id,
          encoded: changed,
        ),
        throwsA(anything),
      );
    }
    expect(
      () => ExperimentalPassphraseEnvelope.unwrap(
        sodium: sodium,
        password: Uint8List.fromList([1]),
        expectedVaultId: vault,
        expectedWrapperId: id,
        encoded: encoded,
      ),
      throwsA(anything),
    );
    expect(
      () => ExperimentalPassphraseEnvelope.unwrap(
        sodium: sodium,
        password: pass,
        expectedVaultId: vault,
        expectedWrapperId: id,
        encoded: Uint8List(0),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalPassphraseEnvelope.wrap(
        sodium: sodium,
        password: Uint8List(0),
        rootKey: root,
        vaultId: vault,
        wrapperId: id,
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPassphraseEnvelope.wrap(
        sodium: sodium,
        password: Uint8List(1025),
        rootKey: root,
        vaultId: vault,
        wrapperId: id,
      ),
      throwsArgumentError,
    );
  });

  test(
    'passphrase worker isolates native work or fails closed on web',
    () async {
      final worker = ExperimentalPassphraseWorker(sodium);
      final password = Uint8List.fromList(
        utf8.encode('public test passphrase'),
      );
      final salt = Uint8List.fromList(List.generate(16, (i) => i));
      if (!const bool.fromEnvironment('dart.library.io')) {
        await expectLater(
          worker.derive(password: password, salt: salt, checkActive: () {}),
          throwsUnsupportedError,
        );
        return;
      }
      var ticks = 0;
      final timer = Timer.periodic(
        const Duration(milliseconds: 2),
        (_) => ticks++,
      );
      addTearDown(timer.cancel);
      final pending = worker.derive(
        password: password,
        salt: salt,
        checkActive: () {},
      );
      await expectLater(
        worker.derive(password: password, salt: salt, checkActive: () {}),
        throwsStateError,
      );
      final secondWorker = ExperimentalPassphraseWorker(sodium);
      await expectLater(
        secondWorker.derive(password: password, salt: salt, checkActive: () {}),
        throwsStateError,
      );
      final result = await pending;
      addTearDown(result.dispose);
      final bytes = result.extractBytes();
      try {
        expect(
          asHex(bytes),
          '14608a7edd2d9e6a0ed326ab5c419b15a4d10ef2c9fa3d00bf8e816a174718d6',
        );
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
      expect(ticks, greaterThan(0));
      var active = true;
      final stale = worker.derive(
        password: password,
        salt: salt,
        checkActive: () {
          if (!active) throw StateError('locked');
        },
      );
      active = false;
      await expectLater(stale, throwsStateError);
      await expectLater(
        worker.derive(password: Uint8List(0), salt: salt, checkActive: () {}),
        throwsArgumentError,
      );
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
      'closing a session while decryption is pending releases no result',
      () async {
        final frames = await crypto.encryptComplete(
          Uint8List(65537),
          key: key,
          context: context,
        );
        final pending = crypto.decryptComplete(
          frames,
          key: key,
          context: context,
        );
        crypto.dispose();
        await expectLater(pending, throwsA(anything));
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
