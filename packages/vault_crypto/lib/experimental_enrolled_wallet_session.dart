/// Key-owning application session over enrolled storage; experimental only.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_persistent_index.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_archive_acquisition.dart';
import 'experimental_archive_export.dart';
import 'experimental_document_import.dart';
import 'experimental_history_budget.dart';
import 'experimental_session_cleanup.dart';
import 'experimental_retained_backup.dart';
import 'experimental_recovery_envelope.dart';
import 'experimental_recovery_candidate.dart';
import 'experimental_recovery_kit.dart';
import 'experimental_recovery_registry.dart';
import 'experimental_public_recovery_envelope.dart';
import 'experimental_synthetic_enrollment_probe.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_documents.dart';
import 'experimental_document_view.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_original_document_copy.dart';
import 'experimental_catalog_original_source.dart';
import 'experimental_paged_original_source.dart';
import 'experimental_paged_backup.dart';
import 'experimental_paged_manifest.dart';
import 'experimental_paged_manifest_cipher.dart'
    show ExperimentalPagedOpeningCleanupRequired;
import 'experimental_persistent_index_session.dart';
import 'experimental_wallet_adoption.dart';
import 'experimental_wallet_selection.dart';
import 'experimental_wallet_preference.dart';
import 'experimental_pending_wallet_selection.dart';
import 'experimental_retained_history.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Retain this cleanup-only capability after a failed opening. It cannot read
/// metadata/keys, unlock, mutate or publish a wallet.
sealed class ExperimentalOpeningWalletCleanup {
  ExperimentalOpeningWalletCleanup._();
  void revoke();
  Future<void> close();
}

final class _OpeningWalletCleanup extends ExperimentalOpeningWalletCleanup {
  _OpeningWalletCleanup(this._revoke, this._release) : super._();
  final void Function() _revoke;
  final Future<void> Function() _release;
  Future<void>? _closing;
  @override
  void revoke() => _revoke();
  @override
  Future<void> close() {
    final pending = _closing;
    if (pending != null) return pending;
    final completion = Completer<void>();
    _closing = completion.future;
    Future.sync(_release).then(
      completion.complete,
      onError: (Object error, StackTrace trace) {
        _closing = null;
        completion.completeError(error, trace);
      },
    );
    return completion.future;
  }
}

final class ExperimentalWalletOpenCleanupRequired implements Exception {
  ExperimentalWalletOpenCleanupRequired._(
    this.cause,
    this.cleanupError,
    this.cleanup,
  );
  final Object cause, cleanupError;
  final ExperimentalOpeningWalletCleanup cleanup;
  @override
  String toString() =>
      'Wallet opening failed; retain its cleanup owner and retry release';
}

/// No root/content key getter. Metadata callers must clear their own UI caches
/// on lock; previously returned strings cannot be erased by this owner. Caller
/// owns the lifecycle registration exclusively and awaits close before unlocking
/// another session through the same native ownership context.
final class _OriginalReadSource implements ExperimentalCiphertextSource {
  _OriginalReadSource(this.store, this.read);
  final ExperimentalSyntheticCiphertextStore store;
  final Stream<Uint8List> Function(Uint8List) read;
  @override
  void Function()? get onRevoked => store.onRevoked;
  @override
  set onRevoked(void Function()? callback) => store.onRevoked = callback;
  @override
  Future<Uint8List?> readHead() => store.readHead();
  @override
  Stream<Uint8List> readObject(Uint8List id) => read(id);
}

// Expected root-release deferral still lets the existing cleanup ledger revoke
// active operation children synchronously; it is not a reported cleanup defect.
final class _DeferredSelectionRootRelease implements Exception {
  const _DeferredSelectionRootRelease();
}

/// Strict optional startup selection. Native entry MUST provide this whenever
/// a selection record is present; null unlock preserves the no-selection route.
/// Constructor performs no IO, copies raw bytes, and grants no MAC authority.
/// readGuard returns actual raw source metadata; close joins this exact shared
/// callback owner without cancelling/closing the global root domain.
final class ExperimentalEnrolledSelectionGuard {
  ExperimentalEnrolledSelectionGuard({
    required Uint8List selection,
    required this.readGuard,
    required this.closeMetadataCallbacks,
    this.beforeStoreRelease,
  }) : _raw = _copy(selection);
  factory ExperimentalEnrolledSelectionGuard.withMetadataOwner({
    required ExperimentalEnrolledSelectionGuard guard,
    required Future<void> Function() close,
  }) => ExperimentalEnrolledSelectionGuard(
    selection: guard._raw,
    readGuard: guard.readGuard,
    beforeStoreRelease: close,
    closeMetadataCallbacks: () => Future.wait<void>([
      Future<void>.sync(guard.closeMetadataCallbacks),
      Future<void>.sync(close),
    ]).then<void>((_) {}),
  );
  final Future<void> Function()? beforeStoreRelease;
  static Uint8List _copy(Uint8List bytes) {
    if (bytes.length != ExperimentalWalletSelection.encodedBytes)
      throw ArgumentError('Selection record bounds');
    return Uint8List.fromList(bytes);
  }

  final Uint8List _raw;
  final Future<ExperimentalAdoptionRawState> Function(
    ExperimentalWalletSelectionGuard,
  )
  readGuard;
  final Future<void> Function() closeMetadataCallbacks;
  Uint8List get rawSelection => Uint8List.fromList(_raw);
}

/// Trusted platform bundle. Constructor/factory perform no IO. The factory
/// borrows opaque ciphertext capabilities only, never R0 or content keys. Ownership
/// of the fresh target transfers after session preflight, before factory invocation.
final class ExperimentalEnrolledAdoptionPorts {
  ExperimentalEnrolledAdoptionPorts({
    required this.freshTargetPort,
    required this.prepareMigration,
    required this.readSelection,
    required this.readGuard,
    required this.readTargetState,
    required this.reconcileExpectedEnrollment,
    required this.publishSelection,
    this.closeMetadataCallbacks,
    this.controlTimeout = const Duration(seconds: 6),
    this.now,
  });
  final ExperimentalEnrollmentRootPort freshTargetPort;
  final ExperimentalAdoptionMigrationPorts Function(
    ExperimentalSyntheticCiphertextStore source,
    ExperimentalEnrollmentRootPort freshTarget,
  )
  prepareMigration;
  final Future<Uint8List?> Function() readSelection;
  final Future<ExperimentalAdoptionRawState> Function(
    ExperimentalWalletSelectionGuard,
  )
  readGuard;
  final Future<ExperimentalAdoptionRawState> Function(String) readTargetState;
  final Future<bool> Function(Uint8List) reconcileExpectedEnrollment;
  final Future<void> Function(Uint8List?, Uint8List) publishSelection;
  final Future<void> Function()? closeMetadataCallbacks;
  final Duration controlTimeout;
  final DateTime Function()? now;
}

final class _AdoptionSourceBinding {
  _AdoptionSourceBinding(Uint8List record, Uint8List locator, Uint8List store)
    : record = Uint8List.fromList(record),
      locator = Uint8List.fromList(locator),
      store = Uint8List.fromList(store);
  final Uint8List record, locator, store;
}

/// Cleanup-only retry handle. Checkpoint and cause type are public; neither the
/// private adoption owner nor the session's root/ciphertext capabilities escape.
final class ExperimentalEnrolledAdoptionCleanupRequired implements Exception {
  ExperimentalEnrolledAdoptionCleanupRequired._(this._session, this.causeType);
  final ExperimentalEnrolledWalletSession _session;
  final String causeType;
  ExperimentalAdoptionCheckpoint? get checkpoint => _session.adoptionCheckpoint;
  Future<void> retryClose() => _session.close();
  @override
  String toString() => 'Enrolled adoption cleanup remains owned; retry close';
}

/// Metadata-only trusted adapter. Ordered reads and close ACK must satisfy the
/// preference journal contract; they never close the session's store/root ports.
final class ExperimentalEnrolledPreferencePorts {
  ExperimentalEnrolledPreferencePorts({
    required this.readSelection,
    required this.publishSelection,
    required this.closeMetadataCallbacks,
    this.controlTimeout = const Duration(seconds: 6),
    this.now,
    this.readPendingHint,
    this.clearPendingHint,
  });
  final Future<Uint8List?> Function() readSelection;
  final Future<void> Function(Uint8List?, Uint8List) publishSelection;
  final Future<void> Function() closeMetadataCallbacks;
  final Future<Uint8List?> Function()? readPendingHint;
  final Future<void> Function(Uint8List)? clearPendingHint;
  final Duration controlTimeout;
  final DateTime Function()? now;
}

/// Cleanup capability only. The preference owner and borrowed root stay private.
final class ExperimentalEnrolledPreferenceCleanupRequired implements Exception {
  ExperimentalEnrolledPreferenceCleanupRequired._(this._session);
  final ExperimentalEnrolledWalletSession _session;
  ExperimentalWalletPreferenceCheckpoint? get checkpoint =>
      _session.preferenceCheckpoint;
  Future<void> retryClose() => _session.close();
  @override
  String toString() => 'Preferred wallet cleanup remains owned; retry close';
}

