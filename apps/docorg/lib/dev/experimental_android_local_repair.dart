// Generated-only read capability; native repair admission remains separate.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_local_repair.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

final class ExperimentalAndroidLocalRepairCleanupRequired implements Exception {
  const ExperimentalAndroidLocalRepairCleanupRequired(this.owner);
  final ExperimentalAndroidLocalRepairSource owner;
  @override
  String toString() => 'Local repair cleanup remains owned';
}

final class _Broker {
  _Broker(this.channel) {
    channel.setMethodCallHandler((call) async {
      final owner = active;
      if (call.method == 'revoked' && owner?._token == call.arguments) {
        owner?._revoke();
      }
    });
  }
  static final _instances = <(String, BinaryMessenger), _Broker>{};
  static _Broker get(MethodChannel channel) => _instances.putIfAbsent((
    channel.name,
    channel.binaryMessenger,
  ), () => _Broker(channel));
  final MethodChannel channel;
  ExperimentalAndroidLocalRepairSource? active;
}

/// Construct before open; caller retains this exact owner on any failure. One
/// source per channel/messenger, no old key/account/path or mutation capability.
final class ExperimentalAndroidLocalRepairSource
    implements ExperimentalCiphertextSource {
  ExperimentalAndroidLocalRepairSource({
    required this.isCurrent,
    MethodChannel channel = const MethodChannel(channelName),
  }) : _broker = _Broker.get(channel),
       _token = _nonce() {
    if (_broker.active != null) {
      throw StateError('Finish previous repair source');
    }
    _broker.active = this;
  }
  static const channelName = 'docsafe.experimental.local_repair';
  final _Broker _broker;
  final String _token;
  final bool Function() isCurrent;
  final _interrupted = Completer<void>();
  Future<void> _tail = Future.value();
  Future<void>? _interrupting, _closing;
  ExperimentalLocalRepairSelection? _selection;
  void Function()? _callback;
  Object? _wipeFailure;
  bool _notifying = false;
  bool _attempted = false,
      _opened = false,
      _revoked = false,
      _closed = false,
      _busy = false,
      _reading = false,
      _unallocated = false;
  bool get isClosed => _closed;
  Map<String, Object> get _args => {'capability': _token};
  static String _nonce() {
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (token == '0' * 32) throw StateError('Repair capability unavailable');
    return token;
  }

  static bool _id(String value) =>
      RegExp(r'^[0-9a-f]{32}$').hasMatch(value) && value != '0' * 32;
  void _fresh({bool opened = true}) {
    if (_closed || _revoked || !isCurrent() || opened && !_opened) {
      throw StateError('Local repair source revoked');
    }
  }

  @override
  void Function()? get onRevoked => _callback;
  @override
  set onRevoked(void Function()? callback) {
    if (_wipeFailure != null && !identical(callback, _callback)) {
      throw StateError('Finish retained repair key cleanup');
    }
    _callback = callback;
    if (_revoked) _revoke();
  }

  void _revoke() {
    _revoked = true;
    if (_notifying) return;
    _notifying = true;
    try {
      _callback?.call();
      _wipeFailure = null;
    } catch (error) {
      _wipeFailure = error;
    } finally {
      _notifying = false;
    }
  }

  ExperimentalLocalRepairSelection get selection {
    _fresh();
    return _selection!;
  }

  Uint8List _bytes(
    dynamic value,
    int maximum, {
    int? exact,
    bool identity = false,
  }) {
    if (value is! Uint8List ||
        value.isEmpty ||
        value.length > maximum ||
        exact != null && value.length != exact ||
        identity && value.every((b) => b == 0)) {
      throw const FormatException('Local repair reply bounds');
    }
    final owned = Uint8List.fromList(value);
    try {
      _fresh(opened: false);
      return owned;
    } catch (_) {
      owned.fillRange(0, owned.length, 0);
      rethrow;
    }
  }

  Future<dynamic> _operation(
    String method,
    Map<String, Object> args, {
    bool opened = true,
  }) {
    _fresh(opened: opened);
    if (_busy) throw StateError('Repair IO already pending');
    _busy = true;
    final result = _tail
        .then((_) async {
          try {
            _fresh(opened: opened);
            final transport = _broker.channel
                .invokeMethod<dynamic>(method, args)
                .catchError((Object error) {
                  // Only the INITIAL missing handler proves no native allocation. A
                  // missing cleanup after a known/uncertain open never releases owner.
                  if (method == 'open' && error is MissingPluginException) {
                    _unallocated = true;
                  }
                  throw error;
                });
            final value = await Future.any<dynamic>([
              transport,
              _interrupted.future.then<dynamic>(
                (_) => throw StateError('Repair IO cancelled'),
              ),
            ]);
            _fresh(opened: opened);
            return value;
          } catch (_) {
            _revoke();
            rethrow;
          }
        })
        .whenComplete(() => _busy = false);
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> open(String enrollment) async {
    _fresh(opened: false);
    if (_attempted || !_id(enrollment)) {
      throw StateError('Invalid repair enrollment');
    }
    _attempted = true;
    try {
      final value = await _operation('open', {
        ..._args,
        'enrollment': enrollment,
      }, opened: false);
      if (value is! Map || value.length != 7 || value['capability'] != _token) {
        throw const FormatException('Invalid local repair selection');
      }
      final record = _bytes(value['record'], 223, exact: 223),
          vault = _bytes(value['vault'], 16, exact: 16, identity: true),
          selected = _bytes(value['enrollment'], 16, exact: 16, identity: true),
          key = _bytes(value['key'], 16, exact: 16, identity: true),
          store = _bytes(value['store'], 16, exact: 16, identity: true),
          head = _bytes(value['head'], 129, exact: 129);
      if (selected.map((b) => b.toRadixString(16).padLeft(2, '0')).join() !=
          enrollment) {
        throw const FormatException('Repair enrollment reply mismatch');
      }
      _selection = ExperimentalLocalRepairSelection(
        record: record,
        vaultId: vault,
        enrollmentId: selected,
        keyId: key,
        storeId: store,
        head: head,
      );
      _fresh(opened: false);
      _opened = true;
    } catch (error) {
      _revoke();
      try {
        await close();
      } catch (_) {
        throw ExperimentalAndroidLocalRepairCleanupRequired(this);
      }
      rethrow;
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    try {
      if (_reading) throw StateError('Finish current repair object');
      return _bytes(await _operation('head', _args), 129, exact: 129);
    } catch (_) {
      _revoke();
      rethrow;
    }
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) {
    if (id.length != 16 || id.every((b) => b == 0)) {
      throw ArgumentError('Repair object identity');
    }
    final object = id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return _read(object);
  }

  Stream<Uint8List> _read(String object) async* {
    _fresh();
    if (_reading) throw StateError('Finish current repair object');
    _reading = true;
    var acquired = false, received = 0;
    try {
      await _operation('openObject', {..._args, 'id': object});
      acquired = true;
      while (true) {
        final value = await _operation('read', _args);
        if (value == null) break;
        final part = _bytes(value, 65536);
        received += part.length;
        if (received > 252 * 1024 * 1024) {
          throw const FormatException('Repair object size bounds');
        }
        _fresh();
        yield part;
        _fresh();
      }
    } catch (_) {
      _revoke();
      rethrow;
    } finally {
      try {
        if (acquired && !_revoked && !_closed) {
          await _operation('closeObject', _args);
        }
      } finally {
        _reading = false;
      }
    }
  }

  Future<void> interrupt() {
    if (_interrupting != null) return _interrupting!;
    final result = Completer<void>();
    _interrupting = result.future;
    _revoke();
    () async {
      try {
        if (_attempted && !_unallocated && !_closed) {
          await _broker.channel.invokeMethod<void>('interrupt', _args);
        }
        if (!_interrupted.isCompleted) _interrupted.complete();
        await _tail;
        if (_wipeFailure != null) {
          throw StateError('Repair key cleanup remains owned');
        }
        result.complete();
      } catch (error, trace) {
        _interrupting = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> close() {
    if (_closing != null) return _closing!;
    final result = Completer<void>();
    _closing = result.future;
    _revoke();
    () async {
      try {
        if (!_closed) {
          await interrupt();
          if (_attempted && !_unallocated) {
            await _broker.channel.invokeMethod<void>('close', _args);
          }
          _closed = true;
        }
        _selection = null;
        _callback = null;
        if (identical(_broker.active, this)) _broker.active = null;
        result.complete();
      } catch (error, trace) {
        _closing = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }
}
