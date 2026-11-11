// Generated-wallet debug adapter. Native/provider/device admission is separate.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';

typedef ExperimentalRecoveryFileScope = ({String enrollment, Uint8List store});

final class ExperimentalRecoveryFileCleanupRequired implements Exception {
  ExperimentalRecoveryFileCleanupRequired(this.owner);
  final ExperimentalAndroidRecoveryFile owner;
  @override
  String toString() => 'Recovery file cleanup must finish before replacement';
}

final class _RecoveryFileBroker {
  _RecoveryFileBroker(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked' && call.arguments == owner?._token) {
        owner?._revoke();
      }
    });
  }
  final MethodChannel channel;
  ExperimentalAndroidRecoveryFile? owner;
  static final _instances = <(String, BinaryMessenger), _RecoveryFileBroker>{};
  static _RecoveryFileBroker forChannel(MethodChannel channel) =>
      _instances.putIfAbsent((
        channel.name,
        channel.binaryMessenger,
      ), () => _RecoveryFileBroker(channel));
}

/// Reserve before choosing. The chooser never receives a key or enrollment;
/// bind fresh native authentication only when saving AFTER the chooser closes.
/// No path/URI, replacement, deletion or fallback storage API is exposed.
final class ExperimentalAndroidRecoveryFile
    implements ExperimentalKitDestination, ExperimentalKitSource {
  ExperimentalAndroidRecoveryFile._(
    this._broker,
    this._token,
    this._isCurrent,
    this._scope,
    this._readOnly,
  );
  static const channelName = 'docsafe.experimental.recovery_files';
  static const kitBytes = 159;
  static final _id = RegExp(r'^[0-9a-f]{32}$');
  static bool _validId(String value) =>
      value.length == 32 &&
      _id.hasMatch(value) &&
      value.contains(RegExp('[1-9a-f]'));
  final _RecoveryFileBroker _broker;
  final String _token;
  final bool _readOnly;
  final bool Function() _isCurrent;
  final ExperimentalRecoveryFileScope? Function() _scope;
  final _selectionSettled = Completer<void>();
  final _interrupted = Completer<void>();
  Future<void> _tail = Future.value();
  Future<void>? _interrupting, _closing;
  Uint8List? _write, _read, _store;
  String? _enrollment;
  bool _started = false,
      _selected = false,
      _revoked = false,
      _closed = false,
      _writeAttempted = false,
      _saved = false,
      _readAttempted = false;
  bool get isClosed => _closed;
  MethodChannel get _channel => _broker.channel;
  Map<String, Object> get _args => {'destination': _token};

  static Future<ExperimentalAndroidRecoveryFile?> choose({
    required bool Function() isCurrent,
    required ExperimentalRecoveryFileScope? Function() scope,
    MethodChannel channel = const MethodChannel(channelName),
  }) => _choose(
    isCurrent: isCurrent,
    scope: scope,
    channel: channel,
    readOnly: false,
  );

  static Future<ExperimentalAndroidRecoveryFile?> chooseSource({
    required bool Function() isCurrent,
    required ExperimentalRecoveryFileScope? Function() scope,
    MethodChannel channel = const MethodChannel(channelName),
  }) => _choose(
    isCurrent: isCurrent,
    scope: scope,
    channel: channel,
    readOnly: true,
  );

  static Future<ExperimentalAndroidRecoveryFile?> _choose({
    required bool Function() isCurrent,
    required ExperimentalRecoveryFileScope? Function() scope,
    required MethodChannel channel,
    required bool readOnly,
  }) async {
    final broker = _RecoveryFileBroker.forChannel(channel);
    if (broker.owner != null) {
      throw StateError('Finish the previous recovery file');
    }
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (!_validId(token)) throw StateError('Recovery capability unavailable');
    final owner = ExperimentalAndroidRecoveryFile._(
      broker,
      token,
      isCurrent,
      scope,
      readOnly,
    );
    broker.owner = owner;
    Object? failure;
    try {
      owner._fresh(requireSelected: false);
      owner._started = true;
      final reply = await Future.any<Map<String, dynamic>?>([
        channel.invokeMapMethod<String, dynamic>(
          readOnly ? 'chooseKitSource' : 'chooseKitDestination',
          owner._args,
        ),
        owner._interrupted.future.then<Map<String, dynamic>?>(
          (_) => throw StateError('Recovery selection cancelled'),
        ),
      ]);
      owner._fresh(requireSelected: false);
      if (reply == null ||
          reply.length != 2 ||
          reply['destination'] != token ||
          reply['selected'] is! bool) {
        throw const FormatException('Invalid native recovery selection');
      }
      owner._selected = reply['selected'] as bool;
    } on MissingPluginException catch (error) {
      owner._started = false; // No installed handler allocated a native owner.
      failure = error;
    } catch (error) {
      failure = error;
    } finally {
      owner._selectionSettled.complete();
    }
    if (failure != null || !owner._selected) {
      try {
        await owner.close();
      } catch (_) {
        throw ExperimentalRecoveryFileCleanupRequired(owner);
      }
      if (failure != null) throw failure;
      return null;
    }
    return owner;
  }

  /// Joins pending selection/late native acquisition even before choose returns.
  static Future<void> cancelSelection({
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    await _RecoveryFileBroker.forChannel(channel).owner?.close();
  }

  void _revoke() {
    _revoked = true;
    _write?.fillRange(0, _write!.length, 0);
    _read?.fillRange(0, _read!.length, 0);
  }

  void _fresh({bool requireSelected = true}) {
    if (_closed ||
        _revoked ||
        !_isCurrent() ||
        (requireSelected && (!_selectionSettled.isCompleted || !_selected))) {
      throw StateError('Recovery file revoked');
    }
    if (_store != null) {
      final current = _scope();
      if (current == null ||
          current.enrollment != _enrollment ||
          current.store.length != _store!.length) {
        throw StateError('Recovery authentication changed');
      }
      for (var i = 0; i < _store!.length; i++) {
        if (current.store[i] != _store![i]) {
          throw StateError('Recovery store changed');
        }
      }
    }
  }

  Future<void> _operation(Future<void> Function() action) {
    _fresh();
    final result = _tail.then((_) async {
      _fresh();
      await Future.any<void>([
        action(),
        _interrupted.future.then<void>(
          (_) => throw StateError('Recovery operation cancelled'),
        ),
      ]);
      _fresh();
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  @override
  Future<void> save(Uint8List plaintextKit) {
    _fresh();
    if (_readOnly || _writeAttempted || plaintextKit.length != kitBytes) {
      throw StateError('Recovery save bounds/state');
    }
    _bind();
    _writeAttempted = true; // Never retry an uncertain native write.
    final bytes = Uint8List.fromList(plaintextKit);
    _write = bytes;
    try {
      return _operation(() async {
        await _channel.invokeMethod<void>('saveKit', {
          ..._args,
          'enrollment': _enrollment!,
          'store': _store!,
          'bytes': bytes,
        });
        _fresh();
        _saved = true;
      }).whenComplete(() {
        bytes.fillRange(0, bytes.length, 0);
        if (identical(_write, bytes)) _write = null;
      });
    } catch (_) {
      bytes.fillRange(0, bytes.length, 0);
      _write = null;
      rethrow;
    }
  }

  void _bind() {
    final scope = _scope();
    if (scope == null ||
        !_validId(scope.enrollment) ||
        scope.store.length != 16 ||
        scope.store.every((b) => b == 0)) {
      throw StateError('Fresh recovery authentication required');
    }
    _enrollment = scope.enrollment;
    _store = Uint8List.fromList(scope.store);
  }

  @override
  Future<Uint8List> readback() => _readOnce(source: false);
  @override
  Future<Uint8List> read() => _readOnce(source: true);
  Future<Uint8List> _readOnce({required bool source}) async {
    _fresh();
    if (source != _readOnly || (!source && !_saved) || _readAttempted) {
      throw StateError('Recovery input state');
    }
    if (source) _bind();
    _readAttempted = true;
    try {
      await _operation(() async {
        final frame = await _channel.invokeMethod<Uint8List>(
          source ? 'readKit' : 'readKitBack',
          {
            ..._args,
            if (source) 'enrollment': _enrollment!,
            if (source) 'store': _store!,
          },
        );
        if (frame == null || frame.length != kitBytes) {
          throw const FormatException('Recovery readback bounds');
        }
        // MethodCodec buffers may be read-only. Own/clear a copy; never alter
        // framework memory. Late replies are cleared even if cancellation won.
        final copy = Uint8List.fromList(frame);
        try {
          _fresh();
          _read = copy;
        } catch (_) {
          copy.fillRange(0, copy.length, 0);
          rethrow;
        }
      });
      _fresh();
      final bytes = _read ?? (throw StateError('Recovery readback revoked'));
      _read = null; // Transfer exactly one owned mutable copy to trusted core.
      return bytes;
    } catch (_) {
      _read?.fillRange(0, _read!.length, 0);
      _read = null;
      rethrow;
    }
  }

  @override
  Future<void> interrupt() {
    _revoke(); // Synchronous secret clearing precedes any cancellation wait.
    return _interrupting ??= _interrupt();
  }

  Future<void> _interrupt() async {
    try {
      if (_started && !_closed) {
        await _channel.invokeMethod<void>('interrupt', _args);
      }
      // Only a native joined acknowledgment can settle lost individual replies.
      if (!_interrupted.isCompleted) _interrupted.complete();
      await _selectionSettled.future;
      await _tail;
    } catch (_) {
      _interrupting = null;
      rethrow;
    }
  }

  @override
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    try {
      if (_closed) return;
      await interrupt();
      if (_started) await _channel.invokeMethod<void>('close', _args);
      _closed = true;
      _store?.fillRange(0, _store!.length, 0);
      if (identical(_broker.owner, this)) _broker.owner = null;
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}
