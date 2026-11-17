// Generated-wallet candidate. Native admission/UI orchestration remain separate.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_archive_export.dart';
import 'package:vault_crypto/experimental_archive_handoff.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_user_backup.dart'
    show ExperimentalBackupDestinationInfo;

enum _Role { source, target }

final class ExperimentalAndroidHandoffCleanupRequired implements Exception {
  ExperimentalAndroidHandoffCleanupRequired(this.owner);
  final ExperimentalAndroidHandoffOwner owner;
  @override
  String toString() =>
      'Encrypted handoff cleanup must finish before replacement';
}

final class _Broker {
  _Broker(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked') {
        for (final owner in owners.values.toList()) {
          if (call.arguments == owner._token) owner._revoked = true;
        }
      }
    });
  }
  final MethodChannel channel;
  final owners = <_Role, ExperimentalAndroidHandoffOwner>{};
  static final _instances = <(String, BinaryMessenger), _Broker>{};
  static _Broker get(MethodChannel channel) => _instances.putIfAbsent((
    channel.name,
    channel.binaryMessenger,
  ), () => _Broker(channel));
}

/// One source AND one target can coexist. Owner reservation precedes native IO;
/// no URI/path/root/secret arguments, automatic write retry or storage fallback.
abstract class ExperimentalAndroidHandoffOwner {
  ExperimentalAndroidHandoffOwner._(this._broker, this._role, this._isCurrent)
    : _token = _nonce() {
    if (_broker.owners.containsKey(_role)) {
      throw StateError('Finish previous handoff owner');
    }
    _broker.owners[_role] = this;
  }
  static const channelName = 'docsafe.experimental.archive_handoff';
  static final _id = RegExp(r'^[0-9a-f]{32}$');
  static bool _validId(String value) =>
      value.length == 32 &&
      _id.hasMatch(value) &&
      value != '00000000000000000000000000000000';
  static String _nonce() {
    final random = Random.secure();
    final value = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (!_validId(value)) throw StateError('Handoff capability unavailable');
    return value;
  }

  static Uint8List _store(String enrollment, Uint8List store) {
    if (!_validId(enrollment) ||
        store.length != 16 ||
        store.every((b) => b == 0)) {
      throw ArgumentError('Handoff enrollment/store bounds');
    }
    return Uint8List.fromList(store);
  }

  final _Broker _broker;
  final _Role _role;
  final String _token;
  final bool Function() _isCurrent;
  final _settled = Completer<void>(), _interrupted = Completer<void>();
  Future<void> _tail = Future.value();
  Future<void>? _interrupting, _closing;
  bool _started = false, _revoked = false, _closed = false, _busy = false;
  bool get isClosed => _closed;
  MethodChannel get _channel => _broker.channel;
  Map<String, Object> get _args => {'capability': _token};
  void _fresh({bool allocated = true}) {
    if (_revoked ||
        _closed ||
        !_isCurrent() ||
        (allocated && !_settled.isCompleted)) {
      throw StateError('Encrypted handoff owner revoked');
    }
  }

  void _free() {
    _fresh();
    if (_busy) throw StateError('Handoff IO is already pending');
  }

