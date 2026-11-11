/// Device enrollment candidate. Not a production format or anti-rollback anchor.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_storage_compatibility.dart';

Uint8List _id(Uint8List value) {
  if (value.length != 16 || value.every((b) => b == 0))
    throw ArgumentError('Enrollment identity bounds');
  return Uint8List.fromList(value);
}

/// Public bootstrap is untrusted until the recovered root authenticates open().
final class ExperimentalEnrollmentBootstrap {
  ExperimentalEnrollmentBootstrap._(this._encoded);
  final Uint8List _encoded;
  Uint8List get vaultId => Uint8List.fromList(_encoded.sublist(7, 23));
  Uint8List get enrollmentId => Uint8List.fromList(_encoded.sublist(23, 39));
  Uint8List get keyId => Uint8List.fromList(_encoded.sublist(39, 55));
  Uint8List get wrappedRoot => Uint8List.fromList(_encoded.sublist(55, 155));
}

/// Authenticated metadata, not an authorization to publish, erase keys or migrate.
final class ExperimentalEnrolledStore {
  ExperimentalEnrolledStore._(this._store, this.createdAtUtc);
  final Uint8List _store;
  final DateTime createdAtUtc;
  Uint8List get storeId => Uint8List.fromList(_store);
}

final class ExperimentalDeviceEnrollment {
  ExperimentalDeviceEnrollment._();
  static const encodedBytes = 223;
  static const _aadBytes = 179;
  static const _domain = [
    0x44,
    0x53,
    0x45,
    0x52,
    1,
    1,
    1,
  ]; // DSER/v1/suite/purpose
  static const _localRoot = [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1];
  static const kdfContext = 'DSENRL01'; // Candidate purpose registry, subkey 0.

  static ExperimentalEnrollmentBootstrap inspect(Uint8List encoded) {
    rejectExperimentalFutureStorageHeader(
      bytes: encoded,
      magic: const [0x44, 0x53, 0x45, 0x52],
      maximumVersion: 1,
      component: ExperimentalStorageComponent.enrollment,
    );
    if (encoded.length != encodedBytes)
      throw const FormatException('Enrollment bounds');
    final copy = Uint8List.fromList(encoded);
    for (var i = 0; i < _domain.length; i++) {
      if (i >= 4 && copy[i] > _domain[i])
        throw const ExperimentalUnsupportedStorageFormat(
          ExperimentalStorageComponent.enrollment,
        );
      if (copy[i] != _domain[i])
        throw const FormatException(
          'Unsupported enrollment version/suite/purpose',
        );
    }
    for (final offset in [7, 23, 39]) {
      if (copy.sublist(offset, offset + 16).every((b) => b == 0))
        throw const FormatException('Invalid enrollment identity');
    }
    final result = ExperimentalEnrollmentBootstrap._(copy);
    _validateWrapper(result.wrappedRoot, result.vaultId, result.keyId);
    return result;
  }

  static void _validateWrapper(
    Uint8List wrapper,
    Uint8List vault,
    Uint8List key,
  ) {
    rejectExperimentalFutureStorageHeader(
      bytes: wrapper,
      magic: const [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54],
      maximumVersion: 1,
      component: ExperimentalStorageComponent.localRoot,
    );
    if (wrapper.length != 100)
      throw const FormatException('Local root wrapper bounds');
    for (var i = 0; i < _localRoot.length; i++) {
      if (wrapper[i] != _localRoot[i])
        throw const FormatException('Unsupported local root wrapper');
    }
    for (var i = 0; i < 16; i++) {
      if (wrapper[8 + i] != vault[i] || wrapper[24 + i] != key[i])
        throw const FormatException('Wrapper enrollment context mismatch');
    }
  }

