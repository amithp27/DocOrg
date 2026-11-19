// Debug-only bounded channel adapter for newly generated synthetic fixtures.
import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';

final class ExperimentalAndroidCiphertextStore
    implements ExperimentalPagedMigrationStore, ExperimentalAppendLeaseStore {
  ExperimentalAndroidCiphertextStore._(
    this._channel,
    this.fixtureId,
    this._token,
  ) : _dispatcher = _CiphertextDispatcher.forChannel(_channel) {
    _dispatcher.register(this);
  }
  final _CiphertextDispatcher _dispatcher;
  _MigrationPair? _pair;
  bool _pairOpening = false;
  ExperimentalAndroidMigrationAllocation? _allocation;

  void _receiveRevocation() {
    if (_revoked || _released) return;
    _revoke();
    onRevoked?.call();
  }

  /// One secondary fresh namespace; ordinary second-open remains unavailable.
  /// Bound allocation accepts only a root bridge's existing fresh reservation.
  Future<ExperimentalAndroidCiphertextStore> openMigrationTarget({
    String? enrollment,
    Uint8List? storeId,
  }) async {
    _check();
    if (_pair != null ||
        _pairOpening ||
        _streaming ||
        _readClosePending ||
        _enumerationClosePending ||
        _targetPending) {
      throw StateError('Migration pair unavailable');
    }
    if ((enrollment == null) != (storeId == null) ||
        enrollment != null && !RegExp(r'^[0-9a-f]{32}$').hasMatch(enrollment)) {
      throw ArgumentError('Invalid migration reservation');
    }
    final expected = storeId == null ? null : _id(storeId);
    if (_allocation == null) {
      _pairOpening = true;
      final reply = await _call<Map<dynamic, dynamic>>('openMigrationPair', {
        'enrollment': ?enrollment,
        if (storeId != null) 'store': Uint8List.fromList(storeId),
      });
      final fixture = reply?['fixture'],
          token = reply?['token'],
          pair = reply?['pair'];
      if (fixture is! String ||
          token is! String ||
          pair is! String ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(fixture) ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(token) ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(pair) ||
          token == _token ||
          fixture == fixtureId ||
          expected != null && fixture != expected) {
        throw const FormatException('Invalid migration pair reply');
      }
      final target = ExperimentalAndroidCiphertextStore._(
        _channel,
        fixture,
        token,
      );
      final context = _MigrationPair(pair, this, target);
      _pair = target._pair = context;
      _pairOpening = false;
      return target;
    }
    _pairOpening = true;
    final attempt = _allocation!;
    attempt._started = true;
    try {
      final result = Completer<Map<dynamic, dynamic>?>(),
          generation = _generation;
      _dispatcher.enqueue(() async {
        try {
          _check();
          if (attempt._closed || generation != _generation) {
            throw StateError('Allocation revoked');
          }
          attempt._sent = true;
          final transport = _channel.invokeMethod<Map<dynamic, dynamic>>(
            'openMigrationPair',
            {
              'token': _token,
              'attempt': attempt.nonce,
              'enrollment': ?enrollment,
              if (storeId != null) 'store': Uint8List.fromList(storeId),
            },
          );
          // A cleanup-only ACK is an ordered native proof that this exact open
          // finished. It retires ONLY this local wait, never a replacement call.
          final reply = await Future.any<Map<dynamic, dynamic>?>([
            transport,
            attempt._joined.future.then<Map<dynamic, dynamic>?>(
              (_) => throw StateError('Allocation joined'),
            ),
          ]);
          _check();
          if (attempt._closed ||
              generation != _generation ||
              !identical(_allocation, attempt)) {
            throw StateError('Allocation revoked');
          }
          result.complete(reply);
        } catch (e, s) {
          result.completeError(e, s);
        }
      });
      final reply = await result.future;
      if (attempt._closed || !identical(_allocation, attempt)) {
        throw StateError('Allocation joined');
      }
      final fixture = reply?['fixture'],
          token = reply?['token'],
          pair = reply?['pair'];
      if (fixture is! String ||
          token is! String ||
          pair is! String ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(fixture) ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(token) ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(pair) ||
          token == _token ||
          fixture == fixtureId ||
          expected != null && fixture != expected) {
        throw const FormatException('Invalid migration pair reply');
      }
      final target = ExperimentalAndroidCiphertextStore._(
        _channel,
        fixture,
        token,
      );
      attempt._target = target;
      final context = _MigrationPair(pair, this, target);
      _pair = target._pair = context;
      _pairOpening = false;
      return target;
    } finally {
      attempt._settled.complete();
    }
  }

  /// Preallocate one exact adoption attempt without IO. Legacy callers remain
  /// on their original pair protocol; only this explicit owner uses nonce cleanup.
  ExperimentalAndroidMigrationAllocation preallocateMigrationAllocation() {
    _check();
    if (_allocation != null || _pair != null || _pairOpening) {
      throw StateError('Allocation owner retained');
    }
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    if (bytes.every((b) => b == 0)) bytes[0] = 1;
    return _allocation = ExperimentalAndroidMigrationAllocation._(
      this,
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    );
  }

  Future<void> _finishMigrationAllocation(
    ExperimentalAndroidMigrationAllocation attempt,
  ) async {
    if (attempt._closed) return;
    if (!identical(_allocation, attempt)) {
      throw StateError('Foreign allocation cleanup');
    }
    if (attempt._sent) {
      final reply = await _channel
          .invokeMethod<Object?>('finishMigrationAllocation', {
            'token': _token,
            'attempt': attempt.nonce,
          })
          .timeout(const Duration(seconds: 6));
      if (reply != null) throw const FormatException('Allocation cleanup ACK');
    }
    attempt._closed = true;
    if (!attempt._started) attempt._settled.complete();
    attempt._joined.complete(); // Retire a lost open codec wait ONLY after ACK.
    await attempt._settled.future;
    final target = attempt._target;
    if (target != null) {
      target._pair = null;
      target._releaseLocally();
    }
    _generation++;
    _sourcePending = false;
    _source = null;
    _pairOpening = false;
    _pair = null;
    if (identical(_allocation, attempt)) _allocation = null;
  }

  _AndroidAppendLease? _appendLease;
  @override
  ExperimentalAppendLease get appendLease {
    _ordinary();
    final existing = _appendLease;
    if (existing != null && existing.generation == _generation) return existing;
    return _appendLease = _AndroidAppendLease(
      this,
      _token,
      _generation,
      _pair?.source,
      _pair?.source._generation,
    );
  }

  @override
  Future<void> requireAppendLease(
    ExperimentalAppendLease exactLease,
    Uint8List expectedHead,
  ) async {
    final lease = appendLease as _AndroidAppendLease;
    if (!identical(lease, exactLease) || expectedHead.length != 129) {
      throw StateError('Foreign append lease/head bounds');
    }
    final expected = Uint8List.fromList(expectedHead);
    try {
      lease.checkCurrent();
      // Request actual token-scoped native ownership/head admission. This local
      // opening generation is checked on both sides of the await; native delivery
      // must also revalidate root/session ownership (separate native route gate).
      final actual = await readHead();
      lease.checkCurrent();
      if (actual == null || actual.length != expected.length) {
        throw StateError('Append head changed');
      }
      for (var i = 0; i < expected.length; i++) {
        if (actual[i] != expected[i]) throw StateError('Append head changed');
      }
    } catch (_) {
      lease.invalid = true;
      rethrow;
    }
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
  final Object storageScope = Object();
  ExperimentalAndroidPreservationSource? _source;
  _AndroidPreservationTarget? _target;
  bool _sourcePending = false,
      _targetPending = false,
      _enumerationClosePending = false;

  void _ordinary({bool allowUnpreserved = false}) {
    _check();
    if (_sourcePending ||
        _enumerationClosePending ||
        _targetPending ||
        _pairOpening ||
        identical(_pair?.source, this)) {
      throw StateError('Preservation capability still owned');
    }
    if (!allowUnpreserved &&
        identical(_pair?.target, this) &&
        !_pair!.preservationFinished) {
      throw StateError('Migration preservation must finish first');
    }
  }

  /// Pins this exact native lease until the returned source or store is closed.
  Future<ExperimentalAndroidPreservationSource> openPreservationSource(
    Uint8List expectedHead,
  ) async {
    _check();
    if (_sourcePending ||
        _enumerationClosePending ||
        _targetPending ||
        _pairOpening ||
        _streaming ||
        _readClosePending ||
        expectedHead.length != 129) {
      throw StateError('Invalid preservation source admission');
    }
    final head = Uint8List.fromList(expectedHead);
    _sourcePending = true; // Own even an uncertain or stale native reply.
    await _call<void>('pinPreservationSource', {'expected': head});
    return _source = ExperimentalAndroidPreservationSource._(this);
  }

  Future<void> _finishSource() async {
    if (!_sourcePending) return;
    if (_streaming || _readClosePending || _enumerationClosePending) {
      throw StateError('Source IO active');
    }
    await _call<void>('finishPreservationSource', {}, true);
    _sourcePending = false;
    _source = null;
  }

  @override
  Future<ExperimentalPreservationTarget> beginPreservation() async {
    _ordinary(allowUnpreserved: true);
    if (_streaming || _readClosePending || _enumerationClosePending) {
      throw StateError('Store IO active');
    }
    _targetPending = true;
    await _call<void>('beginPreservation');
    return _target = _AndroidPreservationTarget(this);
  }

  @override
  Future<void> finishPreservation() async {
    if (!_targetPending) return;
    if (_streaming || _readClosePending || _enumerationClosePending) {
      throw StateError('Target IO active');
    }
    await _call<void>('finishPreservation', {}, true);
    _targetPending = false;
    _target = null;
    if (identical(_pair?.target, this)) _pair!.preservationFinished = true;
  }

  Stream<ExperimentalPreservationObject> _enumerate(String method) async* {
    _beginStream();
    _enumerationClosePending =
        true; // Retain even an uncertain native admission.
    try {
      dynamic raw = await _call<dynamic>(method);
      final paged = raw is Map;
      if (!paged) {
        _enumerationClosePending = false; // Legacy bounded bridge reply.
      }
      var total = 0, count = 0;
      final ids = <String>{};
      while (true) {
        _check();
        late List<dynamic> rows;
        late bool done;
        if (paged) {
          if (raw is! Map ||
              raw.length != 2 ||
              raw['rows'] is! List ||
              raw['done'] is! bool) {
            throw const FormatException('Native enumeration page schema');
          }
          rows = raw['rows'] as List<dynamic>;
          done = raw['done'] as bool;
          if (rows.length > 128 || (!done && rows.isEmpty)) {
            throw const FormatException(
              'Native enumeration page bounds/progress',
            );
          }
        } else {
          if (raw is! List || raw.length > 4096) {
            throw const FormatException('Native enumeration bounds');
          }
          rows = raw;
          done = true;
        }
        for (final row in rows) {
          _check();
          if (++count > (paged ? 100000 : 4096) ||
              row is! Map ||
              row['id'] is! String ||
              row['length'] is! int) {
            throw const FormatException('Native enumeration schema/budget');
          }
          final id = row['id'] as String, length = row['length'] as int;
          if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id) || !ids.add(id)) {
            throw const FormatException('Native enumeration identity');
          }
          final entry = ExperimentalPreservationObject(
            id: Uint8List.fromList([
              for (var i = 0; i < 32; i += 2)
                int.parse(id.substring(i, i + 2), radix: 16),
            ]),
            length: length,
          );
          total += length;
          if (total > 8 * 1024 * 1024 * 1024) {
            throw const FormatException('Native enumeration byte budget');
          }
          yield entry;
        }
        if (done) break;
        raw = await _call<dynamic>('nextEnumeration');
      }
    } finally {
      try {
        if (_enumerationClosePending) {
          await _call<void>('closeEnumeration', {}, true);
          _enumerationClosePending = false;
        }
      } finally {
        _streaming = false;
      }
    }
  }

  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    _ordinary(allowUnpreserved: true);
    yield* _enumerate('enumerateNamespace');
  }

  @override
  final String fixtureId;
  final String _token;
  @override
  void Function()? onRevoked;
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
    if (_revoked ||
        _released ||
        identical(_pair?.target, this) && _pair!.source._revoked) {
      throw StateError('Native store session closed');
    }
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
    final allocation = _allocation ?? _pair?.source._allocation;
    // Internal calls are serial; stream methods await each <=64 KiB message.
    _dispatcher.enqueue(() async {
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
        final transport = _channel.invokeMethod<T>(method, {
          'token': _token,
          if (_pair != null) 'pair': _pair!.token,
          ...arguments,
        });
        final value = allocation == null
            ? await transport
            : await Future.any<T?>([
                transport,
                allocation._joined.future.then<T?>(
                  (_) => throw StateError('Exact allocation joined'),
                ),
              ]);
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
    if (_streaming || _readClosePending || _enumerationClosePending) {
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
    _ordinary();
    await _installObject(_id(id), ciphertext, false);
  }

  Future<void> _installObject(
    String objectId,
    Stream<Uint8List> ciphertext,
    bool preservation,
  ) async {
    _beginStream();
    var began = false, finished = false;
    try {
      began = true; // Native create may succeed before a failed reply.
      await _call<void>(
        preservation ? 'beginPreservationWrite' : 'beginWrite',
        {'id': objectId},
      );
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
    _ordinary();
    final objectId = _id(id);
    return _readObject(objectId); // Freeze selection before deferred listening.
  }

  Stream<Uint8List> _readObject(
    String objectId, [
    String method = 'openRead',
  ]) async* {
    if (method == 'openRead') _ordinary();
    _beginStream();
    try {
      // Native open can succeed even when its reply fails or becomes stale.
      // This token/serial queue owns cleanup before issuing that open.
      _readClosePending = true;
      await _call<void>(method, {'id': objectId});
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
  Future<Uint8List?> readHead() => _head();

  Future<Uint8List?> _head() async {
    _check();
    if (_streaming || _readClosePending || _enumerationClosePending) {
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
    _ordinary();
    if (_streaming || _readClosePending || _enumerationClosePending) {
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
    final pair = _pair;
    if (pair == null) {
      _revoke();
      return _cancellation ??= _cancelNative();
    }
    final notify = [
      if (!pair.source._revoked && !pair.source._released) pair.source,
      if (!pair.target._revoked && !pair.target._released) pair.target,
    ];
    // Revoke EVERY member and launch the barrier before invoking callbacks.
    pair.source._revoke();
    pair.target._revoke();
    final joined = pair.cancellation ??= _cancelNative();
    Object? notificationError;
    StackTrace? notificationTrace;
    for (final member in notify) {
      try {
        member.onRevoked?.call();
      } catch (error, trace) {
        notificationError ??= error;
        notificationTrace ??= trace;
      }
    }
    if (notificationError == null) return joined;
    return joined.then((_) {
      Error.throwWithStackTrace(notificationError!, notificationTrace!);
    });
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
    final pair = _pair;
    try {
      await _channel.invokeMethod<void>('cancel', {
        'token': _token,
        if (_pair != null) 'pair': _pair!.token,
      });
    } catch (_) {
      _cancellation = null;
      if (pair != null) pair.cancellation = null;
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
      final pair = _pair;
      if (pair != null &&
          identical(pair.target, this) &&
          pair.source._allocation != null) {
        await pair.source._allocation!.close();
      } else if (pair != null && identical(pair.target, this)) {
        // Normal target finish preserves the current source's authorization.
        await _call<void>('finishMigrationPair', {}, true);
        pair.source._generation++; // Reject any reply from the completed pin.
        pair.source._sourcePending = false;
        pair.source._source = null;
        pair.source._pairOpening = false;
        pair.source._pair = null;
        _pair = null;
      } else {
        await cancel();
        await _call<void>('close', {}, true);
        if (pair != null) {
          pair.target._releaseLocally();
          pair.target._pair = null;
          _pair = null;
        }
      }
      _readClosePending = false; // Full native-session close acknowledged.
      _enumerationClosePending = false;
      _sourcePending = _targetPending = false;
      _source = null;
      _target = null;
      _pairOpening = false;
      _releaseLocally();
    } finally {
      _closing = null;
    }
  }

  void _releaseLocally() {
    _released = true;
    onRevoked = null;
    _dispatcher.remove(this);
  }
}

/// Exact source-opening/nonce cleanup capability. No root/source cancellation.
/// Failed ACK retains this owner and cannot admit replacement allocation.
final class ExperimentalAndroidMigrationAllocation {
  ExperimentalAndroidMigrationAllocation._(this._source, this.nonce);
  final ExperimentalAndroidCiphertextStore _source;
  final String nonce;
  final _joined = Completer<void>(), _settled = Completer<void>();
  ExperimentalAndroidCiphertextStore? _target;
  Future<void>? _closing;
  bool _closed = false, _started = false, _sent = false;
  Future<void> close() {
    if (_closed) return Future.value();
    final existing = _closing;
    if (existing != null) return existing;
    final done = Completer<void>();
    _closing = done.future;
    _source
        ._finishMigrationAllocation(this)
        .then(
          (_) {
            _closing = null;
            done.complete();
          },
          onError: (Object e, StackTrace s) {
            _closing = null;
            done.completeError(e, s);
          },
        );
    return done.future;
  }
}

/// This is an adapter assertion of continuous ownership, not a root/MAC proof.
/// Captures concrete opening token and both local/pair-source generations.
final class _AndroidAppendLease implements ExperimentalAppendLease {
  _AndroidAppendLease(
    this.store,
    this.token,
    this.generation,
    this.pairSource,
    this.sourceGeneration,
  );
  final ExperimentalAndroidCiphertextStore store;
  final String token;
  final int generation;
  final ExperimentalAndroidCiphertextStore? pairSource;
  final int? sourceGeneration;
  bool invalid = false;
  @override
  void checkCurrent() {
    store._ordinary();
    if (invalid ||
        store._token != token ||
        store._generation != generation ||
        !identical(store._pair?.source, pairSource) ||
        (pairSource != null && pairSource!._generation != sourceGeneration)) {
      throw StateError('Append opening lease revoked');
    }
  }
}

/// Read-only exact-head capability; closing releases its pin, never source bytes.
final class ExperimentalAndroidPreservationSource
    implements ExperimentalPagedMigrationSource {
  ExperimentalAndroidPreservationSource._(this._store);
  final ExperimentalAndroidCiphertextStore _store;
  void _check() {
    _store._check();
    if (!identical(_store._source, this) || _store._pairOpening) {
      throw StateError('Source pin closed or pair opening');
    }
  }

  @override
  Object get storageScope => _store.storageScope;
  @override
  void Function()? get onRevoked => _store.onRevoked;
  @override
  set onRevoked(void Function()? callback) => _store.onRevoked = callback;
  @override
  Future<Uint8List?> readHead() async {
    _check();
    return _store._head();
  }

  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    _check();
    yield* _store._enumerate('enumeratePreservation');
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) {
    _check();
    final objectId = _store._id(id);
    return _read(objectId);
  }

  Stream<Uint8List> _read(String id) async* {
    _check();
    yield* _store._readObject(id, 'openPreservationSourceRead');
  }

  Future<void> close() async {
    if (identical(_store._source, this)) await _store._finishSource();
  }
}

final class _AndroidPreservationTarget
    implements ExperimentalPreservationTarget {
  _AndroidPreservationTarget(this._store);
  final ExperimentalAndroidCiphertextStore _store;
  void _check() {
    _store._check();
    if (!identical(_store._target, this)) {
      throw StateError('Target phase closed');
    }
  }

  @override
  Object get storageScope => _store.storageScope;
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) async {
    _check();
    return _store._installObject(_store._id(id), bytes, true);
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) {
    _check();
    final objectId = _store._id(id);
    return _read(objectId);
  }

  Stream<Uint8List> _read(String id) async* {
    _check();
    yield* _store._readObject(id, 'openPreservationTargetRead');
  }
}

final class _MigrationPair {
  _MigrationPair(this.token, this.source, this.target);
  final String token;
  final ExperimentalAndroidCiphertextStore source, target;
  bool preservationFinished = false;
  Future<void>? cancellation;
}

/// One listener and message queue per actual channel/messenger, never per member.
final class _CiphertextDispatcher {
  _CiphertextDispatcher(this.channel);
  final MethodChannel channel;
  final Map<String, ExperimentalAndroidCiphertextStore> _owners = {};
  Future<void> _tail = Future.value();
  static final _channels = <(BinaryMessenger, String), _CiphertextDispatcher>{};
  static _CiphertextDispatcher forChannel(MethodChannel channel) =>
      _channels.putIfAbsent((
        channel.binaryMessenger,
        channel.name,
      ), () => _CiphertextDispatcher(channel));
  void register(ExperimentalAndroidCiphertextStore owner) {
    if (_owners.containsKey(owner._token)) {
      throw StateError('Duplicate native session token');
    }
    if (_owners.isEmpty) {
      channel.setMethodCallHandler((call) async {
        if (call.method == 'revoked' && call.arguments is String) {
          _owners[call.arguments]?._receiveRevocation();
        }
      });
    }
    _owners[owner._token] = owner;
  }

  void remove(ExperimentalAndroidCiphertextStore owner) {
    if (identical(_owners[owner._token], owner)) _owners.remove(owner._token);
    if (_owners.isEmpty) {
      channel.setMethodCallHandler(null);
      _channels.remove((channel.binaryMessenger, channel.name));
    }
  }

  void enqueue(Future<void> Function() operation) {
    _tail = _tail.then((_) => operation());
  }
}
