/// Debug-only Android bindings for the portable adoption owner. No entry routing,
/// source deletion, root custody ownership or authentication proof is added here.
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';
import 'package:vault_crypto/experimental_wallet_adoption.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_android_ciphertext_store.dart';
import 'experimental_android_root_custody.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Preallocate/register this owner before Core begins. Construction performs no
/// IO. Source store and target root are borrowed; this owner never closes either.
/// A permanently lost allocation reply remains owned until that original body
/// settles; no synthetic timeout grants release/replacement authority.
final class ExperimentalAndroidAdoptionMigrationPorts
    implements ExperimentalAdoptionMigrationPorts {
  ExperimentalAndroidAdoptionMigrationPorts({
    required this.sourceStore,
    required this.targetRootPort,
  }) {
    if (!targetRootPort.createEnrollment) {
      throw ArgumentError('Fresh enrolled target required');
    }
    _sourcePort = _Source(this);
    _targetPort = _Target(this);
  }
  @override
  final ExperimentalAndroidCiphertextStore sourceStore;
  @override
  final ExperimentalAndroidRootCustody targetRootPort;
  late final _Source _sourcePort;
  late final _Target _targetPort;
  ExperimentalAndroidCiphertextStore? _target;
  ExperimentalAndroidMigrationAllocation? _allocation;
  ExperimentalAndroidPreservationSource? _pin;
  String? _locator, _store;
  Future<void>? _opening, _closing;
  final _operations = <Future<void>>{};
  bool _begun = false,
      _ready = false,
      _revoked = false,
      _closed = false,
      _allocationStarted = false;
  void Function()? _priorSource, _sourceHook, _targetHook;
  @override
  ExperimentalPagedMigrationSource get source {
    _check();
    return _sourcePort;
  }

  @override
  ExperimentalPagedMigrationStore get target {
    _check();
    return _targetPort;
  }

  void _check() {
    if (!_ready ||
        _revoked ||
        _closed ||
        _closing != null ||
        targetRootPort.enrollmentId != _locator ||
        _hex(targetRootPort.storeId ?? Uint8List(0)) != _store ||
        _target?.fixtureId != _store ||
        _pin == null ||
        !identical(sourceStore.onRevoked, _sourceHook) ||
        !identical(_target?.onRevoked, _targetHook)) {
      throw StateError('Migration capability unavailable');
    }
  }

  void _openingCurrent() {
    if (_revoked || _closed || _closing != null) {
      throw StateError('Migration opening revoked');
    }
  }

  @override
  Future<void> open(Uint8List reviewedHead) {
    if (_begun || _revoked || _closed || reviewedHead.length != 129) {
      throw StateError('Migration one-shot/head bounds');
    }
    final locator = targetRootPort.enrollmentId, store = targetRootPort.storeId;
    if (locator == null ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(locator) ||
        locator == '0' * 32 ||
        store == null ||
        store.length != 16 ||
        store.every((b) => b == 0) ||
        _hex(store) == sourceStore.fixtureId) {
      throw StateError('Exact fresh target reservation required');
    }
    _begun = true;
    _locator = locator;
    _store = _hex(store);
    final head = Uint8List.fromList(reviewedHead), done = Completer<void>();
    _opening =
        done.future; // Own late allocation/pin handles BEFORE first await.
    _priorSource = sourceStore.onRevoked;
    _sourceHook = () {
      try {
        revoke();
      } finally {
        _priorSource?.call();
      }
    };
    sourceStore.onRevoked = _sourceHook;
    () async {
      // Native owns fresh reservation allocation before replying. Do not revoke
      // the borrowed store while this reply is pending: capture its late handle.
      _allocationStarted = true;
      _allocation = sourceStore.preallocateMigrationAllocation();
      final opening = targetRootPort.openMigrationStore(sourceStore);
      _target = await opening;
      _targetHook = revoke;
      _target!.onRevoked = _targetHook;
      _openingCurrent();
      if (_target!.fixtureId != _store ||
          targetRootPort.enrollmentId != _locator ||
          _hex(targetRootPort.storeId ?? Uint8List(0)) != _store) {
        throw StateError('Migration binding changed');
      }
      _pin = await sourceStore.openPreservationSource(head);
      _openingCurrent();
      _ready = true;
    }().then(
      (_) => done.complete(),
      onError: (Object e, StackTrace s) => done.completeError(e, s),
    );
    return done.future;
  }

  @override
  void revoke() {
    if (_revoked || _closed) return;
    _revoked = true;
    _ready = false;
    Object? failure;
    StackTrace? stack;
    for (final callback in [_sourcePort.onRevoked, _targetPort.onRevoked]) {
      try {
        callback?.call();
      } catch (e, s) {
        failure ??= e;
        stack ??= s;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, stack!);
  }

  @override
  Future<void> cancel() {
    Object? failure;
    StackTrace? stack;
    try {
      revoke();
    } catch (e, s) {
      failure = e;
      stack = s;
    }
    // Pair finish owns the native IO barrier, without source/root cancellation.
    return close().then((_) {
      if (failure != null) Error.throwWithStackTrace(failure!, stack!);
    });
  }

  @override
  Future<void> close() {
    if (_closed) return Future.value();
    final existing = _closing;
    if (existing != null) return existing;
    final done = Completer<void>();
    _closing = done.future;
    _ready = false;
    _close().then(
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

  Future<void> _close() async {
    // Opening errors do not discard an allocated target or uncertain pin. Keep
    // exact handles until cleanup ACK; a late open may only populate this owner.
    final allocation = _allocation;
    if (allocation != null) await allocation.close();
    try {
      await _opening;
    } catch (_) {}
    final target = _target;
    if (_allocationStarted && allocation == null && target == null) {
      throw StateError(
        'Unresolved native pair allocation remains owned; exact recovery capability required',
      );
    }
    if (target != null) {
      await target.close(); // finishMigrationPair, source left open.
    }
    final pin = _pin;
    if (pin != null) await pin.close(); // Idempotent after pair finish.
    await Future.wait<void>(_operations.toList());
    if (identical(sourceStore.onRevoked, _sourceHook)) {
      sourceStore.onRevoked = _priorSource;
    }
    _target = null;
    _pin = null;
    _ready = false;
    _closed = true;
    _sourcePort.onRevoked = null;
    _targetPort.onRevoked = null;
  }

  Future<T> _call<T>(Future<T> Function() start) async {
    _check();
    final done = Completer<void>();
    _operations.add(done.future);
    return Future<T>.sync(start)
        .then((value) {
          _check();
          return value;
        })
        .whenComplete(() {
          _operations.remove(done.future);
          done.complete();
        });
  }

  Stream<T> _stream<T>(Stream<T> Function() start) async* {
    _check();
    final done = Completer<void>();
    _operations.add(done.future);
    try {
      await for (final value in start()) {
        _check();
        yield value;
      }
      _check();
    } finally {
      _operations.remove(done.future);
      done.complete();
    }
  }
}

final class _Source implements ExperimentalPagedMigrationSource {
  _Source(this.owner);
  final ExperimentalAndroidAdoptionMigrationPorts owner;
  @override
  void Function()? onRevoked;
  @override
  Object get storageScope {
    owner._check();
    return owner.sourceStore.storageScope;
  }

  @override
  Future<Uint8List?> readHead() => owner._call(() => owner._pin!.readHead());
  @override
  Stream<Uint8List> readObject(Uint8List id) =>
      owner._stream(() => owner._pin!.readObject(id));
  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() =>
      owner._stream(() => owner._pin!.enumerateObjects());
}

final class _Target implements ExperimentalPagedMigrationStore {
  _Target(this.owner);
  final ExperimentalAndroidAdoptionMigrationPorts owner;
  @override
  void Function()? onRevoked;
  @override
  String get fixtureId {
    owner._check();
    return owner._target!.fixtureId;
  }

  @override
  Object get storageScope {
    owner._check();
    return owner._target!.storageScope;
  }

  @override
  Future<Uint8List?> readHead() => owner._call(() => owner._target!.readHead());
  @override
  Stream<Uint8List> readObject(Uint8List id) =>
      owner._stream(() => owner._target!.readObject(id));
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      owner._call(() => owner._target!.installObject(id, bytes));
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) =>
      owner._call(() => owner._target!.commitHead(expected, next));
  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() =>
      owner._stream(() => owner._target!.enumerateObjects());
  @override
  Future<ExperimentalPreservationTarget> beginPreservation() =>
      owner._call(() async {
        final target = await owner._target!.beginPreservation();
        return _Preservation(owner, target);
      });
  @override
  Future<void> finishPreservation() =>
      owner._call(() => owner._target!.finishPreservation());
  @override
  Future<void> cancel() => owner.cancel();
  @override
  Future<void> close() => owner.close();
}

final class _Preservation implements ExperimentalPreservationTarget {
  _Preservation(this.owner, this.target);
  final ExperimentalAndroidAdoptionMigrationPorts owner;
  final ExperimentalPreservationTarget target;
  @override
  Object get storageScope {
    owner._check();
    return target.storageScope;
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      owner._call(() => target.installObject(id, bytes));
  @override
  Stream<Uint8List> readObject(Uint8List id) =>
      owner._stream(() => target.readObject(id));
}

/// Key-free native callbacks. Register this separate cleanup owner with Session:
/// pair.close happens BEFORE these later reads/publications, so Session must
/// await this bundle.close AND sourceStore.close ACK before global root cancel.
/// No callback here closes/cancels either root or the borrowed source store.
final class ExperimentalAndroidWalletAdoptionCallbacks {
  ExperimentalAndroidWalletAdoptionCallbacks({
    required this.targetRootPort,
    MethodChannel? metadataChannel,
  }) : _metadata = ExperimentalAndroidUntrustedWalletStateClient(
         channel: metadataChannel,
       );
  final ExperimentalAndroidRootCustody targetRootPort;
  final ExperimentalAndroidUntrustedWalletStateClient _metadata;
  bool _closed = false;
  Future<void>? _closing;
  final _pending = <Future<void>>{};
  void _check() {
    if (_closed) throw StateError('Adoption callbacks closed');
  }

  Future<T> _call<T>(Future<T> Function() start) async {
    _check();
    if (_pending.isNotEmpty) {
      throw StateError('Another adoption callback is pending');
    }
    final done = Completer<void>();
    _pending.add(done.future);
    return Future<T>.sync(start)
        .then((value) {
          _check();
          return value;
        })
        .whenComplete(() {
          _pending.remove(done.future);
          done.complete();
        });
  }

  Future<ExperimentalAdoptionRawState> _read(
    String locator,
    Uint8List store,
  ) async {
    await _metadata.retryWalletSelectionCleanup();
    _check();
    final state = await _metadata.readRetainedWalletState(
      enrollment: locator,
      storeId: store,
    );
    _check();
    return ExperimentalAdoptionRawState(state.record, state.head);
  }

  Future<ExperimentalAdoptionRawState> readGuard(
    ExperimentalWalletSelectionGuard guard,
  ) => _call(() => _read(_hex(guard.locator), guard.storeId));
  Future<ExperimentalAdoptionRawState> readTargetState(String locator) =>
      _call(() {
        final store = targetRootPort.storeId;
        if (locator != targetRootPort.enrollmentId || store == null) {
          throw StateError('Foreign adoption target');
        }
        return _read(locator, store);
      });
  Future<bool> reconcileExpectedEnrollment(Uint8List expected) =>
      _call(() => targetRootPort.reconcileEnrollmentPublication(expected));
  Future<Uint8List?> readSelection() => _call(() async {
    await targetRootPort.retryWalletSelectionCleanup();
    _check();
    final bytes = await targetRootPort.readWalletSelection();
    _check();
    return bytes;
  });
  Future<void> publishSelection(Uint8List? expected, Uint8List next) => _call(
    () => targetRootPort.publishWalletSelection(expected: expected, next: next),
  );
  Future<void> close() {
    _closed = true;
    final existing = _closing;
    if (existing != null) return existing;
    final done = Completer<void>();
    _closing = done.future;
    _close().then(
      (_) => done.complete(),
      onError: (Object e, StackTrace s) {
        _closing = null;
        done.completeError(e, s);
      },
    );
    return done.future;
  }

  Future<void> _close() async {
    // Metadata cleanup ACK is required even if the last callback failed/timed
    // out. No failed close or pending local body is discarded for replacement.
    await Future.wait<void>([
      _metadata.close(),
      ..._pending.toList(),
    ], eagerError: true).timeout(const Duration(seconds: 6));
  }
}
