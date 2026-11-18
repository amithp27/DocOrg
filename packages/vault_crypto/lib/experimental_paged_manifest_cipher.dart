/// Isolated paged-manifest encryption candidate; not wired into the wallet.
/// Authentication of one object is not proof of a complete snapshot/history.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_paged_manifest.dart';

Uint8List _id(Uint8List bytes) {
  if (bytes.length != 16 || bytes.every((v) => v == 0)) {
    throw ArgumentError('Invalid paged object identity');
  }
  return Uint8List.fromList(bytes);
}

/// Owns immutable ciphertext and its digest. This is not a commit capability.
final class ExperimentalSealedPagedManifest {
  ExperimentalSealedPagedManifest._(
    this._owner,
    this._bytes,
    this._digest,
    this._snapshot,
  );
  final Object _owner;
  final Uint8List _bytes, _digest;
  final Uint8List? _snapshot;
  Uint8List get ciphertext => Uint8List.fromList(_bytes);
  Uint8List get digest => Uint8List.fromList(_digest);
}

/// Authenticated ciphertext candidate, never a completeness/commit capability.
final class ExperimentalSealedPagedObject {
  ExperimentalSealedPagedObject._(this._bytes, this._digest);
  final Uint8List _bytes, _digest;
  Uint8List get ciphertext => Uint8List.fromList(_bytes);
  Uint8List get digest => Uint8List.fromList(_digest);
  int get ciphertextBytes => _bytes.length;
}

/// Authentication of a head establishes its root reference, not closure or
/// permission to publish. Proofs are scoped to the exact live key session.
final class ExperimentalAuthenticatedPagedHead {
  ExperimentalAuthenticatedPagedHead._(
    this._owner,
    this._encoded,
    this._snapshot,
    this._object,
    this.ciphertextBytes,
    this._digest,
  );
  final Object _owner;
  final Uint8List _encoded, _snapshot, _object, _digest;
  final int ciphertextBytes;
  Uint8List get encoded => Uint8List.fromList(_encoded);
  Uint8List get snapshotId => Uint8List.fromList(_snapshot);
  Uint8List get objectId => Uint8List.fromList(_object);
  Uint8List get digest => Uint8List.fromList(_digest);
}

/// Retains the exact partial session if derivation fails and key disposal also
/// fails. The caller must finish retryClose before retrying setup.
final class ExperimentalPagedOpeningCleanupRequired implements Exception {
  ExperimentalPagedOpeningCleanupRequired._(this._session);
  final ExperimentalPagedManifestCipher _session;
  void retryClose() => _session.close();
  @override
  String toString() => 'Paged key setup requires cleanup';
}

/// Borrows a root only for derivation and owns purpose-separated keys.
/// The caller must close the session when its owning wallet is revoked.
final class ExperimentalPagedManifestCipher {
  ExperimentalPagedManifestCipher._(this._sodium, this._vault, this._key);

  static const headerBytes = 62;
  static const maxPlaintextBytes = 65536;
  static const maxCiphertextBytes = maxPlaintextBytes + headerBytes + 16;
  static const kdfContext = 'DSPAGE01';
  static const headKdfContext = 'DSPHED01';
  static const headBytes = 129;
  final SodiumSumo _sodium;
  final Uint8List _vault;
  final SecureKey _key;
  final Object _owner = Object();
  SecureKey? _headKey;
  bool _closed = false, _disposed = false, _headDisposed = false;