  Future<T> _race<T>(Future<T> operation) => Future.any<T>([
    operation,
    _interrupted.future.then<T>(
      (_) => throw StateError('Handoff IO cancelled'),
    ),
  ]);
  Future<T> _operation<T>(Future<T> Function() operation) {
    _free();
    _busy = true;
    final result = _tail
        .then((_) async {
          _fresh();
          final value = await _race(operation());
          _fresh();
          return value;
        })
        .whenComplete(() => _busy = false);
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Future<void> _failedCreation(Object error) async {
    try {
      await close();
    } catch (_) {
      throw ExperimentalAndroidHandoffCleanupRequired(this);
    }
    throw error;
  }

  Future<void> interrupt() {
    _revoked = true;
    return _interrupting ??= _interrupt();
  }

  Future<void> _interrupt() async {
    try {
      // Successful native acknowledgment joins creation and all earlier IO;
      // individual replies may be late or lost. Send before joining either.
      if (_started && !_closed) {
        await _channel.invokeMethod<void>('interrupt', _args);
      }
      if (!_interrupted.isCompleted) _interrupted.complete();
      await _settled.future;
      await _tail;
    } catch (_) {
      _interrupting = null;
      rethrow;
    }
  }

  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    try {
      if (_closed) return;
      await interrupt();
      if (_started) await _channel.invokeMethod<void>('close', _args);
      _closed = true;
      if (identical(_broker.owners[_role], this)) _broker.owners.remove(_role);
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}

final class ExperimentalAndroidPublishedArchiveSource
    extends ExperimentalAndroidHandoffOwner
    implements ExperimentalPublishedArchiveSource {
  ExperimentalAndroidPublishedArchiveSource._(
    super.broker,
    super.role,
    super.isCurrent,
    this._length,
  ) : super._();
  final int _length;
  bool _reading = false;
  static Future<ExperimentalAndroidPublishedArchiveSource> create({
    required String enrollment,
    required Uint8List storeId,
    required String archiveId,
    required int length,
    required bool Function() isCurrent,
    required void Function(ExperimentalAndroidPublishedArchiveSource)
    registerOwner,
    MethodChannel channel = const MethodChannel(
      ExperimentalAndroidHandoffOwner.channelName,
    ),
  }) async {
    final store = ExperimentalAndroidHandoffOwner._store(enrollment, storeId);
    if (!ExperimentalAndroidHandoffOwner._validId(archiveId) ||
        length < 1 ||
        length > ExperimentalArchiveExport.maxBytes) {
      throw ArgumentError('Published archive bounds');
    }
    final owner = ExperimentalAndroidPublishedArchiveSource._(
      _Broker.get(channel),
      _Role.source,
      isCurrent,
      length,
    );
    Object? failure;
    try {
      registerOwner(owner);
      owner._fresh(allocated: false);
      owner._started = true;
      final reply = await owner._race(
        channel.invokeMapMethod<String, dynamic>('createSource', {
          ...owner._args,
          'enrollment': enrollment,
          'store': store,
          'archive': archiveId,
          'length': length,
        }),
      );
      owner._fresh(allocated: false);
      if (reply == null ||
          reply.length != 1 ||
          reply['capability'] != owner._token) {
        throw const FormatException('Invalid native archive source reply');
      }
    } on MissingPluginException catch (error) {
      owner._started = false;
      failure = error;
    } catch (error) {
      failure = error;
    } finally {
      owner._settled.complete();
    }
    if (failure != null) await owner._failedCreation(failure);
    return owner;
  }

  @override
  Stream<Uint8List> read() async* {
    _fresh();
    if (_reading) throw StateError('Published archive read already used');
    _reading = true;
    var total = 0, complete = false;
    try {
      while (true) {
        final frame = await _operation(
          () => _channel.invokeMethod<Uint8List>('read', _args),
        );
        _fresh();
        if (frame == null) {
          if (total != _length) {
            throw const FormatException('Published archive EOF mismatch');
          }
          complete = true;
          break;
        }
        if (frame.isEmpty ||
            frame.length > 65536 ||
            total + frame.length > _length) {
          throw const FormatException('Published archive chunk bounds');
        }
        total += frame.length;
        yield Uint8List.fromList(frame);
        _fresh();
      }
    } finally {
      if (!complete) await interrupt();
    }
  }
}

final class ExperimentalAndroidArchiveTarget
    extends ExperimentalAndroidHandoffOwner
    implements ExperimentalEncryptedArchiveTarget {
  ExperimentalAndroidArchiveTarget._(super.broker, super.role, super.isCurrent)
    : super._();
  bool _passwordFile = false;
  ExperimentalBackupDestinationInfo? _destinationInfo;
  ExperimentalBackupDestinationInfo? get destinationInfo => _destinationInfo;
  bool _selected = false,
      _bindingAttempted = false,
      _bound = false,
      _beginAttempted = false,
      _begun = false,
      _writeFailed = false,
      _sealAttempted = false,
      _sealed = false,
      _readStarted = false;
  static Future<ExperimentalAndroidArchiveTarget?> choose({
    required bool Function() isCurrent,
    bool passwordFile = false,
    MethodChannel channel = const MethodChannel(
      ExperimentalAndroidHandoffOwner.channelName,
    ),
  }) async {
    final owner = ExperimentalAndroidArchiveTarget._(
      _Broker.get(channel),
      _Role.target,
      isCurrent,
    );
    owner._passwordFile = passwordFile;
    Object? failure;
    try {
      owner._fresh(allocated: false);
      owner._started = true;
      final reply = await owner._race(
        channel.invokeMapMethod<String, dynamic>('chooseTarget', owner._args),
      );
      owner._fresh(allocated: false);
      if (reply == null ||
          reply.length != 2 ||
          reply['capability'] != owner._token ||
          reply['selected'] is! bool) {
        throw const FormatException('Invalid native backup selection');
      }
      owner._selected = reply['selected'] as bool;
    } on MissingPluginException catch (error) {
      owner._started = false;
      failure = error;
    } catch (error) {
      failure = error;
    } finally {
      owner._settled.complete();
    }
    if (failure != null) await owner._failedCreation(failure);
    if (!owner._selected) {
      try {
        await owner.close();
      } catch (_) {
        throw ExperimentalAndroidHandoffCleanupRequired(owner);
      }
      return null;
    }
    return owner;
  }

  static Future<void> cancelSelection({
    MethodChannel channel = const MethodChannel(
      ExperimentalAndroidHandoffOwner.channelName,
    ),
  }) async {
    await _Broker.get(channel).owners[_Role.target]?.close();
  }

  /// Call immediately after fresh unlock, BEFORE long private export. No file
  /// content IO yet; native captures actual generation/presence and optionally
  /// queries display-only location metadata on its joined IO queue. Never rebind/retry.
  Future<void> authorize({
    required String enrollment,
    required Uint8List storeId,
  }) {
    _free();
    if (!_selected || _bindingAttempted) {
      throw StateError('Backup target binding state');
    }
    final store = ExperimentalAndroidHandoffOwner._store(enrollment, storeId);
    _bindingAttempted = true;
    return _operation(() async {
      await _channel.invokeMethod<void>('bindTarget', {
        ..._args,
        'enrollment': enrollment,
        'store': store,
      });
      _fresh();
      _bound = true;
      if (_passwordFile) {
        final reply = await _channel.invokeMapMethod<String, dynamic>(
          'describeTarget',
          _args,
        );
        _fresh();
        if (reply == null ||
            reply.length != 3 ||
            !reply.keys.toSet().containsAll({
              'provider',
              'identifier',
              'name',
            }) ||
            reply['provider'] is! String ||
            reply['identifier'] is! String ||
            (reply['name'] != null && reply['name'] is! String)) {
          throw const FormatException('Invalid backup location metadata');
        }
        _destinationInfo = ExperimentalBackupDestinationInfo(
          provider: reply['provider'] as String,
          identifier: reply['identifier'] as String,
          name: reply['name'] as String?,
        );
      }
    });
  }

  @override
  Future<void> append(Uint8List ciphertext) {
    _free();
    if (!_bound ||
        _writeFailed ||
        _sealAttempted ||
        ciphertext.isEmpty ||
        ciphertext.length > 65536) {
      throw StateError('Encrypted backup write bounds/state');
    }
    final bytes = Uint8List.fromList(ciphertext);
    return _operation(() async {
      try {
        if (!_begun) {
          if (_beginAttempted) throw StateError('Uncertain backup begin');
          _beginAttempted = true;
          await _channel.invokeMethod<void>('beginWrite', _args);
          _fresh();
          _begun = true;
        }
        await _channel.invokeMethod<void>('append', {..._args, 'bytes': bytes});
      } catch (_) {
        _writeFailed = true;
        rethrow;
      }
    });
  }

  @override
  Future<void> finishWrites() {
    _free();
    if (!_begun || _writeFailed || _sealAttempted) {
      throw StateError('Encrypted backup seal state');
    }
    _sealAttempted = true;
    return _operation(() async {
      await _channel.invokeMethod<void>('seal', _args);
      _fresh();
      _sealed = true;
    });
  }

  @override
  Stream<Uint8List> readback() async* {
    _free();
    if (!_sealed || _readStarted) throw StateError('Backup readback state');
    _readStarted = true;
    var total = 0;
    try {
      await _operation(() => _channel.invokeMethod<void>('openRead', _args));
      while (true) {
        final frame = await _operation(
          () => _channel.invokeMethod<Uint8List>('read', _args),
        );
        _fresh();
        if (frame == null) break;
        if (frame.isEmpty ||
            frame.length > 65536 ||
            total + frame.length >
                ExperimentalArchiveExport.maxBytes +
                    (_passwordFile
                        ? ExperimentalPasswordBackupHeader.maxEncodedBytes
                        : 0)) {
          throw const FormatException('External backup chunk bounds');
        }
        total += frame.length;
        yield Uint8List.fromList(frame);
        _fresh();
      }
    } finally {
      if (_started && !_closed) {
        await _channel.invokeMethod<void>('closeRead', _args);
      }
    }
  }
}
