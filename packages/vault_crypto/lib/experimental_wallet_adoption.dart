/// Portable full legacy-to-paged enrollment adoption candidate. No native/UI
/// admission, source deletion, root export API or anti-rollback claim.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:sodium/sodium_sumo.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_synthetic_enrollment_probe.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_wallet_selection.dart';
import 'experimental_paged_manifest_cipher.dart'
    show ExperimentalPagedOpeningCleanupRequired;

/// Preallocated exact native owner; constructor MUST do no IO. open owns target
/// migration allocation BEFORE awaiting, then pins this exact source head.
/// revoke synchronously notifies all admitted source/target revocation callbacks.
/// cancel joins owned IO; neither cancel nor revoke calls either root port.
/// open must bind target namespace to targetRootPort.storeId exactly.
/// close joins ONLY pair/pins/target store, never sourceStore
/// or either root port. Every failed close must remain retryable on this owner.
abstract interface class ExperimentalAdoptionMigrationPorts {
  ExperimentalSyntheticCiphertextStore get sourceStore;
  ExperimentalEnrollmentRootPort get targetRootPort;
  Future<void> open(Uint8List reviewedHead);
  ExperimentalPagedMigrationSource get source;
  ExperimentalPagedMigrationStore get target;
  void revoke();
  Future<void> cancel();
  Future<void> close();
}

/// Raw metadata only. Hash/MAC/authentication and exact comparison belong to Core.
final class ExperimentalAdoptionRawState {
  ExperimentalAdoptionRawState(Uint8List enrollment, Uint8List head)
    : _enrollment = _fixed(enrollment, 223),
      _head = _fixed(head, 129);
  final Uint8List _enrollment, _head;
  Uint8List get enrollment => Uint8List.fromList(_enrollment);
  Uint8List get head => Uint8List.fromList(_head);
}

enum ExperimentalAdoptionPhase {
  idle,
  validating,
  wrapping,
  migrating,
  joiningMigration,
  publishingEnrollment,
  readingTarget,
  publishingSelection,
  cleanup,
  complete,
  failed,
  reconciliationRequired,
  conflict,
  cancelled,
  cleanupRequired,
}

/// Safe-to-persist public reconciliation facts, never root/derived keys or paths.
final class ExperimentalAdoptionCheckpoint {
  ExperimentalAdoptionCheckpoint._(
    this.phase,
    this.failedAt,
    this.targetLocator,
    Uint8List? enrollment,
    Uint8List? head,
    Uint8List? selection,
    this.causeType,
    this.unjoinedSteps,
    this.lateErrorTypes,
  ) : expectedEnrollment = _optional(enrollment),
      expectedHead = _optional(head),
      expectedSelection = _optional(selection);
  final ExperimentalAdoptionPhase phase;
  final ExperimentalAdoptionPhase? failedAt;
  final String? targetLocator, causeType;
  final Uint8List? expectedEnrollment, expectedHead, expectedSelection;
  final List<String> unjoinedSteps, lateErrorTypes;
}

final class ExperimentalWalletAdoptionResult {
  ExperimentalWalletAdoptionResult._(
    this.locator,
    Uint8List record,
    Uint8List head,
    Uint8List selection,
  ) : enrollment = Uint8List.fromList(record),
      head = Uint8List.fromList(head),
      selection = Uint8List.fromList(selection);
  final String locator;
  final Uint8List enrollment, head, selection;
}

final class ExperimentalAdoptionNeedsReconciliation implements Exception {
  ExperimentalAdoptionNeedsReconciliation(this.checkpoint);
  final ExperimentalAdoptionCheckpoint checkpoint;
  @override
  String toString() =>
      'Adoption requires explicit reconciliation; retain all bytes';
}

final class ExperimentalAdoptionCleanupRequired implements Exception {
  ExperimentalAdoptionCleanupRequired(this.owner);
  final ExperimentalWalletAdoption owner;
  Future<void> retryClose() => owner.retryClose();
  @override
  String toString() =>
      'Adoption cleanup remains owned; do not release borrowed root';
}

