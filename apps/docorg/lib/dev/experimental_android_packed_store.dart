// Default-OFF native packed ciphertext transport. No Root getter or plaintext.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:vault_crypto/experimental_packed_layout.dart';
import 'package:vault_crypto/experimental_packed_store_port.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

bool _same(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  var n = 0;
  for (var i = 0; i < a.length; i++) {
    n |= a[i] ^ b[i];
  }
  return n == 0;
}

String _hex(Uint8List id) =>
    id.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
Uint8List _id(Uint8List value) {
  if (value.length != 16 || value.every((v) => v == 0))
    throw ArgumentError('Packed identity bounds');
  return Uint8List.fromList(value);
}

final class ExperimentalAndroidPackedStorePort
    implements ExperimentalPackedStorePort {
  const ExperimentalAndroidPackedStorePort({
    this.channel = const MethodChannel(channelName),
    this.afterTransferAcknowledgedForTesting,
  });
  static const channelName = 'docsafe.experimental.packed_store';
  final MethodChannel channel;
  @visibleForTesting
  final Future<void> Function()? afterTransferAcknowledgedForTesting;
  @override
  ExperimentalPackedStoreOpening allocate({
    required String enrollment,
    required Uint8List storeId,
    bool freshUnpublishedTarget = false,
  }) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(enrollment) ||
        enrollment.split('').every((v) => v == '0'))
      throw ArgumentError('Enrollment locator');
    return ExperimentalAndroidPackedStoreOpening._(
      channel,
      enrollment,
      _id(storeId),
      freshUnpublishedTarget,
      afterTransferAcknowledgedForTesting,
    );
  }
}

final class _PackedDispatcher {
  _PackedDispatcher(this.channel) {
    channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked' && call.arguments is String)
        owners[call.arguments]?._revoke();
    });
  }
  final MethodChannel channel;
  final owners = <String, ExperimentalAndroidPackedStoreOpening>{};
  static final _channels = Expando<_PackedDispatcher>();
  static _PackedDispatcher forChannel(MethodChannel channel) =>
      _channels[channel] ??= _PackedDispatcher(channel);
}

final class _PackedAppendLease implements ExperimentalAppendLease {
  _PackedAppendLease(this.owner, this.epoch);
  final ExperimentalAndroidPackedStoreOpening owner;
  final int epoch;
  @override
  void checkCurrent() {
    owner._checkStore();
    if (epoch != owner._epoch) throw StateError('Packed append lease revoked');
  }
}

