part of '../experimental_wallet_catalog.dart';

/// Authenticated page directory with a single borrowed record-page lease.
/// This does NOT establish global record/payload uniqueness, metadata links,
/// retained-history completeness or permission to publish/backup a snapshot.
/// Use complete snapshot verification for those operations.
/// Selection/quarantine authentication only, never a complete-snapshot proof.
final class ExperimentalVerifiedDirectoryAsset {
  ExperimentalVerifiedDirectoryAsset._(
    this._directory,
    this._document,
    this._payload,
    this._quarantine,
  );
  final ExperimentalPagedReadDirectory _directory;
  final Uint8List _document, _payload;
  final ExperimentalPlaintextQuarantine _quarantine;
}

final class ExperimentalPagedReadMetadata {
  ExperimentalPagedReadMetadata._(
    this.household,
    this.trips,
    this.recovery,
    this._identities,
  );
  final ExperimentalPrivateHousehold? household;
  final ExperimentalPrivateTrips? trips;
  final ExperimentalRecoveryRegistry? recovery;
  final Set<String> _identities;
  Set<String> get reservedIdentities => Set.unmodifiable(_identities);
}

final class ExperimentalPagedReadDirectory {
  ExperimentalPagedReadDirectory._(
    this._session,
    this._source,
    this._head,
    this._publishedHead,
    this._root,
    this._pages,
    this._reserved,
    this._objects,
    this._checkCurrent,
  );
  final ExperimentalPagedWalletSession _session;
  final ExperimentalCiphertextSource _source;
  final Uint8List _head;
  final Uint8List? _publishedHead;
  final ExperimentalPagedManifest _root;
  final List<ExperimentalPagedReference> _pages;
  final Set<String> _reserved;
  final List<ExperimentalPagedClosureObject> _objects;
  final void Function() _checkCurrent;
  ExperimentalOpenedPagedRecords? _lease;
  bool _closed = false, _busy = false;
  void _check() {
    _session._checkActive();
    if (_closed) throw StateError('Read directory closed');
    _checkCurrent();
    _session._checkActive();
    if (_closed) throw StateError('Read directory closed');
  }

  int get recordCount {
    _check();
    return _root.recordCount;
  }

  int get pageCount {
    _check();
    return _pages.length;
  }

  Uint8List get head {
    _check();
    return Uint8List.fromList(_head);
  }

  Future<void> _requireHead() async {
    _check();
    final actual = await _source.readHead();
    _check();
    final expected = _publishedHead;
    if ((actual == null) != (expected == null) ||
        (actual != null &&
            (actual.length != expected!.length ||
                !_session._sodium.memcmp(actual, expected)))) {
      throw StateError('Read directory head changed');
    }
  }

  int _pageFor(Uint8List document) {
    var low = 0, high = _pages.length - 1;
    while (low <= high) {
      final middle = (low + high) ~/ 2, ref = _pages[middle];
      if (_recordIdCompare(document, ref.firstRecordId) < 0) {
        high = middle - 1;
      } else if (_recordIdCompare(document, ref.lastRecordId) > 0) {
        low = middle + 1;
      } else {
        return middle;
      }
    }
    throw const FormatException('Unknown directory document');
  }

  Future<ExperimentalVerifiedDirectoryAsset> verifyAsset({
    required Uint8List documentId,
    required Uint8List payloadId,
    required ExperimentalPlaintextQuarantine Function() createQuarantine,
  }) async {
    final document = _copyCatalogId(documentId),
        payload = _copyCatalogId(payloadId);
    _check();
    final metadata = await readMetadata();
    final people = metadata.household?.personIds ?? {'self'};
    if (metadata.reservedIdentities.contains(_hex(document)) ||
        metadata.reservedIdentities.contains(_hex(payload))) {
      throw const FormatException('Directory selection identity collision');
    }
    _VerificationSink? sink;
    try {
      await withRecordPage(_pageFor(document), (page) async {
        final docs = page.documents
            .where((d) => _session._sodium.memcmp(d._id, document))
            .toList();
        if (docs.length != 1)
          throw const FormatException('Unknown directory document');
        if (!people.containsAll(docs.single.personIds))
          throw const FormatException('Directory selected owner missing');
        final assets = docs.single.assets
            .where((a) => _session._sodium.memcmp(a._id, payload))
            .toList();
        if (assets.length != 1)
          throw const FormatException('Unknown directory payload');
        sink = _VerificationSink(createQuarantine());
        _check();
        await _verifyCatalogAssetBytes(
          sodium: _session._sodium,
          vault: _session._vault,
          checkActive: () {
            _check();
            page._keys.checkActive();
          },
          doc: docs.single,
          asset: assets.single,
          readCiphertext: _source.readObject,
          quarantine: sink!,
          keepOnSuccess: true,
        );
      });
      _check();
      return ExperimentalVerifiedDirectoryAsset._(
        this,
        document,
        payload,
        sink!.inner,
      );
    } catch (_) {
      await sink?.discard();
      rethrow;
    }
  }

