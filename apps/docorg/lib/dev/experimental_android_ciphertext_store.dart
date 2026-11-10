// Debug-only bounded channel adapter for newly generated synthetic fixtures.
import 'dart:async';

import 'package:flutter/services.dart';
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
  final MethodChannel _channel;
  @override
  final String fixtureId;
  final String _token;
  @override
  void Function()? onRevoked;
  Future<void> _tail = Future.value();
  Future<void>? _cancellation, _closing;
  bool _revoked = false, _released = false, _streaming = false;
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
    if (_streaming) throw StateError('Another stream is active');
    _streaming = true;
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    final objectId = _id(id);
    _beginStream();
    var began = false, finished = false;
    try {
      await _call<void>('beginWrite', {'id': objectId});
      began = true;
      await for (final chunk in ciphertext) {
        _check();
        if (chunk.isEmpty || chunk.length > 65553) {
          throw const FormatException('Ciphertext chunk bounds');
        }
        for (var offset = 0; offset < chunk.length; offset += 65536) {
          final end = (offset + 65536).clamp(0, chunk.length);
          await _call<void>('write', {
            'bytes': Uint8List.fromList(chunk.sublist(offset, end)),
          });
        }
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
  Stream<Uint8List> readObject(Uint8List id) async* {
    final objectId = _id(id);
    _beginStream();
    var began = false;
    try {
      await _call<void>('openRead', {'id': objectId});
      began = true;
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
        if (began) await _call<void>('closeRead', {}, true);
      } finally {
        _streaming = false;
      }
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    _check();
    if (_streaming) throw StateError('A stream is active');
    final bytes = await _call<Uint8List>('head');
    if (bytes != null && (bytes.isEmpty || bytes.length > 65536)) {
      throw const FormatException('Head bounds');
    }
    return bytes == null ? null : Uint8List.fromList(bytes);
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    _check();
    if (_streaming) throw StateError('A stream is active');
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
      _released = true;
      onRevoked = null;
    } finally {
      _closing = null;
    }
  }
}