// Allocated before the preference owner's first IO. The exact verification
// future and all app-owned key/retry capabilities survive revoke and late errors.
final class _EnrolledPreferenceVerifier
    implements ExperimentalWalletPreferenceVerifier {
  _EnrolledPreferenceVerifier(this.session, this.kind, [this.pendingHint]);
  final ExperimentalEnrolledWalletSession session;
  final ExperimentalWalletSelectionKind kind;
  final ExperimentalPendingWalletSelection? pendingHint;
  ExperimentalPagedWalletSession? _paged;
  ExperimentalWalletCatalogSession? _catalog;
  final _children = <void Function()>{};
  final _asyncChildren = <Future<void> Function()>{};
  void _registerVerificationCleanup(
    Future<void> Function() close,
    bool retain,
  ) {
    if (retain) {
      _asyncChildren.add(close);
    } else {
      _asyncChildren.remove(close);
    }
  }

  Future<void>? _verification;
  bool _revoked = false;
  void _check() {
    if (_revoked) throw StateError('Preference verification revoked');
    session._check();
  }

  void _register(void Function()? callback) {
    // Unregistration acknowledges only this exact most-recent child.
    if (callback == null) {
      final previous = _currentChild;
      if (previous != null) _children.remove(previous);
      _currentChild = null;
    } else {
      _children.add(callback);
      _currentChild = callback;
      if (_revoked) callback();
    }
  }

  void Function()? _currentChild;
  @override
  Future<void> verify(Uint8List expectedHead) {
    if (_verification != null || _revoked)
      throw StateError('Preference verifier is one-shot');
    return _verification = Future<void>.sync(() => _verify(expectedHead));
  }

  Future<void> _verify(Uint8List head) async {
    try {
      _check();
      final s = session;
      final hint = pendingHint;
      final requireGenesis =
          kind == ExperimentalWalletSelectionKind.create ||
          hint?.kind == ExperimentalPendingWalletSelectionKind.create;
      if (hint != null &&
          !s._sodium.memcmp(
            hint.verifiedHeadSha256,
            Uint8List.fromList(crypto.sha256.convert(head).bytes),
          ))
        throw StateError('Pending review head changed');
      if (head[4] == 2) {
        _paged = ExperimentalPagedWalletSession.open(
          sodium: s._sodium,
          rootKey: s._root,
          vaultId: s._vault,
        );
        _check();
        final proof = await _paged!.verifyTraversal(
          head: head,
          publishedHead: head,
          source: s._store,
          checkCurrent: _check,
          legacyRootKey: s._root,
          registerKeyRevocation: _register,
          registerVerificationCleanup: _registerVerificationCleanup,
        );
        _check();
        _paged!.requireTraversal(
          proof,
          source: s._store,
          head: head,
          publishedHead: head,
        );
        if (requireGenesis &&
            (proof.recordCount != 0 ||
                proof.historySnapshots != 1 ||
                proof.parentHead != null))
          throw StateError('CREATE requires empty genesis');
      } else {
        final cut = await verifyExperimentalRetainedHistory(
          sodium: s._sodium,
          rootKey: s._root,
          vaultId: s._vault,
          head: head,
          readObject: s._store.readObject,
          checkActive: _check,
          registerKeyRevocation: _register,
          registerVerificationCleanup: _registerVerificationCleanup,
        );
        _check();
        if (requireGenesis) {
          _catalog = ExperimentalWalletCatalogSession.open(
            sodium: s._sodium,
            rootKey: s._root,
            vaultId: s._vault,
          );
          final catalog = _catalog!.openCatalog(
            _catalog!.openHead(head),
            cut.snapshots.first.catalog,
          );
          if (cut.snapshots.length != 1 ||
              _catalog!.parentHead(catalog) != null ||
              _catalog!.documents(catalog).isNotEmpty)
            throw StateError('CREATE requires empty genesis');
        }
      }
      _check();
    } on ExperimentalPagedOpeningCleanupRequired catch (error) {
      _children.add(error.retryClose);
      rethrow;
    } on ExperimentalCatalogOpeningCleanupRequired catch (error) {
      _children.add(error.retryClose);
      rethrow;
    } on ExperimentalPagedLegacyCleanupRequired catch (error) {
      _children.add(error.retryClose);
      rethrow;
    }
  }

  void _closeKeys() {
    Object? failure;
    StackTrace? trace;
    void attempt(void Function() close) {
      try {
        close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }

    for (final child in _children.toList()) {
      attempt(() {
        child();
        _children.remove(child);
      });
    }
    attempt(() {
      _catalog?.close();
      _catalog = null;
    });
    attempt(() {
      _paged?.close();
      _paged = null;
    });
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
  }

  @override
  void revoke() {
    _revoked = true;
    _closeKeys();
  }

  @override
  Future<void> close() async {
    _revoked = true;
    // Actual store close, when cancellation needs it, precedes this join in
    // Session.close. A successful metadata ACK cannot replace verify settlement.
    final verification = _verification;
    if (verification != null) {
      try {
        await verification;
      } catch (_) {
        /* Outcome is reported by run. */
      }
    }
    Object? failure;
    StackTrace? trace;
    for (final child in _asyncChildren.toList()) {
      try {
        await child();
        _asyncChildren.remove(child);
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    try {
      _closeKeys();
    } catch (error, stack) {
      failure ??= error;
      trace ??= stack;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }
}

final class ExperimentalEnrolledWalletSession {
  ExperimentalEnrolledWalletSession._(
    this._sodium,
    SecureKey root,
    this._vault,
    this._store,
    this._port,
    this._register,
    this._onLocked,
    this._enableAppend,
    this._adoptionSource,
    ExperimentalEnrolledSelectionGuard? selectionGuard,
  ) : _root = root,
      _selectionGuard = selectionGuard,
      _selectionMetadataJoined = selectionGuard == null {
    _keyCleanup = ExperimentalSessionCleanup(
      disposeRoot: () {
        // Persistent borrowed page sessions must join before root release, including
        // failed-close retries. Operation children never own this persistent pair.
        _requireAdoptionJoined();
        if (_preference != null && !_preference!.isReleased)
          throw const _DeferredSelectionRootRelease();
        _closeAppend();
        _closeSelectionKeys();
        if (!_selectionMetadataJoined)
          throw const _DeferredSelectionRootRelease();
        root.dispose();
      },
    );
  }
  final SodiumSumo _sodium;
  final SecureKey _root;
  final Uint8List _vault;
  final ExperimentalSyntheticCiphertextStore _store;
  final ExperimentalEnrollmentRootPort _port;
  final void Function(void Function()? revoke) _register;
  final void Function()? _onLocked;
  late final ExperimentalSessionCleanup _keyCleanup;
  final bool _enableAppend;
  ExperimentalPagedWalletSession? _appendPagedKeys;
  ExperimentalPagedOpeningCleanupRequired? _appendOpeningCleanup;
  ExperimentalPagedAppendOwner? _appendOwner;
  bool _appendCleanupRequired = false;
  void _closeAppend() {
    _appendOwner?.close();
    _appendOwner = null;
    Object? failure;
    StackTrace? trace;
    try {
      _appendOpeningCleanup?.retryClose();
      _appendOpeningCleanup = null;
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    try {
      _appendPagedKeys?.close();
      _appendPagedKeys = null;
    } catch (error, stack) {
      failure ??= error;
      trace ??= stack;
    }
    _appendCleanupRequired = failure != null;
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  Future<ExperimentalPagedAppendOwner?> _appendForImport({
    required bool eligible,
  }) async {
    _check();
    if (!_enableAppend ||
        !eligible ||
        _store is! ExperimentalAppendLeaseStore) {
      _closeAppend();
      return null;
    }
    final head = await _store.readHead();
    _check();
    if (head == null || head.length != 129 || head[4] != 2) {
      _closeAppend();
      return null;
    }
    final current = _appendOwner;
    if (current != null && !current.isClosed) {
      await current.requireImportContext(
        store: _store,
        vaultId: _vault,
        head: head,
      );
      _check();
      return current;
    }
    _closeAppend();
    try {
      _appendPagedKeys = ExperimentalPagedWalletSession.open(
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
      );
      final owner = await _appendPagedKeys!.seedAppend(
        store: _store,
        head: head,
        checkCurrent: _check,
        legacyRootKey: _root,
        registerKeyRevocation: _childRegistration,
      );
      _check();
      _appendOwner = owner;
      return owner;
    } on ExperimentalPagedOpeningCleanupRequired catch (error) {
      _appendOpeningCleanup = error;
      _appendCleanupRequired = true;
      rethrow;
    } catch (_) {
      _closeAppend();
      rethrow;
    }
  }

  void _requirePendingHintTarget(ExperimentalPendingWalletSelection hint) {
    if (!_sodium.memcmp(hint.locator, _adoptionSource.locator) ||
        !_sodium.memcmp(hint.storeId, _adoptionSource.store) ||
        !_sodium.memcmp(
          hint.enrollmentSha256,
          Uint8List.fromList(
            crypto.sha256.convert(_adoptionSource.record).bytes,
          ),
        ))
      throw StateError('Pending review differs from authenticated enrollment');
  }

  /// Forgetting an untrusted hint for an already selected wallet confers no
  /// restore/closure proof. Normal current selection MAC/guard authentication
  /// MUST already have succeeded; raw custody bytes alone cannot satisfy this.
  Future<void> verifySelectedPendingHint({
    required ExperimentalPendingWalletSelection hint,
    required Uint8List actualSelection,
  }) => _run(() async {
    _requirePendingHintTarget(hint);
    final guard = _selectionGuard, proof = _selectionProof;
    if (guard == null ||
        proof == null ||
        !_sodium.memcmp(actualSelection, guard._raw))
      throw StateError('No exact authenticated current selection');
    final target = proof.record.target;
    if (!_sodium.memcmp(target.locator, hint.locator) ||
        !_sodium.memcmp(target.storeId, hint.storeId) ||
        !_sodium.memcmp(target.enrollmentSha256, hint.enrollmentSha256))
      throw StateError('Selected wallet differs from pending review');
  });

  Future<void> _clearKnownPendingHint(
    ExperimentalPendingWalletSelection hint,
    ExperimentalEnrolledPreferencePorts ports,
  ) async {
    final read = ports.readPendingHint, clear = ports.clearPendingHint;
    if (read == null || clear == null)
      throw StateError('Pending hint metadata owner unavailable');
    final expected = hint.encode();
    final actual = await read();
    _check();
    if (actual == null)
      return; // Exact readback reconciles a lost prior clear ACK.
    if (!_sodium.memcmp(actual, expected))
      throw StateError('Pending hint changed; preserve it');
    try {
      await clear(expected);
    } catch (_) {
      final after = await read();
      _check();
      if (after != null)
        throw StateError('Pending clear requires reconciliation');
    }
    _check();
  }

  ExperimentalWalletPreference? _preference;
  ExperimentalPendingWalletSelection? _preferenceHint;
  ExperimentalEnrolledPreferencePorts? _preferencePorts;
  ExperimentalWalletPreferenceCheckpoint? _lastPreferenceCheckpoint;
  ExperimentalWalletPreferenceCheckpoint? get preferenceCheckpoint =>
      _preference?.checkpoint ?? _lastPreferenceCheckpoint;

  /// Explicit CREATE/RESTORE only; never exports root or accepts caller target
  /// hints. RESTORE's predecessor is opaque SHA-256, not old-root authentication.
  /// Unknown publication remains owned for read-only reconcile or session close.
  /// A pending hint is only a constraint on the private authenticated target.
  /// expectedPreviousSelectionSha256 is supplied ONLY after a fresh explicit
  /// conflict confirmation; it overrides only the hint's stale predecessor and
  /// is rechecked against the actual initial journal read before its exact CAS.
  Future<ExperimentalWalletPreferenceResult> publishPreferredWallet({
    required ExperimentalWalletSelectionKind kind,
    required ExperimentalEnrolledPreferencePorts ports,
    ExperimentalPendingWalletSelection? pendingHint,
    Uint8List? expectedPreviousSelectionSha256,
  }) async {
    _check();
    final previousOverride = expectedPreviousSelectionSha256 == null
        ? null
        : Uint8List.fromList(expectedPreviousSelectionSha256);
    if (previousOverride != null &&
        (pendingHint == null ||
            kind != ExperimentalWalletSelectionKind.restore ||
            previousOverride.length != 32 ||
            previousOverride.every((b) => b == 0)))
      throw ArgumentError('Fresh explicit conflict confirmation bounds');
    if (kind == ExperimentalWalletSelectionKind.migrate)
      throw ArgumentError('Use adoption for migration');
    if (isBusy || _adoptionBarrier || _adoption != null)
      throw StateError('Another wallet operation is active');
    _busy = true;
    try {
      if (_selectionGuard != null) await _verifySelectionGuards();
      _check();
      if (pendingHint != null) _requirePendingHintTarget(pendingHint);
      final verifier = _EnrolledPreferenceVerifier(this, kind, pendingHint);
      var previousObserved = false;
      final owner = ExperimentalWalletPreference(
        sodium: _sodium,
        rootKey: _root,
        target: ExperimentalWalletSelectionTarget(
          locator: _adoptionSource.locator,
          vaultId: _vault,
          storeId: _adoptionSource.store,
          enrollmentSha256: Uint8List.fromList(
            crypto.sha256.convert(_adoptionSource.record).bytes,
          ),
        ),
        targetStore: _store,
        verifier: verifier,
        readSelection: () async {
          final raw = await ports.readSelection();
          if (pendingHint != null && !previousObserved) {
            previousObserved = true;
            if (!_sodium.memcmp(
              previousOverride ?? pendingHint.observedSelectionSha256,
              ExperimentalPendingWalletSelection.observedSelectionDigest(raw),
            ))
              throw StateError(
                'Saved wallet choice changed; fresh review required',
              );
            final actualHint = await ports.readPendingHint?.call();
            _check();
            if (actualHint == null ||
                !_sodium.memcmp(actualHint, pendingHint.encode()))
              throw StateError('Pending wallet review changed');
          }
          return raw;
        },
        publishSelection: ports.publishSelection,
        closeMetadataCallbacks: ports.closeMetadataCallbacks,
        checkCurrent: _check,
        nextOperationId: () => _sodium.randombytes.buf(16),
        kind: kind,
        controlTimeout: ports.controlTimeout,
        now: ports.now,
      );
      _preferenceHint = pendingHint;
      _preferencePorts = ports;
      _preference = owner; // Sole owner, before first IO/reentrant callback.
      try {
        final result = await owner.run(
          registerOwner: (registered) {
            if (!identical(registered, _preference))
              throw StateError('Preference ownership changed');
          },
        );
        if (pendingHint != null) {
          try {
            await _clearKnownPendingHint(pendingHint, ports);
          } catch (_) {
            throw ExperimentalWalletPreferenceNeedsReconciliation(
              owner.checkpoint,
            );
          }
        }
        await owner.close();
        _lastPreferenceCheckpoint = owner.checkpoint;
        _preference = null;
        _preferenceHint = null;
        _preferencePorts = null;
        if (_closed)
          throw ExperimentalWalletPreferenceNeedsReconciliation(
            owner.checkpoint,
          );
        _check();
        return result;
      } catch (error, stack) {
        _lastPreferenceCheckpoint = owner.checkpoint;
        if (error is ExperimentalWalletPreferenceNeedsReconciliation)
          Error.throwWithStackTrace(error, stack);
        // Cleanup errors never expose the service owner/ciphertext capabilities.
        if (error is ExperimentalWalletPreferenceCleanupRequired)
          throw ExperimentalEnrolledPreferenceCleanupRequired._(this);
        try {
          await owner.close();
          _preference = null;
          _preferenceHint = null;
          _preferencePorts = null;
        } catch (_) {
          throw ExperimentalEnrolledPreferenceCleanupRequired._(this);
        }
        Error.throwWithStackTrace(error, stack);
      }
    } finally {
      _busy = false;
    }
  }

  /// Read-only reconciliation of the exact attempted CAS; never republish.
  Future<ExperimentalWalletPreferenceResult> reconcilePreferredWallet() async {
    _check();
    final owner = _preference;
    if (_busy || owner == null) throw StateError('No preference to reconcile');
    _busy = true;
    try {
      // A lost hint CLEAR may fence ordinary selection RPCs in custody. Resolve
      // only its actual metadata effect before the read-only preference check.
      if (_preferenceHint != null)
        await _preferencePorts?.readPendingHint?.call();
      final result = await owner.reconcile();
      final hint = _preferenceHint;
      if (hint != null) await _clearKnownPendingHint(hint, _preferencePorts!);
      await owner.close();
      _lastPreferenceCheckpoint = owner.checkpoint;
      _preference = null;
      _preferenceHint = null;
      _preferencePorts = null;
      if (_closed)
        throw ExperimentalWalletPreferenceNeedsReconciliation(owner.checkpoint);
      _check();
      return result;
    } on ExperimentalWalletPreferenceCleanupRequired {
      throw ExperimentalEnrolledPreferenceCleanupRequired._(this);
    } finally {
      _busy = false;
    }
  }

  final ExperimentalEnrolledSelectionGuard? _selectionGuard;
  ExperimentalAuthenticatedWalletSelection? _selectionProof;
  ExperimentalWalletSelectionCleanupRequired? _selectionKeyCleanup;
  bool _selectionMetadataJoined;
  Future<void>? _selectionClosing;
  final _selectionWaiters = <Completer<ExperimentalAdoptionRawState>>{};
  Future<ExperimentalAdoptionRawState> _readSelectionGuard(
    ExperimentalEnrolledSelectionGuard owner,
    ExperimentalWalletSelectionGuard guard,
  ) async {
    final waiter = Completer<ExperimentalAdoptionRawState>();
    _selectionWaiters.add(waiter);
    Future<ExperimentalAdoptionRawState>.sync(() => owner.readGuard(guard))
        .then(
          (raw) {
            if (!waiter.isCompleted) waiter.complete(raw);
          },
          onError: (Object error, StackTrace stack) {
            if (!waiter.isCompleted) waiter.completeError(error, stack);
          },
        );
    try {
      return await waiter.future;
    } finally {
      _selectionWaiters.remove(waiter);
    }
  }

  void _closeSelectionKeys() {
    _selectionKeyCleanup?.close();
    _selectionKeyCleanup = null;
  }

  Future<void> _closeSelectionMetadata() {
    if (_selectionMetadataJoined) return Future.value();
    final existing = _selectionClosing;
    if (existing != null) return existing;
    final complete = Completer<void>();
    _selectionClosing = complete.future;
    () async {
      try {
        if (!_storeReleased)
          throw StateError(
            'Source store must ACK before selection metadata join',
          );
        await _selectionGuard!.closeMetadataCallbacks();
        _selectionMetadataJoined = true;
        complete.complete();
      } catch (error, stack) {
        complete.completeError(error, stack);
      } finally {
        _selectionClosing = null;
      }
    }();
    return complete.future;
  }

  Future<void> _verifySelectionGuards() async {
    final selected = _selectionGuard;
    if (selected == null) return;
    final epoch = _sessionEpoch;
    void check() {
      _check();
      if (epoch != _sessionEpoch)
        throw StateError('Selection session epoch changed');
    }

    Uint8List sha(Uint8List bytes) =>
        Uint8List.fromList(crypto.sha256.convert(bytes).bytes);
    try {
      check();
      final proof = _selectionProof ??= ExperimentalWalletSelection.open(
        sodium: _sodium,
        rootKey: _root,
        encoded: selected._raw,
        expectedTarget: ExperimentalWalletSelectionTarget(
          locator: _adoptionSource.locator,
          vaultId: _vault,
          storeId: _adoptionSource.store,
          enrollmentSha256: sha(_adoptionSource.record),
        ),
        checkActive: check,
      );
      check();
      for (final guard in proof.record.guards) {
        check();
        final actual = await _readSelectionGuard(selected, guard);
        check();
        if (!_sodium.memcmp(sha(actual.enrollment), guard.enrollmentSha256) ||
            !_sodium.memcmp(sha(actual.head), guard.reviewedHeadSha256))
          throw StateError(
            'Retained selected source changed; reconcile before opening',
          );
      }
      check();
    } on ExperimentalWalletSelectionCleanupRequired catch (error) {
      _selectionKeyCleanup = error;
      _selectionProof = null;
      _revoke();
      rethrow;
    } catch (_) {
      _selectionProof = null;
      _revoke();
      rethrow;
    }
  }

  Future<void> _closeAdoptionMetadata(Future<void> Function()? other) async {
    await _closeSelectionMetadata();
    await other?.call();
  }

  final _AdoptionSourceBinding _adoptionSource;
  ExperimentalWalletAdoption? _adoption;
  ExperimentalAdoptionCheckpoint? _lastAdoptionCheckpoint;
  ExperimentalAdoptionMigrationPorts? _unstartedAdoptionMigration;
  ExperimentalEnrollmentRootPort? _unstartedAdoptionTarget;
  Future<void> Function()? _unstartedMetadataClose;
  bool _unstartedTargetCancelled = false;
  bool _adoptionBarrier = false, _adoptionFinalizing = false;
  int _sessionEpoch = 0;
  Completer<void>? _adoptionPrepared;
  Future<void>? _adoptionSourceClosing;
  ExperimentalAdoptionCheckpoint? get adoptionCheckpoint =>
      _adoption?.checkpoint ?? _lastAdoptionCheckpoint;
  void _requireAdoptionJoined() {
    if (_adoptionBarrier || (_adoption != null && !_adoption!.isReleased))
      throw StateError('Adoption must join before root disposal');
  }

  Future<void> _closeAdoptionSource() {
    if (_storeReleased) return Future.value();
    final pending = _adoptionSourceClosing;
    if (pending != null) return pending;
    final completed = Completer<void>();
    _adoptionSourceClosing = completed.future;
    // Verified publication is complete at normal cleanup. Native revocation
    // caused by our own source/target close now locks the old UI but must not
    // abort that already-published owner's ordered finalization.
    _adoptionFinalizing = _adoption?.phase == ExperimentalAdoptionPhase.cleanup;
    () async {
      try {
        await _store.close();
        _storeReleased = true;
        completed.complete();
      } catch (error, stack) {
        completed.completeError(error, stack);
      } finally {
        _adoptionSourceClosing = null;
      }
    }();
    return completed.future;
  }

  Future<void> _joinAdoption() async {
    final prepared = _adoptionPrepared;
    if (prepared != null) await prepared.future;
    final owner = _adoption;
    if (owner != null) {
      owner.revoke();
      await owner.cancel();
      if (!owner.isReleased) throw StateError('Adoption IO still owned');
      _lastAdoptionCheckpoint = owner.checkpoint;
      _adoption = null;
    }
    final migration = _unstartedAdoptionMigration;
    if (migration != null) {
      migration.revoke();
      await migration.cancel();
      await migration.close();
      _unstartedAdoptionMigration = null;
    }
    final target = _unstartedAdoptionTarget;
    if (target != null) {
      await _closeAdoptionSource();
      await _unstartedMetadataClose?.call();
      _unstartedMetadataClose = null;
      if (!_unstartedTargetCancelled) {
        await target.cancel();
        _unstartedTargetCancelled = true;
      }
      await target.close();
      _unstartedAdoptionTarget = null;
    }
    _adoptionPrepared = null;
  }

  /// Full legacy enrollment adoption, privately lending the authenticated R0 and
  /// source bindings. Returns only public routing facts after joined cleanup.
  /// Hardware auth/full migration have no short total timeout. Other session work
  /// is excluded, and this old session ends on every transferred adoption attempt.
  Future<ExperimentalWalletAdoptionResult> adoptLegacyToPaged({
    required Uint8List reviewedHead,
    required ExperimentalEnrolledAdoptionPorts ports,
  }) async {
    if (reviewedHead.length != 129 || reviewedHead[4] != 1)
      throw ArgumentError('Reviewed legacy head required');
    final expected = Uint8List.fromList(reviewedHead);
    _check();
    if (isBusy || _adoptionBarrier || _adoption != null)
      throw StateError('Another wallet operation is active');
    if (identical(ports.freshTargetPort, _port) ||
        ports.freshTargetPort.enrollmentId != null ||
        ports.freshTargetPort.storeId != null)
      throw ArgumentError('Distinct unreserved adoption target required');
    _busy = true;
    _adoptionBarrier = true;
    _adoptionFinalizing = false;
    final epoch = ++_sessionEpoch;
    final prepared = Completer<void>();
    _adoptionPrepared = prepared;
    void check() {
      _check();
      if (epoch != _sessionEpoch)
        throw StateError('Adoption session epoch changed');
    }

    try {
      if (_selectionGuard != null) await _verifySelectionGuards();
      check();
      _closeAppend();
      for (final view in _views.toList()) await view.close();
      for (final candidate in _recoveryCandidates.toList()) {
        candidate.dispose();
        _recoveryCandidates.remove(candidate);
        _preparedRecovery.remove(candidate);
      }
      await closePersistentIndex();
      check();
      final current = await _store.readHead();
      check();
      if (current == null || !_sodium.memcmp(current, expected))
        throw StateError('Wallet changed before adoption');
      // Exact target and pair ownership are saved before their first async IO,
      // including the constructor/factory-failure cleanup path.
      _unstartedAdoptionTarget = ports.freshTargetPort;
      _unstartedTargetCancelled = false;
      _unstartedMetadataClose = () =>
          _closeAdoptionMetadata(ports.closeMetadataCallbacks);
      final migration = ports.prepareMigration(_store, ports.freshTargetPort);
      if (!identical(migration.sourceStore, _store) ||
          !identical(migration.targetRootPort, ports.freshTargetPort))
        throw StateError('Migration factory returned foreign bindings');
      _unstartedAdoptionMigration = migration;
      final owner = ExperimentalWalletAdoption(
        sodium: _sodium,
        sourceRoot: _root,
        sourcePort: _port,
        sourceStore: _store,
        sourceEnrollment: _adoptionSource.record,
        vaultId: _vault,
        sourceStoreId: _adoptionSource.store,
        sourceLocator: _adoptionSource.locator,
        reviewedLegacyHead: expected,
        freshTargetPort: ports.freshTargetPort,
        migration: migration,
        readSelection: ports.readSelection,
        readGuard: ports.readGuard,
        readTargetState: ports.readTargetState,
        reconcileExpectedEnrollment: ports.reconcileExpectedEnrollment,
        publishSelection: ports.publishSelection,
        closeSourceStore: _closeAdoptionSource,
        checkCurrent: check,
        nextObjectId: () => _sodium.randombytes.buf(16),
        controlTimeout: ports.controlTimeout,
        now: ports.now,
        closeMetadataCallbacks: () =>
            _closeAdoptionMetadata(ports.closeMetadataCallbacks),
      );
      _adoption = owner;
      _unstartedAdoptionMigration = null;
      _unstartedAdoptionTarget = null;
      _unstartedMetadataClose = null;
      prepared.complete();
      final result = await owner.run(
        registerOwner: (registered) {
          if (!identical(registered, _adoption))
            throw StateError('Foreign adoption registration');
        },
      );
      if (!owner.isReleased || (epoch != _sessionEpoch && !_adoptionFinalizing))
        throw StateError('Adoption completion revoked');
      _lastAdoptionCheckpoint = owner.checkpoint;
      _adoption = null;
      _adoptionFinalizing = false;
      _revoke();
      await close();
      return result;
    } catch (error, stack) {
      if (!prepared.isCompleted) prepared.complete();
      _lastAdoptionCheckpoint =
          _adoption?.checkpoint ?? _lastAdoptionCheckpoint;
      _revoke();
      try {
        await close();
      } catch (_) {
        throw ExperimentalEnrolledAdoptionCleanupRequired._(
          this,
          error.runtimeType.toString(),
        );
      }
      // Keep the orchestrator private even when it reports retained cleanup.
      if (error is ExperimentalAdoptionCleanupRequired)
        throw ExperimentalEnrolledAdoptionCleanupRequired._(
          this,
          error.runtimeType.toString(),
        );
      Error.throwWithStackTrace(error, stack);
    } finally {
      if (!prepared.isCompleted) prepared.complete();
      _busy = false;
    }
  }

  ExperimentalPersistentIndexSession? _persistentIndex;
  ExperimentalArchiveExport? _archive;
  ExperimentalOriginalDocumentCopy? _originalCopy;
  final _recoveryCandidates = <ExperimentalRecoveryKitCandidate>{};
  final _preparedRecovery =
      <ExperimentalRecoveryKitCandidate, ExperimentalRecoveryRegistration>{};
  final _views = <ExperimentalDocumentViewLease>{};
  bool _closed = false, _busy = false;
  bool _storeReleased = false,
      _portReleased = false,
      _lifecycleReleased = false;
  Future<void>? _closing;
  Object? _revocationError;
  StackTrace? _revocationTrace;
  bool get isClosed => _closed;
  bool get isBusy =>
      _busy || _archive != null || _originalCopy != null || _preference != null;
  void _check() {
    if (_closed || _appendCleanupRequired)
      throw StateError('Vault session locked or append cleanup required');
    _keyCleanup.checkActive();
  }

  void _revoke() {
    if (_closed) return;
    _closed = true;
    for (final waiter in _selectionWaiters.toList())
      if (!waiter.isCompleted)
        waiter.completeError(StateError('Selection guard read revoked'));
    _selectionProof = null;
    try {
      _preference?.revoke();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
    try {
      _closeSelectionKeys();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
    if (!_adoptionFinalizing) {
      _sessionEpoch++;
      try {
        _adoption?.revoke();
        _unstartedAdoptionMigration?.revoke();
      } catch (error, trace) {
        _revocationError ??= error;
        _revocationTrace ??= trace;
      }
    }
    try {
      _closeAppend();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
    try {
      _persistentIndex?.revoke();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
    for (final view in _views.toList()) {
      view.revoke();
    }
    for (final candidate in _recoveryCandidates.toList()) {
      try {
        candidate.dispose();
      } catch (error, trace) {
        _revocationError ??= error;
        _revocationTrace ??= trace;
      }
    }
    if (!_adoptionBarrier)
      try {
        _keyCleanup.revoke();
      } catch (error, trace) {
        if (error is! _DeferredSelectionRootRelease) {
          _revocationError = error;
          _revocationTrace = trace;
        }
      }
    try {
      _onLocked?.call();
    } catch (error, trace) {
      _revocationError ??= error;
      _revocationTrace ??= trace;
    }
  }

  void _childRegistration(void Function()? callback) {
    _keyCleanup.register(callback);
  }

  Future<T> _run<T>(
    Future<T> Function() action, {
    bool mutating = false,
    bool preserveAppend = false,
  }) async {
    _check();
    if (isBusy) throw StateError('Another wallet operation is active');
    _busy = true;
    var succeeded = false, delivered = false;
    try {
      if (_selectionGuard != null) await _verifySelectionGuards();
      _check();
      if (mutating) {
        if (!preserveAppend) _closeAppend();
        // Recovery drafts are bound to the reviewed revision being replaced.
        for (final candidate in _recoveryCandidates.toList()) {
          candidate.dispose();
          _recoveryCandidates.remove(candidate);
          _preparedRecovery.remove(candidate);
        }
        for (final view in _views.toList()) {
          await view.close();
        }
        _check();
      }
      final value = await action();
      succeeded = true;
      _check();
      delivered = true;
      return value;
    } catch (error, trace) {
      if (_appendCleanupRequired) _revoke();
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
      try {
        _keyCleanup.finishOperation(completed: delivered);
      } catch (error, trace) {
        // This private signal defers root disposal until the async metadata
        // owner joins. It is not a failed release and must not replace the
        // original guard/authentication error during the later close barrier.
        if (error is _DeferredSelectionRootRelease) {
          _revoke();
          if (delivered) throw StateError('Selected session revoked');
        } else {
          _revocationError ??= error;
          _revocationTrace ??= trace;
          _revoke();
          // Preserve the original operation/uncertain-publication error. Cleanup
          // failure remains owned by this now-locked session for explicit close.
          if (delivered) {
            if (mutating) throw ExperimentalCommitOutcomeUnknown(error);
            Error.throwWithStackTrace(error, trace);
          }
        }
      } finally {
        _busy = false;
      }
    }
  }

  /// Trusted disposable adapter only. Registers its lifecycle before deriving
  /// DSIDX001; no root getter and no implicit index/search/publication admission.
  Future<void> attachPersistentIndex(
    ExperimentalPersistentIndexPort port,
  ) async {
    // This derives a separate key and performs no authoritative store IO.
    // Keep background cache opening independent from the source operation lock.
    void checkIndex() {
      _check();
      if (_adoptionBarrier) throw StateError('Adoption owns session');
    }

    checkIndex();
    if (_persistentIndex != null)
      throw StateError('Previous index still owned');
    try {
      await ExperimentalPersistentIndexSession.open(
        sodium: _sodium,
        rootKey: _root,
        port: port,
        registerOwner: (owner) {
          _persistentIndex = owner;
        },
        checkCurrent: checkIndex,
      );
      checkIndex();
    } catch (_) {
      if (_persistentIndex?.isReleased == true) _persistentIndex = null;
      rethrow;
    }
  }

  /// Public identifier already bound into the authenticated wallet head; no key.
  Uint8List get vaultId {
    _check();
    return Uint8List.fromList(_vault);
  }

  /// A failed join retains the exact adapter and blocks replacement. Ordinary
  /// source saves are independent of index contents; native close is still required.
  Future<void> closePersistentIndex() async {
    final owner = _persistentIndex;
    if (owner == null) return;
    await owner.close();
    if (identical(_persistentIndex, owner) && owner.isReleased)
      _persistentIndex = null;
  }

  static Future<ExperimentalEnrolledWalletSession> unlock({
    required ExperimentalEnrollmentRootPort port,
    required String locator,
    required void Function(void Function()? revoke) registerKeyRevocation,
    void Function()? onLocked,
    bool enableAppend = false,
    ExperimentalEnrolledSelectionGuard? selectionGuard,
    // Trusted dependency seam for deterministic cleanup tests; normal callers
    // use the platform SDK. Never exports a key or changes global SDK state.
    SodiumSumo? sodiumOverride,
  }) async {
    SodiumSumo? initialized;
    if (selectionGuard == null) {
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator))
        throw ArgumentError('Invalid enrollment locator');
      initialized = sodiumOverride ?? await SodiumSumoInit.init();
    }
    late final SodiumSumo sodium;
    SecureKey? root;
    ExperimentalSyntheticCiphertextStore? store;
    ExperimentalEnrolledWalletSession? session;
    var active = true, portReleased = false, unregistered = false;
    var openingMetadataJoined = selectionGuard == null,
        registrationAttempted = false;
    void revoke() {
      active = false;
      try {
        if (openingMetadataJoined) {
          root?.dispose();
          root = null;
        }
      } finally {
        session?._revoke();
      }
    }

    void check() {
      if (!active) throw StateError('Unlock revoked');
    }

    Future<void> releaseOpening() async {
      Object? failure;
      StackTrace? trace;
      void record(Object error, StackTrace stack) {
        failure ??= error;
        trace ??= stack;
      }

      try {
        revoke();
      } catch (error, stack) {
        record(error, stack);
      }
      final opened = session;
      if (opened != null) {
        try {
          await opened.close();
          session = null;
          store = null;
          portReleased = true;
          unregistered =
              true; // Successful session.close joined its registration.
        } catch (error, stack) {
          record(error, stack);
        }
      } else {
        final ownedStore = store;
        if (ownedStore != null) {
          try {
            await ownedStore.close();
            store = null;
          } catch (error, stack) {
            record(error, stack);
          }
        }
        if (selectionGuard != null && store == null && !openingMetadataJoined) {
          try {
            await selectionGuard.closeMetadataCallbacks();
            openingMetadataJoined = true;
          } catch (error, stack) {
            record(error, stack);
          }
        }
        if (openingMetadataJoined) {
          try {
            root?.dispose();
            root = null;
          } catch (error, stack) {
            record(error, stack);
          }
        }
        if (!portReleased &&
            (selectionGuard == null ||
                (store == null && openingMetadataJoined && root == null))) {
          try {
            await port.close();
            portReleased = true;
          } catch (error, stack) {
            record(error, stack);
          }
        }
      }
      if (failure != null) Error.throwWithStackTrace(failure!, trace!);
      if (!unregistered && registrationAttempted) {
        registerKeyRevocation(null);
        unregistered = true;
      }
    }

    final openingCleanup = _OpeningWalletCleanup(revoke, releaseOpening);

    try {
      if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator))
        throw ArgumentError('Invalid enrollment locator');
      registrationAttempted = true;
      registerKeyRevocation(revoke);
      check();
      sodium = initialized ?? sodiumOverride ?? await SodiumSumoInit.init();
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
      final adoptionSource = _AdoptionSourceBinding(
        encoded,
        boot.enrollmentId,
        expectedStore,
      );
      final openedStore = await port.openStore(create: false);
      store = openedStore;
      check();
      final created = ExperimentalEnrolledWalletSession._(
        sodium,
        root!,
        boot.vaultId,
        openedStore,
        port,
        registerKeyRevocation,
        onLocked,
        enableAppend,
        adoptionSource,
        selectionGuard,
      );
      session = created;
      root = null;
      store = null; // Session is now the sole owner of its store/root/port.
      created._store.onRevoked = created._revoke;
      registerKeyRevocation(created._revoke);
      created._check();
      await created.documents();
      created._check();
      return created;
    } catch (error) {
      try {
        await openingCleanup.close();
      } catch (cleanupError) {
        throw ExperimentalWalletOpenCleanupRequired._(
          error,
          cleanupError,
          openingCleanup,
        );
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

  /// Optional metadata-only projection under the same live append lease.
  Future<ExperimentalDocumentList?> projectImportedDocument({
    required ExperimentalDocumentList previous,
    required ExperimentalImportedDocument imported,
  }) => _run(() async {
    final receipt = imported.projectionReceipt;
    if (receipt == null) return null;
    final owner = _appendOwner;
    if (owner == null) throw StateError('Import projection owner unavailable');
    final epoch = _sessionEpoch;
    void check() {
      _check();
      if (epoch != _sessionEpoch || !identical(owner, _appendOwner))
        throw StateError('Import projection session changed');
      owner.checkCurrent();
    }

    check();
    await owner.requireImportContext(
      store: _store,
      vaultId: _vault,
      head: receipt.afterHead,
    );
    check();
    final actual = await _store.readHead();
    check();
    if (actual == null) throw StateError('Import projection head unavailable');
    return applyExperimentalImportProjection(
      previous: previous,
      receipt: receipt,
      store: _store,
      owner: owner,
      vaultId: _vault,
      committedHead: actual,
    );
  });

  Future<ExperimentalImportedDocument> importDocument({
    required Stream<Uint8List> plaintext,
    required String sourceDisplayName,
    String? friendlyName,
    String? customTypeName,
    DocumentReminderDraft? reminder,
    ExperimentalDocumentFileMetadata? fileMetadata,
    required ExperimentalDocumentKind kind,
    required Set<String> personIds,
    required Set<String> knownPeople,
    Uint8List? reviewedHead,
  }) {
    final head = reviewedHead == null ? null : Uint8List.fromList(reviewedHead);
    return _run(
      () async => importExperimentalDocument(
        append: await _appendForImport(eligible: reminder == null),
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        store: _store,
        plaintext: plaintext,
        sourceDisplayName: sourceDisplayName,
        friendlyName: friendlyName,
        customTypeName: customTypeName,
        reminder: reminder,
        fileMetadata: fileMetadata,
        kind: kind,
        personIds: personIds,
        knownPeople: knownPeople,
        reviewedHead: head,
        registerKeyRevocation: _childRegistration,
      ),
      mutating: true,
      preserveAppend: _enableAppend && reminder == null,
    );
  }

  Future<void> renameDocument({
    required Uint8List documentId,
    required Uint8List reviewedHead,
    required String name,
    Set<String>? personIds,
    bool updateReminder = false,
    DocumentReminderDraft? reminder,
  }) {
    final selectedPeople = personIds == null ? null : Set<String>.of(personIds);
    final document = Uint8List.fromList(documentId),
        head = Uint8List.fromList(reviewedHead);
    return _run(
      () => renameExperimentalDocument(
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        store: _store,
        expectedHead: head,
        documentId: document,
        name: name,
        personIds: selectedPeople,
        updateReminder: updateReminder,
        reminder: reminder,
        registerKeyRevocation: _childRegistration,
      ),
      mutating: true,
    );
  }

  Future<ExperimentalImportedDocument> replaceDocumentAsset({
    required Stream<Uint8List> plaintext,
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    ExperimentalDocumentFileMetadata? fileMetadata,
  }) {
    final document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId),
        head = Uint8List.fromList(reviewedHead);
    return _run(
      () async => replaceExperimentalDocumentAsset(
        append: await _appendForImport(eligible: true),
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        store: _store,
        plaintext: plaintext,
        fileMetadata: fileMetadata,
        documentId: document,
        payloadId: payload,
        reviewedHead: head,
        registerKeyRevocation: _childRegistration,
      ),
      mutating: true,
      preserveAppend: _enableAppend,
    );
  }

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

  Future<void> updateHousehold({
    required ExperimentalPrivateHousehold household,
    required Uint8List reviewedHead,
  }) {
    final head = Uint8List.fromList(reviewedHead);
    return _run(
      () => updateExperimentalPrivateHousehold(
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        store: _store,
        expectedHead: head,
        household: household,
        registerKeyRevocation: _childRegistration,
      ),
      mutating: true,
    );
  }

  Future<void> putTrip({
    required ExperimentalPrivateTrip trip,
    bool? phoneNotificationsRequested,
    required Uint8List reviewedHead,
  }) {
    final head = Uint8List.fromList(reviewedHead);
    return _run(
      () => putExperimentalPrivateTrip(
        phoneNotificationsRequested: phoneNotificationsRequested,
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        store: _store,
        expectedHead: head,
        trip: trip,
        registerKeyRevocation: _childRegistration,
      ),
      mutating: true,
    );
  }

  Future<void> deleteTrip({
    required String tripId,
    required Uint8List reviewedHead,
  }) {
    final head = Uint8List.fromList(reviewedHead);
    return _run(
      () => deleteExperimentalPrivateTrip(
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        store: _store,
        expectedHead: head,
        tripId: tripId,
        registerKeyRevocation: _childRegistration,
      ),
      mutating: true,
    );
  }

  /// Create an ephemeral kit/envelope without a root getter. This does not save
  /// or durably register it. Replacement never revokes older kits/backups.
  Future<ExperimentalRecoveryKitCandidate> createRecoveryKitCandidate({
    required Uint8List reviewedHead,
  }) {
    if (reviewedHead.length != ExperimentalWalletCatalogSession.headBytes) {
      throw ArgumentError('Recovery review bounds');
    }
    final head = Uint8List.fromList(reviewedHead);
    return _run(() async {
      final current = await _store.readHead();
      _check();
      if (current == null || !_sodium.memcmp(current, head)) {
        throw StateError('Wallet changed before recovery setup');
      }
      late Set<String> unavailable;
      if (current[4] == 2) {
        ExperimentalPagedWalletSession? paged;
        void Function()? child;
        _childRegistration(() {
          try {
            child?.call();
          } finally {
            paged?.close();
          }
        });
        try {
          paged = ExperimentalPagedWalletSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          _check();
          final verified = await paged.verifyTraversal(
            head: current,
            publishedHead: current,
            source: _store,
            checkCurrent: _check,
            legacyRootKey: _root,
            registerKeyRevocation: (callback) {
              child = callback;
              if (_closed) callback?.call();
            },
          );
          _check();
          if (verified.historySnapshots >=
                  ExperimentalPagedManifest.maxHistorySnapshots ||
              verified.objects.length + 8 >= 16384)
            throw const ExperimentalHistoryCapacityReached();
          unavailable = verified.identityRoles.keys.toSet();
        } finally {
          paged?.close();
          _childRegistration(null);
        }
      } else {
        final budget = await requireExperimentalHistoryCapacity(
          sodium: _sodium,
          rootKey: _root,
          vaultId: _vault,
          head: current,
          readObject: _store.readObject,
          checkActive: _check,
          registerKeyRevocation: _childRegistration,
        );
        budget.remainingCiphertextBytes(
          catalogBytes: ExperimentalWalletCatalogSession.maxPlaintextBytes + 93,
        );
        unavailable = budget.occupiedIdentities;
      }
      _check();
      _recoveryCandidates.removeWhere((candidate) => candidate.isDisposed);
      _preparedRecovery.removeWhere((candidate, _) => candidate.isDisposed);
      if (_recoveryCandidates.length >= 2) {
        throw StateError('Close a previous recovery setup');
      }
      final candidate = ExperimentalRecoveryKitCandidate.create(
        sodium: _sodium,
        rootKey: _root,
        vaultId: _vault,
        reviewedHead: head,
        unavailableIdentities: unavailable,
      );
      _recoveryCandidates.add(candidate);
      return candidate;
    });
  }

  /// Read-only check of a saved key against the exact authenticated current
  /// registry, actual immutable wrapper and wallet head. No document plaintext,
  /// root getter, new registration or claim of complete backup verification.
  Future<void> verifySavedRecoveryKit({
    required Uint8List reviewedHead,
    required Uint8List encodedKit,
  }) {
    if (reviewedHead.length != ExperimentalWalletCatalogSession.headBytes ||
        encodedKit.length != ExperimentalRecoveryKitCodec.encodedBytes) {
      throw ArgumentError('Recovery check bounds');
    }
    _check();
    final head = Uint8List.fromList(reviewedHead),
        encoded = Uint8List.fromList(encodedKit);
    void wipe() => encoded.fillRange(0, encoded.length, 0);
    return _run(() async {
      ExperimentalRecoveryKitMaterial? material;
      SecureKey? secret, recovered;
      ExperimentalWalletCatalogSession? keys, proof;
      ExperimentalPagedWalletSession? paged, pagedProof;
      void revoke() {
        wipe();
        try {
          material?.dispose();
        } finally {
          try {
            secret?.dispose();
          } finally {
            try {
              recovered?.dispose();
            } finally {
              try {
                keys?.close();
              } finally {
                try {
                  proof?.close();
                } finally {
                  try {
                    paged?.close();
                  } finally {
                    pagedProof?.close();
                  }
                }
              }
            }
          }
        }
      }

      try {
        _childRegistration(revoke);
        _check();
        material = ExperimentalRecoveryKitCodec.decode(
          sodium: _sodium,
          encoded: encoded,
        );
        wipe();
        if (!_sodium.memcmp(material.vaultId, _vault)) {
          throw const FormatException('Recovery key belongs to another wallet');
        }
        final identity = material.envelopeId;
        secret = material.takeSecret();
        material.dispose();
        material = null;
        final current = await _store.readHead();
        _check();
        if (current == null || !_sodium.memcmp(current, head)) {
          throw StateError('Wallet changed before recovery check');
        }
        ExperimentalRecoveryRegistry? registry;
        if (head[4] == 2) {
          paged = ExperimentalPagedWalletSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          _check();
          final directory = await paged.openReadDirectory(
            head: head,
            source: _store,
            checkCurrent: _check,
          );
          registry = (await directory.readMetadata()).recovery;
          directory.close();
          _check();
        } else {
          keys = ExperimentalWalletCatalogSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          final selected = keys.openHead(head), bytes = BytesBuilder();
          await for (final part in _store.readObject(selected.catalogId)) {
            _check();
            if (part.isEmpty ||
                part.length > 65536 ||
                bytes.length + part.length >
                    ExperimentalWalletCatalogSession.maxPlaintextBytes + 93) {
              throw const FormatException('Recovery check catalog bounds');
            }
            bytes.add(part);
          }
          _check();
          registry = keys.recovery(
            keys.openCatalog(selected, bytes.takeBytes()),
          );
        }
        final matches = registry?.entries
            .where((entry) => _sodium.memcmp(entry.envelopeId, identity))
            .toList();
        if (matches == null || matches.length != 1) {
          throw StateError('Key is not registered in this wallet');
        }
        final wrapper = await materializeExperimentalRecoveryEnvelope(
          sodium: _sodium,
          store: _store,
          registration: matches.single,
          checkActive: _check,
          install: false,
        );
        _check();
        recovered = ExperimentalRecoveryEnvelope.unwrap(
          sodium: _sodium,
          recoveryKey: secret,
          expectedVaultId: _vault,
          expectedEnvelopeId: identity,
          encoded: wrapper,
        );
        if (head[4] == 2) {
          pagedProof = ExperimentalPagedWalletSession.open(
            sodium: _sodium,
            rootKey: recovered,
            vaultId: _vault,
          );
          pagedProof.openHead(head);
        } else {
          proof = ExperimentalWalletCatalogSession.open(
            sodium: _sodium,
            rootKey: recovered,
            vaultId: _vault,
          );
          proof.openHead(head); // Recovered root proves the actual wallet MAC.
        }
        final latest = await _store.readHead();
        _check();
        if (latest == null || !_sodium.memcmp(latest, head)) {
          throw StateError('Wallet changed during recovery check');
        }
      } finally {
        revoke();
      }
    }).whenComplete(wipe); // Also wipe if busy admission refuses before action.
  }

  /// Store/read back the immutable public envelope. A retry only reads the same
  /// attempted identity; it never repeats an uncertain create or overwrites it.
  Future<void> protectRecoveryKitCandidate({
    required ExperimentalRecoveryKitCandidate candidate,
    required Uint8List password,
    String hint = '',
  }) {
    _check();
    if (!_recoveryCandidates.contains(candidate))
      throw StateError('Foreign password backup setup');
    return _run(() async {
      Future<void> review() async {
        _check();
        final current = await _store.readHead();
        _check();
        if (current == null || !_sodium.memcmp(current, candidate.reviewedHead))
          throw StateError('Password backup setup revision changed');
      }

      await review();
      await candidate.protectWithPassword(
        password: password,
        hint: hint,
        checkActive: _check,
      );
      await review();
    });
  }

  Future<void> stageRecoveryKitCandidate(
    ExperimentalRecoveryKitCandidate candidate,
  ) {
    _check();
    if (!_recoveryCandidates.contains(candidate) ||
        !candidate.mayStageEnvelope) {
      throw StateError('Verify the saved recovery kit first');
    }
    final head = candidate.reviewedHead;
    return _run(() async {
      // The session's persistent candidate set already owns lock/disposal.
      // A failed/uncertain immutable write must keep this same kit available
      // for readback reconciliation, rather than revoke it as a transient child.
      final current = await _store.readHead();
      _check();
      if (current == null || !_sodium.memcmp(current, head))
        throw StateError('Recovery setup revision changed');
      final firstAttempt = !_preparedRecovery.containsKey(candidate);
      final registration = _preparedRecovery.putIfAbsent(
        candidate,
        () => ExperimentalRecoveryRegistration.create(
          sodium: _sodium,
          vaultId: _vault,
          envelopeId: candidate.envelopeId,
          recoveryEnvelope: candidate.recoveryEnvelope,
          createdAtUtc: DateTime.now().toUtc(),
          passwordBackupHeader: candidate.passwordBackupHeader,
        ),
      );
      final readback = await materializeExperimentalRecoveryEnvelope(
        sodium: _sodium,
        store: _store,
        registration: registration,
        install: firstAttempt,
        checkActive: _check,
      );
      _check();
      candidate.checkEnvelopeReadback(readback);
      final latest = await _store.readHead();
      _check();
      if (latest == null || !_sodium.memcmp(latest, head))
        throw StateError('Recovery setup revision changed');
    });
  }

  /// Candidate must belong to this exact session/review and pass saved-copy
  /// checks. Actual native saved-file durability remains a separate admission
  /// gate. Persist public envelope/digest only; dispose setup secrets before IO.
  Future<void> registerRecoveryKitCandidate(
    ExperimentalRecoveryKitCandidate candidate,
  ) {
    _check();
    if (!_recoveryCandidates.contains(candidate) ||
        !candidate.mayStageEnvelope) {
      throw StateError('Verify this recovery setup before registration');
    }
    return stageRecoveryKitCandidate(candidate)
        .then((_) {
          _check();
          if (!candidate.mayRegister)
            throw StateError('Recovery envelope is not verified');
          final head = candidate.reviewedHead,
              registration = _preparedRecovery[candidate]!;
          return _run(
            () => registerExperimentalRecoveryEnvelope(
              sodium: _sodium,
              rootKey: _root,
              vaultId: _vault,
              store: _store,
              expectedHead: head,
              registration: registration,
              registerKeyRevocation: _childRegistration,
            ),
            mutating: true,
          );
        })
        .catchError((Object error, StackTrace trace) {
          candidate.dispose();
          Error.throwWithStackTrace(error, trace);
        });
  }

  /// Borrow a kit secret only long enough to take an owned secure copy. The
  /// root never leaves this session. Trusted native creation must reserve its
  /// owner before IO; the finalizer owns creation, exact readback and cleanup.
  /// The store's exclusive lease remains held throughout. Successful export
  /// releases its operation pin, not the session's underlying store lease.
  /// Cancellation/failure interrupts the store and locks this session. Failed
  /// destination cleanup retains admission until close() successfully retries.
  /// This does not register/save a kit or prove an external/off-device backup.
  /// User flows must requireRegisteredEnvelope; false retains the standalone
  /// synthetic/legacy transport proof API and is not user-backup admission.
  Future<ExperimentalExportReceipt> exportRetainedArchive({
    required Uint8List reviewedHead,
    required SecureKey recoveryKey,
    required Uint8List envelopeId,
    required Uint8List recoveryEnvelope,
    required ExperimentalArchiveDestinationFactory createDestination,
    bool requireRegisteredEnvelope = false,
    void Function(ExperimentalExportPhase phase)? onChanged,
  }) {
    if (reviewedHead.length != ExperimentalWalletCatalogSession.headBytes ||
        envelopeId.length != 16 ||
        envelopeId.every((b) => b == 0) ||
        recoveryEnvelope.length != ExperimentalRecoveryEnvelope.encodedBytes ||
        recoveryKey.length != 32) {
      throw ArgumentError('Wallet export context bounds');
    }
    final head = Uint8List.fromList(reviewedHead),
        identity = Uint8List.fromList(envelopeId),
        envelope = Uint8List.fromList(recoveryEnvelope);
    ExperimentalArchiveExport? operation;
    return _run(() async {
      // Before the first await: caller may dispose its kit handle immediately.
      final recovery = recoveryKey.runUnlockedSync(_sodium.secureCopy);
      var released = false;
      void Function()? revokeWriter;
      ExperimentalWalletCatalogSession? preflightKeys;
      ExperimentalPagedWalletSession? preflightPaged;
      ExperimentalArchiveExport? job;
      try {
        _childRegistration(() {
          try {
            revokeWriter?.call();
          } finally {
            try {
              try {
                preflightKeys?.close();
              } finally {
                preflightPaged?.close();
              }
            } finally {
              try {
                // Cleanup pins retain IO ownership, never an unlocking secret.
                recovery.dispose();
              } finally {
                // Installed before preflight/acquisition can await or revoke.
                job?.cancel().ignore();
              }
            }
          }
        });
        final current = await _store.readHead();
        _check();
        if (current == null || !_sodium.memcmp(current, head)) {
          throw StateError('Wallet changed before archive acquisition');
        }
        if (requireRegisteredEnvelope) {
          ExperimentalRecoveryRegistry? registry;
          try {
            if (head[4] == 2) {
              preflightPaged = ExperimentalPagedWalletSession.open(
                sodium: _sodium,
                rootKey: _root,
                vaultId: _vault,
              );
              _check();
              final directory = await preflightPaged.openReadDirectory(
                head: head,
                source: _store,
                checkCurrent: _check,
              );
              registry = (await directory.readMetadata()).recovery;
              directory.close();
              _check();
            } else {
              preflightKeys = ExperimentalWalletCatalogSession.open(
                sodium: _sodium,
                rootKey: _root,
                vaultId: _vault,
              );
              final selected = preflightKeys.openHead(current),
                  bytes = BytesBuilder();

              await for (final part in _store.readObject(selected.catalogId)) {
                _check();
                if (part.isEmpty ||
                    part.length > 65536 ||
                    bytes.length + part.length >
                        ExperimentalWalletCatalogSession.maxPlaintextBytes +
                            93) {
                  throw const FormatException('Recovery catalog bounds');
                }
                bytes.add(part);
              }
              _check();
              registry = preflightKeys.recovery(
                preflightKeys.openCatalog(selected, bytes.takeBytes()),
              );
            }
            if (!(registry?.entries.any(
                  (entry) =>
                      _sodium.memcmp(entry.envelopeId, identity) &&
                      _sodium.memcmp(entry.recoveryEnvelope, envelope),
                ) ??
                false)) {
              throw StateError(
                'This kit is not registered in the reviewed wallet',
              );
            }
          } finally {
            try {
              preflightKeys?.close();
              preflightKeys = null;
            } finally {
              preflightPaged?.close();
              preflightPaged = null;
            }
          }
        }
        final destination = ExperimentalAcquiredArchiveDestination(
          create: createDestination,
          isCurrent: () => !_closed,
        );
        final export = ExperimentalArchiveExport(
          sodium: _sodium,
          destination: destination,
          openArchive: () async* {
            await destination.acquire();
            _check();
            if (head[4] == 2) {
              yield* writeExperimentalPagedBackup(
                sodium: _sodium,
                rootKey: _root,
                recoveryKey: recovery,
                vaultId: _vault,
                envelopeId: identity,
                recoveryEnvelope: envelope,
                reviewedHead: head,
                source: _store,
                checkActive: _check,
                registerKeyRevocation: (callback) {
                  revokeWriter = callback;
                  if (_closed) callback?.call();
                },
              );
            } else {
              yield* writeExperimentalRetainedArchive(
                sodium: _sodium,
                rootKey: _root,
                vaultId: _vault,
                store: _store,
                reviewedHead: head,
                recoveryKey: recovery,
                envelopeId: identity,
                recoveryEnvelope: envelope,
                registerKeyRevocation: (callback) {
                  revokeWriter = callback;
                  if (_closed) callback?.call();
                },
              );
            }
          },
          cancelSource: () async {
            try {
              revokeWriter?.call();
            } finally {
              await _store.cancel();
            }
          },
          releaseSource: () async {
            recovery.dispose();
            released = true;
          },
          onChanged: () {
            final phase = job?.phase;
            if (phase != null) onChanged?.call(phase);
          },
        );
        job = export;
        operation = export;
        _archive = export;
        _check();
        return await export.start();
      } catch (_) {
        if (job != null) _revoke();
        rethrow;
      } finally {
        try {
          try {
            preflightKeys?.close();
          } finally {
            preflightPaged?.close();
          }
        } finally {
          if (job == null) {
            recovery.dispose();
          } else if (released && identical(_archive, job)) {
            _archive = null;
          }
        }
      }
    }).catchError((Object error, StackTrace trace) {
      // Lock may win after native publication/cleanup but before _run delivers
      // the receipt. Preserve that outcome rather than report a retryable save.
      if (error is! ExperimentalExportFailure &&
          operation?.publicationAttempted == true) {
        Error.throwWithStackTrace(
          ExperimentalExportFailure(
            error,
            publicationAttempted: true,
            cleanupRequired:
                operation!.phase == ExperimentalExportPhase.cleanupRequired,
          ),
          trace,
        );
      }
      Error.throwWithStackTrace(error, trace);
    });
  }

  /// Caller retains its selected target/lifecycle owner, including failures
  /// before copy construction. No consent/presence is inferred here: the caller
  /// must freshly unlock, confirm an original export and bind its reviewed action.
  /// This session keeps its store lease until copy cleanup joins; failed copies
  /// remain owned here and block replacement. Any failure closes this session.
  Future<ExperimentalOriginalCopyReceipt> copyOriginalDocument({
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    required ExperimentalOriginalDocumentTarget target,
    required bool Function() isCurrent,
  }) {
    if (documentId.length != 16 ||
        payloadId.length != 16 ||
        reviewedHead.length != ExperimentalWalletCatalogSession.headBytes) {
      throw ArgumentError('Original copy context bounds');
    }
    final document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId),
        expected = Uint8List.fromList(reviewedHead);
    ExperimentalOriginalDocumentCopy? operation;
    return _run(() async {
      ExperimentalWalletCatalogSession? keys;
      ExperimentalPagedWalletSession? paged;
      ExperimentalOriginalCopyReceipt? receipt;
      Object? failure;
      StackTrace? trace;
      var readers = 0;
      void check() {
        _check();
        if (!isCurrent()) throw StateError('Original copy action changed');
        _check();
      }

      Future<void> headMatches() async {
        check();
        final actual = await _store.readHead();
        check();
        if (actual == null || !_sodium.memcmp(actual, expected))
          throw StateError('Wallet changed; reopen the document');
      }

      Stream<Uint8List> read(Uint8List id) async* {
        check();
        readers++;
        try {
          yield* _store.readObject(id);
        } finally {
          readers--;
        }
      }

      void revoke() {
        Object? error;
        StackTrace? trace;
        try {
          keys?.close();
        } catch (e, s) {
          error = e;
          trace = s;
        }
        try {
          paged?.close();
        } catch (e, s) {
          error ??= e;
          trace ??= s;
        }
        if (error != null) Error.throwWithStackTrace(error, trace!);
      }

      _childRegistration(revoke);
      try {
        await headMatches();
        late final ExperimentalOriginalDocumentSource source;
        if (expected[4] == 2) {
          paged = ExperimentalPagedWalletSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          check();
          final directory = await paged.openReadDirectory(
            head: expected,
            source: _OriginalReadSource(_store, read),
            checkCurrent: check,
          );
          check();
          final prepared = await directory.prepareAssetReplay(
            documentId: document,
            payloadId: payload,
          );
          await headMatches();
          source = ExperimentalPagedOriginalSource.directory(
            session: paged,
            directory: directory,
            prepared: prepared,
            documentId: document,
            payloadId: payload,
            readCiphertext: read,
            checkCurrent: check,
            interruptReads: () async {
              // Only cancellation of an active read needs the store-wide native
              // barrier. Normal exhausted readers already joined closeRead.
              if (readers != 0) await _store.cancel();
            },
            closeReads: () async {
              if (readers != 0)
                throw StateError('Original input reader not joined');
            },
          );
        } else {
          keys = ExperimentalWalletCatalogSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          final openedHead = keys.openHead(expected), builder = BytesBuilder();
          await for (final part in read(openedHead.catalogId)) {
            check();
            if (part.isEmpty ||
                part.length > 65536 ||
                builder.length + part.length >
                    ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
              throw const FormatException('Catalog bounds');
            builder.add(part);
          }
          final catalog = keys.openCatalog(openedHead, builder.takeBytes());
          final prepared = await keys.prepareAssetReplay(
            catalog,
            documentId: document,
            payloadId: payload,
            readCiphertext: read,
            checkCurrent: check,
          );
          await headMatches();
          source = ExperimentalCatalogOriginalSource(
            session: keys,
            catalog: catalog,
            prepared: prepared,
            documentId: document,
            payloadId: payload,
            readCiphertext: read,
            checkCurrent: check,
            interruptReads: () async {
              // Only cancellation of an active read needs the store-wide native
              // barrier. Normal exhausted readers already joined closeRead.
              if (readers != 0) await _store.cancel();
            },
            closeReads: () async {
              if (readers != 0)
                throw StateError('Original input reader not joined');
            },
          );
        }
        final created = ExperimentalOriginalDocumentCopy(
          sodium: _sodium,
          source: source,
          target: target,
          isCurrent: () {
            check();
            return true;
          },
        );
        operation = created;
        _originalCopy = created; // Before start/any await.
        receipt = await created.start();
        await headMatches();
      } catch (error, stack) {
        failure = error;
        trace = stack;
      }
      try {
        revoke();
        _childRegistration(null); // Only after key cleanup acknowledges.
      } catch (error, stack) {
        failure = ExperimentalOriginalCopyFailure(
          cause: (operation: failure, keyCleanup: error),
          writeAttempted: operation?.writeAttempted ?? false,
          readbackVerified: operation?.readbackVerified ?? false,
          cleanupRequired: true,
        );
        trace = stack;
      }
      if (operation?.phase != ExperimentalOriginalCopyPhase.cleanupRequired &&
          identical(_originalCopy, operation))
        _originalCopy = null;
      if (failure != null) {
        // Reconcile native readers even after failed preparation/close replies.
        // Target ownership before construction still belongs to the caller.
        try {
          await close();
        } catch (error) {
          failure = ExperimentalOriginalCopyFailure(
            cause: (operation: failure, sessionCleanup: error),
            writeAttempted: operation?.writeAttempted ?? false,
            readbackVerified: operation?.readbackVerified ?? false,
            cleanupRequired: true,
          );
        }
        final reported = failure is ExperimentalOriginalCopyFailure
            ? failure
            : ExperimentalOriginalCopyFailure(
                cause: failure,
                writeAttempted: operation?.writeAttempted ?? false,
                readbackVerified: operation?.readbackVerified ?? false,
                cleanupRequired: false,
              );
        Error.throwWithStackTrace(reported, trace!);
      }
      return receipt!;
    }).catchError((Object error, StackTrace trace) {
      if (error is ExperimentalOriginalCopyFailure ||
          operation?.writeAttempted != true) {
        Error.throwWithStackTrace(error, trace);
      }
      // _run performs a final session check after the action returns. Preserve
      // the external-copy outcome if revocation wins that last delivery race.
      Error.throwWithStackTrace(
        ExperimentalOriginalCopyFailure(
          cause: error,
          writeAttempted: true,
          readbackVerified: operation?.readbackVerified ?? false,
          cleanupRequired:
              operation?.phase ==
                  ExperimentalOriginalCopyPhase.cleanupRequired ||
              _keyCleanup.cleanupRequired,
        ),
        trace,
      );
    });
  }

  Future<ExperimentalDocumentViewLease> stageDocument({
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    required ExperimentalPrivateDocumentQuarantine Function() createQuarantine,
  }) {
    if (documentId.length != 16 ||
        payloadId.length != 16 ||
        reviewedHead.length != ExperimentalWalletCatalogSession.headBytes) {
      throw ArgumentError('Private view context bounds');
    }
    final selectedDocument = Uint8List.fromList(documentId);
    final selectedPayload = Uint8List.fromList(payloadId);
    final expected = Uint8List.fromList(reviewedHead);
    return _run(() async {
      if (_views.length >= 2)
        throw StateError('Close an existing document view');
      ExperimentalWalletCatalogSession? keys;
      ExperimentalPagedWalletSession? paged;
      ExperimentalDocumentViewLease? view;
      void closeKeys() {
        Object? error;
        StackTrace? trace;
        try {
          keys?.close();
        } catch (e, s) {
          error = e;
          trace = s;
        }
        try {
          paged?.close();
        } catch (e, s) {
          error ??= e;
          trace ??= s;
        }
        if (error != null) Error.throwWithStackTrace(error, trace!);
      }

      void revoke() {
        try {
          closeKeys();
        } finally {
          view?.revoke();
        }
      }

      ExperimentalPrivateDocumentQuarantine staging() {
        final sink = createQuarantine();
        late final ExperimentalDocumentViewLease lease;
        lease = ExperimentalDocumentViewLease._(
          sink,
          onClosed: () => _views.remove(lease),
        );
        view = lease;
        _views.add(lease);
        return sink;
      }

      _childRegistration(revoke);
      try {
        final head = await _store.readHead();
        _check();
        if (head == null)
          throw StateError('Missing committed wallet; recovery required');
        if (!_sodium.memcmp(head, expected))
          throw StateError('Wallet changed; reopen this document');
        if (head.length == 129 && head[4] == 2) {
          paged = ExperimentalPagedWalletSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          _check();
          final directory = await paged.openReadDirectory(
            head: head,
            source: _store,
            checkCurrent: _check,
          );
          try {
            final proof = await directory.verifyAsset(
              documentId: selectedDocument,
              payloadId: selectedPayload,
              createQuarantine: staging,
            );
            _check();
            directory.requireVerifiedAsset(
              proof,
              documentId: selectedDocument,
              payloadId: selectedPayload,
              quarantine: view!._quarantine,
            );
          } finally {
            directory.close();
          }
        } else {
          keys = ExperimentalWalletCatalogSession.open(
            sodium: _sodium,
            rootKey: _root,
            vaultId: _vault,
          );
          final openedHead = keys.openHead(head), builder = BytesBuilder();
          await for (final part in _store.readObject(openedHead.catalogId)) {
            _check();
            if (part.isEmpty ||
                part.length > 65536 ||
                builder.length + part.length >
                    ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
              throw const FormatException('Catalog bounds');
            builder.add(part);
          }
          final catalog = keys.openCatalog(openedHead, builder.takeBytes());
          final proof = await keys.verifyAsset(
            catalog,
            documentId: selectedDocument,
            payloadId: selectedPayload,
            readCiphertext: _store.readObject,
            createQuarantine: staging,
          );
          _check();
          keys.requireVerifiedAsset(
            proof,
            catalog,
            documentId: selectedDocument,
            payloadId: selectedPayload,
            quarantine: view!._quarantine,
          );
        }
        await view!._quarantine.seal();
        _check();
        keys?.checkActive();
        paged?.checkActive();
        final latest = await _store.readHead();
        _check();
        if (latest == null || !_sodium.memcmp(latest, expected))
          throw StateError('Wallet changed during private staging');
        view!._activate();
        return view!;
      } catch (_) {
        await view?.close();
        rethrow;
      } finally {
        closeKeys();
        _childRegistration(null);
      }
    });
  }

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
      _revocationError = null;
      _revocationTrace = null;
      if (_adoptionBarrier ||
          _adoption != null ||
          _unstartedAdoptionTarget != null)
        try {
          await _joinAdoption();
        } catch (error, stack) {
          _closing = null;
          completed.completeError(error, stack);
          return;
        }
      try {
        await _selectionGuard?.beforeStoreRelease?.call();
        await _preferencePorts?.closeMetadataCallbacks();
      } catch (error, stack) {
        _closing = null;
        completed.completeError(
          ExperimentalEnrolledPreferenceCleanupRequired._(this),
          stack,
        );
        return;
      }
      final preference = _preference;
      if (preference != null) {
        try {
          // Join actual reads first. Store close ACK is independent of the
          // metadata close ACK, and neither can substitute for the other.
          if (!_storeReleased) {
            // A failed cancellation reply cannot skip the stronger store-close
            // join. Only its actual ACK permits the verifier/borrowed-root release.
            try {
              await _store.cancel();
            } catch (_) {}
            await _store.close();
            _storeReleased = true;
          }
          await preference.close();
          if (!preference.isReleased)
            throw StateError('Preference release not acknowledged');
          _lastPreferenceCheckpoint = preference.checkpoint;
          _preference = null;
        } catch (error, stack) {
          _closing = null;
          completed.completeError(
            ExperimentalEnrolledPreferenceCleanupRequired._(this),
            stack,
          );
          return;
        }
      }
      if (!_adoptionBarrier && _selectionMetadataJoined)
        try {
          _keyCleanup.revoke();
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      for (final candidate in _recoveryCandidates.toList()) {
        try {
          candidate.dispose();
          _recoveryCandidates.remove(candidate);
          _preparedRecovery.remove(candidate);
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
      for (final view in _views.toList()) {
        try {
          await view.close();
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
      if (_adoptionBarrier && _views.isNotEmpty) {
        _closing = null;
        completed.completeError(
          failure ?? StateError('Adoption view cleanup still owned'),
          trace,
        );
        return;
      }
      final original = _originalCopy;
      if (original != null) {
        try {
          if (original.phase == ExperimentalOriginalCopyPhase.cleanupRequired) {
            await original.retryCleanup();
          } else {
            await original.cancel();
          }
          _originalCopy = null;
        } catch (error, stack) {
          // Keep the store/target owner while any late IO remains unresolved.
          _closing = null;
          completed.completeError(error, stack);
          return;
        }
      }
      final archive = _archive;
      if (archive != null) {
        try {
          if (archive.phase == ExperimentalExportPhase.cleanupRequired) {
            await archive.retryCleanup();
          } else {
            await archive.cancel();
          }
          _archive = null;
        } catch (error, stack) {
          // Do not release the source/store/root lifecycle owner underneath an
          // unresolved destination or writer. Explicit close retries this owner.
          _closing = null;
          completed.completeError(error, stack);
          return;
        }
      }
      try {
        await closePersistentIndex();
      } catch (error, stack) {
        _closing = null;
        completed.completeError(error, stack);
        return;
      }
      try {
        _closeAppend();
      } catch (error, stack) {
        // Keep exact failed key/store/root ownership until an explicit retry joins.
        _closing = null;
        completed.completeError(error, stack);
        return;
      }
      if (_adoptionBarrier) {
        _adoptionBarrier = false;
        _adoptionFinalizing = false;
        if (_selectionMetadataJoined)
          try {
            _keyCleanup.revoke();
          } catch (error, stack) {
            failure ??= error;
            trace ??= stack;
          }
      }
      if (!_storeReleased) {
        try {
          await _store.cancel();
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
        try {
          await _store.close();
          _storeReleased = true;
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
      if (_selectionGuard != null) {
        if (!_storeReleased) {
          _closing = null;
          completed.completeError(
            failure ?? StateError('Source store close still owned'),
            trace,
          );
          return;
        }
        try {
          await _closeSelectionMetadata();
          _closeSelectionKeys();
          _keyCleanup.revoke();
        } catch (error, stack) {
          _closing = null;
          completed.completeError(error, stack);
          return;
        }
      }
      if (!_portReleased) {
        try {
          await _port.close();
          _portReleased = true;
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
      try {
        if (!_keyCleanup.cleanupRequired && !_lifecycleReleased) {
          _register(null);
          _lifecycleReleased = true;
        }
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

/// The UI must check this lease before rendering and close it on navigation.
/// The supplied private adapter must enforce revoke even for late callbacks.
final class ExperimentalDocumentViewLease {
  ExperimentalDocumentViewLease._(
    this._quarantine, {
    required void Function() onClosed,
  }) : _onClosed = onClosed;
  final ExperimentalPrivateDocumentQuarantine _quarantine;
  final void Function() _onClosed;
  bool _ready = false, _revoked = false, _finished = false;
  Object? _revokeError;
  StackTrace? _revokeTrace;
  Future<void>? _closing;
  bool get isActive => _ready && !_revoked && !_finished;
  void checkActive() {
    if (!isActive) throw StateError('Document view unavailable');
  }

  // Activation is a UI-level capability only; it is not a cryptographic proof.
  void _activate() {
    if (_revoked || _finished) throw StateError('Document view revoked');
    _ready = true;
  }

  void revoke() {
    if (_revoked) return;
    _revoked = true;
    try {
      _quarantine.revoke();
    } catch (error, trace) {
      _revokeError = error;
      _revokeTrace = trace;
    }
  }

  Future<void> close() {
    final pending = _closing;
    if (pending != null) return pending;
    final complete = Completer<void>();
    _closing = complete.future;
    revoke();
    () async {
      try {
        await _quarantine.discard();
        _finished = true;
        _onClosed();
        final error = _revokeError;
        _revokeError = null;
        if (error != null)
          complete.completeError(error, _revokeTrace);
        else
          complete.complete();
      } catch (error, trace) {
        _closing = null;
        complete.completeError(error, trace);
      }
    }();
    return complete.future;
  }
}