  /// Fully verify the selected original before exporting any bytes. A single
  /// independent replay key survives page release, never the whole leaf's keys.
  Future<ExperimentalPreparedPagedAssetReplay> prepareAssetReplay({
    required Uint8List documentId,
    required Uint8List payloadId,
  }) async {
    final document = _copyCatalogId(documentId),
        payload = _copyCatalogId(payloadId);
    _check();
    if (_session._preparingReplay || _session._replayReleases.isNotEmpty)
      throw StateError('Close previous document preparation');
    _session._preparingReplay = true;
    void Function()? release;
    void closeOwned() {
      final closer = release;
      if (closer == null) return;
      closer();
      _session._replayReleases.remove(closer);
      _session._replaySnapshots.remove(closer);
    }

    try {
      final metadata = await readMetadata();
      if (metadata.reservedIdentities.contains(_hex(document)) ||
          metadata.reservedIdentities.contains(_hex(payload)))
        throw const FormatException('Directory selection identity collision');
      final replay = await withRecordPage(_pageFor(document), (page) async {
        final doc = page.documents.singleWhere(
          (d) => _session._sodium.memcmp(d._id, document),
        );
        if (!(metadata.household?.personIds ?? {'self'}).containsAll(
          doc.personIds,
        ))
          throw const FormatException('Directory selected owner missing');
        final asset = doc.assets.singleWhere(
          (a) => _session._sodium.memcmp(a._id, payload),
        );
        return _verifyCatalogAssetBytes(
          sodium: _session._sodium,
          vault: _session._vault,
          checkActive: () {
            _check();
            page._keys.checkActive();
          },
          doc: doc,
          asset: asset,
          readCiphertext: _source.readObject,
          quarantine: _VerificationSink(_ReplayDiscard()),
          keepOnSuccess: false,
          registerReplay: (callback) {
            if (callback == null || release != null)
              throw StateError('Invalid directory replay ownership');
            release = callback;
            _session._replayReleases.add(callback);
            _session._replaySnapshots[callback] = this;
            if (_session._closed || _closed) callback();
          },
        );
      });
      _check();
      if (replay == null || release == null)
        throw StateError('Directory replay missing');
      return ExperimentalPreparedPagedAssetReplay._(
        _session,
        this,
        document,
        payload,
        replay,
        closeOwned,
      );
    } catch (error, trace) {
      try {
        closeOwned();
      } catch (cleanup) {
        throw ExperimentalPagedAssetCleanupRequired._(_session, error, cleanup);
      }
      Error.throwWithStackTrace(error, trace);
    } finally {
      _session._preparingReplay = false;
    }
  }

  void checkPreparedAssetReplay(
    ExperimentalPreparedPagedAssetReplay prepared, {
    required Uint8List documentId,
    required Uint8List payloadId,
  }) {
    _check();
    if (!identical(prepared._session, _session) ||
        !identical(prepared._snapshot, this) ||
        prepared._closed ||
        prepared._used ||
        documentId.length != 16 ||
        payloadId.length != 16 ||
        !_session._sodium.memcmp(prepared._document, documentId) ||
        !_session._sodium.memcmp(prepared._payload, payloadId))
      throw StateError('Foreign, stale or consumed directory replay');
  }

