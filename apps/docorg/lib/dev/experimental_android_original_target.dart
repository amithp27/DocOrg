// Debug candidate only. Not wired into launchers until native admission.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_core/experimental_original_file_hint.dart';
import 'package:vault_crypto/experimental_user_original_download.dart';

final class _OriginalTargetBroker {
  _OriginalTargetBroker(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked' && call.arguments == owner?._token) {
        owner?._revoke();
      }
    });
  }
  final MethodChannel channel;
  ExperimentalAndroidOriginalTarget? owner;
  static final _instances =
      <(String, BinaryMessenger), _OriginalTargetBroker>{};
  static _OriginalTargetBroker get(MethodChannel channel) =>
      _instances.putIfAbsent((
        channel.name,
        channel.binaryMessenger,
      ), () => _OriginalTargetBroker(channel));
}

/// A request owner exists before native selection. No path/URI, overwrite,
/// deletion, persistent grant or plaintext-cache API is exposed to Dart.
/// Native interrupt/close acknowledgements MUST join pending selection and IO.
/// Failed acknowledgement retains the exact broker slot for cleanup retry.
final class ExperimentalAndroidOriginalTarget
    implements ExperimentalUserOriginalTarget {
  ExperimentalAndroidOriginalTarget._(
    this._broker,
    this._token,
    this._enrollment,
    this._store,
    this._isCurrent,
  );
  static const channelName = 'docsafe.experimental.original_target';
  static const maxBytes = 250 * 1024 * 1024;
  static final _id = RegExp(r'^[0-9a-f]{32}$');
  final _OriginalTargetBroker _broker;
  final String _token, _enrollment;
  final Uint8List _store;
  final bool Function() _isCurrent;
  final _interrupted = Completer<void>();
  final _selectionSettled = Completer<void>();
  Future<void> _tail = Future.value();
  Future<void>? _interrupting, _closing;
  Future<void>? _readSettled;
  bool _requested = false,
      _selected = false,
      _revoked = false,
      _released = false,
      _authorized = false,
      _authorizeAttempted = false,
      _begun = false,
      _sealed = false,
      _reading = false,
      _readAttempted = false;
  int _expected = 0, _written = 0;
  MethodChannel get _channel => _broker.channel;
  bool get isReleased => _released;
  Map<String, Object> get _args => {'destination': _token};
  static bool _validId(String value) =>
      _id.hasMatch(value) && value != '00000000000000000000000000000000';

  static Future<ExperimentalAndroidOriginalTarget?> select({
    required String enrollment,
    required Uint8List storeId,
    required ExperimentalOriginalFileHint hint,
    required bool Function() isCurrent,
    required void Function(ExperimentalAndroidOriginalTarget) registerOwner,
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    if (!_validId(enrollment) ||
        storeId.length != 16 ||
        storeId.every((b) => b == 0)) {
      throw ArgumentError('Original target enrollment/store bounds');
    }
    final broker = _OriginalTargetBroker.get(channel);
    if (broker.owner != null) {
      throw StateError('Original target cleanup required');
    }
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (!_validId(token)) throw StateError('Original target unavailable');
    final owner = ExperimentalAndroidOriginalTarget._(
      broker,
      token,
      enrollment,
      Uint8List.fromList(storeId),
      isCurrent,
    );
    broker.owner = owner;
    try {
      registerOwner(owner);
      owner._fresh(selected: false);
      owner._requested = true;
      final reply = await Future.any<Object?>([
        channel.invokeMethod<Object?>('select', {
          ...owner._args,
          'displayName': hint.displayName,
          'mediaType': hint.mediaType,
        }),
        owner._interrupted.future.then<Object?>(
          (_) => throw StateError('Original selection cancelled'),
        ),
      ]);
      owner._fresh(selected: false);
      if (reply is! bool) {
        throw const FormatException('Original selection reply');
      }
      owner._selected = reply;
      return reply ? owner : null;
    } finally {
      owner._selectionSettled.complete();
      if (!owner._requested) {
        // Registration/scope failed before any native message. There can be no
        // platform allocation to reconcile; do not strand this empty slot.
        owner._revoke();
        owner._released = true;
        owner._store.fillRange(0, owner._store.length, 0);
        if (identical(broker.owner, owner)) broker.owner = null;
      }
      // Caller registered this owner before allocation and must join close on
      // null/error too. Never drop it or retry an uncertain native operation.
    }
  }

  void _revoke() {
    _revoked = true;
  }

  void _fresh({bool selected = true}) {
    if (_released || _revoked || !_isCurrent() || (selected && !_selected)) {
      throw StateError('Original target revoked');
    }
  }

  Future<T> _operation<T>(Future<T> Function() action) {
    _fresh();
    final result = _tail.then((_) async {
      _fresh();
      try {
        final value = await Future.any<T>([
          action(),
          _interrupted.future.then<T>(
            (_) => throw StateError('Original target interrupted'),
          ),
        ]);
        _fresh();
        return value;
      } catch (_) {
        _revoke();
        rethrow;
      }
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _ack(String method, Map<String, Object> args) async {
    if (await _channel.invokeMethod<Object?>(method, args) != true) {
      throw FormatException('Original $method acknowledgement');
    }
  }

  @override
  Future<void> authorize() async => _operation(() async {
    if (_authorizeAttempted || _begun) {
      throw StateError('Original authorization used');
    }
    _authorizeAttempted = true;
    await _ack('authorize', {
      ..._args,
      'enrollment': _enrollment,
      'store': Uint8List.fromList(_store),
    });
    _authorized = true;
  });
  @override
  Future<void> begin(int expectedBytes) async {
    if (expectedBytes < 1 || expectedBytes > maxBytes) {
      throw ArgumentError('Original size bounds');
    }
    return _operation(() async {
      if (!_authorized || _begun) throw StateError('Original begin state');
      _begun = true;
      _expected = expectedBytes;
      await _ack('begin', {..._args, 'length': expectedBytes});
    });
  }

  @override
  Future<void> append(Uint8List plaintext) async {
    if (plaintext.isEmpty || plaintext.length > 65536) {
      throw ArgumentError('Original chunk bounds');
    }
    final bytes = Uint8List.fromList(plaintext);
    try {
      await _operation(() async {
        if (!_begun || _sealed || _written + bytes.length > _expected) {
          throw StateError('Original write state/length');
        }
        // The standard messenger encodes synchronously; native owns its decoded
        // copy until its IO settles, even if interruption wins a late reply.
        await _ack('append', {..._args, 'bytes': bytes});
        _written += bytes.length;
      });
    } finally {
      // The standard messenger encodes synchronously before its future returns.
      // Clear our copy; platform/codec copies are not a physical-erasure claim.
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  @override
  Future<void> finishWrites() async => _operation(() async {
    if (!_begun || _sealed || _written != _expected) {
      throw StateError('Original output incomplete');
    }
    await _ack('seal', _args);
    _sealed = true;
  });
  @override
  Future<void> readback(Future<void> Function(Uint8List) consume) async {
    _fresh();
    if (!_sealed || _readAttempted) throw StateError('Original readback state');
    _readAttempted = true;
    _reading = true;
    final settled = Completer<void>();
    _readSettled = settled.future;
    var total = 0;
    try {
      await _operation(() => _ack('openRead', _args));
      while (true) {
        final raw = await _operation(
          () => _channel.invokeMethod<Object?>('read', _args),
        );
        if (raw == null) {
          if (total != _expected) {
            throw const FormatException('Original short readback');
          }
          break;
        }
        if (raw is! Uint8List ||
            raw.isEmpty ||
            raw.length > 65536 ||
            total + raw.length > _expected) {
          throw const FormatException('Original readback bounds');
        }
        final owned = Uint8List.fromList(raw);
        try {
          await consume(owned);
          _fresh();
          total += owned.length;
        } finally {
          owned.fillRange(0, owned.length, 0);
        }
      }
    } catch (_) {
      _revoke();
      rethrow;
    } finally {
      // Also runs for malformed/late/consumer errors. An uncertain reader close
      // revokes all further IO; close/interrupt must reconcile native ownership.
      try {
        await _ack('closeRead', _args);
      } catch (_) {
        _revoke();
        rethrow;
      } finally {
        _reading = false;
        settled.complete();
      }
    }
  }

  @override
  Future<void> interrupt() {
    _revoke();
    return _interrupting ??= _interrupt();
  }

  Future<void> _interrupt() async {
    try {
      if (_requested && !_released) await _ack('interrupt', _args);
      if (!_interrupted.isCompleted) _interrupted.complete();
      await _selectionSettled.future;
      await _tail;
    } catch (_) {
      _interrupting = null;
      rethrow;
    }
  }

  Future<void> publishShare() async {
    if (!_released ||
        !_sealed ||
        !_readAttempted ||
        !_isCurrent() ||
        _channel.name != 'docsafe.experimental.share_target') {
      throw StateError('Share copy unavailable');
    }
    await _ack('publish', _args);
  }

  @override
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    try {
      if (_released) return;
      await interrupt();
      await _readSettled;
      // Native close joins pending callbacks/IO and detached owners. It never
      // deletes output or repeats a write, including after digest mismatch.
      if (_requested) await _ack('close', _args);
      if (_reading) throw StateError('Original reader still owned');
      _released = true;
      _store.fillRange(0, _store.length, 0);
      if (identical(_broker.owner, this)) _broker.owner = null;
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}
