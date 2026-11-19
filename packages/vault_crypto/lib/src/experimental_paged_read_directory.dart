part of '../experimental_wallet_catalog.dart';

/// Authenticated page directory with a single borrowed record-page lease.
/// This does NOT establish global record/payload uniqueness, metadata links,
/// retained-history completeness or permission to publish/backup a snapshot.
/// Use complete snapshot verification for those operations.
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
    this._root,
    this._pages,
    this._reserved,
    this._checkCurrent,
  );
  final ExperimentalPagedWalletSession _session;
  final ExperimentalCiphertextSource _source;
  final Uint8List _head;
  final ExperimentalPagedManifest _root;
  final List<ExperimentalPagedReference> _pages;
  final Set<String> _reserved;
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
    if (actual == null ||
        actual.length != _head.length ||
        !_session._sodium.memcmp(actual, _head)) {
      throw StateError('Read directory head changed');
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
    try {
      _lease?.close();
      _lease = null;
    } catch (_) {
      throw ExperimentalPagedRecordCleanupRequired._(_session);
    }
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
  }) async {
    _checkActive();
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
    void reserve(ExperimentalPagedReference ref) {
      if (!reserved.add(_hex(ref.objectId)))
        throw const FormatException('Duplicate directory object');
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
      root,
      List.unmodifiable(pages),
      Set.unmodifiable(reserved),
      checkCurrent,
    );
    await result._requireHead();
    return result;
  }
}
