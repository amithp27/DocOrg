/// Synthetic-only streaming decryption experiment; not for real vault data.
///
/// Quarantine implementations must not expose staged plaintext before this
/// method succeeds. This API cannot itself guarantee filesystem privacy,
/// crash cleanup, secure erasure, lifecycle locking, or atomic publication.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_stream_encryption.dart';

/// A private, unpublished destination. [discard] must remove staged output.
abstract interface class ExperimentalPlaintextQuarantine {
  /// Receives a borrowed chunk; copy it before returning if retaining it.
  Future<void> append(Uint8List chunk);
  Future<void> discard();
}

/// A complete authenticated first pass followed by one exact-frame replay.
/// This primitive is NOT catalog, user-presence, download or sharing authority.
/// The caller must additionally prove its catalog digest and current reviewed
/// source before release, and own destination cancellation/partial-file cleanup.
/// Owns a protected key copy registered for immediate scope revocation. The
/// caller retains the registration until close succeeds; never pass a freed key.
sealed class ExperimentalStreamReplayCleanup {
  ExperimentalStreamReplayCleanup._();
  void close();
}

final class ExperimentalReplayCleanupRequired implements Exception {
  ExperimentalReplayCleanupRequired(
    this.cause,
    this.cleanupError,
    this.cleanup,
  );
  final Object cause, cleanupError;
  final ExperimentalStreamReplayCleanup cleanup;
  @override
  String toString() => 'Replay preparation failed; retain its cleanup owner';
}

