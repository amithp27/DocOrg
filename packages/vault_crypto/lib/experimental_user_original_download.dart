/// Owned original Download journey. Native admission and UI remain separate.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:vault_core/experimental_original_file_hint.dart';

import 'experimental_original_document_copy.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_wallet_controller.dart';

abstract interface class ExperimentalUserOriginalTarget
    implements ExperimentalOriginalDocumentTarget {
  /// Bind selected local destination to the actual fresh native store presence.
  Future<void> authorize();
}

/// Register the exact new owner BEFORE allocating/awaiting platform resources.
/// Return that same owner, or null for cancellation. Failed/late owners remain
/// registered for joined cleanup even if selection throws or is cancelled.
typedef ExperimentalOriginalTargetChooser =
    Future<ExperimentalUserOriginalTarget?> Function(
      ExperimentalOriginalFileHint hint,
      void Function(ExperimentalUserOriginalTarget) registerOwner,
    );

enum ExperimentalUserOriginalPhase {
  idle,
  confirming,
  locking,
  choosing,
  waitingForForeground,
  unlocking,
  authorizing,
  copying,
  closing,
  complete,
  cancelled,
  failed,
  cleanupRequired,
}

/// One shot: keep this owner until cleanup succeeds. Confirmation is UI consent,
/// not authentication. Selection finishes locked, fresh unlock is mandatory,
/// native target authorization follows it and backend binds exact review/head.
/// No download/retry/delete occurs without a selected acknowledged capability.
final class ExperimentalUserOriginalDownload {
  ExperimentalUserOriginalDownload({
    required this.wallet,
    required this.reviewedAction,
    required Uint8List documentId,
    required Uint8List payloadId,
    required Uint8List reviewedHead,
    required this.confirmOriginal,
    required this.cancelConfirmation,
    required this.chooseTarget,
    required this.cancelSelection,
    required this.waitForForeground,
    this.onChanged,
    this.reauthenticate = true,
  }) : _document = Uint8List.fromList(documentId),
       _payload = Uint8List.fromList(payloadId),
       _head = Uint8List.fromList(reviewedHead) {
    if (_document.length != 16 ||
        _document.every((b) => b == 0) ||
        _payload.length != 16 ||
        _payload.every((b) => b == 0) ||
        _head.length != ExperimentalWalletCatalogSession.headBytes) {
      throw ArgumentError('Original Download review bounds');
    }
  }
  final bool reauthenticate;
  final ExperimentalWalletController wallet;
  final ExperimentalWalletAction reviewedAction;
  final Uint8List _document, _payload, _head;
  final Future<bool> Function() confirmOriginal;
  final Future<void> Function() cancelConfirmation,
      cancelSelection,
      waitForForeground;
  final ExperimentalOriginalTargetChooser chooseTarget;
  final void Function()? onChanged;
  final _targets = HashSet<ExperimentalUserOriginalTarget>.identity();
  final _interrupted = HashSet<ExperimentalUserOriginalTarget>.identity();
  final _closed = HashSet<ExperimentalUserOriginalTarget>.identity();
  final _revoked = Completer<void>();
  Future<bool>? _running;
  Future<void>? _cancelling, _retrying;
  Future<List<Object>>? _interrupting, _cleaning;
  bool _cancelled = false, _finished = false, _busy = false;
  bool _confirmPending = false, _confirmationCancelled = false;
  bool _selectionStarted = false,
      _selectionFinished = false,
      _selectionCancelled = false;
  bool _lockRequested = false, _walletJoined = false;
  bool _writeAttempted = false, _verified = false;
  ExperimentalUserOriginalPhase _phase = ExperimentalUserOriginalPhase.idle;
  ExperimentalUserOriginalPhase get phase => _phase;
  bool get isBusy =>
      _busy ||
      _cancelling != null ||
      _phase == ExperimentalUserOriginalPhase.cleanupRequired;
  bool get writeAttempted => _writeAttempted;
  bool get readbackVerified => _verified;
  bool get awaitingExternalSelection =>
      _busy &&
      !_cancelled &&
      {
        ExperimentalUserOriginalPhase.choosing,
        ExperimentalUserOriginalPhase.waitingForForeground,
      }.contains(_phase);
  void _state(ExperimentalUserOriginalPhase value) {
    _phase = value;
    try {
      onChanged?.call();
    } catch (_) {
      /* Cleanup cannot be defeated. */
    }
  }

