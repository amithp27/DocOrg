part of '../experimental_wallet_catalog.dart';

final class ExperimentalVerifiedPagedAsset {
  ExperimentalVerifiedPagedAsset._(
    this._session,
    this._snapshot,
    this._document,
    this._payload,
    this._quarantine,
  );
  final ExperimentalPagedWalletSession _session;
  final ExperimentalOpenedPagedSnapshot _snapshot;
  final Uint8List _document, _payload;
  final ExperimentalPlaintextQuarantine _quarantine;
}

final class ExperimentalPreparedPagedAssetReplay {
  ExperimentalPreparedPagedAssetReplay._(
    this._session,
    this._snapshot,
    this._document,
    this._payload,
    this._replay,
    this._release,
  );
  final ExperimentalPagedWalletSession _session;
  final ExperimentalOpenedPagedSnapshot _snapshot;
  final Uint8List _document, _payload;
  final ExperimentalVerifiedStreamReplay _replay;
  final void Function() _release;
  bool _closed = false, _released = false, _used = false;
  int get plaintextBytes => _replay.plaintextBytes;
  void close() {
    _closed = true;
    if (_released) return;
    _release();
    _released = true;
  }
}

final class ExperimentalPagedAssetCleanupRequired implements Exception {
  ExperimentalPagedAssetCleanupRequired._(
    this._session,
    this.cause,
    this.cleanupError,
  );
  final ExperimentalPagedWalletSession _session;
  final Object cause, cleanupError;
  void retryClose() => _session.close();
  @override
  String toString() => 'Paged asset preparation requires owned cleanup';
}

extension ExperimentalPagedAssetOperations on ExperimentalPagedWalletSession {
  (ExperimentalCatalogDocument, ExperimentalCatalogAsset) _asset(
    ExperimentalOpenedPagedSnapshot snapshot,
    Uint8List documentId,
    Uint8List payloadId,
  ) {
    _requireSnapshot(snapshot);
    final document = _copyCatalogId(documentId),
        payload = _copyCatalogId(payloadId);
    final docs = snapshot.documents
        .where((d) => _sodium.memcmp(d._id, document))
        .toList();
    if (docs.length != 1) throw const FormatException('Unknown paged document');
    final assets = docs.single.assets
        .where((a) => _sodium.memcmp(a._id, payload))
        .toList();
    if (assets.length != 1) throw const FormatException('Unknown paged asset');
    return (docs.single, assets.single);
  }

  Future<ExperimentalVerifiedPagedAsset> verifyAsset(
    ExperimentalOpenedPagedSnapshot snapshot, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required ExperimentalPlaintextQuarantine Function() createQuarantine,
  }) async {
    final document = _copyCatalogId(documentId),
        payload = _copyCatalogId(payloadId);
    final selected = _asset(snapshot, document, payload),
        sink = _VerificationSink(createQuarantine());
    try {
      await _verifyCatalogAssetBytes(
        sodium: _sodium,
        vault: _vault,
        checkActive: () => _requireSnapshot(snapshot),
        doc: selected.$1,
        asset: selected.$2,
        readCiphertext: readCiphertext,
        quarantine: sink,
        keepOnSuccess: true,
      );
      _requireSnapshot(snapshot);
      return ExperimentalVerifiedPagedAsset._(
        this,
        snapshot,
        document,
        payload,
        sink.inner,
      );
    } catch (_) {
      await sink.discard();
      rethrow;
    }
  }

  void requireVerifiedAsset(
    ExperimentalVerifiedPagedAsset proof,
    ExperimentalOpenedPagedSnapshot snapshot, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required ExperimentalPlaintextQuarantine quarantine,
  }) {
    _requireSnapshot(snapshot);
    if (!identical(proof._session, this) ||
        !identical(proof._snapshot, snapshot) ||
        !identical(proof._quarantine, quarantine) ||
        documentId.length != 16 ||
        payloadId.length != 16 ||
        !_sodium.memcmp(proof._document, documentId) ||
        !_sodium.memcmp(proof._payload, payloadId))
      throw StateError('Foreign paged asset proof');
  }

  Future<ExperimentalPreparedPagedAssetReplay> prepareAssetReplay(
    ExperimentalOpenedPagedSnapshot snapshot, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required void Function() checkCurrent,
  }) async {
    _requireSnapshot(snapshot);
    if (_preparingReplay || _replayReleases.isNotEmpty)
      throw StateError('Close previous document preparation');
    final selected = _asset(snapshot, documentId, payloadId),
        document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId);
    _preparingReplay = true;
    void Function()? release;
    void check() {
      _requireSnapshot(snapshot);
      checkCurrent();
      _requireSnapshot(snapshot);
    }

    void closeOwned() {
      final closer = release;
      if (closer == null) return;
      closer();
      _replayReleases.remove(closer);
      _replaySnapshots.remove(closer);
    }

    try {
      final replay = await _verifyCatalogAssetBytes(
        sodium: _sodium,
        vault: _vault,
        checkActive: check,
        doc: selected.$1,
        asset: selected.$2,
        readCiphertext: readCiphertext,
        quarantine: _VerificationSink(_ReplayDiscard()),
        keepOnSuccess: false,
        extraCheck: check,
        registerReplay: (callback) {
          if (callback == null || release != null)
            throw StateError('Invalid paged replay ownership');
          release = callback;
          _replayReleases.add(callback);
          _replaySnapshots[callback] = snapshot;
          if (_closed || snapshot._closed) callback();
        },
      );
      check();
      if (replay == null || release == null)
        throw StateError('Paged replay preparation missing');
      return ExperimentalPreparedPagedAssetReplay._(
        this,
        snapshot,
        document,
        payload,
        replay,
        closeOwned,
      );
    } catch (error, stack) {
      try {
        closeOwned();
      } catch (cleanup) {
        throw ExperimentalPagedAssetCleanupRequired._(this, error, cleanup);
      }
      Error.throwWithStackTrace(error, stack);
    } finally {
      _preparingReplay = false;
    }
  }

  void checkPreparedAssetReplay(
    ExperimentalPreparedPagedAssetReplay prepared,
    ExperimentalOpenedPagedSnapshot snapshot, {
    required Uint8List documentId,
    required Uint8List payloadId,
  }) {
    _requireSnapshot(snapshot);
    if (!identical(prepared._session, this) ||
        !identical(prepared._snapshot, snapshot) ||
        prepared._closed ||
        prepared._used ||
        documentId.length != 16 ||
        payloadId.length != 16 ||
        !_sodium.memcmp(prepared._document, documentId) ||
        !_sodium.memcmp(prepared._payload, payloadId))
      throw StateError('Foreign, stale or consumed paged replay');
  }

  Future<void> replayAsset(
    ExperimentalPreparedPagedAssetReplay prepared,
    ExperimentalOpenedPagedSnapshot snapshot, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required Future<void> Function(Uint8List) append,
    required void Function() checkCurrent,
  }) {
    checkPreparedAssetReplay(
      prepared,
      snapshot,
      documentId: documentId,
      payloadId: payloadId,
    );
    prepared._used = true;
    void check() {
      _requireSnapshot(snapshot);
      if (prepared._closed) throw StateError('Paged replay closed');
      checkCurrent();
      _requireSnapshot(snapshot);
      if (prepared._closed) throw StateError('Paged replay closed');
    }

    check();
    return ExperimentalStreamPipeline.replayTo(
      prepared: prepared._replay,
      ciphertext: readCiphertext(Uint8List.fromList(prepared._payload)),
      append: append,
      checkActive: check,
    );
  }
}
