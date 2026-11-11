// Debug-only bounded channel adapter for newly generated synthetic fixtures.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

final class ExperimentalAndroidCiphertextStore
    implements ExperimentalSyntheticCiphertextStore {
  ExperimentalAndroidCiphertextStore._(
    this._channel,
    this.fixtureId,
    this._token,
  ) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked' && call.arguments == _token) {
        _revoke();
        onRevoked?.call();
      }
    });
  }
  static const channelName = 'docsafe.synthetic.catalog_store';
  static Future<Map<String, dynamic>?> probeOptions() =>
      const MethodChannel(channelName)
          .invokeMapMethod<String, dynamic>('options');
  static Future<void> report(
    String stage, {
    int elapsedMs = 0,
    int plainBytes = 0,
  }) => const MethodChannel(channelName).invokeMethod<void>('report', {
    'stage': stage,
    'elapsed_ms': elapsedMs,
    'plain_bytes': plainBytes,
  });
  final MethodChannel _channel;
  @override
  final String fixtureId;
  final String _token;
  @override
  void Function()? onRevoked;
  Future<void> _tail = Future.value();
  Future<void>? _cancellation, _closing;
  bool _revoked = false, _released = false, _streaming = false;
  bool _readClosePending = false;
  int _generation = 0;
  void _revoke() {
    if (!_revoked) {
      _revoked = true;
      _generation++;
    }
  }

  void _check() {
    if (_revoked || _released) throw StateError('Native store session closed');
  }

  static Future<ExperimentalAndroidCiphertextStore> open({
    String? fixture,
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    final result = await channel.invokeMapMethod<String, dynamic>(
      fixture == null ? 'create' : 'reopen',
      fixture == null ? null : {'fixture': fixture},
    );
    final id = result?['fixture'], token = result?['token'];
    if (id is! String ||
        token is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(token) ||
        (fixture != null && id != fixture)) {
      throw const FormatException('Invalid native fixture/session');
    }
    return ExperimentalAndroidCiphertextStore._(channel, id, token);
  }

  static Future<ExperimentalAndroidCiphertextStore> openEnrolled({
    required String enrollment,
    required Uint8List storeId,
    required bool create,
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(enrollment) ||
        storeId.length != 16 ||
        storeId.every((b) => b == 0)) {
      throw ArgumentError('Invalid enrolled store context');
    }
    final expected = storeId
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final reply = await channel.invokeMapMethod<String, dynamic>(
      'openEnrolledStore',
      {
        'enrollment': enrollment,
        'store': Uint8List.fromList(storeId),
        'create': create,
      },
    );
    final token = reply?['token'];
    if (reply?['fixture'] != expected ||
        token is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(token)) {
      throw const FormatException('Invalid enrolled store session');
    }
    return ExperimentalAndroidCiphertextStore._(channel, expected, token);
  }

  static Future<void> cleanup(
    String fixture, {
    MethodChannel channel = const MethodChannel(channelName),
  }) => channel.invokeMethod<void>('cleanup', {'fixture': fixture});
  String _id(Uint8List id) {
    if (id.length != 16 || id.every((x) => x == 0)) {
      throw ArgumentError('Invalid object ID');
    }
    return id.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<T?> _call<T>(
    String method, [
    Map<String, Object?> arguments = const {},
    bool cleanup = false,
  ]) {
    final result = Completer<T?>(), generation = _generation;
    // Internal calls are serial; stream methods await each <=64 KiB message.
    _tail = _tail.then((_) async {
      try {
        if (cleanup && _released) {
          result.complete(null);
          return;
        }
        if (!cleanup) {
          _check();
          if (generation != _generation) {
            throw StateError('Stale native result');
          }
        }
        final value = await _channel.invokeMethod<T>(method, {
          'token': _token,
          ...arguments,
        });
        if (!cleanup) {
          _check();
          if (generation != _generation) {
            throw StateError('Stale native result');
          }
        }
        result.complete(value);
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    });
    return result.future;
  }

  void _beginStream() {
    _check();
    if (_streaming || _readClosePending) {
      throw StateError('Another stream or unresolved reader cleanup is active');
    }
    _streaming = true;
  }

  // Coalesce framing headers/tags and data before crossing the channel. This
  // changes message boundaries only, never the stored ciphertext byte stream.
  Stream<Uint8List> _ciphertextMessages(Stream<Uint8List> source) async* {
    var buffer = Uint8List(65536), filled = 0, total = 0;
    await for (final incoming in source) {
      _check();
      if (incoming.isEmpty || incoming.length > 65536 + 93) {
        throw const FormatException('Ciphertext source chunk bounds');
      }
      total += incoming.length;
      if (total > ExperimentalBackupInventory.maxObjectBytes) {
        throw const FormatException('Ciphertext object bounds');
      }
      final snapshot = Uint8List.fromList(incoming);
      var offset = 0;
      while (offset < snapshot.length) {
        final remaining = snapshot.length - offset;
        final space = buffer.length - filled;
        final count = remaining < space ? remaining : space;
        buffer.setRange(filled, filled + count, snapshot, offset);
        filled += count;
        offset += count;
        if (filled == buffer.length) {
          yield buffer;
          _check();
          buffer = Uint8List(65536);
          filled = 0;
        }
      }
    }
    _check();
    if (filled != 0) yield Uint8List.fromList(buffer.sublist(0, filled));
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    final objectId = _id(id);
    _beginStream();
    var began = false, finished = false;
    try {
      await _call<void>('beginWrite', {'id': objectId});
      began = true;
      await for (final message in _ciphertextMessages(ciphertext)) {
        await _call<void>('write', {'bytes': message});
      }
      await _call<void>('finishWrite');
      finished = true;
    } finally {
      try {
        if (began && !finished) await _call<void>('abortWrite', {}, true);
      } finally {
        _streaming = false;
      }
    }
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) {
    final objectId = _id(id);
    return _readObject(objectId); // Freeze selection before deferred listening.
  }

  Stream<Uint8List> _readObject(String objectId) async* {
    _beginStream();
    try {
      // Native open can succeed even when its reply fails or becomes stale.
      // This token/serial queue owns cleanup before issuing that open.
      _readClosePending = true;
      await _call<void>('openRead', {'id': objectId});
      while (true) {
        final bytes = await _call<Uint8List>('read');
        if (bytes == null) break;
        if (bytes.isEmpty || bytes.length > 65536) {
          throw const FormatException('Native read bounds');
        }
        yield Uint8List.fromList(bytes);
      }
    } finally {
      try {
        await _call<void>('closeRead', {}, true);
        _readClosePending = false;
      } finally {
        _streaming = false;
      }
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    _check();
    if (_streaming || _readClosePending) {
      throw StateError('A stream or unresolved reader cleanup is active');
    }
    final bytes = await _call<Uint8List>('head');
    if (bytes != null && (bytes.isEmpty || bytes.length > 65536)) {
      throw const FormatException('Head bounds');
    }
    return bytes == null ? null : Uint8List.fromList(bytes);
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    _check();
    if (_streaming || _readClosePending) {
      throw StateError('A stream or unresolved reader cleanup is active');
    }
    if (next.isEmpty ||
        next.length > 65536 ||
        expected != null && (expected.isEmpty || expected.length > 65536)) {
      throw const FormatException('Head bounds');
    }
    try {
      await _call<void>('commit', {
        'expected': expected == null ? null : Uint8List.fromList(expected),
        'next': Uint8List.fromList(next),
      });
    } catch (error) {
      throw ExperimentalCommitOutcomeUnknown(error);
    }
  }

  @override
  Future<void> cancel() {
    _revoke();
    // Out-of-band signal bypasses queued writes, then waits for native barrier.
    return _cancellation ??= _cancelNative();
  }

  /// Negative test only: deliberately bypass the Dart guard to test native
  /// stale-token rejection. Never used by the normal wallet or production API.
  Future<bool> nativeRejectsStaleCommitForProbe(
    Uint8List expected,
    Uint8List next,
  ) async {
    try {
      await _channel.invokeMethod<void>('commit', {
        'token': _token,
        'expected': Uint8List.fromList(expected),
        'next': Uint8List.fromList(next),
      });
      return false;
    } on PlatformException catch (error) {
      if (error.code == 'session_revoked') return true;
      rethrow;
    }
  }

  Future<void> _cancelNative() async {
    try {
      await _channel.invokeMethod<void>('cancel', {'token': _token});
    } catch (_) {
      _cancellation = null;
      rethrow;
    }
  }

  @override
  Future<void> close() {
    if (_released) return Future.value();
    _revoke();
    return _closing ??= _close();
  }

  Future<void> _close() async {
    try {
      await cancel();
      await _call<void>('close', {}, true);
      _readClosePending = false; // Full native-session close acknowledged.
      _released = true;
      onRevoked = null;
    } finally {
      _closing = null;
    }
  }
}