  void _check() {
    if (_cancelled) throw StateError('Original Download revoked');
  }

  ExperimentalOriginalCopyFailure _failure(Object cause, bool cleanup) =>
      ExperimentalOriginalCopyFailure(
        cause: cause,
        writeAttempted: _writeAttempted,
        readbackVerified: _verified,
        cleanupRequired: cleanup,
      );
  void _record(Object error) {
    if (error is ExperimentalOriginalCopyFailure) {
      _writeAttempted |= error.writeAttempted;
      _verified |= error.readbackVerified;
    }
  }

  void _register(ExperimentalUserOriginalTarget target) {
    // Adopt even an unexpected second/late owner before rejecting the factory.
    final unexpected = _targets.isNotEmpty && !_targets.contains(target);
    _targets.add(target);
    if (unexpected)
      throw StateError('Original selection produced multiple owners');
  }

  Future<bool> start() {
    if (_running != null || _cancelled || _busy)
      throw StateError('Download already used');
    wallet.requireAction(reviewedAction);
    final listing = wallet.reviewedListing;
    bool same(Uint8List a, Uint8List b) =>
        a.length == b.length &&
        Iterable<int>.generate(a.length).every((i) => a[i] == b[i]);
    if (listing == null || !same(listing.head, _head)) {
      throw StateError('Original Download requires the reviewed revision');
    }
    final matches = listing.documents.where(
      (doc) => same(doc.documentId, _document),
    );
    if (matches.length != 1 ||
        !matches.single.payloadIds.any((id) => same(id, _payload))) {
      throw StateError('Original Download requires the reviewed document file');
    }
    final hint = ExperimentalOriginalFileHint.fromMetadata(
      matches.single.metadataFor(_payload),
    );
    final result = Completer<bool>();
    _running = result.future;
    _busy = true;
    () async {
      try {
        result.complete(await _perform(hint));
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _finished = true;
      }
    }();
    return result.future;
  }