final class _Attempt {
  _Attempt(this.label, this.domain);
  final String label, domain;
  bool settled = false, joined = false, timedOut = false;
  late Future<void> done;
}

Uint8List _fixed(Uint8List bytes, int length) {
  if (bytes.length != length) throw ArgumentError('Adoption byte bounds');
  return Uint8List.fromList(bytes);
}

Uint8List? _optional(Uint8List? bytes) =>
    bytes == null ? null : Uint8List.fromList(bytes);
Uint8List _id(Uint8List bytes) {
  final copy = _fixed(bytes, 16);
  if (copy.every((b) => b == 0))
    throw ArgumentError('Adoption nonzero identity');
  return copy;
}

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
bool _same(Uint8List? a, Uint8List? b) {
  if (a == null || b == null) return a == null && b == null;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) if (a[i] != b[i]) return false;
  return true;
}

Uint8List _sha(Uint8List bytes) =>
    Uint8List.fromList(crypto.sha256.convert(bytes).bytes);

/// Register this exact owner before run's first async operation. Borrowed R0 and
/// sourcePort are NEVER disposed/cancelled here. closeSourceStore transfers only
/// the responsibility to call/await the actual sourceStore.close owner. Its ACK
/// MUST gate every targetRoot cancel/close, whose native domain may be global.
///
/// freshTargetPort cancel/close MUST join all its own in-flight native IO.
/// Small callbacks are bounded, while hardware-auth wrap, migration open and full
/// byte verification have no short total timeout. Their owned cancellation must
/// join them. Permanently lost callbacks without a proven barrier retain UNKNOWN.
final class ExperimentalWalletAdoption {
  ExperimentalWalletAdoption({
    required SodiumSumo sodium,
    required SecureKey sourceRoot,
    required ExperimentalEnrollmentRootPort sourcePort,
    required ExperimentalSyntheticCiphertextStore sourceStore,
    required Uint8List sourceEnrollment,
    required Uint8List vaultId,
    required Uint8List sourceStoreId,
    required Uint8List sourceLocator,
    required Uint8List reviewedLegacyHead,
    required ExperimentalEnrollmentRootPort freshTargetPort,
    required ExperimentalAdoptionMigrationPorts migration,
    required this.readSelection,
    required this.readGuard,
    required this.readTargetState,
    required this.reconcileExpectedEnrollment,
    required this.publishSelection,
    required this.closeSourceStore,
    this.closeMetadataCallbacks,
    required this.checkCurrent,
    required this.nextObjectId,
    this.controlTimeout = const Duration(seconds: 6),
    DateTime Function()? now,
  }) : _sodium = sodium,
       _root = sourceRoot,
       _sourcePort = sourcePort,
       _sourceStore = sourceStore,
       _sourceEnrollment = _fixed(sourceEnrollment, 223),
       _vault = _id(vaultId),
       _sourceStoreId = _id(sourceStoreId),
       _sourceLocator = _id(sourceLocator),
       _reviewed = _fixed(reviewedLegacyHead, 129),
       _targetPort = freshTargetPort,
       _migration = migration,
       _now = now ?? DateTime.now {
    if (sourceRoot.length != 32 ||
        _reviewed[4] != 1 ||
        identical(sourcePort, freshTargetPort) ||
        !identical(migration.sourceStore, sourceStore) ||
        !identical(migration.targetRootPort, freshTargetPort) ||
        freshTargetPort.enrollmentId != null ||
        freshTargetPort.storeId != null ||
        controlTimeout <= Duration.zero)
      throw ArgumentError('Distinct fresh adoption ownership required');
    _ownedSodium = _AdoptionSodium(sodium, this);
  }
  final SodiumSumo _sodium;
  late final SodiumSumo _ownedSodium;
  final SecureKey _root;
  final ExperimentalEnrollmentRootPort _sourcePort, _targetPort;
  final ExperimentalSyntheticCiphertextStore _sourceStore;
  final ExperimentalAdoptionMigrationPorts _migration;
  final Uint8List _sourceEnrollment,
      _vault,
      _sourceStoreId,
      _sourceLocator,
      _reviewed;

