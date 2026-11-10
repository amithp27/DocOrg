// Debug candidate protocol. Not wired into the app or admitted for user backup.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_archive_export.dart';

final class ExperimentalNativeArchiveCleanupRequired implements Exception {
  ExperimentalNativeArchiveCleanupRequired(this.owner, this.cause);
  final ExperimentalAndroidArchiveDestination owner;
  final Object cause;
  @override
  String toString() => 'Native archive cleanup must finish before replacement';
}

/// One destination per channel/binary messenger until joined release. Client
/// capability is reserved BEFORE native create, so malformed/late replies can
/// still be cancelled by their exact request ID. Native must remember/join a
/// pending creation on interrupt, not merely cancel an already-open file.
final class _ArchiveBroker {
  _ArchiveBroker(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked' && call.arguments == owner?._token) {
        owner?._revoke();
      }
    });
  }
  final MethodChannel channel;
  ExperimentalAndroidArchiveDestination? owner;
  static final _instances = <(String, BinaryMessenger), _ArchiveBroker>{};
  static _ArchiveBroker forChannel(MethodChannel channel) =>
      _instances.putIfAbsent((
        channel.name,
        channel.binaryMessenger,
      ), () => _ArchiveBroker(channel));
}

final class ExperimentalAndroidArchiveDestination
    implements ExperimentalArchiveDestination {
  ExperimentalAndroidArchiveDestination._(
    this._broker,
    this._token,
    this._isCurrent,
  );
  static const channelName = 'docsafe.experimental.archive_destination';
  static final _id = RegExp(r'^[0-9a-f]{32}$');
  static bool _validId(String value) =>
      value.length == 32 &&
      _id.hasMatch(value) &&
      value != '00000000000000000000000000000000';
  final _ArchiveBroker _broker;
  final String _token;
  final bool Function() _isCurrent;
  final _creationSettled = Completer<void>();
  final _interrupted = Completer<void>();
  Future<void> _tail = Future.value();
  Future<void>? _interrupting, _aborting, _releasing;
  bool _creationStarted = false,
      _revoked = false,
      _released = false,
      _aborted = false,
      _sealed = false,
      _reading = false,
      _readComplete = false,
      _publicationAttempted = false;
  int _generation = 0;
  String? _archiveId;
  String? get archiveId => _archiveId;
  bool get publicationAttempted => _publicationAttempted;
  bool get isReleased => _released;
  MethodChannel get _channel => _broker.channel;

  static Future<ExperimentalAndroidArchiveDestination> create({
    required String enrollment,
    required Uint8List storeId,
    required bool Function() isCurrent,
    required void Function(ExperimentalAndroidArchiveDestination owner)
    registerOwner,
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    if (!_validId(enrollment) ||
        storeId.length != 16 ||
        storeId.every((b) => b == 0)) {
      throw ArgumentError('Invalid archive enrollment/store');
    }
    final store = Uint8List.fromList(storeId),
        broker = _ArchiveBroker.forChannel(channel);
    if (broker.owner != null) {
      throw StateError('Finish the previous archive destination');
    }
    final random = Random.secure();
    final token = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    if (!_validId(token)) throw StateError('Archive capability unavailable');
    final owner = ExperimentalAndroidArchiveDestination._(
      broker,
      token,
      isCurrent,
    );
    broker.owner = owner;
    Object? failure;
    try {
      registerOwner(owner); // Reentrant cancellation has an exact owner now.
      owner._fresh(requireCreated: false);
      owner._creationStarted = true;
      final reply = await Future.any<Map<String, dynamic>?>([
        channel.invokeMapMethod<String, dynamic>('create', {
          'destination': token,
          'enrollment': enrollment,
          'store': store,
        }),
        owner._interrupted.future.then<Map<String, dynamic>?>(
          (_) => throw StateError('Archive creation cancelled'),
        ),
      ]);
      owner._fresh(requireCreated: false);
      if (reply == null ||
          reply.length != 2 ||
          reply['destination'] != token ||
          reply['archive'] is! String ||
          !_validId(reply['archive'] as String)) {
        throw const FormatException('Invalid native archive reply');
      }
      owner._archiveId = reply['archive'] as String;
    } on MissingPluginException catch (error) {
      owner._creationStarted = false;
      failure = error;
    } catch (error) {
      failure = error;
    } finally {
      owner._creationSettled.complete();
    }
    if (failure != null) {
      try {
        await owner.interrupt();
        await owner.abort();
        await owner.release();
      } catch (cleanup) {
        throw ExperimentalNativeArchiveCleanupRequired(owner, (
          operation: failure,
          cleanup: cleanup,
        ));
      }
      throw failure;
    }
    return owner;
  }

  void _revoke() {
    if (!_revoked) {
      _revoked = true;
      _generation++;
    }
  }

  void _fresh({bool requireCreated = true}) {
    if (_released ||
        _revoked ||
        !_isCurrent() ||
        (requireCreated &&
            (!_creationSettled.isCompleted || _archiveId == null))) {
      throw StateError('Archive destination revoked');
    }
  }

  Future<T> _operation<T>(Future<T> Function() action) {
    _fresh();
    final generation = _generation;
    final result = _tail.then((_) async {
      _fresh();
      if (generation != _generation) {
        throw StateError('Stale archive operation');
      }
      final value = await Future.any<T>([
        action(),
        _interrupted.future.then<T>(
          (_) => throw StateError('Archive operation cancelled'),
        ),
      ]);
      _fresh();
      if (generation != _generation) {
        throw StateError('Late archive acknowledgement');
      }
      return value;
    });
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }

  Map<String, Object> get _args => {'destination': _token};
  @override
  Future<void> append(Uint8List ciphertext) {
    if (ciphertext.isEmpty ||
        ciphertext.length > 65536 ||
        _sealed ||
        _reading) {
      throw StateError('Archive write bounds/state');
    }
    final bytes = Uint8List.fromList(ciphertext);
    return _operation(() {
      if (_sealed || _reading) throw StateError('Archive write state changed');
      return _channel.invokeMethod<void>('append', {..._args, 'bytes': bytes});
    });
  }

  @override
  Future<void> finishWrites() => _operation(() async {
    if (_sealed || _reading) throw StateError('Archive already sealed');
    await _channel.invokeMethod<void>('seal', _args);
    _sealed = true;
  });

  @override
  Stream<Uint8List> openRead() async* {
    _fresh();
    if (!_sealed || _reading || _publicationAttempted) {
      throw StateError('Archive readback state');
    }
    _reading = true;
    _readComplete = false;
    final generation = _generation;
    var total = 0, complete = false;
    try {
      await _operation(() => _channel.invokeMethod<void>('openRead', _args));
      while (true) {
        final bytes = await _operation(
          () => _channel.invokeMethod<Uint8List>('read', _args),
        );
        _fresh();
        if (generation != _generation) {
          throw StateError('Archive readback revoked');
        }
        if (bytes == null) {
          complete = true;
          break;
        }
        if (bytes.isEmpty ||
            bytes.length > 65536 ||
            total + bytes.length > ExperimentalArchiveExport.maxBytes) {
          throw const FormatException('Archive readback bounds');
        }
        total += bytes.length;
        yield Uint8List.fromList(bytes);
        _fresh();
        if (generation != _generation) {
          throw StateError('Queued archive readback revoked');
        }
      }
    } finally {
      // Even failed/cancelled streams join native reader close. Do not silently
      // clear ownership after a failed close; interrupt/abort can retry it.
      if (!_released && _creationStarted) {
        await _channel.invokeMethod<void>('closeRead', _args);
      }
      _reading = false;
      _readComplete = complete && total > 0 && !_revoked && _isCurrent();
    }
  }

  @override
  Future<void> publish() {
    final alreadyAttempted = _publicationAttempted;
    _publicationAttempted = true;
    return _operation(() async {
      if (!_sealed || _reading || !_readComplete || alreadyAttempted) {
        throw StateError('Archive not verified for publication');
      }
      await _channel.invokeMethod<void>('publish', _args);
    });
  }

  @override
  Future<void> interrupt() {
    _revoke();
    return _interrupting ??= _interrupt();
  }

  Future<void> _interrupt() async {
    try {
      // Send BEFORE waiting for create/read/write: native must close late
      // handles and join its queue, otherwise cancellation can deadlock.
      if (_creationStarted && !_released) {
        await _channel.invokeMethod<void>('interrupt', _args);
      }
      // Native success proves its pending creation and all earlier I/O have
      // joined. Their individual replies may arrive late or never arrive.
      if (!_interrupted.isCompleted) _interrupted.complete();
      await _creationSettled.future;
      await _tail;
    } catch (_) {
      _interrupting = null;
      rethrow;
    }
  }

  @override
  Future<void> abort() => _aborting ??= _abort();
  Future<void> _abort() async {
    try {
      if (_publicationAttempted) {
        throw StateError('Archive publication needs reconciliation');
      }
      await interrupt();
      if (!_aborted && !_released && _creationStarted) {
        await _channel.invokeMethod<void>('abort', _args);
      }
      _aborted = true;
    } catch (_) {
      _aborting = null;
      rethrow;
    }
  }

  @override
  Future<void> release() => _releasing ??= _release();
  Future<void> _release() async {
    try {
      if (_released) return;
      await _creationSettled.future;
      await _tail;
      if (_creationStarted && !_publicationAttempted && !_aborted) {
        throw StateError('Abort incomplete archive before release');
      }
      if (_creationStarted) await _channel.invokeMethod<void>('release', _args);
      _released = true;
      _revoke();
      if (identical(_broker.owner, this)) _broker.owner = null;
    } catch (_) {
      _releasing = null;
      rethrow;
    }
  }
}
