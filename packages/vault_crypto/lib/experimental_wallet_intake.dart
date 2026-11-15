/// Portable source-intake orchestration. Platform adapters own grants/handles;
/// this layer never accepts filesystem paths or exposes encryption keys.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_document_media.dart';

import 'experimental_stream_encryption.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_controller.dart';
import 'experimental_wallet_catalog.dart';

enum ExperimentalIntakeRoute { select, capture }

enum ExperimentalIntakeOutcome { saved, cancelled }

abstract interface class ExperimentalIntakeSource {
  String get displayName;
  int? get sizeHint;

  /// Lazy single-use read; the adapter must bind to the current enrolled store
  /// and unlock generation, not a root/path supplied by a UI caller.
  Stream<Uint8List> read();
  Future<void> close();
}

/// Optional untrusted provider/capture hint, frozen before review. Unknown
/// sources remain compatible and use octet-stream; no filename inference.
abstract interface class ExperimentalIntakeMediaSource
    implements ExperimentalIntakeSource {
  ExperimentalDocumentMedia? get declaredMedia;
}

typedef ExperimentalIntakeReview =
    Future<ExperimentalDocumentIntakeMetadata?> Function(
      String sourceName,
      ExperimentalWalletAction action,
      Uint8List reviewedHead,
      Map<String, String> people,
    );

typedef ExperimentalReplacementReview = Future<bool> Function(
  String documentName,
  String sourceName,
  ExperimentalWalletAction action,
  Uint8List reviewedHead,
);
typedef _Replacement = ({
  Uint8List document,
  Uint8List payload,
  Uint8List head,
});
bool _same(Uint8List left, Uint8List right) =>
    left.length == right.length &&
    Iterable<int>.generate(left.length).every((i) => left[i] == right[i]);

final class ExperimentalIntakeCleanupRequired implements Exception {
  ExperimentalIntakeCleanupRequired(
    this.cause, {
    required this.saveMayHaveCommitted,
  });
  final Object cause;
  final bool saveMayHaveCommitted;
  @override
  String toString() =>
      'Document input cleanup must finish before another import';
}

/// One owned selection/import at a time. The UI must call cancel on disposal or
/// unrelated sensitive lifecycle loss. Idle picker/review transitions may use
/// the bounded metadata-session grace policy; no source is read in background.
/// All cancellation acknowledgements join
/// late selection results and exact source cleanup. Failed cleanup retains busy.
final class ExperimentalWalletIntake {
  ExperimentalWalletIntake({
    required this.wallet,
    required this.pick,
    required this.cancelSelection,
    required this.waitForForeground,
    required this.review,
    this.confirmReplacement,
  });
  final ExperimentalWalletController wallet;
  final Future<ExperimentalIntakeSource?> Function(ExperimentalIntakeRoute)
  pick;
  final Future<void> Function() cancelSelection, waitForForeground;
  final ExperimentalIntakeReview review;
  final ExperimentalReplacementReview? confirmReplacement;
  ExperimentalIntakeSource? _source;
  Future<ExperimentalIntakeOutcome>? _running;
  Future<void>? _cancelling;
  Completer<void>? _revoked;
  int _generation = 0;
  bool _busy = false,
      _disposed = false,
      _importStarted = false,
      _reviewing = false;
  bool get isBusy => _busy;
  bool get isReviewing => _busy && _reviewing && _cancelling == null;
  bool get awaitingExternalSource =>
      _busy && _source == null && _cancelling == null;
  void _check(int generation) {
    if (_disposed || generation != _generation)
      throw StateError('Document intake revoked');
  }

  Future<ExperimentalIntakeOutcome> start(ExperimentalIntakeRoute route) =>
      _start(route);