  /// Ordered actual journal read: returning after a CAS proves prior journal IO
  /// joined, even when its initial transport reply was lost. No cached hints.
  final Future<Uint8List?> Function() readSelection;
  final Future<ExperimentalAdoptionRawState> Function(
    ExperimentalWalletSelectionGuard,
  )
  readGuard;
  final Future<ExperimentalAdoptionRawState> Function(String locator)
  readTargetState;

  /// True ONLY if the ORIGINAL publication attempt is joined, live-auth binding
  /// and exact expected bytes are verified by its owned native reservation.
  final Future<bool> Function(Uint8List expectedRecord)
  reconcileExpectedEnrollment;
  final Future<void> Function(Uint8List? expected, Uint8List proposed)
  publishSelection;
  final Future<void> Function() closeSourceStore;

  /// Join a separate key-free metadata callback owner after the actual source
  /// store closes and before either root port may globally cancel its IO.
  /// Failure retains this exact owner and gates all target-root cleanup.
  final Future<void> Function()? closeMetadataCallbacks;
  final void Function() checkCurrent;
  final Uint8List Function() nextObjectId;
  final Duration controlTimeout;
  final DateTime Function() _now;
  final _attempts = <_Attempt>[],
      _lateErrors = <String>[],
      _keys = <_AdoptionKey>{};
  final _keyRetries = <Future<void> Function()>[];
  final _revoked = Completer<void>(), _settled = Completer<void>();
  ExperimentalAdoptionPhase _phase = ExperimentalAdoptionPhase.idle;
  ExperimentalAdoptionPhase? _failedAt;
  Object? _cause;
  Uint8List? _transfer, _record, _head, _selection, _previous;
  String? _locator;
  bool _begun = false,
      _inactive = false,
      _migrationClosed = false,
      _migrationCancelled = false,
      _sourceClosed = false,
      _metadataClosed = false,
      _targetCancelled = false,
      _targetClosed = false,
      _released = false,
      _keyFailed = false,
      _enrollmentAttempted = false;
  Future<void>? _closing;
  ExperimentalAdoptionPhase get phase => _phase;
  bool get isReleased => _released;
  ExperimentalAdoptionCheckpoint get checkpoint =>
      ExperimentalAdoptionCheckpoint._(
        _phase,
        _failedAt,
        _locator,
        _record,
        _head,
        _selection,
        _cause?.runtimeType.toString(),
        List.unmodifiable(
          _attempts.where((a) => !a.settled && !a.joined).map((a) => a.label),
        ),
        List.unmodifiable(_lateErrors),
      );
  void _check() {
    if (_inactive || _keyFailed)
      throw StateError('Adoption revoked or key cleanup required');
    checkCurrent();
    if (_inactive) throw StateError('Adoption revoked');
  }

  void _capture(Object error) {
    if (error is ExperimentalPagedMigrationCleanupRequired)
      _keyRetries.add(error.retryClose);
    if (error is ExperimentalWalletSelectionCleanupRequired)
      _keyRetries.add(() async {
        error.close();
      });
    if (error is ExperimentalPagedOpeningCleanupRequired)
      _keyRetries.add(() async {
        error.retryClose();
      });
    if (error is ExperimentalPagedRecordCleanupRequired)
      _keyRetries.add(() async {
        error.retryClose();
      });
  }

