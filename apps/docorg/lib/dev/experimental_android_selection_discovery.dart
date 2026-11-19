/// Pilot-only key-free selection discovery. Syntax hints never grant wallet
/// authority: Session must authenticate selection/enrollment/guards after unwrap.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_wallet_adoption.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_android_root_custody.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Pure untrusted routing, never a MAC proof. A journal conflict has no fallback.
String? experimentalSelectionHintLocator({
  required List<String> enrollments,
  required Object? requested,
  required Uint8List? selection,
}) {
  if (enrollments.length > 16 ||
      enrollments.toSet().length != enrollments.length ||
      enrollments.any(
        (e) => !RegExp(r'^[0-9a-f]{32}$').hasMatch(e) || e == '0' * 32,
      )) {
    throw const FormatException('Invalid enrollment discovery');
  }
  if (requested != null &&
      (requested is! String || !enrollments.contains(requested))) {
    throw const FormatException('Requested enrollment unavailable');
  }
  if (selection != null) {
    final locator = _hex(
      ExperimentalWalletSelection.inspect(selection).target.locator,
    );
    if (!enrollments.contains(locator) ||
        requested != null && requested != locator) {
      throw const FormatException(
        'Selection hint conflicts with available/requested wallet',
      );
    }
    return locator;
  }
  return requested as String? ??
      (enrollments.length == 1 ? enrollments.single : null);
}

/// No root port is created or cancelled. One static exact owner survives entry
/// disposal/failed cleanup; replacement discovery is refused until it joins.
final class ExperimentalAndroidSelectionDiscovery {
  ExperimentalAndroidSelectionDiscovery({MethodChannel? channel})
    : _channel =
          channel ??
          const MethodChannel(ExperimentalAndroidRootCustody.channelName) {
    if (_retained != null) {
      throw StateError('Selection discovery cleanup retained');
    }
    _retained = this; // Constructor does no IO, records ownership first.
  }
  static ExperimentalAndroidSelectionDiscovery? _retained;
  static Future<void> retryRetainedCleanup() async {
    final exact = _retained;
    if (exact != null) await exact.close();
  }

  final MethodChannel _channel;
  static const _timeout = Duration(seconds: 6);
  Completer<void>? _pending;
  Future<void>? _joining, _closing;
  bool _closed = false, _released = false, _needsNativeJoin = false;
  bool get isReleased => _released;
  Future<Uint8List?> read() async {
    if (_closed || _pending != null || _joining != null || _needsNativeJoin) {
      throw StateError('Discovery owner unavailable');
    }
    final settled = Completer<void>();
    _pending = settled;
    _needsNativeJoin = true;
    try {
      // INTERNAL timeout: late raw RPC errors are observed, but cannot resume
      // this settled body or clear another attempt's pending/cleanup state.
      final raw = await _channel
          .invokeMethod<Object?>('readWalletSelection')
          .timeout(_timeout);
      if (raw != null && (raw is! Uint8List || raw.length != 1716)) {
        throw const FormatException('Selection discovery bounds');
      }
      if (_closed) throw StateError('Discovery result revoked');
      _needsNativeJoin = false;
      return raw == null ? null : Uint8List.fromList(raw as Uint8List);
    } on PlatformException catch (error) {
      if (error.code == 'selection_format_unsupported') {
        throw const ExperimentalUnsupportedWalletSelectionFormat();
      }
      rethrow;
    } finally {
      settled.complete();
      if (identical(_pending, settled)) _pending = null;
    }
  }

  Future<void> retryCleanup() {
    final existing = _joining;
    if (existing != null) return existing;
    final done = Completer<void>();
    _joining = done.future;
    final pending = _pending?.future;
    () async {
      final ack = _channel
          .invokeMethod<Object?>('retryWalletSelectionCleanup')
          .then<void>((value) {
            if (value != null) {
              throw const FormatException('Discovery cleanup reply');
            }
          });
      await Future.wait<void>([
        ack,
        if (pending != null) pending,
      ], eagerError: true).timeout(_timeout);
      _needsNativeJoin = false;
    }().then(
      (_) {
        _joining = null;
        done.complete();
      },
      onError: (Object e, StackTrace s) {
        _joining = null;
        done.completeError(e, s);
      },
    );
    return done.future;
  }

  Future<void> close() {
    if (_released) return Future.value();
    _closed = true;
    final existing = _closing;
    if (existing != null) return existing;
    final done = Completer<void>();
    _closing = done.future;
    retryCleanup().then(
      (_) {
        _released = true;
        if (identical(_retained, this)) _retained = null;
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

/// NO-IO factory. Session accepts this guard owner before its first IO, including
/// early failures, and joins its metadata client after store ACK/before root close.
ExperimentalEnrolledSelectionGuard experimentalAndroidSelectionGuard(
  Uint8List selection, {
  MethodChannel? metadataChannel,
}) {
  final owner = _GuardMetadata(metadataChannel);
  return ExperimentalEnrolledSelectionGuard(
    selection: Uint8List.fromList(selection),
    readGuard: owner.read,
    closeMetadataCallbacks: owner.close,
  );
}

final class _GuardMetadata {
  _GuardMetadata(MethodChannel? channel)
    : client = ExperimentalAndroidUntrustedWalletStateClient(channel: channel);
  final ExperimentalAndroidUntrustedWalletStateClient client;
  bool closed = false;
  Future<ExperimentalAdoptionRawState> read(
    ExperimentalWalletSelectionGuard guard,
  ) async {
    if (closed) throw StateError('Selection guard metadata owner closed');
    await client.retryWalletSelectionCleanup();
    if (closed) throw StateError('Selection guard metadata owner closed');
    final raw = await client.readRetainedWalletState(
      enrollment: _hex(guard.locator),
      storeId: guard.storeId,
    );
    if (closed) throw StateError('Selection guard metadata owner closed');
    return ExperimentalAdoptionRawState(raw.record, raw.head);
  }

  Future<void> close() {
    closed = true;
    return client.close();
  }
}