final class ExperimentalVerifiedStreamReplay
    extends ExperimentalStreamReplayCleanup {
  ExperimentalVerifiedStreamReplay._(
    this._sodium,
    this._key,
    this._context,
    this._digests,
  ) : super._();
  final SodiumSumo _sodium;
  final SecureKey _key;
  final Uint8List _context;
  final List<Uint8List> _digests;
  int _plaintextBytes = 0;
  int get plaintextBytes => _plaintextBytes;
  bool _closed = false,
      _started = false,
      _prepared = false,
      _keyReleased = false,
      _closing = false;
  int get retainedDigestBytes => _digests.length * 32;

  void _check(void Function() checkActive) {
    if (_closed) throw StateError('Verified replay revoked');
    checkActive();
    if (_closed) throw StateError('Verified replay revoked');
  }

  static void _frameBounds(SodiumSumo sodium, Uint8List bytes, int count) {
    if (count > ExperimentalStreamEncryption.maxDataFrames + 1 ||
        (count == 1
            ? bytes.length != sodium.crypto.secretStream.headerBytes
            : bytes.length < sodium.crypto.secretStream.aBytes ||
                  bytes.length >
                      ExperimentalStreamEncryption.maxChunkBytes +
                          sodium.crypto.secretStream.aBytes)) {
      throw const FormatException('Replay frame bounds');
    }
  }

  /// No plaintext leaves preparation. Digests cover owned frame snapshots used
  /// by the same full authentication, including header, ordering and final tag.
  static Future<ExperimentalVerifiedStreamReplay> prepare({
    required SodiumSumo sodium,
    required SecureKey key,
    required Uint8List context,
    required Stream<Uint8List> frames,
    required void Function() checkActive,
    required void Function(void Function()? revoke) registerKeyRevocation,
  }) async {
    if (context.isEmpty ||
        context.length > ExperimentalStreamEncryption.maxContextBytes) {
      throw ArgumentError('Authentication context length is out of bounds');
    }
    checkActive();
    // SecureKey has no portable disposed-state query. Copy while the caller's
    // scope is live, before any await; never reuse its borrowed handle later.
    final result = ExperimentalVerifiedStreamReplay._(
      sodium,
      key.copy(),
      Uint8List.fromList(context),
      <Uint8List>[],
    );
    void check() => result._check(checkActive);
    Stream<Uint8List> recording() async* {
      await for (final frame in frames) {
        check();
        _frameBounds(sodium, frame, result._digests.length + 1);
        final copy = Uint8List.fromList(frame);
        result._digests.add(
          sodium.crypto.genericHash(message: copy, outLen: 32),
        );
        yield copy;
      }
      check();
    }

    try {
      // The exact owner exists BEFORE registration can reenter or revoke it.
      registerKeyRevocation(result.close);
      check();
      result._plaintextBytes =
          await ExperimentalStreamDecryption._decryptAuthenticated(
            sodium: sodium,
            key: result._key,
            context: result._context,
            frames: recording(),
            append: (_) async {},
            checkActive: check,
          );
      check();
      result._prepared = true;
      return result;
    } catch (error, stack) {
      try {
        result.close();
      } catch (cleanup) {
        throw ExperimentalReplayCleanupRequired(error, cleanup, result);
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  /// Every frame must match the authenticated first pass BEFORE decryption.
  /// A later source/write failure may leave an authentic prefix externally;
  /// callers must report uncertainty, never success or automatic deletion.
  /// append borrows plaintext only until its Future completes.
  Future<void> replayTo({
    required Stream<Uint8List> frames,
    required Future<void> Function(Uint8List bytes) append,
    required void Function() checkActive,
  }) {
    if (_closed || _started || !_prepared)
      throw StateError('Verified replay unavailable');
    _started = true;
    _check(checkActive); // Admission precedes a potentially reentrant observer.
    return _replay(frames, append, checkActive);
  }

  Future<void> _replay(
    Stream<Uint8List> frames,
    Future<void> Function(Uint8List) append,
    void Function() checkActive,
  ) async {
    var index = 0;
    void check() => _check(checkActive);
    Stream<Uint8List> matching() async* {
      await for (final frame in frames) {
        check();
        _frameBounds(_sodium, frame, index + 1);
        if (index >= _digests.length)
          throw const FormatException('Extra replay frame');
        final copy = Uint8List.fromList(frame);
        final digest = _sodium.crypto.genericHash(message: copy, outLen: 32);
        try {
          if (!_sodium.memcmp(digest, _digests[index])) {
            throw const FormatException('Replay source changed');
          }
        } finally {
          digest.fillRange(0, digest.length, 0);
        }
        index++;
        yield copy;
      }
      check();
      if (index != _digests.length)
        throw const FormatException('Truncated replay source');
    }

    final count = await ExperimentalStreamDecryption._decryptAuthenticated(
      sodium: _sodium,
      key: _key,
      context: _context,
      frames: matching(),
      append: append,
      checkActive: check,
    );
    check();
    if (count != plaintextBytes)
      throw const FormatException('Replay plaintext size changed');
  }

  @override
  void close() {
    if (_closing || _keyReleased) return;
    _closed = true; // Revoke before any cleanup callback can reenter.
    _closing = true;
    try {
      _context.fillRange(0, _context.length, 0);
      for (final digest in _digests) {
        digest.fillRange(0, digest.length, 0);
      }
      _digests.clear();
      _key.dispose();
      _keyReleased = true;
    } finally {
      _closing = false;
    }
  }
}

final class ExperimentalStreamDecryption {
  ExperimentalStreamDecryption._();

  /// On success, the caller may arrange publication only after its own current
  /// unlock/session checks. Failure attempts to discard all staged plaintext.
  /// The stream must be a stable snapshot: external storage and lifecycle
  /// policies are not implemented here. No support for production files.
  static Future<void> decryptToQuarantine({
    required SodiumSumo sodium,
    required SecureKey key,
    required Uint8List context,
    required Stream<Uint8List> frames,
    required ExperimentalPlaintextQuarantine quarantine,
    required void Function() checkActive,
  }) async {
    var complete = false;
    try {
      await _decryptAuthenticated(
        sodium: sodium,
        key: key,
        context: context,
        frames: frames,
        append: quarantine.append,
        checkActive: checkActive,
      );
      complete = true;
    } finally {
      if (!complete) await quarantine.discard();
    }
  }

  // Shared primitive validator. External streaming is exposed only by a fully
  // prepared one-use replay below; ordinary callers still need quarantine.
  static Future<int> _decryptAuthenticated({
    required SodiumSumo sodium,
    required SecureKey key,
    required Uint8List context,
    required Stream<Uint8List> frames,
    required Future<void> Function(Uint8List bytes) append,
    required void Function() checkActive,
  }) async {
    if (context.isEmpty ||
        context.length > ExperimentalStreamEncryption.maxContextBytes) {
      throw ArgumentError('Authentication context length is out of bounds');
    }
    final aad = Uint8List.fromList(context);
    var count = 0;
    var declaredPlaintext = 0;
    var sourceFinished = false;
    var finalSeen = false;
    var outputBytes = 0;
    Stream<SecretStreamCipherMessage> checkedFrames() async* {
      await for (final frame in frames) {
        checkActive();
        count++;
        if (count > ExperimentalStreamEncryption.maxDataFrames + 1) {
          throw const FormatException('Too many encrypted frames');
        }
        if (count == 1) {
          if (frame.length != sodium.crypto.secretStream.headerBytes) {
            throw const FormatException('Invalid stream header');
          }
        } else {
          final size = frame.length - sodium.crypto.secretStream.aBytes;
          if (size < 0 || size > ExperimentalStreamEncryption.maxChunkBytes) {
            throw const FormatException('Encrypted frame length out of bounds');
          }
          declaredPlaintext += size;
          if (declaredPlaintext > ExperimentalStreamEncryption.maxFileBytes) {
            throw const FormatException('Encrypted document exceeds limit');
          }
        }
        yield SecretStreamCipherMessage(
          Uint8List.fromList(frame),
          additionalData: aad,
        );
      }
      sourceFinished = true;
    }

    checkActive();
    await for (final part in sodium.crypto.secretStream.pullEx(
      cipherStream: checkedFrames(),
      key: key,
    )) {
      try {
        checkActive();
        if (finalSeen ||
            (part.tag != SecretStreamMessageTag.message &&
                part.tag != SecretStreamMessageTag.finalPush)) {
          throw const FormatException('Unexpected authenticated frame tag');
        }
        outputBytes += part.message.length;
        if (outputBytes > ExperimentalStreamEncryption.maxFileBytes) {
          throw const FormatException('Plaintext exceeds limit');
        }
        await append(part.message);
        checkActive();
        finalSeen = part.tag == SecretStreamMessageTag.finalPush;
      } finally {
        part.message.fillRange(0, part.message.length, 0);
      }
    }
    checkActive();
    if (!sourceFinished ||
        count < 2 ||
        !finalSeen ||
        outputBytes != declaredPlaintext) {
      throw const FormatException('Complete authenticated document is missing');
    }
    return outputBytes;
  }
}
