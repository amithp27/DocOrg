import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late Uint8List record;
  final date = DateTime.utc(2026, 11, 10);
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    // Public placeholder wrapper: only record authentication is tested here.
    final wrapper = Uint8List(100)
      ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
      ..setRange(8, 24, id(1))
      ..setRange(24, 40, id(3));
    record = ExperimentalDeviceEnrollment.seal(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      enrollmentId: id(2),
      keyId: id(3),
      storeId: id(4),
      wrappedRoot: wrapper,
      createdAtUtc: date,
    );
  });
  tearDown(() => root.dispose());
  ExperimentalEnrolledStore open(
    Uint8List bytes, {
    SecureKey? key,
    int vault = 1,
    int enrollment = 2,
    int keyId = 3,
    int store = 4,
  }) => ExperimentalDeviceEnrollment.open(
    sodium: sodium,
    rootKey: key ?? root,
    encoded: bytes,
    expectedVaultId: id(vault),
    expectedEnrollmentId: id(enrollment),
    expectedKeyId: id(keyId),
    expectedStoreId: id(store),
  );
  test('authenticated enrollment binds root wrapper and exact local store', () {
    final boot = ExperimentalDeviceEnrollment.inspect(record);
    expect(record.length, 223);
    expect(boot.vaultId, id(1));
    expect(boot.enrollmentId, id(2));
    expect(boot.keyId, id(3));
    final saved = open(record);
    expect(saved.storeId, id(4));
    expect(saved.createdAtUtc, date);
    boot.wrappedRoot.fillRange(0, 100, 0);
    saved.storeId[0] = 99;
    expect(open(record).storeId, id(4));
  });
  test(
    'every changed byte rejects; wrong root and all swapped contexts reject',
    () {
      for (var i = 0; i < record.length; i++) {
        final changed = Uint8List.fromList(record)..[i] ^= 1;
        expect(() => open(changed), throwsA(anything));
      }
      final wrong = sodium.secureRandom(32);
      try {
        expect(() => open(record, key: wrong), throwsA(anything));
      } finally {
        wrong.dispose();
      }
      expect(() => open(record, vault: 9), throwsA(anything));
      expect(() => open(record, enrollment: 9), throwsA(anything));
      expect(() => open(record, keyId: 9), throwsA(anything));
      expect(() => open(record, store: 9), throwsA(anything));
    },
  );
  test(
    'length and future header versions reject without changing source bytes',
    () {
      for (final n in [0, 222, 224, 4096]) {
        expect(
          () => ExperimentalDeviceEnrollment.inspect(Uint8List(n)),
          throwsFormatException,
        );
      }
      final newer = Uint8List.fromList(record)..[4] = 2;
      final before = Uint8List.fromList(newer);
      expect(() => open(newer), throwsFormatException);
      expect(newer, before);
    },
  );
  test('even authenticated future schema, invalid reader and store mismatch reject', () {
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: ExperimentalDeviceEnrollment.kdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    try {
      for (final offset in [0, 24, 26]) {
        final plain = Uint8List(28)..setRange(0, 16, id(4));
        final view = ByteData.sublistView(plain);
        view.setUint32(
          16,
          date.millisecondsSinceEpoch ~/ 4294967296,
          Endian.big,
        );
        view.setUint32(
          20,
          date.millisecondsSinceEpoch % 4294967296,
          Endian.big,
        );
        view.setUint16(24, 1, Endian.big);
        view.setUint16(26, 1, Endian.big);
        plain[offset] ^= 1;
        final aad = Uint8List.fromList(record.sublist(0, 179))
          ..setRange(155, 179, sodium.randombytes.buf(24));
        final changed = Uint8List.fromList([
          ...aad,
          ...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
            message: plain,
            nonce: Uint8List.sublistView(aad, 155, 179),
            key: key,
            additionalData: aad,
          ),
        ]);
        expect(() => open(changed), throwsFormatException);
        plain.fillRange(0, plain.length, 0);
      }
    } finally {
      key.dispose();
    }
  });
}