  Future<ExperimentalIntakeOutcome> replaceAsset(
    ExperimentalIntakeRoute route, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    required ExperimentalWalletAction action,
  }) {
    wallet.requireAction(action);
    if (confirmReplacement == null ||
        wallet.phase != ExperimentalWalletPhase.ready ||
        documentId.length != 16 ||
        documentId.every((b) => b == 0) ||
        payloadId.length != 16 ||
        payloadId.every((b) => b == 0) ||
        reviewedHead.length != ExperimentalWalletCatalogSession.headBytes) {
      throw StateError('Reviewed replacement unavailable');
    }
    return _start(
      route,
      replacement: (
        document: Uint8List.fromList(documentId),
        payload: Uint8List.fromList(payloadId),
        head: Uint8List.fromList(reviewedHead),
      ),
    );
  }

  Future<ExperimentalIntakeOutcome> _start(
    ExperimentalIntakeRoute route, {
    _Replacement? replacement,
  }) {
    if (_disposed ||
        _busy ||
        !{
          ExperimentalWalletPhase.locked,
          ExperimentalWalletPhase.ready,
        }.contains(wallet.phase))
      throw StateError('Finish the previous wallet operation');
    _busy = true;
    _importStarted = false;
    _revoked = Completer<void>();
    final generation = ++_generation;
    final result = Completer<ExperimentalIntakeOutcome>();
    _running = result.future;
    () async {
      try {
        result.complete(await _perform(route, generation, replacement));
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<T?> _untilRevoked<T>(Future<T> operation) =>
      Future.any<T?>([operation, _revoked!.future.then<T?>((_) => null)]);

  Future<void> _closeSource() async {
    final source = _source;
    if (source == null) return;
    await source.close();
    if (identical(_source, source)) _source = null;
  }

  Future<ExperimentalIntakeOutcome> _perform(
    ExperimentalIntakeRoute route,
    int generation,
    _Replacement? replacement,
  ) async {
    Object? operationError;
    try {
      // Native/Dart lifecycle owners bound an idle metadata session's grace.
      // Reading/encrypting remains a foreground-only operation.
      _check(generation);
      _source = await pick(route);
      // Even a result returned after cancellation remains owned until closed.
      _check(generation);
      final source = _source;
      if (source == null) return ExperimentalIntakeOutcome.cancelled;
      final sourceName = source.displayName, hint = source.sizeHint;
      final declaredMedia = source is ExperimentalIntakeMediaSource
          ? source.declaredMedia
          : null;
      if (sourceName.trim().isEmpty ||
          sourceName.length > 240 ||
          utf8.encode(sourceName).length > 480 ||
          utf8.decode(utf8.encode(sourceName), allowMalformed: false) !=
              sourceName ||
          sourceName.runes.any((r) => r < 32 || r == 127) ||
          (hint != null &&
              (hint < 1 || hint > ExperimentalStreamEncryption.maxFileBytes)))
        throw const FormatException('Selected source metadata bounds');
      await _untilRevoked(waitForForeground());
      _check(generation);
      // Authentication belongs to the existing vault port, never the source.
      await wallet.unlock();
      _check(generation);
      final listing = wallet.reviewedListing;
      if (listing == null || wallet.phase != ExperimentalWalletPhase.ready)
        throw StateError('Wallet not ready');
      final head = listing.head, action = wallet.beginAction();
      final people = Map<String, String>.unmodifiable(
        listing.household?.people ?? {'self': 'Myself'},
      );
      ExperimentalDocumentIntakeMetadata? metadata;
      if (replacement == null) {
        _reviewing = true;
        try {
          metadata = await _untilRevoked<ExperimentalDocumentIntakeMetadata?>(
            review(sourceName, action, Uint8List.fromList(head), people),
          );
        } finally {
          _reviewing = false;
        }
        _check(generation);
        if (metadata == null) return ExperimentalIntakeOutcome.cancelled;
        if (!people.keys.toSet().containsAll(metadata.personIds))
          throw StateError('Unknown selected owner');
      } else {
        if (!_same(head, replacement.head))
          throw StateError('Wallet changed; review the document again');
        final selected = listing.documents.where(
          (doc) => _same(doc.documentId, replacement.document),
        );
        if (selected.length != 1 ||
            !selected.single.payloadIds.any(
              (id) => _same(id, replacement.payload),
            )) {
          throw StateError('Reviewed document file unavailable');
        }
        _reviewing = true;
        bool? confirmed;
        try {
          confirmed = await _untilRevoked(
            confirmReplacement!(
              selected.single.name,
              sourceName,
              action,
              Uint8List.fromList(head),
            ),
          );
        } finally {
          _reviewing = false;
        }
        _check(generation);
        if (confirmed != true) return ExperimentalIntakeOutcome.cancelled;
      }
      wallet.requireAction(action);
      Stream<Uint8List> input() async* {
        _check(generation);
        wallet.requireAction(action);
        yield* ExperimentalDocumentMediaPreflight.check(
          source.read(),
          onIdentified: (actual) {
            if (declaredMedia != null && actual != declaredMedia) {
              throw const ExperimentalDocumentMediaRejected();
            }
          },
        );
      }

      final sourceFacts = ExperimentalDocumentFileMetadata(
        sourceName: sourceName,
        declaredMediaType:
            declaredMedia?.mimeType ?? 'application/octet-stream',
        importedAtUtc: DateTime.now().toUtc(),
      );
      _importStarted = true;
      if (replacement != null) {
        await wallet.replaceDocumentAsset(
          plaintext: input(),
          fileMetadata: sourceFacts,
          documentId: replacement.document,
          payloadId: replacement.payload,
          reviewedHead: replacement.head,
          action: action,
          cancelSource: source.close,
        );
      } else {
        await wallet.importDocument(
          plaintext: input(),
          fileMetadata: sourceFacts,
          sourceDisplayName: sourceName,
          friendlyName: metadata!.friendlyName,
          customTypeName: metadata.customTypeName,
          reminder: metadata.reminder,
          kind: metadata.kind,
          personIds: metadata.personIds,
          knownPeople: people.keys.toSet(),
          action: action,
          reviewedHead: head,
          cancelSource: source.close,
        );
      }
      if (generation != _generation || _disposed)
        throw ExperimentalCommitOutcomeUnknown(
          StateError('Import acknowledgement revoked'),
        );
      return ExperimentalIntakeOutcome.saved;
    } catch (error) {
      operationError = error;
      if (generation != _generation || _disposed) {
        if (_importStarted) {
          if (error is ExperimentalCommitOutcomeUnknown) rethrow;
          throw ExperimentalCommitOutcomeUnknown(error);
        }
        return ExperimentalIntakeOutcome.cancelled;
      }
      rethrow;
    } finally {
      try {
        await _closeSource();
        if (_cancelling == null) _busy = false;
      } catch (cleanup) {
        throw ExperimentalIntakeCleanupRequired((
          operation: operationError,
          cleanup: cleanup,
        ), saveMayHaveCommitted: _importStarted);
      }
    }
  }

  Future<void> cancel() {
    if (!_busy && _source == null) return Future.value();
    final existing = _cancelling;
    if (existing != null) return existing;
    final result = Completer<void>();
    _cancelling = result.future;
    () async {
      try {
        await _cancel();
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> _cancel() async {
    ++_generation;
    if (!(_revoked?.isCompleted ?? true)) _revoked!.complete();
    Object? failure;
    // Initiate both immediately. Neither waits behind the outstanding picker.
    Future<void> settle(Future<void> task) async {
      try {
        await task;
      } catch (error) {
        failure ??= error;
      }
    }

    await Future.wait([
      settle(Future<void>.sync(cancelSelection)),
      settle(Future<void>.sync(wallet.lock)),
    ]);
    try {
      await _running;
    } catch (_) {
      /* Operation caller receives its own result. */
    }
    try {
      await _closeSource();
    } catch (error) {
      failure ??= error;
    }
    _cancelling = null;
    final cleanupFailure = failure;
    if (cleanupFailure != null)
      throw ExperimentalIntakeCleanupRequired(
        cleanupFailure,
        saveMayHaveCommitted: _importStarted,
      );
    _busy = false;
  }

  Future<void> dispose() async {
    _disposed = true;
    await cancel();
  }
}