  static ExperimentalPagedManifestCipher open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
  }) {
    final vault = _id(vaultId);
    if (rootKey.length != 32) throw ArgumentError('Invalid root key');
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: kdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    final session = ExperimentalPagedManifestCipher._(sodium, vault, key);
    try {
      session._headKey = sodium.crypto.kdf.deriveFromKey(
        masterKey: rootKey,
        context: headKdfContext,
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      return session;
    } catch (error, stack) {
      try {
        session.close();
      } catch (_) {
        throw ExperimentalPagedOpeningCleanupRequired._(session);
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  void _checkActive() {
    if (_closed) throw StateError('Paged key session closed');
  }

  /// Revokes access immediately; a failed disposal can be retried by its owner.
  void close() {
    _closed = true;
    Object? failure;
    StackTrace? trace;
    if (!_disposed) {
      try {
        _key.dispose();
        _disposed = true;
      } catch (error, stack) {
        failure = error;
        trace = stack;
      }
    }
    if (!_headDisposed) {
      try {
        _headKey?.dispose();
        _headDisposed = true;
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  ExperimentalSealedPagedManifest seal({
    required Uint8List objectId,
    required ExperimentalPagedManifest manifest,
  }) {
    _checkActive();
    final plain = manifest.encode();
    try {
      final sealed = _sealBytes(objectId, manifest.isRoot ? 1 : 2, plain);
      return ExperimentalSealedPagedManifest._(
        _owner,
        sealed._bytes,
        sealed._digest,
        manifest.snapshotId,
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Typed record/metadata bytes. The caller still owns and must clear plaintext.
  /// Root and branch manifests must use seal(), not this opaque-body API.
  ExperimentalSealedPagedObject sealObject({
    required Uint8List objectId,
    required ExperimentalPagedObjectKind kind,
    required Uint8List plaintext,
  }) {
    _checkActive();
    if (kind == ExperimentalPagedObjectKind.branch) {
      throw ArgumentError('Use manifest encoding for branches');
    }
    return _sealBytes(objectId, kind.wire, plaintext);
  }

  ExperimentalSealedPagedObject _sealBytes(
    Uint8List objectId,
    int kind,
    Uint8List input,
  ) {
    _checkActive();
    final object = _id(objectId);
    if (input.isEmpty || input.length > maxPlaintextBytes) {
      throw ArgumentError('Paged plaintext bounds');
    }
    final plain = Uint8List.fromList(input);
    try {
      final nonce = _sodium.randombytes.buf(24);
      final header = Uint8List.fromList([
        0x44,
        0x53,
        0x50,
        0x47,
        1,
        kind,
        ..._vault,
        ...object,
        ...nonce,
      ]);
      final cipher = _sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: nonce,
        key: _key,
        additionalData: header,
      );
      final bytes = Uint8List.fromList([...header, ...cipher]);
      return ExperimentalSealedPagedObject._(
        bytes,
        _sodium.crypto.genericHash.call(message: bytes, outLen: 32),
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Only a root freshly sealed by this session can create a candidate head.
  /// Descendant verification/publication remain separate, unimplemented gates.
  Uint8List sealHead(ExperimentalSealedPagedManifest root) {
    _checkActive();
    if (!identical(root._owner, _owner) || root._snapshot == null) {
      throw ArgumentError('Expected this session’s sealed root');
    }
    final plain = Uint8List(68)
      ..setRange(0, 16, root._snapshot)
      ..setRange(16, 32, root._bytes.sublist(22, 38))
      ..setRange(36, 68, root._digest);
    ByteData.sublistView(plain).setUint32(32, root._bytes.length, Endian.big);
    try {
      final nonce = _sodium.randombytes.buf(24);
      final header = Uint8List.fromList([
        0x44,
        0x53,
        0x57,
        0x48,
        2,
        ..._vault,
        ...nonce,
      ]);
      return Uint8List.fromList([
        ...header,
        ..._sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: plain,
          nonce: nonce,
          key: _headKey!,
          additionalData: header,
        ),
      ]);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  ExperimentalAuthenticatedPagedHead openHead(Uint8List encoded) {
    _checkActive();
    if (encoded.length != headBytes)
      throw const FormatException('Paged head bounds');
    final bytes = Uint8List.fromList(encoded);
    final expected = [0x44, 0x53, 0x57, 0x48, 2, ..._vault];
    for (var at = 0; at < expected.length; at++) {
      if (bytes[at] != expected[at])
        throw const FormatException('Paged head context');
    }
    final header = Uint8List.sublistView(bytes, 0, 45);
    final plain = _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(bytes, 45),
      nonce: Uint8List.sublistView(bytes, 21, 45),
      key: _headKey!,
      additionalData: header,
    );
    try {
      if (plain.length != 68) throw const FormatException('Paged head body');
      final length = ByteData.sublistView(plain).getUint32(32, Endian.big);
      if (length < 37 + headerBytes + 16 || length > maxCiphertextBytes) {
        throw const FormatException('Paged root bounds');
      }
      return ExperimentalAuthenticatedPagedHead._(
        _owner,
        bytes,
        _id(Uint8List.sublistView(plain, 0, 16)),
        _id(Uint8List.sublistView(plain, 16, 32)),
        length,
        Uint8List.fromList(plain.sublist(36)),
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  ExperimentalPagedManifest openRoot({
    required ExperimentalAuthenticatedPagedHead head,
    required Uint8List ciphertext,
  }) {
    _checkActive();
    if (!identical(head._owner, _owner))
      throw ArgumentError('Foreign paged head proof');
    final root = openManifest(
      objectId: head._object,
      isRoot: true,
      ciphertextBytes: head.ciphertextBytes,
      digest: head._digest,
      ciphertext: ciphertext,
    );
    if (!_sodium.memcmp(root.snapshotId!, head._snapshot)) {
      throw const FormatException('Paged snapshot mismatch');
    }
    return root;
  }

  /// Parent/head provenance and descendant completeness remain caller-owned.
  ExperimentalPagedManifest openManifest({
    required Uint8List objectId,
    required bool isRoot,
    required int ciphertextBytes,
    required Uint8List digest,
    required Uint8List ciphertext,
  }) {
    final plain = _openBytes(
      objectId: objectId,
      kind: isRoot ? 1 : 2,
      ciphertextBytes: ciphertextBytes,
      digest: digest,
      ciphertext: ciphertext,
      minimumPlaintext: 11,
    );
    try {
      final manifest = ExperimentalPagedManifest.decode(plain);
      if (manifest.isRoot != isRoot)
        throw const FormatException('Paged manifest kind');
      return manifest;
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Returns owned plaintext; caller must wipe it after typed decoding. A public
  /// reference is not proof that its parent was authenticated.
  Uint8List openObject({
    required ExperimentalPagedReference reference,
    required Uint8List ciphertext,
  }) {
    _checkActive();
    if (reference.kind == ExperimentalPagedObjectKind.branch) {
      throw ArgumentError('Use manifest decoding for branches');
    }
    return _openBytes(
      objectId: reference.objectId,
      kind: reference.kind.wire,
      ciphertextBytes: reference.ciphertextBytes,
      digest: reference.digest,
      ciphertext: ciphertext,
      minimumPlaintext: 1,
    );
  }

  Uint8List _openBytes({
    required Uint8List objectId,
    required int kind,
    required int ciphertextBytes,
    required Uint8List digest,
    required Uint8List ciphertext,
    required int minimumPlaintext,
  }) {
    _checkActive();
    final object = _id(objectId);
    if (digest.length != 32 ||
        ciphertext.length < headerBytes + 16 + minimumPlaintext ||
        ciphertext.length > maxCiphertextBytes ||
        ciphertext.length != ciphertextBytes) {
      throw const FormatException('Paged object bounds');
    }
    final encoded = Uint8List.fromList(ciphertext);
    final expected = [0x44, 0x53, 0x50, 0x47, 1, kind, ..._vault, ...object];
    for (var at = 0; at < expected.length; at++) {
      if (encoded[at] != expected[at])
        throw const FormatException('Paged object context');
    }
    if (!_sodium.memcmp(
      digest,
      _sodium.crypto.genericHash.call(message: encoded, outLen: 32),
    )) {
      throw const FormatException('Paged object digest');
    }
    return _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, headerBytes),
      nonce: Uint8List.sublistView(encoded, 38, headerBytes),
      key: _key,
      additionalData: Uint8List.sublistView(encoded, 0, headerBytes),
    );
  }
}
