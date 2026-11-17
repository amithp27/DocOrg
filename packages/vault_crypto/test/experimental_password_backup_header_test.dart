@TestOn('vm')
library;

import 'dart:typed_data';
import 'dart:convert';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';

void main() {
  late SodiumSumo sodium;
  late Uint8List kit, password;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    final secret = sodium.secureRandom(32);
    try {
      kit = ExperimentalRecoveryKitCodec.encode(
        sodium: sodium,
        vaultId: Uint8List(16)..[15] = 1,
        envelopeId: Uint8List(16)..[15] = 2,
        recoveryKey: secret,
      );
    } finally {
      secret.dispose();
    }
    password = ExperimentalPasswordBackupHeader.passwordBytes(
      'test-only long password',
    );
  });
  tearDown(() {
    kit.fillRange(0, kit.length, 0);
    password.fillRange(0, password.length, 0);
  });

  test(
    'password restores exact kit; public multilingual hint is authenticated',
    () async {
      final codec = ExperimentalPasswordBackupHeader(sodium);
      final encoded = await codec.seal(
        kit: kit,
        password: password,
        hint: 'A fictional memory • ഓർമ്മ',
        checkActive: () {},
      );
      expect(
        ExperimentalPasswordBackupHeader.inspect(encoded).text,
        'A fictional memory • ഓർമ്മ',
      );
      final restored = await codec.open(
        encoded: encoded,
        password: password,
        checkActive: () {},
      );
      try {
        expect(restored, kit);
        expect(encoded.toString().contains(kit.toString()), isFalse);
      } finally {
        restored.fillRange(0, restored.length, 0);
      }
      final changed = Uint8List.fromList(encoded)..[50] ^= 1;
      await expectLater(
        codec.open(encoded: changed, password: password, checkActive: () {}),
        throwsA(anything),
      );
    },
  );

  test('random salt/nonce, wrong password and changed ciphertext', () async {
    final codec = ExperimentalPasswordBackupHeader(sodium);
    final a = await codec.seal(
      kit: kit,
      password: password,
      checkActive: () {},
    );
    final b = await codec.seal(
      kit: kit,
      password: password,
      checkActive: () {},
    );
    expect(a, isNot(b));
    final wrong = ExperimentalPasswordBackupHeader.passwordBytes(
      'different test password',
    );
    try {
      await expectLater(
        codec.open(encoded: a, password: wrong, checkActive: () {}),
        throwsA(anything),
      );
    } finally {
      wrong.fillRange(0, wrong.length, 0);
    }
    a[a.length - 1] ^= 1;
    await expectLater(
      codec.open(encoded: a, password: password, checkActive: () {}),
      throwsA(anything),
    );
  });

  test(
    'unknown profile, truncation, surplus and oversized hint refuse before KDF',
    () async {
      final codec = ExperimentalPasswordBackupHeader(sodium);
      final valid = await codec.seal(
        kit: kit,
        password: password,
        checkActive: () {},
      );
      for (final invalid in [
        Uint8List.fromList(valid)..[7] = 255,
        Uint8List.fromList(valid.sublist(0, valid.length - 1)),
        Uint8List.fromList([...valid, 0]),
        Uint8List.fromList(valid)..[8] = 255,
      ]) {
        var checks = 0;
        await expectLater(
          codec.open(
            encoded: invalid,
            password: password,
            checkActive: () => checks++,
          ),
          throwsFormatException,
        );
        expect(checks, 0);
      }
    },
  );

  test(
    'optional hint bounds, control characters and literal password refusal',
    () async {
      final codec = ExperimentalPasswordBackupHeader(sodium);
      for (final hint in [
        'a' * 241,
        'hidden\nline',
        '\u202eoverride',
        'test-only long password',
      ]) {
        await expectLater(
          codec.seal(
            kit: kit,
            password: password,
            hint: hint,
            checkActive: () {},
          ),
          throwsArgumentError,
        );
      }
      final encoded = await codec.seal(
        kit: kit,
        password: password,
        hint: 'a' * 240,
        checkActive: () {},
      );
      expect(encoded.length, ExperimentalPasswordBackupHeader.maxEncodedBytes);
      expect(
        ExperimentalPasswordBackupHeader.inspect(encoded).text.length,
        240,
      );
    },
  );

  test('NFC password profile restores across equivalent keyboards without changing the public hint', () async {
    final codec = ExperimentalPasswordBackupHeader(sodium);
    final decomposed = Uint8List.fromList(
      utf8.encode('cafe\u0301 synthetic phrase'),
    );
    final composed = Uint8List.fromList(
      utf8.encode('caf\u00e9 synthetic phrase'),
    );
    const hint = 'A cafe\u0301 memory';
    try {
      final encoded = await codec.seal(
        kit: kit,
        password: decomposed,
        hint: hint,
        checkActive: () {},
      );
      expect(encoded[7], 2);
      expect(ExperimentalPasswordBackupHeader.inspect(encoded).text, hint);
      final restored = await codec.open(
        encoded: encoded,
        password: composed,
        checkActive: () {},
      );
      try {
        expect(restored, kit);
      } finally {
        restored.fillRange(0, restored.length, 0);
      }
      final oldProfile = Uint8List.fromList(encoded)..[7] = 1;
      var checks = 0;
      await expectLater(
        codec.open(
          encoded: oldProfile,
          password: composed,
          checkActive: () => checks++,
        ),
        throwsFormatException,
      );
      expect(checks, 0);
    } finally {
      decomposed.fillRange(0, decomposed.length, 0);
      composed.fillRange(0, composed.length, 0);
    }
  });

  test('password exact spaces/Unicode and byte bounds', () {
    expect(
      ExperimentalPasswordBackupHeader.passwordBytes('  fourteen spaces  ')
          .first,
      32,
    );
    expect(ExperimentalPasswordBackupHeader.passwordBytes('ഓ' * 15).length, 45);
    expect(
      () => ExperimentalPasswordBackupHeader.passwordBytes('short'),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPasswordBackupHeader.passwordBytes('a' * 1025),
      throwsArgumentError,
    );
  });

  test(
    'revocation during derivation yields no plaintext and worker can be reused',
    () async {
      final codec = ExperimentalPasswordBackupHeader(sodium);
      final encoded = await codec.seal(
        kit: kit,
        password: password,
        checkActive: () {},
      );
      var active = true;
      final pending = codec.open(
        encoded: encoded,
        password: password,
        checkActive: () {
          if (!active) throw StateError('revoked');
        },
      );
      active = false;
      await expectLater(pending, throwsStateError);
      final restored = await codec.open(
        encoded: encoded,
        password: password,
        checkActive: () {},
      );
      expect(restored, kit);
      restored.fillRange(0, restored.length, 0);
    },
  );
}