  Future<T> _call<T>(
    String label,
    Future<T> Function() start, {
    bool bounded = true,
    bool cancellable = true,
    String domain = 'control',
  }) {
    final attempt = _Attempt(label, domain), result = Completer<T>();
    _attempts.add(attempt);
    Timer? timer;
    void error(Object error, StackTrace stack) {
      timer?.cancel();
      if (!result.isCompleted) result.completeError(error, stack);
    }

    final observed = Future<T>.sync(start).then(
      (value) {
        attempt.settled = true;
        timer?.cancel();
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object e, StackTrace s) {
        attempt.settled = true;
        _capture(e);
        if (result.isCompleted) _lateErrors.add(e.runtimeType.toString());
        error(e, s);
      },
    );
    attempt.done = observed.then<void>((_) {});
    if (bounded)
      timer = Timer(controlTimeout, () {
        attempt.timedOut = true;
        error(
          TimeoutException('Adoption step outcome unknown: $label'),
          StackTrace.current,
        );
      });
    if (cancellable)
      _revoked.future.then(
        (_) => error(StateError('Adoption cancelled'), StackTrace.current),
      );
    return result.future;
  }

  void revoke() {
    if (_inactive || _released) return;
    _inactive = true;
    _transfer?.fillRange(0, _transfer!.length, 0);
    if (!_revoked.isCompleted) _revoked.complete();
    try {
      _migration.revoke();
    } catch (error) {
      _capture(error);
      _cause ??= error;
    }
    for (final key in _keys.toList())
      try {
        key.dispose();
      } catch (error) {
        _cause ??= error;
      }
  }

  Future<ExperimentalWalletAdoptionResult> run({
    required void Function(ExperimentalWalletAdoption owner) registerOwner,
  }) {
    if (_begun) throw StateError('Adoption is one-shot');
    registerOwner(this);
    _begun = true;
    final result = Completer<ExperimentalWalletAdoptionResult>();
    result.future.ignore(); // Cancellation may precede the caller's await.
    () async {
      try {
        result.complete(await _execute());
      } catch (error, stack) {
        result.completeError(error, stack);
      } finally {
        if (!_settled.isCompleted) _settled.complete();
      }
    }();
    return result.future;
  }

  Future<void> _pinSource() async {
    if (_sourcePort.enrollmentId != _hex(_sourceLocator) ||
        !_same(_sourcePort.storeId, _sourceStoreId))
      throw StateError('Source port binding changed');
    final actual = await _call('sourceHead', _sourceStore.readHead);
    _check();
    final record = await _call(
      'sourceEnrollment',
      () => _sourcePort.loadEnrollment(_hex(_sourceLocator)),
    );
    _check();
    if (!_same(actual, _reviewed) || !_same(record, _sourceEnrollment))
      throw StateError('Reviewed source diverged');
  }

  Future<void> _guards(List<ExperimentalWalletSelectionGuard> guards) async {
    for (final guard in guards) {
      final raw = await _call('sourceGuard', () => readGuard(guard));
      _check();
      if (!_same(_sha(raw.enrollment), guard.enrollmentSha256) ||
          !_same(_sha(raw.head), guard.reviewedHeadSha256))
        throw StateError('Retained source guard diverged');
    }
  }

