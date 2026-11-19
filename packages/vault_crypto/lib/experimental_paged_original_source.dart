/// Owned snapshot replay adapter. Does not grant user export permission.
library;

import 'dart:async';
import 'dart:typed_data';

import 'experimental_original_document_copy.dart';
import 'experimental_wallet_catalog.dart';

/// Takes ownership of an ALREADY prepared replay and reader lease on successful
/// construction. Until then the caller retains both. Paged snapshot retains failed key
/// releases too. Register this owner before any subsequent asynchronous work.
/// checkCurrent must bind the reviewed head/action, not just session liveness.
/// interruptReads signals pending input; closeReads joins all owned late IO.
final class ExperimentalPagedOriginalSource
    implements ExperimentalOriginalDocumentSource {
  ExperimentalPagedOriginalSource({
    required this.session,
    required this.snapshot,
    required this.prepared,
    required Uint8List documentId,
    required Uint8List payloadId,
    required this.readCiphertext,
    required this.checkCurrent,
    required this.interruptReads,
    required this.closeReads,
  }) : _document = Uint8List.fromList(documentId),
       _payload = Uint8List.fromList(payloadId),
       _directory = null {
    session.checkPreparedAssetReplay(
      prepared,
      snapshot!,
      documentId: _document,
      payloadId: _payload,
    );
  }
  ExperimentalPagedOriginalSource.directory({
    required this.session,
    required ExperimentalPagedReadDirectory directory,
    required this.prepared,
    required Uint8List documentId,
    required Uint8List payloadId,
    required this.readCiphertext,
    required this.checkCurrent,
    required this.interruptReads,
    required this.closeReads,
  }) : snapshot = null,
       _directory = directory,
       _document = Uint8List.fromList(documentId),
       _payload = Uint8List.fromList(payloadId) {
    directory.checkPreparedAssetReplay(
      prepared,
      documentId: _document,
      payloadId: _payload,
    );
  }
  final ExperimentalPagedWalletSession session;
  final ExperimentalOpenedPagedSnapshot? snapshot;
  final ExperimentalPagedReadDirectory? _directory;
  final ExperimentalPreparedPagedAssetReplay prepared;
  final Uint8List _document, _payload;
  final Stream<Uint8List> Function(Uint8List) readCiphertext;
  final void Function() checkCurrent;
  final Future<void> Function() interruptReads, closeReads;
  Future<void>? _running, _interrupting, _closing;
  bool _revoked = false, _keyReleased = false;
  bool _readsInterrupted = false, _readsClosed = false;
  @override
  int get plaintextBytes {
    _check();
    return prepared.plaintextBytes;
  }

  void _check() {
    if (_revoked) throw StateError('Original source revoked');
    checkCurrent();
    if (_revoked) throw StateError('Original source revoked');
  }

  @override
  Future<void> replay(Future<void> Function(Uint8List) append) {
    if (_running != null || _revoked)
      throw StateError('Original source already used/revoked');
    final result = Completer<void>();
    _running = result.future;
    () async {
      try {
        _check();
        if (_directory case final directory?) {
          await directory.replayAsset(
            prepared,
            documentId: _document,
            payloadId: _payload,
            readCiphertext: readCiphertext,
            append: append,
            checkCurrent: _check,
          );
        } else {
          await session.replayAsset(
            prepared,
            snapshot!,
            documentId: _document,
            payloadId: _payload,
            readCiphertext: readCiphertext,
            append: append,
            checkCurrent: _check,
          );
        }
        _check();
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  @override
  Future<void> interrupt() {
    _revoked = true;
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<void>();
    _interrupting = result.future;
    final errors = <Object>[];
    // Revoke the protected key synchronously, before an interrupt can await.
    if (!_keyReleased) {
      try {
        prepared.close();
        _keyReleased = true;
      } catch (error) {
        errors.add(error);
      }
    }
    () async {
      try {
        if (!_readsInterrupted) {
          try {
            await interruptReads();
            _readsInterrupted = true;
          } catch (error) {
            errors.add(error);
          }
        }
        if (errors.isNotEmpty)
          throw StateError('Original source release needs reconciliation');
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _interrupting = null;
      }
    }();
    return result.future;
  }

  @override
  Future<void> close() {
    _revoked = true;
    final pending = _closing;
    if (pending != null) return pending;
    final result = Completer<void>();
    _closing = result.future;
    () async {
      final errors = <Object>[];
      try {
        try {
          await interrupt();
        } catch (error) {
          errors.add(error);
        }
        try {
          await _running;
        } catch (_) {
          /* Original replay error is separate. */
        }
        if (!_readsClosed) {
          try {
            await closeReads();
            _readsClosed = true;
          } catch (error) {
            errors.add(error);
          }
        }
        if (errors.isNotEmpty)
          throw StateError('Original source cleanup needs reconciliation');
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      } finally {
        _closing = null;
      }
    }();
    return result.future;
  }
}
