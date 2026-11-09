/// Experimental primitive adapter. This is not a vault/container wire format.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
export 'package:sodium/sodium_sumo.dart' show SodiumException;

/// In-process key handle, not a serialized credential or hardware-backed key.
final class CryptoKey {
  CryptoKey._(this._owner, this._value);
  final Object _owner;
  SecureKey? _value;
  bool get isDisposed => _value == null;

  void dispose() {
    final key = _value;
    _value = null;
    key?.dispose();
  }
}

/// Bounded proof adapter; whole-file acceptance precedes returning plaintext.
///
/// Filesystem streaming, canonical context/codec, recovery, worker scheduling
/// and OS-authenticated key custody are separate, still unimplemented layers.
final class VaultCrypto {
  VaultCrypto(this._sodium);

  static Future<VaultCrypto> initialize() async =>
      VaultCrypto(await SodiumSumoInit.init());
  static const maxFileBytes = 25 * 1024 * 1024;
  static const chunkBytes = 64 * 1024;
  static const maxContextBytes = 4096;
  static const maxFrames =
      maxFileBytes ~/ chunkBytes + 2; // Header + data/final.

  final SodiumSumo _sodium;
  final Object _owner = Object();
  final Set<CryptoKey> _keys = {};
  bool _closed = false;

  CryptoKey newKey() {
    _checkOpen();
    final key = CryptoKey._(_owner, _sodium.secureRandom(32));
    _keys.add(key);
    return key;
  }

  void dispose() {
    if (_closed) return;
    _closed = true;
    for (final key in _keys) {
      key.dispose();
    }
    _keys.clear();
  }

  SecureKey _readKey(CryptoKey key) {
    _checkOpen();
    if (!identical(key._owner, _owner) || key._value == null) {
      throw StateError('Key is unavailable for this crypto session');
    }
    return key._value!;
  }

  void _checkOpen() {
    if (_closed) throw StateError('Crypto session is closed');
  }

  void _checkContext(Uint8List context) {
    if (context.isEmpty || context.length > maxContextBytes) {
      throw ArgumentError('Authentication context length is out of bounds');
    }
  }

  Future<List<Uint8List>> encryptComplete(
    Uint8List plaintext, {
    required CryptoKey key,
    required Uint8List context,
  }) async {
    final value = _readKey(key);
    _checkContext(context);
    if (plaintext.length > maxFileBytes) {
      throw ArgumentError('Document exceeds proof-adapter limit');
    }
    // Snapshot caller-owned mutable buffers across asynchronous boundaries.
    final input = Uint8List.fromList(plaintext);
    final aad = Uint8List.fromList(context);
    try {
      final messages = <SecretStreamPlainMessage>[];
      for (var offset = 0; offset < input.length; offset += chunkBytes) {
        final end = (offset + chunkBytes).clamp(0, input.length);
        messages.add(
          SecretStreamPlainMessage(
            Uint8List.sublistView(input, offset, end),
            additionalData: aad,
            tag: end == input.length
                ? SecretStreamMessageTag.finalPush
                : SecretStreamMessageTag.message,
          ),
        );
      }
      if (messages.isEmpty) {
        messages.add(
          SecretStreamPlainMessage(
            Uint8List(0),
            additionalData: aad,
            tag: SecretStreamMessageTag.finalPush,
          ),
        );
      }
      final result = await _sodium.crypto.secretStream
          .pushEx(messageStream: Stream.fromIterable(messages), key: value)
          .map((frame) => Uint8List.fromList(frame.message))
          .toList();
      // A dispose during the asynchronous work invalidates its result.
      _readKey(key);
      return result;
    } finally {
      input.fillRange(0, input.length, 0);
    }
  }

  Future<Uint8List> decryptComplete(
    List<Uint8List> frames, {
    required CryptoKey key,
    required Uint8List context,
  }) async {
    final value = _readKey(key);
    _checkContext(context);
    if (frames.length < 2 ||
        frames.length > maxFrames ||
        frames.first.length != _sodium.crypto.secretStream.headerBytes) {
      throw FormatException('Invalid encrypted document framing');
    }
    var declaredBytes = 0;
    for (final frame in frames.skip(1)) {
      final bytes = frame.length - _sodium.crypto.secretStream.aBytes;
      if (bytes < 0 || bytes > chunkBytes) {
        throw FormatException('Encrypted chunk length is out of bounds');
      }
      declaredBytes += bytes;
      if (declaredBytes > maxFileBytes) {
        throw FormatException('Encrypted document exceeds bounds');
      }
    }
    final snapshot = frames.map(Uint8List.fromList).toList(growable: false);
    final aad = Uint8List.fromList(context);
    final output = Uint8List(declaredBytes);
    var offset = 0;
    var finalized = false;
    var accepted = false;
    try {
      await for (final part in _sodium.crypto.secretStream.pullEx(
        cipherStream: Stream.fromIterable(
          snapshot.map(
            (bytes) => SecretStreamCipherMessage(bytes, additionalData: aad),
          ),
        ),
        key: value,
      )) {
        try {
          if (finalized || offset + part.message.length > output.length) {
            throw FormatException('Invalid authenticated chunk sequence');
          }
          output.setRange(offset, offset + part.message.length, part.message);
          offset += part.message.length;
          finalized = part.tag == SecretStreamMessageTag.finalPush;
        } finally {
          part.message.fillRange(0, part.message.length, 0);
        }
      }
      if (!finalized || offset != declaredBytes) {
        throw FormatException('Complete authenticated document is missing');
      }
      _readKey(key);
      accepted = true;
      return output;
    } finally {
      // Never return staged plaintext before complete-file acceptance.
      // Best effort in Dart/JS; not comprehensive memory erasure.
      if (!accepted) output.fillRange(0, output.length, 0);
    }
  }
}