  Future<ExperimentalWalletAdoptionResult> _execute() async {
    var terminal = ExperimentalAdoptionPhase.failed;
    try {
      _check();
      _phase = ExperimentalAdoptionPhase.validating;
      final boot = ExperimentalDeviceEnrollment.inspect(_sourceEnrollment);
      ExperimentalDeviceEnrollment.open(
        sodium: _ownedSodium,
        rootKey: _root,
        encoded: _sourceEnrollment,
        expectedVaultId: _vault,
        expectedEnrollmentId: _sourceLocator,
        expectedKeyId: boot.keyId,
        expectedStoreId: _sourceStoreId,
      );
      _check();
      await _pinSource();
      final previousRaw = await _call('readPreviousSelection', readSelection);
      _check();
      if (previousRaw != null &&
          previousRaw.length != ExperimentalWalletSelection.encodedBytes)
        throw const FormatException('Previous selection bounds');
      _previous = _optional(previousRaw);
      final binding = ExperimentalWalletSelectionTarget(
        locator: _sourceLocator,
        vaultId: _vault,
        storeId: _sourceStoreId,
        enrollmentSha256: _sha(_sourceEnrollment),
      );
      final old = _previous == null
          ? null
          : ExperimentalWalletSelection.open(
              sodium: _ownedSodium,
              rootKey: _root,
              encoded: _previous!,
              expectedTarget: binding,
              checkActive: _check,
            ).record;
      final guards = <ExperimentalWalletSelectionGuard>[...?old?.guards];
      if (guards.length >= ExperimentalWalletSelection.maximumGuards)
        throw StateError('Adoption source guard budget');
      await _guards(guards);
      await _pinSource();
      _check();
      _phase = ExperimentalAdoptionPhase.wrapping;
      final transfer = _root.runUnlockedSync(Uint8List.fromList);
      _transfer = transfer;
      late Uint8List wrapper;
      try {
        wrapper = await _call(
          'wrap',
          () => _targetPort.wrap(transfer, Uint8List.fromList(_vault)),
          bounded: false,
          domain: 'targetRoot',
        );
      } finally {
        transfer.fillRange(0, transfer.length, 0);
        _transfer = null;
      }
      _check();
      _locator = _targetPort.enrollmentId;
      final rawStore = _targetPort.storeId;
      if (_locator == null ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(_locator!) ||
          rawStore == null ||
          rawStore.length != 16 ||
          wrapper.length != 100 ||
          _locator == _hex(_sourceLocator) ||
          _same(rawStore, _sourceStoreId) ||
          guards.any(
            (g) => _hex(g.locator) == _locator || _same(g.storeId, rawStore),
          ))
        throw const FormatException('Fresh target binding differs');
      final store = _id(rawStore);
      final enrollment = _id(
            Uint8List.fromList([
              for (var i = 0; i < 32; i += 2)
                int.parse(_locator!.substring(i, i + 2), radix: 16),
            ]),
          ),
          keyId = _id(Uint8List.fromList(wrapper.sublist(24, 40)));
      if (_same(keyId, boot.keyId))
        throw const FormatException('Target reuses source key identity');
      _record = ExperimentalDeviceEnrollment.seal(
        sodium: _ownedSodium,
        rootKey: _root,
        vaultId: _vault,
        enrollmentId: enrollment,
        keyId: keyId,
        storeId: store,
        wrappedRoot: wrapper,
        createdAtUtc: _now().toUtc(),
      );
      ExperimentalDeviceEnrollment.open(
        sodium: _ownedSodium,
        rootKey: _root,
        encoded: _record!,
        expectedVaultId: _vault,
        expectedEnrollmentId: enrollment,
        expectedKeyId: keyId,
        expectedStoreId: store,
      );
      _check();
      _phase = ExperimentalAdoptionPhase.migrating;
      await _call(
        'openMigration',
        () => _migration.open(Uint8List.fromList(_reviewed)),
        bounded: false,
        domain: 'migration',
      );
      _check();
      final migration = await _call(
        'fullMigration',
        () => migrateExperimentalLegacyToPaged(
          sodium: _sodium,
          rootKey: _root,
          vaultId: _vault,
          reviewedHead: _reviewed,
          source: _migration.source,
          target: _migration.target,
          createdAtUtc: _now().toUtc(),
          nextObjectId: nextObjectId,
          checkCurrent: _check,
        ),
        bounded: false,
        domain: 'migration',
      );
      _head = migration.head;
      _check();
      _phase = ExperimentalAdoptionPhase.joiningMigration;
      await _call('joinMigration', _migration.close);
      _migrationClosed = true;
      _check();
      await _pinSource();
      _phase = ExperimentalAdoptionPhase.publishingEnrollment;
      final before = _attempts.length;
      _enrollmentAttempted = true;
      try {
        await _call(
          'publishEnrollment',
          () => _targetPort.publishEnrollment(Uint8List.fromList(_record!)),
          domain: 'targetRoot',
        );
      } catch (error) {
        _check();
        final reconciled = await _call(
          'reconcileEnrollment',
          () => reconcileExpectedEnrollment(Uint8List.fromList(_record!)),
        );
        _check();
        if (!reconciled) {
          terminal = ExperimentalAdoptionPhase.reconciliationRequired;
          _failedAt = _phase;
          _phase = terminal;
          _cause = error;
          throw ExperimentalAdoptionNeedsReconciliation(checkpoint);
        }
        _attempts[before].joined = true;
      }
      _check();
      _phase = ExperimentalAdoptionPhase.readingTarget;
      final raw = await _call(
        'readTargetState',
        () => readTargetState(_locator!),
      );
      _check();
      if (!_same(raw.enrollment, _record) || !_same(raw.head, _head))
        throw StateError('Published target readback differs');
      await _guards(guards);
      await _pinSource();
      _check();
      if (_targetPort.enrollmentId != _locator ||
          !_same(_targetPort.storeId, store))
        throw StateError('Target reservation replaced');
      guards.add(
        ExperimentalWalletSelectionGuard(
          locator: _sourceLocator,
          storeId: _sourceStoreId,
          enrollmentSha256: _sha(_sourceEnrollment),
          reviewedHeadSha256: _sha(_reviewed),
        ),
      );
      Uint8List operation() {
        for (var i = 0; i < 8; i++) {
          final id = _id(nextObjectId());
          if (!_same(id, old?.operationId) &&
              !_same(id, _sourceLocator) &&
              !_same(id, enrollment) &&
              !_same(id, store))
            return id;
        }
        throw StateError('Cannot allocate adoption operation');
      }

      _selection = ExperimentalWalletSelection.seal(
        sodium: _ownedSodium,
        rootKey: _root,
        record: ExperimentalWalletSelectionRecord(
          operationId: operation(),
          predecessorSha256: _previous == null
              ? Uint8List(32)
              : _sha(_previous!),
          target: ExperimentalWalletSelectionTarget(
            locator: enrollment,
            vaultId: _vault,
            storeId: store,
            enrollmentSha256: _sha(_record!),
          ),
          kind: ExperimentalWalletSelectionKind.migrate,
          createdAtUtc: _now().toUtc(),
          guards: guards,
        ),
        checkActive: _check,
      );
      _phase = ExperimentalAdoptionPhase.publishingSelection;
      final selectionAttempt = _attempts.length;
      Object? publicationError;
      try {
        await _call(
          'publishSelection',
          () => publishSelection(
            _optional(_previous),
            Uint8List.fromList(_selection!),
          ),
        );
      } catch (error) {
        publicationError = error;
        _check();
      }
      final actual = await _call('readSelectionBack', readSelection);
      _check();
      // readSelection is an explicitly ordered native journal barrier.
      _attempts[selectionAttempt].joined = true;
      if (!_same(actual, _selection)) {
        terminal = _same(actual, _previous)
            ? ExperimentalAdoptionPhase.reconciliationRequired
            : ExperimentalAdoptionPhase.conflict;
        _cause = publicationError ?? StateError('Selection readback differs');
        _failedAt = _phase;
        _phase = terminal;
        throw ExperimentalAdoptionNeedsReconciliation(checkpoint);
      }
      await _pinSource();
      _check();
      _phase = ExperimentalAdoptionPhase.cleanup;
      await _cleanup();
      _phase = ExperimentalAdoptionPhase.complete;
      return ExperimentalWalletAdoptionResult._(
        _locator!,
        _record!,
        _head!,
        _selection!,
      );
    } catch (error, stack) {
      final cleanupFailed = _phase == ExperimentalAdoptionPhase.cleanupRequired;
      if (_enrollmentAttempted && terminal == ExperimentalAdoptionPhase.failed)
        terminal = ExperimentalAdoptionPhase.reconciliationRequired;
      _failedAt ??= _phase;
      _cause ??= error;
      _capture(error);
      if (error is ExperimentalPagedMigrationNeedsReconciliation)
        _head = error.expectedHead;
      if (error is ExperimentalPagedMigrationCleanupRequired)
        _head = error.expectedHead;
      if (_inactive) terminal = ExperimentalAdoptionPhase.cancelled;
      revoke();
      _phase = terminal;
      if (cleanupFailed) {
        _phase = ExperimentalAdoptionPhase.cleanupRequired;
        throw ExperimentalAdoptionCleanupRequired(this);
      }
      try {
        await _cleanup();
      } catch (_) {
        _phase = ExperimentalAdoptionPhase.cleanupRequired;
        throw ExperimentalAdoptionCleanupRequired(this);
      }
      _phase = terminal;
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<void> cancel() async {
    revoke();
    Object? failure;
    StackTrace? trace;
    try {
      await _cleanup();
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    if (_begun) await _settled.future;
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  Future<void> retryClose() {
    revoke();
    return _cleanup();
  }

  Future<void> _cleanup() {
    if (_released) return Future.value();
    final existing = _closing;
    if (existing != null) return existing;
    final result = Completer<void>();
    _closing = result.future;
    () async {
      try {
        _transfer?.fillRange(0, _transfer!.length, 0);
        if (_inactive && !_migrationCancelled) {
          await _call('cancelMigration', _migration.cancel, cancellable: false);
          _migrationCancelled = true;
        }
        final pendingMigration = _attempts
            .where((a) => a.domain == 'migration' && !a.settled && !a.joined)
            .toList();
        if (pendingMigration.isNotEmpty)
          await _call(
            'joinCancelledMigration',
            () => Future.wait(pendingMigration.map((a) => a.done)),
            cancellable: false,
          );
        for (final closer in _keyRetries.toList()) {
          await _call('closeChildKeys', closer, cancellable: false);
          _keyRetries.remove(closer);
        }
        for (final key in _keys.toList()) key.dispose();
        _keyFailed = false;
        if (!_migrationClosed) {
          await _call('closeMigration', _migration.close, cancellable: false);
          _migrationClosed = true;
        }
        if (!_sourceClosed) {
          await _call('closeSourceStore', closeSourceStore, cancellable: false);
          _sourceClosed = true;
        }
        if (!_metadataClosed) {
          final closeMetadata = closeMetadataCallbacks;
          if (closeMetadata != null) {
            await _call(
              'closeMetadataCallbacks',
              closeMetadata,
              cancellable: false,
            );
          }
          _metadataClosed = true;
        }
        if (_inactive && !_targetCancelled) {
          await _call(
            'cancelTargetRoot',
            _targetPort.cancel,
            cancellable: false,
          );
          _targetCancelled = true;
          for (final a in _attempts.where((a) => a.domain == 'targetRoot'))
            a.joined = true;
        }
        if (!_targetClosed) {
          await _call('closeTargetRoot', _targetPort.close, cancellable: false);
          _targetClosed = true;
          for (final a in _attempts.where((a) => a.domain == 'targetRoot'))
            a.joined = true;
        }
        if (_attempts.any((a) => !a.settled && !a.joined))
          throw StateError(
            'Unjoined callback requires explicit reconciliation/restart',
          );
        _released = true;
        result.complete();
      } catch (error, stack) {
        _cause ??= error;
        _phase = ExperimentalAdoptionPhase.cleanupRequired;
        result.completeError(error, stack);
      } finally {
        _closing = null;
      }
    }();
    return result.future;
  }
}

// Enrollment's existing codec disposes in finally without an external failed-key
// owner. This narrow proxy registers each derived key BEFORE returning it and
// retains it when disposal fails. No borrowed root key is ever registered.
final class _AdoptionKey implements SecureKey {
  _AdoptionKey(this.inner, this.owner);
  final SecureKey inner;
  final ExperimentalWalletAdoption owner;
  bool released = false;
  @override
  int get length => inner.length;
  @override
  SecureKey copy() => inner.copy();
  @override
  Uint8List extractBytes() => inner.extractBytes();
  @override
  T runUnlockedSync<T>(
    T Function(Uint8List) callback, {
    bool writable = false,
  }) => inner.runUnlockedSync(callback, writable: writable);
  @override
  FutureOr<T> runUnlockedAsync<T>(
    FutureOr<T> Function(Uint8List) callback, {
    bool writable = false,
  }) => inner.runUnlockedAsync(callback, writable: writable);
  @override
  void dispose() {
    if (released) return;
    try {
      inner.dispose();
      released = true;
      owner._keys.remove(this);
    } catch (_) {
      owner._keyFailed = true;
      rethrow;
    }
  }
}

SecureKey _real(SecureKey key) => key is _AdoptionKey ? key.inner : key;

final class _AdoptionKdf implements Kdf {
  _AdoptionKdf(this.inner, this.owner);
  final Kdf inner;
  final ExperimentalWalletAdoption owner;
  @override
  SecureKey deriveFromKey({
    required SecureKey masterKey,
    required String context,
    required BigInt subkeyId,
    required int subkeyLen,
  }) {
    final key = _AdoptionKey(
      inner.deriveFromKey(
        masterKey: _real(masterKey),
        context: context,
        subkeyId: subkeyId,
        subkeyLen: subkeyLen,
      ),
      owner,
    );
    owner._keys.add(key);
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnsupportedError('Unsupported adoption KDF');
}

final class _AdoptionAead implements Aead {
  _AdoptionAead(this.inner);
  final Aead inner;
  @override
  Uint8List encrypt({
    required Uint8List message,
    required Uint8List nonce,
    required SecureKey key,
    Uint8List? additionalData,
  }) => inner.encrypt(
    message: message,
    nonce: nonce,
    key: _real(key),
    additionalData: additionalData,
  );
  @override
  Uint8List decrypt({
    required Uint8List cipherText,
    required Uint8List nonce,
    required SecureKey key,
    Uint8List? additionalData,
  }) => inner.decrypt(
    cipherText: cipherText,
    nonce: nonce,
    key: _real(key),
    additionalData: additionalData,
  );
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnsupportedError('Unsupported adoption AEAD');
}

final class _AdoptionAuth implements Auth {
  _AdoptionAuth(this.inner);
  final Auth inner;
  @override
  int get bytes => inner.bytes;
  @override
  int get keyBytes => inner.keyBytes;
  @override
  SecureKey keygen() => inner.keygen();
  @override
  Uint8List call({required Uint8List message, required SecureKey key}) =>
      inner(message: message, key: _real(key));
  @override
  bool verify({
    required Uint8List tag,
    required Uint8List message,
    required SecureKey key,
  }) => inner.verify(tag: tag, message: message, key: _real(key));
}

final class _AdoptionCrypto implements CryptoSumo {
  _AdoptionCrypto(CryptoSumo inner, ExperimentalWalletAdoption owner)
    : kdf = _AdoptionKdf(inner.kdf, owner),
      aeadXChaCha20Poly1305IETF = _AdoptionAead(
        inner.aeadXChaCha20Poly1305IETF,
      ),
      auth = _AdoptionAuth(inner.auth);
  @override
  final Kdf kdf;
  @override
  final Aead aeadXChaCha20Poly1305IETF;
  @override
  final Auth auth;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnsupportedError('Unsupported adoption crypto');
}

final class _AdoptionSodium implements SodiumSumo {
  _AdoptionSodium(this.inner, ExperimentalWalletAdoption owner)
    : crypto = _AdoptionCrypto(inner.crypto, owner);
  final SodiumSumo inner;
  @override
  final CryptoSumo crypto;
  @override
  Randombytes get randombytes => inner.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw UnsupportedError('Unsupported adoption SDK');
}
