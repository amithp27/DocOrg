// Disposable debug metadata index. No root keys, paths or vault authority.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:vault_core/experimental_persistent_index.dart';

final class ExperimentalAndroidPersistentIndex
    implements ExperimentalPersistentIndexPort {
  ExperimentalAndroidPersistentIndex({
    required String enrollment,
    required Uint8List storeId,
    MethodChannel? channel,
  }) : _enrollment = _enrollmentId(enrollment),
       _store = _storeId(storeId),
       _channel = channel ?? const MethodChannel(channelName);

  static const channelName = 'docsafe.experimental.index';
  static const _cleanupTimeout = Duration(seconds: 6);
  final MethodChannel _channel;
  final String _enrollment;
  String? _handle;
  final Uint8List _store;
  final Set<Uint8List> _buffers = {};
  bool _openedOnce = false, _nativeStarted = false, _ready = false;
  bool _revoked = false, _closed = false, _busy = false;
  int _generation = 0;
  Future<void>? _pending, _closing;

  static String _enrollmentId(String value) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(value) ||
        RegExp(r'^0{32}$').hasMatch(value)) {
      throw ArgumentError('Index enrollment identity');
    }
    return value;
  }

  static Uint8List _storeId(Uint8List value) {
    if (value.length != 16 || value.every((b) => b == 0)) {
      throw ArgumentError('Index store identity');
    }
    return Uint8List.fromList(value);
  }

  static void _wipe(Uint8List bytes) => bytes.fillRange(0, bytes.length, 0);
  Uint8List _own(Uint8List bytes) {
    _buffers.add(bytes);
    return bytes;
  }

  void _release(Uint8List bytes) {
    _wipe(bytes);
    _buffers.remove(bytes);
  }

  void _fresh(int generation) {
    if (_revoked || _closed || generation != _generation) {
      throw StateError('Disposable index revoked');
    }
  }

  void _available() {
    if (!_ready || _revoked || _closed) {
      throw StateError('Disposable index unavailable');
    }
    if (_busy) throw StateError('Index operation already pending');
  }

  // The settlement barrier is registered before action may invoke platform code.
  // It never propagates operation errors to cleanup or queues another operation.
  Future<T> _operation<T>(Future<T> Function(int generation) action) {
    final settled = Completer<void>();
    final pending = settled.future, generation = _generation;
    _pending = pending;
    _busy = true;
    return () async {
      try {
        return await action(generation);
      } finally {
        _busy = false;
        settled.complete();
        if (identical(_pending, pending)) _pending = null;
      }
    }();
  }

  @override
  Future<void> open(Uint8List indexKey) {
    final admitted = !_openedOnce && !_revoked && !_closed && !_busy;
    _openedOnce = true; // Even a rejected first attempt consumes this instance.
    Uint8List? transfer;
    try {
      // This API takes a mutable DERIVED-key transfer. Copy/register first, then
      // wipe that transfer even if state or length admission is rejected. A
      // read-only caller buffer is rejected before native IO; it is not erasable.
      if (indexKey.length == 32) {
        transfer = _own(Uint8List.fromList(indexKey));
      }
      _wipe(indexKey);
      if (transfer == null) throw ArgumentError('Derived index key bounds');
      if (!admitted) throw StateError('Index open is one-shot');
      final owned = transfer;
      return _operation<void>((generation) async {
        try {
          Object? reply;
          try {
            // Claim is key-free and allocates no worker/ownership slot. A lost
            // reply is locally bounded; no open may resume after revocation.
            final claimed = await _channel.invokeMethod<Object?>('claimHandle', {
              'enrollment': _enrollment,
              'store': _store,
            }).timeout(_cleanupTimeout);
            _fresh(generation);
            if (claimed is! String ||
                !RegExp(r'^[0-9a-f]{32}$').hasMatch(claimed) ||
                RegExp(r'^0{32}$').hasMatch(claimed)) {
              throw const FormatException('Index handle claim reply');
            }
            _handle = claimed;
            _nativeStarted = true; // Failed/late open still needs exact close.
            reply = await _channel.invokeMethod<Object?>('open', {
              'handle': _handle,
              'enrollment': _enrollment,
              'store': _store,
              'key': owned,
            });
          } catch (_) {
            revoke();
            throw StateError('Disposable index unavailable');
          }
          _fresh(generation);
          if (reply != null) {
            revoke();
            throw const FormatException('Index open reply');
          }
          _ready = true;
        } finally {
          _release(owned);
        }
      });
    } catch (error, trace) {
      if (transfer != null) _release(transfer);
      return Future<void>.error(error, trace);
    }
  }

  Uint8List _cookie(Uint8List value) {
    if (value.isEmpty || value.length > 1024) {
      throw ArgumentError('Index cookie bounds');
    }
    return _own(Uint8List.fromList(value));
  }

  Future<int> _status(
    int code, {
    Uint8List Function()? first,
    Uint8List Function()? second,
    Int64List Function()? counts,
  }) {
    try {
      _available();
    } catch (error, trace) {
      return Future<int>.error(error, trace);
    }
    return _operation<int>((generation) async {
      Uint8List? a, b, countBytes;
      try {
        a = first?.call();
        b = second?.call();
        final sizes = counts?.call();
        if (sizes != null) countBytes = _own(sizes.buffer.asUint8List());
        final result = await _command(
          generation,
          code,
          first: a,
          second: b,
          counts: sizes,
        );
        return result.$1;
      } finally {
        if (a != null) _release(a);
        if (b != null) _release(b);
        if (countBytes != null) _release(countBytes);
      }
    });
  }

  // Framework codec buffers are borrowed and may be read-only. Only the bounded
  // mutable copy below is ours to wipe; decoded rows are returned to the caller.
  Future<(int, ExperimentalIndexReply?)> _command(
    int generation,
    int code, {
    Uint8List? first,
    Uint8List? second,
    Int64List? counts,
    ExperimentalIndexQuery? query,
  }) async {
    Object? reply;
    try {
      reply = await _channel.invokeMethod<Object?>('command', {
        'handle': _handle,
        'code': code,
        'first': first,
        'second': second,
        'kind': 0,
        'counts': counts,
      });
    } catch (_) {
      revoke();
      throw StateError('Disposable index unavailable');
    }
    Uint8List? ownedReply;
    try {
      _fresh(generation);
      if (reply is! Map ||
          reply.length != 2 ||
          !reply.containsKey('status') ||
          !reply.containsKey('bytes')) {
        throw const FormatException('Index command reply');
      }
      final status = reply['status'], bytes = reply['bytes'];
      if (status is! int ||
          status < 0 ||
          status > 7 ||
          (bytes != null && bytes is! Uint8List)) {
        throw const FormatException('Index command status');
      }
      if (code != 9) {
        if (bytes != null) {
          throw const FormatException('Unexpected index bytes');
        }
        _fresh(generation);
        return (status, null);
      }
      if (status != 0) {
        if (bytes != null) {
          throw const FormatException('Unexpected failed index bytes');
        }
        return (status, ExperimentalIndexReply.failure(status));
      }
      if (bytes is! Uint8List ||
          bytes.length > ExperimentalIndexCodec.maximumPacketBytes) {
        throw const FormatException('Index query reply');
      }
      ownedReply = _own(Uint8List.fromList(bytes));
      final decoded = ExperimentalIndexCodec.reply(ownedReply, query!);
      _fresh(generation);
      return (status, decoded);
    } catch (_) {
      revoke();
      rethrow;
    } finally {
      if (ownedReply != null) _release(ownedReply);
    }
  }

  @override
  Future<int> begin(Uint8List cookie, {Uint8List? previousCookie}) => _status(
    3,
    first: () => _cookie(cookie),
    second: previousCookie == null ? null : () => _cookie(previousCookie),
  );

  @override
  Future<int> put(List<ExperimentalIndexEntity> batch) =>
      _status(4, first: () => _own(ExperimentalIndexCodec.batch(batch)));

  @override
  Future<int> flush() => _status(6);

  @override
  Future<int> finish({
    required int documents,
    required int members,
    required int trips,
  }) => _status(
    7,
    counts: () {
      final values = [documents, members, trips];
      if (values.any((n) => n < 0 || n > 1000000)) {
        throw ArgumentError('Index completion counts');
      }
      return Int64List.fromList(values);
    },
  );

  @override
  Future<int> admit(Uint8List cookie) =>
      _status(8, first: () => _cookie(cookie));

  @override
  Future<ExperimentalIndexReply> query(
    Uint8List cookie,
    ExperimentalIndexQuery query,
  ) {
    try {
      _available();
    } catch (error, trace) {
      return Future<ExperimentalIndexReply>.error(error, trace);
    }
    return _operation<ExperimentalIndexReply>((generation) async {
      Uint8List? a, b;
      try {
        a = _cookie(cookie);
        b = _own(ExperimentalIndexCodec.query(query));
        if (b.length > 4096) throw ArgumentError('Index query bounds');
        final result = await _command(
          generation,
          9,
          first: a,
          second: b,
          query: query,
        );
        return result.$2!;
      } finally {
        if (a != null) _release(a);
        if (b != null) _release(b);
      }
    });
  }

  void _markRevoked() {
    if (!_revoked) {
      _revoked = true;
      _ready = false;
      _generation++;
    }
    for (final bytes in _buffers) {
      _wipe(bytes);
    }
  }

  @override
  void revoke() {
    _markRevoked();
    // Observe automatic-cleanup errors without losing the retryable exact owner.
    _ensureClose().ignore();
  }

  @override
  Future<void> close() {
    _markRevoked();
    return _ensureClose();
  }

  Future<void> _ensureClose() {
    if (_closed) return Future.value();
    if (!_nativeStarted && _pending == null) {
      _closed = true;
      return Future.value();
    }
    final existing = _closing;
    if (existing != null) return existing;
    final completion = Completer<void>();
    _closing = completion.future;
    final pending = _pending;
    () async {
      Object? failure;
      StackTrace? trace;
      try {
        // Send stop BEFORE waiting for open/command replies: native cancellation
        // may be precisely what releases those replies. Never replace the handle.
        if (_nativeStarted) {
          final reply = await _channel
              .invokeMethod<Object?>('close', {'handle': _handle})
              .timeout(_cleanupTimeout);
          if (reply != null) throw const FormatException('Index close reply');
        }
      } catch (error, stack) {
        failure = error;
        trace = stack;
      }
      try {
        await pending?.timeout(_cleanupTimeout);
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
      // Timeout is NOT release: keep the exact pending barrier/handle and clear
      // only the attempt latch on failure so explicit retry remains possible.
      if (failure != null) Error.throwWithStackTrace(failure, trace!);
      _closed = true;
      _nativeStarted = false;
    }().then(
      (_) {
        completion.complete();
      },
      onError: (Object error, StackTrace trace) {
        _closing = null;
        completion.completeError(error, trace);
      },
    );
    return completion.future;
  }
}
