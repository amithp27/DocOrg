/// Portable UI ownership over an existing experimental enrollment. No UI/native
/// imports, key getters, automatic enrollment creation or real-source admission.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'experimental_storage_compatibility.dart';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/experimental_metadata_projection_record.dart';
import 'package:vault_core/experimental_persistent_index.dart';
import 'package:vault_core/vault_core.dart' show OperationEpoch;

import 'experimental_enrolled_wallet_session.dart';
import 'experimental_wallet_preference.dart';
import 'experimental_pending_wallet_selection.dart';
import 'experimental_wallet_selection.dart';
import 'experimental_document_import.dart';
import 'experimental_synthetic_store_probe.dart'
    show ExperimentalCommitOutcomeUnknown;
import 'experimental_archive_acquisition.dart';
import 'experimental_archive_export.dart';
import 'experimental_recovery_candidate.dart';
import 'experimental_document_view.dart';
import 'experimental_synthetic_enrollment_probe.dart';
import 'experimental_wallet_documents.dart';
import 'experimental_history_budget.dart';
import 'experimental_original_document_copy.dart';

part 'src/experimental_persistent_controller.dart';

enum ExperimentalWalletPhase {
  locked,
  unlocking,
  ready,
  working,
  locking,
  blocked,
}

enum ExperimentalWalletProblem {
  unlockFailed,
  operationFailed,
  cleanupFailed,
  observerFailed,
  historyCapacity,
  unsupportedFormat,
}

/// An in-process UI action scoped to one exact controller/unlock generation.
/// This is not a native export grant or a replacement for root authentication.
final class ExperimentalWalletAction {
  ExperimentalWalletAction._(this._owner, this._generation);
  final Object _owner;
  final int _generation;
}

/// Key-free configuration for an explicit completed CREATE/RESTORE intent.
/// The controller alone invokes the private-root Session operation. Ordinary
/// startup and old unique legacy wallets must not receive this configuration.
final class ExperimentalWalletPreferencePublication {
  ExperimentalWalletPreferencePublication({
    required ExperimentalWalletSelectionKind kind,
    required ExperimentalEnrolledPreferencePorts Function() createPorts,
    required void Function(Uint8List selection) onPublished,
    ExperimentalPendingWalletSelection? pendingHint,
    bool alreadySelected = false,
    Future<bool> Function(
      ExperimentalDocumentList listing,
      bool previousChoiceChanged,
    )?
    confirmUseWallet,
    Future<void> Function()? cancelConfirmation,
  }) : _kind = kind,
       _createPorts = createPorts,
       _onPublished = onPublished,
       _pendingHint = pendingHint,
       _alreadySelected = alreadySelected,
       _confirm = confirmUseWallet,
       _cancelConfirmation = cancelConfirmation {
    if (confirmUseWallet != null && cancelConfirmation == null)
      throw ArgumentError('Confirmation must have an exact cancellation owner');
    if (alreadySelected && pendingHint == null)
      throw ArgumentError('Selected reconciliation requires exact hint');
    if (kind == ExperimentalWalletSelectionKind.migrate)
      throw ArgumentError('Migration requires adoption');
  }
  final ExperimentalWalletSelectionKind _kind;
  final ExperimentalEnrolledPreferencePorts Function() _createPorts;
  final void Function(Uint8List) _onPublished;
  final ExperimentalPendingWalletSelection? _pendingHint;
  final bool _alreadySelected;
  final Future<bool> Function(ExperimentalDocumentList, bool)? _confirm;
  final Future<void> Function()? _cancelConfirmation;
}