/// This exact allocation is the lost-open cleanup owner. Keep it even when
/// openControls throws. An ACKed close retires only its own native handle.
final class ExperimentalAndroidPackedStoreOpening
    implements
        ExperimentalPackedStoreOpening,
        ExperimentalSyntheticCiphertextStore,
        ExperimentalAppendLeaseStore {
  ExperimentalAndroidPackedStoreOpening._(
    this._channel,
    this.enrollment,
    this._store,
    this.freshUnpublishedTarget,
    this._afterTransferAcknowledgedForTesting,
  ) : _dispatcher = _PackedDispatcher.forChannel(_channel);
  final MethodChannel _channel;
  final _PackedDispatcher _dispatcher;
  final String enrollment;
  final Uint8List _store;
  final bool freshUnpublishedTarget;
  final Future<void> Function()? _afterTransferAcknowledgedForTesting;
  @visibleForTesting
  int get debugRetainedTransferBytes => _transferPending?.length ?? 0;
  final _joined = Completer<void>();
  Uint8List? _transferPending;
  String? _handle;
  ExperimentalUntrustedPackedControls? _controls;
  bool _started = false,
      _admitted = false,
      _revoked = false,
      _closed = false,
      _busy = false,
      _reading = false,
      _installing = false;
  int _epoch = 0;
  _PackedAppendLease? _lease;
  @override
  void Function()? onRevoked;
  @override
  String get fixtureId => _hex(_store);
  void _revoke() {
    if (_revoked) return;
    _revoked = true;
    _epoch++;
    onRevoked?.call();
  }

  void _check() {
    if (_revoked || _closed) throw StateError('Packed opening revoked');
  }

  void _checkStore() {
    _check();
    if (!_admitted) throw StateError('Actual Core packed admission required');
  }

  Future<T?> _invoke<T>(String method, Map<String, Object?> args) async {
    _check();
    final epoch = _epoch;
    final value = await Future.any<T?>([
      _channel.invokeMethod<T>(method, args),
      _joined.future.then<T?>(
        (_) => throw StateError('Exact native packed opening joined'),
      ),
    ]).timeout(const Duration(seconds: 12));
    _check();
    if (epoch != _epoch) throw StateError('Late packed reply');
    return value;
  }

  Future<T?> _call<T>(
    String method, [
    Map<String, Object?> args = const {},
  ]) async {
    _check();
    if (_busy) throw StateError('Packed operation already active');
    _busy = true;
    try {
      return await _invoke<T>(method, {'handle': _handle, ...args});
    } catch (_) {
      _revoke();
      rethrow;
    } finally {
      _busy = false;
    }
  }

  @override
  Future<ExperimentalUntrustedPackedControls> openControls() async {
    _check();
    if (_started) throw StateError('Packed opening is one-shot');
    _started = true;
    final description = await _call<Map<dynamic, dynamic>>('describe');
    final instance = description?['instance'], serial = description?['serial'];
    if (instance is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(instance) ||
        serial is! int ||
        serial < 1 ||
        serial > 9007199254740990)
      throw const FormatException('Packed opening identity');
    _handle = '$instance:$serial';
    _dispatcher.owners[_handle!] = this; // BEFORE native file IO.
    final reply = await _call<Map<dynamic, dynamic>>('openControls', {
      'instance': instance,
      'serial': serial,
      'enrollment': enrollment,
      'store': Uint8List.fromList(_store),
      'freshUnpublishedTarget': freshUnpublishedTarget,
    });
    final head = reply?['head'], layout = reply?['layout'];
    if (reply?['handle'] != _handle ||
        head != null && head is! Uint8List ||
        layout != null && layout is! Uint8List)
      throw const FormatException('Packed controls reply');
    return _controls = ExperimentalUntrustedPackedControls(
      head: head as Uint8List?,
      layout: layout as Uint8List?,
    );
  }

  @override
  Future<ExperimentalSyntheticCiphertextStore> admit({
    required ExperimentalAuthenticatedPackedLayout authenticated,
    required Uint8List exactLayout,
    required Uint8List exactHead,
  }) async {
    _check();
    final observedLayout = _controls?.layout, observedHead = _controls?.head;
    if (_admitted ||
        observedLayout == null ||
        observedHead == null ||
        exactHead.length != 129 ||
        !_same(observedLayout, exactLayout) ||
        !_same(observedHead, exactHead) ||
        !authenticated.bindsEncoded(exactLayout) ||
        !_same(authenticated.record.storeId, _store))
      throw StateError('Foreign packed receipt/control tuple');
    await _call<void>('admit', {
      'layout': Uint8List.fromList(exactLayout),
      'head': Uint8List.fromList(exactHead),
      'packs': [
        for (final pack in authenticated.record.packs)
          {
            'generation': _hex(pack.generation),
            'length': pack.length,
            'sha256': pack.sha256,
          },
      ],
    });
    _admitted = true;
    return this;
  }

  @override
  ExperimentalAppendLease get appendLease {
    _checkStore();
    return _lease ??= _PackedAppendLease(this, _epoch);
  }

  @override
  Future<void> requireAppendLease(
    ExperimentalAppendLease exactLease,
    Uint8List expectedHead,
  ) async {
    _checkStore();
    if (!identical(exactLease, appendLease) || expectedHead.length != 129)
      throw StateError('Foreign packed append lease');
    exactLease.checkCurrent();
    final expected = Uint8List.fromList(expectedHead),
        actual = await readHead();
    exactLease.checkCurrent();
    if (actual == null || !_same(expected, actual)) {
      _revoke();
      throw StateError('Actual packed head changed');
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    _checkStore();
    final reply = await _call<Object>('head');
    if (reply is! Uint8List || reply.length != 129) {
      _revoke();
      throw const FormatException('Actual native packed head');
    }
    return Uint8List.fromList(reply);
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    _checkStore();
    if (_reading || _installing)
      throw StateError('Packed stream already owned');
    final object = _hex(_id(id));
    _reading = true;
    var opened = false;
    try {
      await _call<void>('openRead', {'object': object});
      opened = true;
      var total = 0;
      while (true) {
        final packet = await _call<Object>('read');
        if (packet == null) break;
        if (packet is! Uint8List ||
            packet.isEmpty ||
            packet.length > 65536 ||
            total + packet.length > 262228106)
          throw const FormatException('Packed read bounds/EOF');
        total += packet.length;
        yield Uint8List.fromList(packet);
        _checkStore();
      }
    } finally {
      try {
        if (opened) await _call<void>('closeRead');
      } finally {
        _reading = false;
      }
    }
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    _checkStore();
    if (_reading || _installing)
      throw StateError('Packed stream already owned');
    _installing = true;
    try {
      await _call<void>('beginInstall', {'object': _hex(_id(id))});
      var bytes = 0;
      await for (final chunk in ciphertext) {
        _checkStore();
        if (chunk.length > 262228106 - bytes)
          throw const FormatException('Packed ciphertext spool bounds');
        bytes += chunk.length;
        // Upstream encryption frames include authentication overhead (a full
        // 64KiB plaintext frame becomes 65553 ciphertext bytes). Transport
        // boundaries must not constrain those borrowed source boundaries.
        for (var offset = 0; offset < chunk.length;) {
          _checkStore(); // No allocation after an ACK-boundary close/revocation.
          final end = chunk.length - offset > 65536
              ? offset + 65536
              : chunk.length;
          final transfer = Uint8List.fromList(
            Uint8List.sublistView(chunk, offset, end),
          );
          _transferPending =
              transfer; // Retain uncertain transfer until exact join.
          await _call<void>('writeInstall', {'bytes': transfer});
          transfer.fillRange(
            0,
            transfer.length,
            0,
          ); // Own copy; native ACK observed.
          if (identical(_transferPending, transfer)) _transferPending = null;
          final acknowledged = _afterTransferAcknowledgedForTesting;
          if (acknowledged != null) await acknowledged();
          offset = end;
        }
      }
      await _call<void>('finishInstall');
      await _call<void>(
        'ackInstall',
      ); // ONLY exact successful install authorizes input cleanup.
    } catch (_) {
      _revoke();
      rethrow;
    } finally {
      _installing = false;
    }
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    _checkStore();
    if (expected == null ||
        expected.length != 129 ||
        next.length != 129 ||
        _reading ||
        _installing)
      throw ArgumentError('Packed head CAS bounds/state');
    try {
      await _call<void>('commit', {
        'expected': Uint8List.fromList(expected),
        'next': Uint8List.fromList(next),
      });
    } catch (error) {
      throw ExperimentalCommitOutcomeUnknown(error);
    }
  }

  @override
  Future<void> cancel() => close();
  @override
  Future<void> close() async {
    if (_closed) return;
    _revoke();
    final handle = _handle;
    if (handle != null) {
      final reply = await _channel
          .invokeMethod<Object>('close', {'handle': handle})
          .timeout(const Duration(seconds: 6));
      if (reply != null)
        throw const FormatException('Exact packed cleanup ACK');
      if (identical(_dispatcher.owners[handle], this))
        _dispatcher.owners.remove(handle);
    }
    final transfer = _transferPending;
    transfer?.fillRange(0, transfer.length, 0);
    _transferPending = null;
    if (!_joined.isCompleted) _joined.complete();
    _closed = true;
    _admitted = false;
  }
}
