// Generated-only standalone recovery inputs; native/UI admission is separate.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_archive_export.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_restore_archive_input.dart';

final class ExperimentalAndroidRestoreCleanupRequired implements Exception {
  ExperimentalAndroidRestoreCleanupRequired(this.owner);
  final ExperimentalAndroidRestoreOwner owner;
  @override
  String toString() => 'Restore input cleanup must finish before replacement';
}

final class _Broker {
  _Broker(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked') {
        final pair = active;
        for (final owner in [pair?._key, pair?._archive]) {
          if (owner != null && call.arguments == owner._token) owner._revoke();
        }
      }
    });
  }
  final MethodChannel channel;
  ExperimentalAndroidRestoreFiles? active;
  static final _instances = <(String, BinaryMessenger), _Broker>{};
  static _Broker get(MethodChannel channel) => _instances.putIfAbsent((
    channel.name,
    channel.binaryMessenger,
  ), () => _Broker(channel));
}

/// Reserves one key/archive pair per channel+messenger. Both choices precede
/// native binding/key read. Binding is a foreground epoch, NOT OS authentication.
/// No old wallet key/account, paths, URI, timestamp or secret method arguments.
final class ExperimentalAndroidRestoreFiles {
  ExperimentalAndroidRestoreFiles({
    required this.isCurrent,
    this.keyOnly = false,
    this.archiveOnly = false,
    MethodChannel channel = const MethodChannel(channelName),
  }) : _broker = _Broker.get(channel) {
    if (keyOnly && archiveOnly) {
      throw ArgumentError('Choose one restore input mode');
    }
  }
  static const channelName = 'docsafe.experimental.restore_files';
  final _Broker _broker;
  final bool Function() isCurrent;

  /// Local repair selects a saved key without choosing an external archive.
  /// Native binding still verifies actual selection/foreground, not old-root auth.
  final bool keyOnly;
  final bool archiveOnly;
  ExperimentalAndroidRestoreKey? _key;
  ExperimentalAndroidRestoreArchive? _archive;
  Future<void>? _binding;
  bool _disposed = false;
  void _reserve() {
    if (_disposed || !isCurrent()) {
      throw StateError('Restore selection revoked');
    }
    final active = _broker.active;
    if (active != null && !identical(active, this)) {
      throw StateError('Finish previous restore inputs');
    }
    _broker.active = this;
  }

  void _release() {
    if ((_key == null || _key!._closed) &&
        (_archive == null || _archive!._closed) &&
        identical(_broker.active, this)) {
      _broker.active = null;
    }
  }

  Future<ExperimentalAndroidRestoreKey?> chooseKey() async {
    if (archiveOnly || _key != null) {
      throw StateError('Restore key selection unavailable');
    }
    final owner = _key = ExperimentalAndroidRestoreKey._(this);
    return await owner._select('chooseKey') ? owner : null;
  }

  Future<ExperimentalAndroidRestoreArchive?> chooseArchive() async {
    if (keyOnly || _archive != null || (!archiveOnly && _key == null)) {
      throw StateError('Select restore key first');
    }
    _key?._fresh();
    final owner = _archive = ExperimentalAndroidRestoreArchive._(this);
    return await owner._select('chooseArchive') ? owner : null;
  }