final class ExperimentalWalletController {
  ExperimentalWalletController({
    required this.locator,
    required this.createPort,
    this.createPersistentIndex,
    this.createSelectionGuard,
    this.enableAppend = false,
    ExperimentalWalletPreferencePublication? preferencePublication,
  }) : _preferencePublication = preferencePublication {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator)) {
      throw ArgumentError('Exact enrollment locator required');
    }
  }
  final String locator;
  final bool enableAppend;
  final ExperimentalEnrollmentRootPort Function() createPort;
  final ExperimentalPersistentIndexPort Function()? createPersistentIndex;
  final ExperimentalEnrolledSelectionGuard? Function()? createSelectionGuard;
  final ExperimentalWalletPreferencePublication? _preferencePublication;
  bool _preferenceAttempted = false, _preferencePublished = false;
  Future<void> Function()? _openingMetadataClose, _cancelPendingConfirmation;
  _PersistentController? _persistent;
  bool get usingPersistentIndex => _persistent?.using == true;
  void Function()? onChanged;
  ExperimentalWalletPhase _phase = ExperimentalWalletPhase.locked;
  ExperimentalWalletProblem? _problem;
  ExperimentalEnrollmentRootPort? _port;
  ExperimentalEnrolledWalletSession? _session;
  final _failedOpenings = <ExperimentalOpeningWalletCleanup, Object>{};
  final _reportedOpeningFailures = <ExperimentalOpeningWalletCleanup>{};
  ExperimentalDocumentList? _listing;
  final _metadataEpoch = OperationEpoch();
  ExperimentalMetadataIndex? _metadataIndex;
  final Map<String, ExperimentalStoredDocument> _indexedDocuments = {};
  Map<ExperimentalDocumentKind, String> _typeSearchLabels = const {};
  List<ExperimentalStoredDocument> _visible = const [];
  ExperimentalMetadataCursor? _nextSearchPage;
  int _searchRevision = 0;
  bool _loadingMore = false;
  void Function()? _revoke;
  Future<void> Function()? _cancelInput;
  final _transientRevocations = <Object, void Function()>{};
  Completer<void>? _openingSettled, _operationSettled;
  Future<void>? _closing;
  int _generation = 0;
  bool _disposed = false, _newestFirst = true;
  PreferredDocumentSort? _appliedDefaultSort;
  String _query = '';
  String? _personFilter;
  ExperimentalWalletPhase get phase => _phase;
  ExperimentalWalletProblem? get problem => _problem;
  List<ExperimentalStoredDocument> get documents => _visible;
  bool get hasMoreDocuments =>
      usingPersistentIndex ? _persistent!.hasMore : _nextSearchPage != null;
  bool get loadingMoreDocuments => _loadingMore;
  ExperimentalDocumentList? get reviewedListing => _listing;
  String get query => _query;
  String? get personFilter => _personFilter;
  bool get newestFirst => _newestFirst;
  bool get isDisposed => _disposed;

  /// Synchronous clearing of caller-owned transient secret buffers on lock.
  /// Callback must not await lock; native adapters still own/join their IO.
  void Function() registerTransientRevocation(void Function() revoke) {
    if (_disposed ||
        !{
          ExperimentalWalletPhase.ready,
          ExperimentalWalletPhase.working,
        }.contains(_phase)) {
      throw StateError('Transient owner requires an unlocked wallet');
    }
    final token = Object();
    _transientRevocations[token] = revoke;
    return () => _transientRevocations.remove(token);
  }

  ExperimentalWalletAction beginAction() {
    if (_disposed || _phase != ExperimentalWalletPhase.ready)
      throw StateError('Wallet action unavailable');
    return ExperimentalWalletAction._(this, _generation);
  }

  bool isCurrentAction(ExperimentalWalletAction action) =>
      !_disposed &&
      (_phase == ExperimentalWalletPhase.ready ||
          _phase == ExperimentalWalletPhase.working) &&
      identical(action._owner, this) &&
      action._generation == _generation;
  void requireAction(ExperimentalWalletAction action) {
    if (!isCurrentAction(action)) throw StateError('Wallet action revoked');
  }

  void _notify() {
    if (_disposed) return;
    try {
      onChanged?.call();
    } catch (_) {
      // A rendering observer cannot prevent key revocation/native release.
      _problem ??= ExperimentalWalletProblem.observerFailed;
    }
  }

  void _check(int generation) {
    if (_disposed || generation != _generation)
      throw StateError('Wallet UI operation revoked');
  }

  void _indexListing() {
    final preferredSort =
        _listing?.household?.profile.preferences?.sort ??
        PreferredDocumentSort.newestFirst;
    if (_appliedDefaultSort != preferredSort) {
      _newestFirst = preferredSort == PreferredDocumentSort.newestFirst;
      _appliedDefaultSort = preferredSort;
    }
    _metadataIndex?.close();
    _metadataIndex = null;
    _indexedDocuments.clear();
    _metadataEpoch.invalidate();
    final index = ExperimentalMetadataIndex(_metadataEpoch);
    try {
      final people = <String, String>{
        'self': 'Myself',
        ...?_listing?.household?.people,
      };
      for (final person in people.entries) {
        index.setPerson(person.key, person.value);
      }
      for (final doc
          in _listing?.documents ?? const <ExperimentalStoredDocument>[]) {
        final id = doc.documentId
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        _upsertDocument(index, doc);
        _indexedDocuments[id] = doc;
      }
      _metadataIndex = index;
      _persistent?.sourceChanged();
    } catch (_) {
      index.close();
      _indexedDocuments.clear();
      rethrow;
    }
  }

  void _upsertDocument(
    ExperimentalMetadataIndex index,
    ExperimentalStoredDocument doc,
  ) {
    final id = doc.documentId
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    index.upsert(
      ExperimentalMetadataRecord(
        document: ExperimentalDocumentDraft(
          id: id,
          kind: doc.kind,
          name: doc.name,
          personIds: doc.personIds,
        ),
        createdAtUtc: doc.createdAtUtc,
        typeLabel: doc.customTypeName ?? doc.kind.displayLabel,
        typeSearchAliases: [
          if (doc.customTypeName == null && _typeSearchLabels[doc.kind] != null)
            _typeSearchLabels[doc.kind]!,
        ],
      ),
    );
  }

  void _indexImported(ExperimentalStoredDocument doc) {
    final index = _metadataIndex;
    if (index == null) throw StateError('Import metadata index unavailable');
    _upsertDocument(index, doc);
    final id = doc.documentId
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    _indexedDocuments[id] = doc;
    // Persistent SQL projection still uses its existing authenticated rebuild.
    _persistent?.sourceChanged();
  }

  void _filter() {
    final people = <String, String>{
      'self': 'Myself',
      ...?_listing?.household?.people,
    };
    if (_personFilter != null &&
        _personFilter != 'self' &&
        !people.containsKey(_personFilter)) {
      _personFilter = null;
    }
    ++_searchRevision;
    _loadingMore = false;
    _nextSearchPage = null;
    final index = _metadataIndex;
    if (index == null) {
      _visible = const [];
      return;
    }
    final page = index.search(
      query: _query,
      personId: _personFilter,
      newestFirst: _newestFirst,
    );
    _visible = List.unmodifiable(
      page.records.map((r) => _indexedDocuments[r.document.id]!),
    );
    _nextSearchPage = page.next;
    _persistent?.filterChanged();
  }

  /// One bounded scan page per request, yielding before the scan. Never drains
  /// all continuation pages synchronously or appends results from an old query.
  Future<void> loadMoreDocuments() async {
    if (_disposed ||
        (_phase != ExperimentalWalletPhase.ready &&
            _phase != ExperimentalWalletPhase.working)) {
      throw StateError('Wallet metadata unavailable');
    }
    if (usingPersistentIndex) {
      await _persistent!.loadMore();
      return;
    }
    final cursor = _nextSearchPage, index = _metadataIndex;
    if (_loadingMore || cursor == null || index == null) return;
    final revision = _searchRevision;
    _loadingMore = true;
    _notify();
    try {
      await Future<void>.delayed(Duration.zero);
      if (_disposed ||
          revision != _searchRevision ||
          !identical(index, _metadataIndex))
        return;
      final page = index.search(
        query: _query,
        personId: _personFilter,
        newestFirst: _newestFirst,
        cursor: cursor,
      );
      if (_disposed || revision != _searchRevision) return;
      _visible = List.unmodifiable([
        ..._visible,
        ...page.records.map((r) => _indexedDocuments[r.document.id]!),
      ]);
      _nextSearchPage = page.next;
    } finally {
      if (revision == _searchRevision) {
        _loadingMore = false;
        _notify();
      }
    }
  }

  void setQuery(String query) {
    if (_phase != ExperimentalWalletPhase.ready &&
        _phase != ExperimentalWalletPhase.working) {
      throw StateError('Wallet metadata unavailable');
    }
    if (query.length > 256) throw ArgumentError('Search query too long');
    _query = query;
    _filter();
    _notify();
  }

  /// Rebuild the unlocked index when public interface labels change. This
  /// never writes the vault, changes an action/head or translates saved text.
  void setDocumentTypeSearchLabels(
    Map<ExperimentalDocumentKind, String> labels,
  ) {
    if (_disposed) throw StateError('Wallet disposed');
    for (final label in labels.values) {
      if (label.trim().isEmpty ||
          label.length > 256 ||
          label.runes.length > 128 ||
          label.runes.any((r) => r < 32 || r == 127)) {
        throw ArgumentError('Invalid interface type label');
      }
    }
    if (_typeSearchLabels.length == labels.length &&
        labels.entries.every((e) => _typeSearchLabels[e.key] == e.value)) {
      return;
    }
    _typeSearchLabels = Map.unmodifiable(labels);
    if (_metadataIndex != null) {
      _indexListing();
      _filter();
      _notify();
    }
  }

  void setPersonFilter(String? personId) {
    if (_phase != ExperimentalWalletPhase.ready &&
        _phase != ExperimentalWalletPhase.working) {
      throw StateError('Wallet metadata unavailable');
    }
    if (personId != null &&
        personId != 'self' &&
        _listing?.household?.people.containsKey(personId) != true) {
      throw ArgumentError('Unknown family member');
    }
    _personFilter = personId;
    _filter();
    _notify();
  }

  void setNewestFirst(bool value) {
    if (_phase != ExperimentalWalletPhase.ready &&
        _phase != ExperimentalWalletPhase.working) {
      throw StateError('Wallet metadata unavailable');
    }
    _newestFirst = value;
    _filter();
    _notify();
  }

  Future<void> unlock() async {
    if (_disposed) throw StateError('Wallet controller disposed');
    final closing = _closing;
    if (closing != null)
      await closing; // Never replace a native/lifecycle owner early.
    if (_disposed) throw StateError('Wallet controller disposed');
    if (_phase == ExperimentalWalletPhase.ready) return;
    if (_phase != ExperimentalWalletPhase.locked)
      throw StateError('Wallet ownership not released');
    if (_preferenceAttempted && !_preferencePublished)
      throw StateError('Preferred wallet outcome requires reconciliation');
    final generation = ++_generation, settled = Completer<void>();
    var sessionLockedWhileOpening = false;
    _openingSettled = settled;
    _phase = ExperimentalWalletPhase.unlocking;
    _problem = null;
    try {
      _port = createPort();
      _notify();
      _check(generation);
      final preference = _preferencePublication;
      ExperimentalEnrolledPreferencePorts? selectedPorts;
      var selectedGuard = createSelectionGuard?.call();
      if (preference != null &&
          preference._alreadySelected &&
          !_preferencePublished) {
        selectedPorts = preference._createPorts();
        _openingMetadataClose = selectedPorts.closeMetadataCallbacks;
        if (selectedGuard == null)
          throw StateError('Selected hint requires normal MAC guard');
        selectedGuard = ExperimentalEnrolledSelectionGuard.withMetadataOwner(
          guard: selectedGuard,
          close: selectedPorts.closeMetadataCallbacks,
        );
      }
      final opened = await ExperimentalEnrolledWalletSession.unlock(
        port: _port!,
        locator: locator,
        enableAppend: enableAppend,
        selectionGuard: selectedGuard,
        registerKeyRevocation: (callback) {
          if (generation == _generation && !_disposed) {
            _revoke = callback;
          } else {
            callback?.call();
          }
        },
        onLocked: () {
          if (generation == _generation) {
            if (_phase == ExperimentalWalletPhase.working)
              _problem ??= ExperimentalWalletProblem.operationFailed;
            if (_phase == ExperimentalWalletPhase.unlocking) {
              sessionLockedWhileOpening = true;
              _problem ??= ExperimentalWalletProblem.unlockFailed;
            }
            _scheduleLock();
          }
        },
      );
      if (generation != _generation || _disposed) {
        await opened.close();
        throw StateError('Late unlock rejected');
      }
      _session = opened;
      _persistent = createPersistentIndex == null
          ? null
          : _PersistentController(this, opened, generation);
      final listing = await opened.documents();
      _check(generation);
      if (preference != null && !_preferencePublished) {
        ExperimentalEnrolledPreferencePorts? reviewPorts;
        Uint8List? explicitlyConfirmedPrevious;
        if (!preference._alreadySelected && preference._confirm != null) {
          var previousChanged = false;
          Uint8List? reviewedPrevious;
          if (preference._pendingHint != null) {
            reviewPorts = preference._createPorts();
            _openingMetadataClose =
                reviewPorts.closeMetadataCallbacks; // Before metadata IO.
            reviewedPrevious =
                ExperimentalPendingWalletSelection.observedSelectionDigest(
                  await reviewPorts.readSelection(),
                );
            _check(generation);
            previousChanged =
                base64Encode(reviewedPrevious) !=
                base64Encode(preference._pendingHint.observedSelectionSha256);
          }
          _cancelPendingConfirmation = preference._cancelConfirmation;
          bool confirmed;
          try {
            confirmed = await preference._confirm(listing, previousChanged);
          } finally {
            _cancelPendingConfirmation = null;
          }
          _check(generation);
          if (!confirmed) throw StateError('Wallet choice not confirmed');
          if (previousChanged) explicitlyConfirmedPrevious = reviewedPrevious;
        }
        Uint8List knownSelection;
        if (preference._alreadySelected) {
          final ports = selectedPorts!;
          final actual = await ports.readSelection();
          _check(generation);
          if (actual == null) throw StateError('Saved selection disappeared');
          await opened.verifySelectedPendingHint(
            hint: preference._pendingHint!,
            actualSelection: actual,
          );
          _check(generation);
          final hint = await ports.readPendingHint?.call();
          _check(generation);
          if (hint != null) {
            if (base64Encode(hint) !=
                base64Encode(preference._pendingHint.encode()))
              throw StateError('Pending hint changed');
            try {
              await ports.clearPendingHint!(hint);
            } catch (_) {
              if (await ports.readPendingHint?.call() != null) rethrow;
            }
          }
          await ports.closeMetadataCallbacks();
          _openingMetadataClose = null;
          knownSelection = actual;
        } else {
          _preferenceAttempted =
              true; // Never repeat a write after uncertainty.
          ExperimentalWalletPreferenceResult result;
          try {
            result = await opened.publishPreferredWallet(
              kind: preference._kind,
              ports: reviewPorts ?? preference._createPorts(),
              pendingHint: preference._pendingHint,
              expectedPreviousSelectionSha256: explicitlyConfirmedPrevious,
            );
          } on ExperimentalWalletPreferenceNeedsReconciliation {
            result = await opened
                .reconcilePreferredWallet(); // READ ONLY exact attempt.
          }
          knownSelection = result.selection;
          _openingMetadataClose = null;
        }
        _check(generation);
        _preferencePublished = true;
        preference._onPublished(knownSelection);
        _check(generation);
      }
      _listing = listing;
      _indexListing();
      _filter();
      _phase = ExperimentalWalletPhase.ready;
      _notify();
    } catch (error) {
      if (error is ExperimentalWalletOpenCleanupRequired) {
        // Ownership is retained even if this exact opening's onLocked callback
        // already started the lock barrier. That barrier joins late owners only
        // after opening settles; no new port may replace them first.
        _failedOpenings[error.cleanup] = error.cleanupError;
        _problem = ExperimentalWalletProblem.cleanupFailed;
        if (generation == _generation) _scheduleLock();
      } else if (error is ExperimentalUnsupportedStorageFormat &&
          sessionLockedWhileOpening &&
          identical(_openingSettled, settled) &&
          _phase == ExperimentalWalletPhase.locking &&
          _problem == ExperimentalWalletProblem.unlockFailed) {
        // This exact opening session's cleanup already advanced the lock
        // generation. Keep its refusal reason without reviving access or letting
        // an independently cancelled/stale opening update another generation.
        _problem = ExperimentalWalletProblem.unsupportedFormat;
        _notify();
      } else if (generation == _generation) {
        _problem = error is ExperimentalUnsupportedStorageFormat
            ? ExperimentalWalletProblem.unsupportedFormat
            : ExperimentalWalletProblem.unlockFailed;
        _scheduleLock();
      }
      rethrow;
    } finally {
      settled.complete();
      if (identical(_openingSettled, settled)) _openingSettled = null;
    }
  }

  /// Join an existing operation without unlocking, retrying or changing its result.
  Future<void> waitForIdle() async {
    while (_operationSettled != null) {
      await _operationSettled!.future;
    }
    if (_disposed || _phase != ExperimentalWalletPhase.ready) {
      throw StateError('Wallet is not ready');
    }
  }

  Future<T> _operation<T>(
    Future<T> Function(ExperimentalEnrolledWalletSession) work, {
    Future<void> Function()? cancelInput,
  }) async {
    if (_disposed ||
        _phase != ExperimentalWalletPhase.ready ||
        _session == null) {
      throw StateError('Wallet is not ready');
    }
    final generation = _generation,
        settled = Completer<void>(),
        session = _session!;
    _operationSettled = settled;
    _cancelInput = cancelInput;
    _phase = ExperimentalWalletPhase.working;
    _problem = null;
    _persistent?.sourceChanging();
    ExperimentalExportReceipt? archiveReceipt;
    ExperimentalOriginalCopyReceipt? originalReceipt;
    ExperimentalImportedDocument? importedReceipt;
    try {
      _notify();
      _check(generation);
      final previousListing = _listing;
      final result = await work(session);
      if (result is ExperimentalImportedDocument) importedReceipt = result;
      if (result is ExperimentalExportReceipt) archiveReceipt = result;
      if (result is ExperimentalOriginalCopyReceipt) originalReceipt = result;
      _check(generation);
      final projected =
          result is ExperimentalImportedDocument && previousListing != null
          ? await session.projectImportedDocument(
              previous: previousListing,
              imported: result,
            )
          : null;
      _check(generation);
      final listing = projected ?? await session.documents();
      _check(generation);
      _listing = listing;
      if (projected != null && result is ExperimentalImportedDocument) {
        final id = result.documentId;
        _indexImported(
          listing.documents.singleWhere(
            (doc) => base64Encode(doc.documentId) == base64Encode(id),
          ),
        );
      } else {
        _indexListing();
      }
      _filter();
      _phase = ExperimentalWalletPhase.ready;
      _notify();
      if (archiveReceipt != null || originalReceipt != null) _check(generation);
      return result;
    } catch (error, trace) {
      if (generation == _generation) {
        _problem = error is ExperimentalHistoryCapacityReached
            ? ExperimentalWalletProblem.historyCapacity
            : error is ExperimentalUnsupportedStorageFormat
            ? ExperimentalWalletProblem.unsupportedFormat
            : ExperimentalWalletProblem.operationFailed;
        _scheduleLock();
      }
      if (archiveReceipt != null && error is! ExperimentalExportFailure) {
        Error.throwWithStackTrace(
          ExperimentalExportFailure(
            error,
            publicationAttempted: true,
            cleanupRequired: false,
          ),
          trace,
        );
      }
      if (originalReceipt != null &&
          error is! ExperimentalOriginalCopyFailure) {
        Error.throwWithStackTrace(
          ExperimentalOriginalCopyFailure(
            cause: error,
            writeAttempted: true,
            readbackVerified: true,
            cleanupRequired: false,
          ),
          trace,
        );
      }
      if (importedReceipt != null &&
          error is! ExperimentalCommitOutcomeUnknown) {
        Error.throwWithStackTrace(
          ExperimentalCommitOutcomeUnknown(error),
          trace,
        );
      }
      rethrow; // No automatic publication retry or assumed rollback.
    } finally {
      settled.complete();
      if (identical(_operationSettled, settled)) {
        _operationSettled = null;
        if (_phase == ExperimentalWalletPhase.ready) _cancelInput = null;
      }
    }
  }

  Future<void> refresh() => _operation((session) async {});
  Future<ExperimentalRecoveryKitCandidate> createRecoveryKitCandidate({
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.createRecoveryKitCandidate(reviewedHead: head),
    );
  }

  Future<void> protectRecoveryKitCandidate({
    required ExperimentalRecoveryKitCandidate candidate,
    required Uint8List password,
    String hint = '',
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final owned = Uint8List.fromList(password);
    return _operation(
      (session) => session.protectRecoveryKitCandidate(
        candidate: candidate,
        password: owned,
        hint: hint,
      ),
    ).whenComplete(() => owned.fillRange(0, owned.length, 0));
  }

  Future<void> registerRecoveryKitCandidate({
    required ExperimentalRecoveryKitCandidate candidate,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    return _operation(
      (session) => session.registerRecoveryKitCandidate(candidate),
    );
  }

  Future<void> stageRecoveryKitCandidate({
    required ExperimentalRecoveryKitCandidate candidate,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    return _operation(
      (session) => session.stageRecoveryKitCandidate(candidate),
    );
  }

  Future<void> verifySavedRecoveryKit({
    required Uint8List reviewedHead,
    required Uint8List encodedKit,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.verifySavedRecoveryKit(
        reviewedHead: head,
        encodedKit: encodedKit,
      ),
    ).then(
      (_) => requireAction(action),
    ); // Reject observer-triggered late lock.
  }

  Future<ExperimentalExportReceipt> exportRetainedArchive({
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
    required SecureKey recoveryKey,
    required Uint8List envelopeId,
    required Uint8List recoveryEnvelope,
    required ExperimentalArchiveDestinationFactory createDestination,
    bool requireRegisteredEnvelope = true,
    void Function(ExperimentalExportPhase phase)? onChanged,
  }) {
    requireAction(action);
    final head = Uint8List.fromList(reviewedHead),
        identity = Uint8List.fromList(envelopeId),
        envelope = Uint8List.fromList(recoveryEnvelope);
    return _operation(
      (session) => session.exportRetainedArchive(
        reviewedHead: head,
        recoveryKey: recoveryKey,
        envelopeId: identity,
        recoveryEnvelope: envelope,
        createDestination: createDestination,
        requireRegisteredEnvelope: requireRegisteredEnvelope,
        onChanged: onChanged,
      ),
    );
  }

  Future<ExperimentalOriginalCopyReceipt> copyOriginalDocument({
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
    required ExperimentalOriginalDocumentTarget target,
  }) {
    requireAction(action);
    final document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId),
        head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.copyOriginalDocument(
        documentId: document,
        payloadId: payload,
        reviewedHead: head,
        target: target,
        isCurrent: () => isCurrentAction(action),
      ),
      cancelInput: target.interrupt,
    );
  }

  Future<ExperimentalDocumentViewLease> stagePrivateDocument({
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
    required ExperimentalPrivateDocumentQuarantine Function() createQuarantine,
  }) {
    requireAction(action);
    final document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId),
        head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.stageDocument(
        documentId: document,
        payloadId: payload,
        reviewedHead: head,
        createQuarantine: createQuarantine,
      ),
    );
  }

  Future<void> importDocument({
    required Stream<Uint8List> plaintext,
    required String sourceDisplayName,
    String? friendlyName,
    String? customTypeName,
    DocumentReminderDraft? reminder,
    ExperimentalDocumentFileMetadata? fileMetadata,
    required ExperimentalDocumentKind kind,
    required Set<String> personIds,
    required Set<String> knownPeople,
    Future<void> Function()? cancelSource,
    ExperimentalWalletAction? action,
    Uint8List? reviewedHead,
  }) {
    if (action != null) requireAction(action);
    final review = reviewedHead ?? (action == null ? null : _listing?.head);
    final head = review == null ? null : Uint8List.fromList(review);
    if (action != null && head == null)
      throw StateError('Reviewed wallet unavailable');
    // Freeze UI-owned inputs before any asynchronous work.
    final people = Set<String>.of(personIds),
        known = Set<String>.of(knownPeople);
    return _operation((session) async {
      return session.importDocument(
        plaintext: plaintext,
        sourceDisplayName: sourceDisplayName,
        friendlyName: friendlyName,
        customTypeName: customTypeName,
        reminder: reminder,
        fileMetadata: fileMetadata,
        kind: kind,
        personIds: people,
        knownPeople: known,
        reviewedHead: head,
      );
    }, cancelInput: cancelSource).then<void>((_) {});
  }

  Future<void> replaceDocumentAsset({
    required Stream<Uint8List> plaintext,
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    ExperimentalDocumentFileMetadata? fileMetadata,
    required ExperimentalWalletAction action,
    Future<void> Function()? cancelSource,
  }) {
    requireAction(action);
    final document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId),
        head = Uint8List.fromList(reviewedHead);
    return _operation((session) async {
      await session.replaceDocumentAsset(
        plaintext: plaintext,
        fileMetadata: fileMetadata,
        documentId: document,
        payloadId: payload,
        reviewedHead: head,
      );
    }, cancelInput: cancelSource);
  }

  Future<void> renameDocument({
    required Uint8List documentId,
    required Uint8List reviewedHead,
    required String name,
    Set<String>? personIds,
    bool updateReminder = false,
    DocumentReminderDraft? reminder,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final selectedPeople = personIds == null ? null : Set<String>.of(personIds);
    final document = Uint8List.fromList(documentId),
        head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.renameDocument(
        documentId: document,
        reviewedHead: head,
        name: name,
        personIds: selectedPeople,
        updateReminder: updateReminder,
        reminder: reminder,
      ),
    );
  }

  Future<void> deleteDocument({
    required Uint8List documentId,
    required Uint8List reviewedHead,
    ExperimentalWalletAction? action,
  }) {
    if (action != null) requireAction(action);
    final id = Uint8List.fromList(documentId),
        head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.deleteDocument(documentId: id, reviewedHead: head),
    );
  }

  Future<void> updateHousehold({
    required ExperimentalPrivateHousehold household,
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) =>
          session.updateHousehold(household: household, reviewedHead: head),
    );
  }

  Future<void> putTrip({
    required ExperimentalPrivateTrip trip,
    bool? phoneNotificationsRequested,
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.putTrip(
        trip: trip,
        reviewedHead: head,
        phoneNotificationsRequested: phoneNotificationsRequested,
      ),
    );
  }

  Future<void> deleteTrip({
    required String tripId,
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
  }) {
    requireAction(action);
    final head = Uint8List.fromList(reviewedHead);
    return _operation(
      (session) => session.deleteTrip(tripId: tripId, reviewedHead: head),
    );
  }

  void _scheduleLock() {
    unawaited(
      lock().catchError((Object _) {}),
    ); // State retains cleanup failure; explicit retry required.
  }

  /// Clears visible metadata and revokes keys synchronously. Completion joins
  /// pending operations AND native cleanup. A stalled source keeps admission
  /// closed; a source adapter should provide cancelSource to interrupt its IO.
  Future<void> lock() {
    final pending = _closing;
    if (pending != null) return pending;
    final completion = Completer<void>();
    _closing = completion.future;
    ++_generation;
    final persistentJob = _persistent?.stop();
    final opening = _openingSettled?.future,
        operation = _operationSettled?.future;
    final session = _session,
        port = _port,
        revoke = _revoke,
        cancelInput = _cancelInput;
    _revoke = null;
    _listing = null;
    _appliedDefaultSort = null;
    _metadataEpoch.invalidate();
    _metadataIndex?.close();
    _metadataIndex = null;
    _indexedDocuments.clear();
    _visible = const [];
    _nextSearchPage = null;
    _loadingMore = false;
    ++_searchRevision;
    _query = '';
    _personFilter = null;
    _phase = ExperimentalWalletPhase.locking;
    Object? failure;
    StackTrace? trace;
    final transients = Map<Object, void Function()>.of(_transientRevocations);
    _transientRevocations.clear();
    for (final entry in transients.entries) {
      try {
        entry.value();
      } catch (error, stack) {
        _transientRevocations[entry.key] = entry.value;
        failure ??= error;
        trace ??= stack;
      }
    }
    try {
      revoke?.call();
    } catch (error, stack) {
      _revoke ??= revoke; // A failed synchronous owner must remain retryable.
      failure = error;
      trace = stack;
    }
    // close() synchronously revokes session keys, before a view can repaint.
    final metadataClose = _openingMetadataClose;
    final sessionClose = () async {
      await metadataClose?.call();
      await session?.close();
    }();
    final confirmationClose = _cancelPendingConfirmation == null
        ? null
        : Future.sync(_cancelPendingConfirmation!);
    final inputClose = cancelInput == null ? null : Future.sync(cancelInput);
    final pendingCancel = session == null && port != null
        ? () async {
            await metadataClose?.call();
            await port.cancel();
          }()
        : null;
    // Attach all handlers immediately, even when the source/operation is stalled.
    Future<void> capture(Future<void>? future) async {
      try {
        await future;
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }

    final releases = Future.wait([
      capture(sessionClose),
      capture(inputClose),
      capture(confirmationClose),
      capture(pendingCancel),
      capture(persistentJob),
    ]);
    _notify();
    () async {
      await releases;
      await opening;
      await operation;
      var openingReleasedPort = false;
      for (final entry in Map<ExperimentalOpeningWalletCleanup, Object>.of(
        _failedOpenings,
      ).entries) {
        // Preserve the failed cleanup outcome once even if this barrier can now
        // finish release. Subsequent explicit retry can acknowledge completion.
        if (_reportedOpeningFailures.add(entry.key)) failure ??= entry.value;
        try {
          await entry.key.close();
          _failedOpenings.remove(entry.key);
          _reportedOpeningFailures.remove(entry.key);
          openingReleasedPort = true;
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
      if (session == null &&
          openingReleasedPort &&
          _failedOpenings.isEmpty &&
          identical(_port, port))
        _port = null;
      if (session == null &&
          port != null &&
          !openingReleasedPort &&
          _failedOpenings.isEmpty)
        await capture(Future.sync(port.close));
      if (failure == null) {
        _session = null;
        _persistent = null;
        _port = null;
        _cancelInput = null;
        _phase = ExperimentalWalletPhase.locked;
      } else {
        _phase = ExperimentalWalletPhase.blocked;
        _problem = ExperimentalWalletProblem.cleanupFailed;
      }
      _closing = null;
      _notify();
      if (failure == null)
        completion.complete();
      else
        completion.completeError(failure!, trace);
    }();
    return completion.future;
  }

  Future<void> dispose() {
    _disposed = true;
    onChanged = null;
    return lock();
  }
}