  static Uint8List seal({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
    required Uint8List enrollmentId,
    required Uint8List keyId,
    required Uint8List storeId,
    required Uint8List wrappedRoot,
    required DateTime createdAtUtc,
  }) {
    final vault = _id(vaultId),
        enrollment = _id(enrollmentId),
        keyIdCopy = _id(keyId),
        store = _id(storeId);
    if (rootKey.length != 32 ||
        !createdAtUtc.isUtc ||
        createdAtUtc.millisecondsSinceEpoch < 0 ||
        createdAtUtc.millisecondsSinceEpoch > 253402300799999)
      throw ArgumentError('Enrollment key/time bounds');
    _validateWrapper(wrappedRoot, vault, keyIdCopy);
    final aad = Uint8List.fromList([
      ..._domain,
      ...vault,
      ...enrollment,
      ...keyIdCopy,
      ...wrappedRoot,
      ...sodium.randombytes.buf(24),
    ]);
    final plain = Uint8List(28)..setRange(0, 16, store);
    ByteData.sublistView(plain)
      ..setUint32(
        16,
        createdAtUtc.millisecondsSinceEpoch ~/ 4294967296,
        Endian.big,
      )
      ..setUint32(
        20,
        createdAtUtc.millisecondsSinceEpoch % 4294967296,
        Endian.big,
      )
      ..setUint16(24, 1, Endian.big) // Current wallet schema.
      ..setUint16(26, 1, Endian.big); // Minimum supported reader.
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: kdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    try {
      return Uint8List.fromList([
        ...aad,
        ...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: plain,
          nonce: Uint8List.sublistView(aad, 155, 179),
          key: key,
          additionalData: aad,
        ),
      ]);
    } finally {
      plain.fillRange(0, plain.length, 0);
      key.dispose();
    }
  }

  /// Expected IDs are selected by an owned enrollment reservation/locator, never
  /// trusted merely because they occur in this record. Full rollback protection
  /// and durable storage admission remain separate responsibilities.
  static ExperimentalEnrolledStore open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List encoded,
    required Uint8List expectedVaultId,
    required Uint8List expectedEnrollmentId,
    required Uint8List expectedKeyId,
    required Uint8List expectedStoreId,
  }) {
    final vault = _id(expectedVaultId),
        enrollment = _id(expectedEnrollmentId),
        keyId = _id(expectedKeyId),
        store = _id(expectedStoreId);
    if (rootKey.length != 32) throw ArgumentError('Root key bounds');
    final bootstrap = inspect(encoded), bytes = bootstrap._encoded;
    if (!sodium.memcmp(vault, bootstrap.vaultId) ||
        !sodium.memcmp(enrollment, bootstrap.enrollmentId) ||
        !sodium.memcmp(keyId, bootstrap.keyId))
      throw const FormatException('Enrollment identity mismatch');
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: kdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    Uint8List? plain;
    try {
      plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: Uint8List.sublistView(bytes, _aadBytes),
        nonce: Uint8List.sublistView(bytes, 155, 179),
        key: key,
        additionalData: Uint8List.sublistView(bytes, 0, _aadBytes),
      );
      if (plain.length != 28)
        throw const FormatException('Enrollment plaintext bounds');
      final view = ByteData.sublistView(plain);
      final high = view.getUint32(16, Endian.big),
          low = view.getUint32(20, Endian.big);
      const maximum = 253402300799999;
      if (high > maximum ~/ 4294967296 ||
          (high == maximum ~/ 4294967296 && low > maximum % 4294967296)) {
        throw const FormatException('Enrollment timestamp bounds');
      }
      final timestamp = high * 4294967296 + low;
      if (!sodium.memcmp(store, Uint8List.sublistView(plain, 0, 16)) ||
          timestamp > 253402300799999 ||
          view.getUint16(24, Endian.big) != 1 ||
          view.getUint16(26, Endian.big) != 1) {
        throw const FormatException(
          'Unsupported or mismatched enrolled store; preserve existing bytes',
        );
      }
      return ExperimentalEnrolledStore._(
        store,
        DateTime.fromMillisecondsSinceEpoch(timestamp, isUtc: true),
      );
    } finally {
      plain?.fillRange(0, plain.length, 0);
      key.dispose();
    }
  }
}