  Future<void> _bind() {
    if (_binding != null) return _binding!;
    final result = Completer<void>();
    _binding = result.future;
    () async {
      try {
        if (archiveOnly) {
          final archive = _archive;
          if (archive == null) throw StateError('Choose a backup file first');
          archive._fresh();
          final reply = await _broker.channel.invokeMapMethod<String, dynamic>(
            'bindArchive',
            {'archive': archive._token},
          );
          archive._fresh();
          if (reply == null ||
              reply.length != 1 ||
              reply['archive'] != archive._token) {
            throw const FormatException('Invalid backup file binding');
          }
          result.complete();
          return;
        }
        final key = _key, archive = _archive;
        if (key == null || !keyOnly && archive == null) {
          throw StateError('Select both recovery files');
        }
        key._fresh();
        if (!keyOnly) archive!._fresh();
        final reply = await _broker.channel.invokeMapMethod<String, dynamic>(
          keyOnly ? 'bindKey' : 'bindInputs',
          {'key': key._token, if (!keyOnly) 'archive': archive!._token},
        );
        key._fresh();
        if (!keyOnly) archive!._fresh();
        if (reply == null ||
            reply.length != (keyOnly ? 1 : 2) ||
            reply['key'] != key._token ||
            !keyOnly && reply['archive'] != archive!._token) {
          throw const FormatException('Invalid restore input binding');
        }
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> cancelKeySelection() => _key?.close() ?? Future.value();
  Future<void> cancelArchiveSelection() => _archive?.close() ?? Future.value();
  Future<void> close() async {
    _disposed = true;
    await Future.wait([cancelKeySelection(), cancelArchiveSelection()]);
    _release();
  }
}

abstract class ExperimentalAndroidRestoreOwner {
  ExperimentalAndroidRestoreOwner._(this._pair) : _token = _nonce() {
    _pair._reserve();
  }
  final ExperimentalAndroidRestoreFiles _pair;
  final String _token;
  final _settled = Completer<void>(), _interrupted = Completer<void>();
  Future<void> _tail = Future.value();
  Future<void>? _interrupting, _closing;
  bool _attempted = false,
      _selected = false,
      _revoked = false,
      _closed = false,
      _busy = false;
  Uint8List? _ownedKey;
  bool get isClosed => _closed;
  MethodChannel get _channel => _pair._broker.channel;
  Map<String, Object> get _args => {'capability': _token};
  static String _nonce() {
    final random = Random.secure();
    final value = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (value == '00000000000000000000000000000000') {
      throw StateError('Restore capability unavailable');
    }
    return value;
  }

  void _fresh({bool selected = true}) {
    if (_revoked ||
        _closed ||
        _pair._disposed ||
        !_pair.isCurrent() ||
        (selected && !_selected)) {
      throw StateError('Restore input revoked');
    }
  }

  void _revoke() {
    _revoked = true;
    _ownedKey?.fillRange(0, _ownedKey!.length, 0);
  }

  Future<T> _race<T>(Future<T> task) => Future.any<T>([
    task,
    _interrupted.future.then<T>(
      (_) => throw StateError('Restore input cancelled'),
    ),
  ]);
  Future<bool> _select(String method) async {
    try {
      _fresh(selected: false);
      _attempted = true;
      Map<String, dynamic>? reply;
      try {
        reply = await _race(
          _channel.invokeMapMethod<String, dynamic>(method, _args),
        );
      } on MissingPluginException {
        // Only this INITIAL missing handler proves no capability allocation.
        _attempted = false;
        _closed = true;
        _revoke();
        if (!_settled.isCompleted) _settled.complete();
        if (!_interrupted.isCompleted) _interrupted.complete();
        _pair._release();
        rethrow;
      }
      _fresh(selected: false);
      if (reply == null ||
          reply.length != 2 ||
          reply['capability'] != _token ||
          reply['selected'] is! bool) {
        throw const FormatException('Invalid restore selection');
      }
      _selected = reply['selected'] as bool;
      if (!_settled.isCompleted) _settled.complete();
      if (!_selected) await close();
      return _selected;
    } catch (error) {
      if (!_settled.isCompleted) _settled.complete();
      try {
        await close();
      } catch (_) {
        throw ExperimentalAndroidRestoreCleanupRequired(this);
      }
      rethrow;
    }
  }

  Future<T> _operation<T>(Future<T> Function() action) {
    _fresh();
    if (_busy) throw StateError('Restore input IO already pending');
    _busy = true;
    final result = _tail
        .then((_) async {
          try {
            _fresh();
            final value = await _race(action());
            _fresh();
            return value;
          } catch (_) {
            _ownedKey?.fillRange(0, _ownedKey!.length, 0);
            rethrow;
          }
        })
        .whenComplete(() => _busy = false);
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Uint8List _copy(dynamic value, {int? exact}) {
    if (value is! Uint8List ||
        value.isEmpty ||
        value.length > ExperimentalBackupArchive.maxInputChunk ||
        exact != null && value.length != exact) {
      throw const FormatException('Restore reply bounds');
    }
    final owned = Uint8List.fromList(value);
    try {
      _fresh();
      return owned;
    } catch (_) {
      owned.fillRange(0, owned.length, 0);
      rethrow;
    }
  }

  Future<void> interrupt() {
    _revoke();
    if (_interrupting != null) return _interrupting!;
    final result = Completer<void>();
    _interrupting = result.future;
    () async {
      try {
        if (_attempted && !_closed) {
          await _channel.invokeMethod<void>('interrupt', _args);
        }
        if (!_interrupted.isCompleted) _interrupted.complete();
        if (!_settled.isCompleted) {
          _settled.complete(); // Native joined all earlier selection/IO.
        }
        await _tail;
        result.complete();
      } catch (error, trace) {
        _interrupting = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> close() {
    _revoke();
    if (_closing != null) return _closing!;
    final result = Completer<void>();
    _closing = result.future;
    () async {
      try {
        if (!_closed) {
          await interrupt();
          if (_attempted) await _channel.invokeMethod<void>('close', _args);
          _closed = true;
        }
        _ownedKey = null;
        _pair._release();
        result.complete();
      } catch (error, trace) {
        _closing = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }
}

final class ExperimentalAndroidRestoreKey
    extends ExperimentalAndroidRestoreOwner
    implements ExperimentalKitSource {
  ExperimentalAndroidRestoreKey._(super.pair) : super._();
  bool _read = false;
  @override
  Future<Uint8List> read() {
    if (_read) throw StateError('Restore key already read');
    _read = true;
    return _operation(() async {
      await _race(_pair._bind());
      _fresh();
      // Transform still executes after a lost/late reply. Copy a framework-owned
      // readonly frame, then check freshness and wipe our copy on rejection.
      final received = _channel.invokeMethod<Uint8List>('readKey', _args).then((
        value,
      ) {
        final owned = _copy(
          value,
          exact: ExperimentalRecoveryKitCodec.encodedBytes,
        );
        _ownedKey = owned;
        return owned;
      });
      return _race(received);
    });
  }
}

final class ExperimentalAndroidRestoreArchive
    extends ExperimentalAndroidRestoreOwner
    implements ExperimentalRestoreArchiveSource {
  ExperimentalAndroidRestoreArchive._(super.pair) : super._();
  bool _reading = false;
  @override
  Stream<Uint8List> read() {
    _fresh();
    if (_reading) throw StateError('Restore archive already read');
    _reading = true;
    return _read();
  }

  Stream<Uint8List> _read() async* {
    var complete = false, total = 0;
    try {
      final length = await _operation(() async {
        await _race(_pair._bind());
        _fresh();
        final value = await _channel.invokeMethod<dynamic>(
          'openArchive',
          _args,
        );
        _fresh();
        if (value is! int ||
            value < ExperimentalBackupArchive.headerBytes ||
            value >
                ExperimentalArchiveExport.maxBytes +
                    (_pair.archiveOnly
                        ? ExperimentalPasswordBackupHeader.maxEncodedBytes
                        : 0)) {
          throw const FormatException('Restore archive length bounds');
        }
        return value;
      });
      while (true) {
        final chunk = await _operation(() async {
          final received = _channel
              .invokeMethod<Uint8List>('readArchive', _args)
              .then((value) {
                if (value == null) {
                  _fresh();
                  return null;
                }
                return _copy(value);
              });
          return _race(received);
        });
        if (chunk == null) {
          if (total != length) {
            throw const FormatException('Truncated restore archive');
          }
          complete = true;
          break;
        }
        if (total + chunk.length > length) {
          throw const FormatException('Trailing restore archive');
        }
        total += chunk.length;
        _fresh();
        yield chunk;
        _fresh();
      }
    } finally {
      if (!complete) await interrupt();
    }
  }
}
