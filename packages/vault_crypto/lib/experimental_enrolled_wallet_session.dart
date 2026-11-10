/// Key-owning application session over enrolled storage; experimental only.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_document_import.dart';
import 'experimental_synthetic_enrollment_probe.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_documents.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// No root/content key getter. Metadata callers must clear their own UI caches
/// on lock; previously returned strings cannot be erased by this owner. Caller
/// owns the lifecycle registration exclusively and awaits close before unlocking
/// another session through the same native ownership context.
final class ExperimentalEnrolledWalletSession {
  ExperimentalEnrolledWalletSession._(
    this._sodium,
    this._root,
    this._vault,
    this._store,
    this._port,
    this._register,
    this._onLocked,
  );
  final SodiumSumo _sodium;
  final SecureKey _root;
  final Uint8List _vault;
  final ExperimentalSyntheticCiphertextStore _store;
  final ExperimentalEnrollmentRootPort _port;
  final void Function(void Function()? revoke) _register;
  final void Function()? _onLocked;
  void Function()? _child;
  bool _closed = false, _busy = false;
  Future<void>? _closing;
  Object? _revocationError;
  StackTrace? _revocationTrace;
  bool get isClosed => _closed;
  bool get isBusy => _busy;
  void _check() {
    if (_closed) throw StateError('Vault session locked');
  }

  void _revoke() {
    if (_closed) return;
    _closed = true;
    try {
      _child?.call();
    } catch (error, trace) {
      _revocationError = error;
      _revocationTrace = trace;
    }
    try {
      _root.dispose();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
    try {
      _onLocked?.call();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
  }

  void _childRegistration(void Function()? callback) {
    _child = callback;
    if (_closed) callback?.call();
  }

  Future<T> _run<T>(
    Future<T> Function() action, {
    bool mutating = false,
  }) async {
    _check();
    if (_busy) throw StateError('Another wallet operation is active');
    _busy = true;
    var succeeded = false;
    try {
      final value = await action();
      succeeded = true;
      _check();
      return value;
    } catch (error, trace) {
      final failure = mutating && succeeded
          ? ExperimentalCommitOutcomeUnknown(error)
          : error;
      if (failure is ExperimentalCommitOutcomeUnknown) {
        try {
          await close();
        } catch (cleanup) {
          throw ExperimentalCommitOutcomeUnknown((
            publication: failure,
            cleanup: cleanup,
          ));
        }
      }
      Error.throwWithStackTrace(failure, trace);
    } finally {
      _child = null;
      _busy = false;
    }
  }

  static Future<ExperimentalEnrolledWalletSession> unlock({
    required ExperimentalEnrollmentRootPort port,
    required String locator,
    required void Function(void Function()? revoke) registerKeyRevocation,
    void Function()? onLocked,
  }) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator))
      throw ArgumentError('Invalid enrollment locator');
    final sodium = await SodiumSumoInit.init();
    SecureKey? root;
    ExperimentalSyntheticCiphertextStore? store;
    ExperimentalEnrolledWalletSession? session;
    var active = true;
    void revoke() {
      active = false;
      root?.dispose();
      root = null;
      session?._revoke();
    }

    void check() {
      if (!active) throw StateError('Unlock revoked');
    }

    try {
      registerKeyRevocation(revoke);
      check();
      final encoded = await port.loadEnrollment(locator);
      check();
      final boot = ExperimentalDeviceEnrollment.inspect(encoded),
          expectedStore = port.storeId;
      if (_hex(boot.enrollmentId) != locator || expectedStore == null)
        throw const FormatException('Enrollment binding mismatch');
      final recovered = await port.unwrap(boot.wrappedRoot, boot.vaultId);
      try {
        check();
        if (recovered.length != 32) throw const FormatException('Root bounds');
        root = sodium.secureCopy(recovered);
      } finally {
        recovered.fillRange(0, recovered.length, 0);
      }
      ExperimentalDeviceEnrollment.open(
        sodium: sodium,
        rootKey: root!,
        encoded: encoded,
        expectedVaultId: boot.vaultId,
        expectedEnrollmentId: boot.enrollmentId,
        expectedKeyId: boot.keyId,
        expectedStoreId: expectedStore,
      );
      check();
      store = await port.openStore(create: false);
      check();
      session = ExperimentalEnrolledWalletSession._(
        sodium,
        root!,
        boot.vaultId,
        store,
        port,
        registerKeyRevocation,
        onLocked,
      );
      root = null;
      store.onRevoked = session._revoke;
      registerKeyRevocation(session._revoke);
      session._check();
      await session.documents();
      session._check();
      return session;
    } catch (error) {
      try {
        if (session != null) {
          await session.close();
        } else {
          await store?.close();
          await port.close();
        }
      } finally {
        root?.dispose();
        registerKeyRevocation(null);
      }
      rethrow;
    }
  }

  Future<ExperimentalDocumentList> documents({
    String query = '',
    String? personId,
    Map<String, String> personLabels = const {},
    bool newestFirst = true,
  }) => _run(
    () => readExperimentalWalletDocuments(
      sodium: _sodium,
      rootKey: _root,
      vaultId: _vault,
      store: _store,
      registerKeyRevocation: _childRegistration,
      query: query,
      personId: personId,
      personLabels: personLabels,
      newestFirst: newestFirst,
    ),
  );

  Future<ExperimentalImportedDocument> importDocument({
    required Stream<Uint8List> plaintext,
    required String sourceDisplayName,
    String? friendlyName,
    required ExperimentalDocumentKind kind,
    required Set<String> personIds,
    required Set<String> knownPeople,
  }) => _run(
    () => importExperimentalDocument(
      sodium: _sodium,
      rootKey: _root,
      vaultId: _vault,
      store: _store,
      plaintext: plaintext,
      sourceDisplayName: sourceDisplayName,
      friendlyName: friendlyName,
      kind: kind,
      personIds: personIds,
      knownPeople: knownPeople,
      registerKeyRevocation: _childRegistration,
    ),
    mutating: true,
  );

  Future<void> deleteDocument({
    required Uint8List documentId,
    required Uint8List reviewedHead,
  }) => _run(
    () => deleteExperimentalDocument(
      sodium: _sodium,
      rootKey: _root,
      vaultId: _vault,
      store: _store,
      documentId: documentId,
      expectedHead: reviewedHead,
      registerKeyRevocation: _childRegistration,
    ),
    mutating: true,
  );

  /// Revokes keys synchronously; future completes after native cancellation and
  /// owned-handle release. Failed cleanup can be explicitly retried; never erase.
  Future<void> close() {
    final pending = _closing;
    if (pending != null) return pending;
    final completed = Completer<void>();
    _closing = completed.future;
    _revoke();
    () async {
      Object? failure = _revocationError;
      StackTrace? trace = _revocationTrace;
      try {
        await _store.cancel();
      } catch (error, stack) {
        failure = error;
        trace = stack;
      }
      try {
        await _store.close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
      try {
        await _port.close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
      try {
        _register(null);
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
      if (failure != null) {
        _closing = null;
        completed.completeError(failure, trace);
      } else {
        completed.complete();
      }
    }();
    return completed.future;
  }
}