  Future<List<Object>> _interrupt() {
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<List<Object>>();
    _interrupting = result.future;
    () async {
      final errors = <Object>[];
      Future<void> attempt(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          _record(error);
          errors.add(error);
        }
      }

      await Future.wait([
        if (_confirmPending && !_confirmationCancelled)
          attempt(() async {
            await cancelConfirmation();
            _confirmationCancelled = true;
          }),
        if (_selectionStarted && !_selectionFinished && !_selectionCancelled)
          attempt(() async {
            await cancelSelection();
            _selectionCancelled = true;
          }),
        for (final target in _targets.toList())
          if (!_interrupted.contains(target))
            attempt(() async {
              await target.interrupt();
              _interrupted.add(target);
            }),
        if (_lockRequested && !_walletJoined)
          attempt(() async {
            await wallet.lock();
            _walletJoined = true;
          }),
      ]);
      _interrupting = null;
      result.complete(errors);
    }();
    return result.future;
  }

  Future<List<Object>> _cleanup() {
    final pending = _cleaning;
    if (pending != null) return pending;
    final result = Completer<List<Object>>();
    _cleaning = result.future;
    () async {
      final errors = <Object>[];
      Future<void> attempt(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          _record(error);
          errors.add(error);
        }
      }

      if (_confirmPending && !_confirmationCancelled)
        await attempt(() async {
          await cancelConfirmation();
          _confirmationCancelled = true;
        });
      // Both release paths run even if the other reports failure.
      await Future.wait([
        for (final target in _targets.toList())
          if (!_closed.contains(target))
            attempt(() async {
              await target.close();
              _closed.add(target);
            }),
        if (_lockRequested && !_walletJoined)
          attempt(() async {
            await wallet.lock();
            _walletJoined = true;
          }),
      ]);
      _cleaning = null;
      result.complete(errors);
    }();
    return result.future;
  }

  Future<bool> _perform(ExperimentalOriginalFileHint hint) async {
    Object? failure;
    var copied = false;
    try {
      _state(ExperimentalUserOriginalPhase.confirming);
      _check();
      wallet.requireAction(reviewedAction);
      _confirmPending = true;
      final confirmation = Future<bool>.sync(confirmOriginal).whenComplete(() {
        _confirmPending = false;
      });
      final confirmed = await Future.any<bool?>([
        confirmation,
        _revoked.future.then<bool?>((_) => null),
      ]);
      _check();
      wallet.requireAction(reviewedAction);
      if (confirmed == true) {
        if (reauthenticate) {
          _lockRequested = true;
          _state(ExperimentalUserOriginalPhase.locking);
          _check();
          await wallet.lock();
          _walletJoined = true;
        }
        _check();
        _state(ExperimentalUserOriginalPhase.choosing);
        _check();
        _selectionStarted = true;
        ExperimentalUserOriginalTarget? selected;
        try {
          selected = await chooseTarget(hint, _register);
        } finally {
          _selectionFinished = true;
        }
        if (selected != null && !_targets.contains(selected)) {
          _register(selected);
          throw StateError(
            'Original owner was not registered before selection',
          );
        }
        _check();
        if (selected != null) {
          _state(ExperimentalUserOriginalPhase.waitingForForeground);
          _check();
          await Future.any<void>([waitForForeground(), _revoked.future]);
          _check();
          _state(ExperimentalUserOriginalPhase.unlocking);
          _check();
          _walletJoined = false;
          if (reauthenticate) await wallet.unlock();
          _check();
          final action = wallet.beginAction();
          _state(ExperimentalUserOriginalPhase.authorizing);
          _check();
          wallet.requireAction(action);
          await selected.authorize();
          _check();
          wallet.requireAction(action);
          _state(ExperimentalUserOriginalPhase.copying);
          _check();
          await wallet.copyOriginalDocument(
            documentId: _document,
            payloadId: _payload,
            reviewedHead: _head,
            action: action,
            target: selected,
          );
          _writeAttempted = true;
          _verified = true;
          copied = true;
          _check();
        }
      }
    } catch (error) {
      failure = error;
      _record(error);
    }
    _state(ExperimentalUserOriginalPhase.closing);
    final errors = <Object>[];
    if (failure != null || _cancelled) {
      _lockRequested = true;
      errors.addAll(await _interrupt());
    }
    errors.addAll(await _cleanup());
    if (errors.isNotEmpty) {
      _state(ExperimentalUserOriginalPhase.cleanupRequired);
      throw _failure((operation: failure, cleanup: errors), true);
    }
    if (failure != null || _cancelled) {
      _busy = false;
      _state(
        _cancelled
            ? ExperimentalUserOriginalPhase.cancelled
            : ExperimentalUserOriginalPhase.failed,
      );
      if (_cancelled && !_writeAttempted) return false;
      throw _failure(
        failure ?? StateError('Original Download cancelled'),
        false,
      );
    }
    _state(
      copied
          ? ExperimentalUserOriginalPhase.complete
          : ExperimentalUserOriginalPhase.cancelled,
    );
    if (_cancelled) {
      _busy = false;
      if (_writeAttempted)
        throw _failure(
          StateError('Copy cancelled after external write'),
          false,
        );
      return false;
    }
    _busy = false;
    return copied;
  }

  Future<void> cancel() {
    final pending = _cancelling;
    if (pending != null) return pending;
    if (_finished && !_busy) return Future.value();
    _cancelled = true;
    _lockRequested = true;
    if (!_revoked.isCompleted) _revoked.complete();
    final result = Completer<void>();
    _cancelling = result.future;
    () async {
      try {
        final errors = await _interrupt();
        // Retain retry admission instead of waiting forever for a failed picker/IO interrupt.
        if (errors.isNotEmpty) {
          _state(ExperimentalUserOriginalPhase.cleanupRequired);
          throw _failure(errors, true);
        }
        try {
          await _running;
        } catch (error) {
          _record(error);
        }
        errors.addAll(await _cleanup());
        if (errors.isNotEmpty) {
          _state(ExperimentalUserOriginalPhase.cleanupRequired);
          throw _failure(errors, true);
        }
        _busy = false;
        _state(ExperimentalUserOriginalPhase.cancelled);
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _cancelling = null;
      }
    }();
    return result.future;
  }

  Future<void> retryCleanup() {
    final pending = _retrying;
    if (pending != null) return pending;
    if (_phase != ExperimentalUserOriginalPhase.cleanupRequired)
      throw StateError('No Download cleanup to retry');
    if (!_finished) return cancel();
    final result = Completer<void>();
    _retrying = result.future;
    () async {
      try {
        final errors = await _interrupt();
        errors.addAll(await _cleanup());
        if (errors.isNotEmpty) throw _failure(errors, true);
        _busy = false;
        _state(
          _cancelled
              ? ExperimentalUserOriginalPhase.cancelled
              : ExperimentalUserOriginalPhase.failed,
        );
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _retrying = null;
      }
    }();
    return result.future;
  }
}