  Future<void> replayAsset(
    ExperimentalPreparedPagedAssetReplay prepared, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required Future<void> Function(Uint8List) append,
    required void Function() checkCurrent,
  }) async {
    checkPreparedAssetReplay(
      prepared,
      documentId: documentId,
      payloadId: payloadId,
    );
    prepared._used = true;
    void check() {
      _check();
      if (prepared._closed) throw StateError('Directory replay closed');
      checkCurrent();
      _check();
      if (prepared._closed) throw StateError('Directory replay closed');
    }

    await _requireHead();
    check();
    await ExperimentalStreamPipeline.replayTo(
      prepared: prepared._replay,
      ciphertext: readCiphertext(Uint8List.fromList(prepared._payload)),
      append: append,
      checkActive: check,
    );
    await _requireHead();
    check();
  }

  void requireVerifiedAsset(
    ExperimentalVerifiedDirectoryAsset proof, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required ExperimentalPlaintextQuarantine quarantine,
  }) {
    if (documentId.length != 16 || payloadId.length != 16)
      throw StateError('Directory asset identity bounds');
    final document = Uint8List.fromList(documentId),
        payload = Uint8List.fromList(payloadId);
    _check();
    if (!identical(proof._directory, this) ||
        !identical(proof._quarantine, quarantine) ||
        documentId.length != 16 ||
        payloadId.length != 16 ||
        !_session._sodium.memcmp(proof._document, document) ||
        !_session._sodium.memcmp(proof._payload, payload)) {
      throw StateError('Foreign directory asset proof');
    }
  }

  /// Key-free metadata only; no record/global-reference completeness proof.
  Future<ExperimentalPagedReadMetadata> readMetadata() async {
    _check();
    await _requireHead();
    ExperimentalPrivateHousehold? household;
    ExperimentalPrivateTrips? trips;
    ExperimentalRecoveryRegistry? recovery;
    final identities = {..._reserved};
    for (final ref in _root.references.where((r) => r.kind.wire >= 4)) {
      final bytes = await _session._readPage(
        ref.objectId,
        ref.ciphertextBytes,
        _source.readObject,
      );
      _check();
      switch (ref.kind) {
        case ExperimentalPagedObjectKind.household:
          household = _session.openHousehold(ref, bytes);
        case ExperimentalPagedObjectKind.trips:
          trips = _session.openTrips(ref, bytes);
        case ExperimentalPagedObjectKind.recovery:
          recovery = _session.openRecovery(ref, bytes);
        default:
          throw const FormatException('Unexpected directory metadata');
      }
    }
    if (recovery != null &&
        !_session._sodium.memcmp(recovery.vaultId, _session._vault)) {
      throw const FormatException('Foreign directory recovery');
    }
    for (final entry
        in recovery?.entries ?? <ExperimentalRecoveryRegistration>[]) {
      if (!identities.add(_hex(entry.envelopeId)))
        throw const FormatException('Recovery identity collision');
      final bytes = await _session._readPage(
        entry.envelopeId,
        entry.recoveryEnvelope.length,
        _source.readObject,
      );
      _check();
      if (!_session._sodium.memcmp(bytes, entry.recoveryEnvelope))
        throw const FormatException('Recovery envelope differs');
    }
    await _requireHead();
    return ExperimentalPagedReadMetadata._(
      household,
      trips,
      recovery,
      Set.unmodifiable(identities),
    );
  }

  /// Select one record using authenticated directory ranges. Callback results
  /// must be key-free; its page lease is closed before this future returns.
  Future<T> withDocument<T>(
    Uint8List documentId,
    Future<T> Function(ExperimentalCatalogDocument document) read,
  ) {
    final id = _copyCatalogId(documentId);
    _check();
    return withRecordPage(_pageFor(id), (page) async {
      final found = page.documents
          .where((doc) => _session._sodium.memcmp(doc._id, id))
          .toList();
      if (found.length != 1)
        throw const FormatException('Unknown directory document');
      return read(found.single);
    });
  }

  /// Borrow only until callback completion. Returned DTOs must contain no keys
  /// or lease-dependent objects. A stale head never returns a callback result.
  Future<T> withRecordPage<T>(
    int pageIndex,
    Future<T> Function(ExperimentalOpenedPagedRecords) read,
  ) async {
    _check();
    if (_busy) throw StateError('Record page lease already in use');
    if (pageIndex < 0 || pageIndex >= _pages.length)
      throw RangeError.index(pageIndex, _pages);
    _busy = true;
    try {
      await _requireHead();
      final ref = _pages[pageIndex],
          bytes = await _session._readPage(
            _pages[pageIndex].objectId,
            _pages[pageIndex].ciphertextBytes,
            _source.readObject,
          );
      await _requireHead();
      final page = _lease = _session.openRecords(
        reference: ref,
        ciphertext: bytes,
      );
      // Directory and record identities occupy disjoint roles even on partial reads.
      for (final doc in page.documents) {
        if (_reserved.contains(_hex(doc._id)))
          throw const FormatException('Directory record collision');
        for (final asset in doc.assets) {
          if (_reserved.contains(_hex(asset._id)))
            throw const FormatException('Directory payload collision');
        }
      }
      final result = await read(page);
      await _requireHead();
      return result;
    } finally {
      try {
        _lease?.close();
        _lease = null;
      } catch (_) {
        // The session retains failed page key owners for exact retry.
        _closed = true;
        throw ExperimentalPagedRecordCleanupRequired._(_session);
      } finally {
        _busy = false;
      }
    }
  }

  void close() {
    _closed = true;
    Object? failure;
    StackTrace? trace;
    for (final entry in _session._replaySnapshots.entries.toList()) {
      if (!identical(entry.value, this)) continue;
      try {
        entry.key();
        _session._replayReleases.remove(entry.key);
        _session._replaySnapshots.remove(entry.key);
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    try {
      _lease?.close();
      _lease = null;
    } catch (_) {
      failure ??= ExperimentalPagedRecordCleanupRequired._(_session);
      trace ??= StackTrace.current;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }
}

extension ExperimentalPagedDirectoryOperations
    on ExperimentalPagedWalletSession {
  /// Reads root/branch ciphertext only, never record pages or original payloads.
  /// Source and live-session ownership remain with the caller.
  Future<ExperimentalPagedReadDirectory> openReadDirectory({
    required Uint8List head,
    required ExperimentalCiphertextSource source,
    required void Function() checkCurrent,
  }) => _openReadDirectory(
    head: head,
    source: source,
    checkCurrent: checkCurrent,
    publishedHead: head,
  );

  // Ancestor/candidate verification only. Public read selection stays bound to
  // its published head. A different anchor never grants selected-view authority.
  Future<ExperimentalPagedReadDirectory> _openReadDirectory({
    required Uint8List head,
    required Uint8List? publishedHead,
    required ExperimentalCiphertextSource source,
    required void Function() checkCurrent,
  }) async {
    _checkActive();
    final anchor = publishedHead == null
        ? null
        : Uint8List.fromList(publishedHead);
    if (anchor != null && anchor.length != 129)
      throw ArgumentError('Directory source anchor bounds');
    final frozen = Uint8List.fromList(head), authenticated = openHead(head);
    void check() {
      _checkActive();
      checkCurrent();
      _checkActive();
    }

    check();
    if (_sodium.memcmp(authenticated.objectId, authenticated.snapshotId)) {
      throw const FormatException('Directory root identity collision');
    }
    final rootBytes = await _readPage(
      authenticated.objectId,
      authenticated.ciphertextBytes,
      source.readObject,
    );
    check();
    final root = openRoot(authenticated, rootBytes),
        pages = <ExperimentalPagedReference>[];
    final reserved = <String>{
      _hex(authenticated.objectId),
      _hex(authenticated.snapshotId),
    };
    final objects = <ExperimentalPagedClosureObject>[
      ExperimentalPagedClosureObject._(
        ExperimentalPagedClosureKind.root,
        authenticated.objectId,
        authenticated.ciphertextBytes,
        authenticated.digest,
      ),
    ];
    void reserve(ExperimentalPagedReference ref) {
      if (!reserved.add(_hex(ref.objectId)))
        throw const FormatException('Duplicate directory object');
      objects.add(
        ExperimentalPagedClosureObject._(
          ExperimentalPagedClosureKind.values.singleWhere(
            (kind) => kind.wire == ref.kind.wire,
          ),
          ref.objectId,
          ref.ciphertextBytes,
          ref.digest,
        ),
      );
    }

    for (final ref in root.references) reserve(ref);
    for (final ref in root.references.where(
      (r) => r.kind == ExperimentalPagedObjectKind.branch,
    )) {
      final bytes = await _readPage(
        ref.objectId,
        ref.ciphertextBytes,
        source.readObject,
      );
      check();
      final branch = openBranch(ref, bytes);
      if (branch.recordCount != ref.recordCount ||
          !_sodium.memcmp(
            branch.references.first.firstRecordId,
            ref.firstRecordId,
          ) ||
          !_sodium.memcmp(
            branch.references.last.lastRecordId,
            ref.lastRecordId,
          )) {
        throw const FormatException('Directory branch declaration mismatch');
      }
      for (final leaf in branch.references) {
        reserve(leaf);
        pages.add(leaf);
      }
    }
    final result = ExperimentalPagedReadDirectory._(
      this,
      source,
      frozen,
      anchor,
      root,
      List.unmodifiable(pages),
      Set.unmodifiable(reserved),
      List.unmodifiable(objects),
      checkCurrent,
    );
    await result._requireHead();
    return result;
  }
}
