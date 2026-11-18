part of '../experimental_wallet_catalog.dart';

enum ExperimentalPagedClosureKind {
  root(1),
  branch(2),
  records(3),
  household(4),
  trips(5),
  recovery(6),
  payload(7),
  envelope(8),
  legacyCatalog(9);

  const ExperimentalPagedClosureKind(this.wire);
  final int wire;
}

final class ExperimentalPagedClosureObject {
  ExperimentalPagedClosureObject._(
    this.kind,
    Uint8List id,
    this.ciphertextBytes,
    Uint8List digest,
  ) : _id = Uint8List.fromList(id),
      _digest = Uint8List.fromList(digest);
  final ExperimentalPagedClosureKind kind;
  final int ciphertextBytes;
  final Uint8List _id, _digest;
  Uint8List get objectId => Uint8List.fromList(_id);
  Uint8List get digest => Uint8List.fromList(_digest);
}

final class ExperimentalPagedInstallObject {
  ExperimentalPagedInstallObject._(Uint8List id, Uint8List bytes)
    : _id = Uint8List.fromList(id),
      _bytes = Uint8List.fromList(bytes);
  final Uint8List _id, _bytes;
  Uint8List get objectId => Uint8List.fromList(_id);
  Uint8List get ciphertext => Uint8List.fromList(_bytes);
}

/// Only newly created immutable pages, not original payloads or old history.
/// Installing these bytes does not authorize publication of candidate.head.
final class ExperimentalPagedSnapshotCandidate {
  ExperimentalPagedSnapshotCandidate._(
    this._head,
    List<ExperimentalPagedInstallObject> objects,
  ) : objects = List.unmodifiable(objects);
  final Uint8List _head;
  final List<ExperimentalPagedInstallObject> objects;
  Uint8List get head => Uint8List.fromList(_head);
}

final class _PagedBranch {
  _PagedBranch(this.reference, this.manifest);
  final ExperimentalPagedReference reference;
  final ExperimentalPagedManifest manifest;
}

final class _PagedLeaf {
  _PagedLeaf(this.reference, this.opened);
  final ExperimentalPagedReference reference;
  final ExperimentalOpenedPagedRecords opened;
}

final class ExperimentalOpenedPagedSnapshot {
  ExperimentalOpenedPagedSnapshot._(
    this._session,
    this._source,
    this._head,
    this._root,
    this._branches,
    this._leaves,
    this._household,
    this._trips,
    this._recovery,
    this._objects,
  );
  final ExperimentalPagedWalletSession _session;
  final ExperimentalCiphertextSource _source;
  final ExperimentalAuthenticatedPagedHead _head;
  final ExperimentalPagedManifest _root;
  final List<_PagedBranch> _branches;
  final List<_PagedLeaf> _leaves;
  final ExperimentalPrivateHousehold? _household;
  final ExperimentalPrivateTrips? _trips;
  final ExperimentalRecoveryRegistry? _recovery;
  final List<ExperimentalPagedClosureObject> _objects;
  bool _closed = false;
  void _check() {
    _session._checkActive();
    if (_closed) throw StateError('Paged snapshot closed');
  }

  Uint8List get head {
    _check();
    return _head.encoded;
  }

  List<ExperimentalCatalogDocument> get documents {
    _check();
    return List.unmodifiable(_leaves.expand((leaf) => leaf.opened.documents));
  }

  ExperimentalPrivateHousehold? get household {
    _check();
    return _household;
  }

  ExperimentalPrivateTrips? get trips {
    _check();
    return _trips;
  }

  ExperimentalRecoveryRegistry? get recovery {
    _check();
    return _recovery;
  }

  DateTime get createdAtUtc {
    _check();
    return _root.createdAtUtc!;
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
    for (final leaf in _leaves) {
      try {
        leaf.opened.close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }
}

/// Complete current snapshot plus bounded retained paged ancestry, including
/// every file's authentication. Native immutable lease stability is external.
final class ExperimentalVerifiedPagedSnapshot {
  ExperimentalVerifiedPagedSnapshot._(
    this._session,
    this._snapshot,
    this.historySnapshots,
    List<ExperimentalPagedClosureObject> objects,
  ) : objects = List.unmodifiable(objects);
  final ExperimentalPagedWalletSession _session;
  final ExperimentalOpenedPagedSnapshot _snapshot;
  final int historySnapshots;
  final List<ExperimentalPagedClosureObject> objects;
}

extension ExperimentalPagedSnapshotOperations
    on ExperimentalPagedWalletSession {
  void _requireSnapshot(ExperimentalOpenedPagedSnapshot snapshot) {
    _checkActive();
    if (!identical(snapshot._session, this))
      throw StateError('Foreign paged snapshot');
    snapshot._check();
  }

  Future<Uint8List> _readPage(
    Uint8List id,
    int expected,
    Stream<Uint8List> Function(Uint8List) read,
  ) async {
    _checkActive();
    if (expected < 1 ||
        expected > ExperimentalPagedManifestCipher.maxCiphertextBytes) {
      throw const FormatException('Paged metadata length');
    }
    var size = 0;
    final output = BytesBuilder(copy: false);
    await for (final chunk in read(Uint8List.fromList(id))) {
      _checkActive();
      if (chunk.isEmpty ||
          chunk.length > 65536 ||
          size + chunk.length > expected) {
        throw const FormatException('Paged metadata stream bounds');
      }
      size += chunk.length;
      output.add(Uint8List.fromList(chunk));
    }
    _checkActive();
    if (size != expected)
      throw const FormatException('Truncated paged metadata');
    return output.takeBytes();
  }

  void _validateMetadata(
    List<ExperimentalCatalogDocument> docs,
    ExperimentalPrivateHousehold? household,
    ExperimentalPrivateTrips? trips,
    ExperimentalRecoveryRegistry? recovery,
  ) {
    final people = household?.personIds ?? {'self'};
    if (docs.any((doc) => !people.containsAll(doc.personIds))) {
      throw const FormatException('Dangling paged owner');
    }
    try {
      household?.requireReferences(docs.map((doc) => doc.personIds));
      household?.profile.preferences?.requireDocuments({
        for (final doc in docs) _hex(doc._id): doc.kind,
      });
      trips?.requireReferences(
        people: people,
        documents: {for (final doc in docs) _hex(doc._id)},
      );
    } on StateError {
      throw const FormatException('Dangling paged metadata reference');
    }
    if (recovery != null && !_sodium.memcmp(recovery.vaultId, _vault)) {
      throw const FormatException('Foreign paged recovery');
    }
  }

  Future<ExperimentalOpenedPagedSnapshot> openSnapshot({
    required Uint8List head,
    required ExperimentalCiphertextSource source,
  }) async {
    _checkActive();
    final readObject = source.readObject;
    final authenticated = openHead(head);
    if (_sodium.memcmp(authenticated.objectId, authenticated.snapshotId)) {
      throw const FormatException('Paged root identity collision');
    }
    final root = openRoot(
      authenticated,
      await _readPage(
        authenticated.objectId,
        authenticated.ciphertextBytes,
        readObject,
      ),
    );
    final branches = <_PagedBranch>[], leaves = <_PagedLeaf>[];
    final objects = <ExperimentalPagedClosureObject>[
      ExperimentalPagedClosureObject._(
        ExperimentalPagedClosureKind.root,
        authenticated.objectId,
        authenticated.ciphertextBytes,
        authenticated.digest,
      ),
    ];
    // Identity sets are separate from key owners and bounded by actual pages.
    final used = <String>{
      _hex(authenticated.objectId),
      _hex(authenticated.snapshotId),
    };
    ExperimentalPrivateHousehold? household;
    ExperimentalPrivateTrips? trips;
    ExperimentalRecoveryRegistry? recovery;
    void reserve(ExperimentalPagedReference ref) {
      if (!used.add(_hex(ref.objectId)))
        throw const FormatException('Duplicate paged object');
      final kind = ExperimentalPagedClosureKind.values.singleWhere(
        (k) => k.wire == ref.kind.wire,
      );
      objects.add(
        ExperimentalPagedClosureObject._(
          kind,
          ref.objectId,
          ref.ciphertextBytes,
          ref.digest,
        ),
      );
    }

    try {
      for (final ref in root.references) reserve(ref);
      for (final ref in root.references.where(
        (r) => r.kind == ExperimentalPagedObjectKind.branch,
      )) {
        final branch = openBranch(
          ref,
          await _readPage(ref.objectId, ref.ciphertextBytes, readObject),
        );
        if (branch.recordCount != ref.recordCount ||
            !_sodium.memcmp(
              branch.references.first.firstRecordId,
              ref.firstRecordId,
            ) ||
            !_sodium.memcmp(
              branch.references.last.lastRecordId,
              ref.lastRecordId,
            )) {
          throw const FormatException('Branch declaration mismatch');
        }
        branches.add(_PagedBranch(ref, branch));
        for (final leaf in branch.references) {
          reserve(leaf);
          final page = openRecords(
            reference: leaf,
            ciphertext: await _readPage(
              leaf.objectId,
              leaf.ciphertextBytes,
              readObject,
            ),
          );
          leaves.add(_PagedLeaf(leaf, page));
        }
      }
      for (final ref in root.references.where((r) => r.kind.wire >= 4)) {
        final bytes = await _readPage(
          ref.objectId,
          ref.ciphertextBytes,
          readObject,
        );
        switch (ref.kind) {
          case ExperimentalPagedObjectKind.household:
            household = openHousehold(ref, bytes);
          case ExperimentalPagedObjectKind.trips:
            trips = openTrips(ref, bytes);
          case ExperimentalPagedObjectKind.recovery:
            recovery = openRecovery(ref, bytes);
          default:
            throw const FormatException('Unexpected paged metadata');
        }
      }
      final docs = leaves.expand((leaf) => leaf.opened.documents).toList();
      if (docs.length != root.recordCount)
        throw const FormatException('Snapshot document count');
      Uint8List? previous;
      for (final doc in docs) {
        if (!used.add(_hex(doc._id)) ||
            (previous != null && _recordIdCompare(previous, doc._id) >= 0)) {
          throw const FormatException('Snapshot document identity/order');
        }
        previous = doc._id;
      }
      for (final doc in docs) {
        for (final asset in doc.assets) {
          if (!used.add(_hex(asset._id)))
            throw const FormatException('Snapshot payload collision');
          objects.add(
            ExperimentalPagedClosureObject._(
              ExperimentalPagedClosureKind.payload,
              asset._id,
              asset.ciphertextBytes,
              asset._digest,
            ),
          );
        }
      }
      _validateMetadata(docs, household, trips, recovery);
      for (final entry
          in recovery?.entries ?? <ExperimentalRecoveryRegistration>[]) {
        if (!used.add(_hex(entry.envelopeId)))
          throw const FormatException('Snapshot recovery collision');
        final bytes = await _readPage(
          entry.envelopeId,
          entry.recoveryEnvelope.length,
          readObject,
        );
        if (!_sodium.memcmp(bytes, entry.recoveryEnvelope))
          throw const FormatException('Recovery envelope differs');
        objects.add(
          ExperimentalPagedClosureObject._(
            ExperimentalPagedClosureKind.envelope,
            entry.envelopeId,
            bytes.length,
            entry.digest,
          ),
        );
      }
      _checkActive();
      return ExperimentalOpenedPagedSnapshot._(
        this,
        source,
        authenticated,
        root,
        List.unmodifiable(branches),
        List.unmodifiable(leaves),
        household,
        trips,
        recovery,
        List.unmodifiable(objects),
      );
    } catch (error, stack) {
      Object? cleanup;
      for (final leaf in leaves) {
        try {
          leaf.opened.close();
        } catch (e) {
          cleanup ??= e;
        }
      }
      if (cleanup != null) {
        try {
          close();
        } catch (_) {
          throw ExperimentalPagedRecordCleanupRequired._(this);
        }
      }
      if (error is ArgumentError) {
        throw const FormatException('Invalid paged snapshot metadata');
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<ExperimentalVerifiedPagedSnapshot> verifySnapshot(
    ExperimentalOpenedPagedSnapshot snapshot, {
    int historyLimit = 128,
    int objectLimit = 16384,
    ExperimentalVerifiedLegacyAnchor? legacyAnchor,
    SecureKey? legacyRootKey,
    void Function(void Function()? revoke)? registerKeyRevocation,
  }) async {
    _requireSnapshot(snapshot);
    final readObject = snapshot._source.readObject;
    if (historyLimit < 1 ||
        historyLimit > 100000 ||
        objectLimit < 1 ||
        objectLimit > 1000000) {
      throw ArgumentError('Paged verification budget');
    }
    final visited = <String>{},
        snapshots = <String>{},
        objects = <String, ExperimentalPagedClosureObject>{};
    var current = snapshot, temporary = false, count = 0;
    final roles = <String, String>{};
    Map<String, ExperimentalRecoveryRegistration>? childRecovery;
    void reserveRole(String id, String role) {
      final old = roles[id];
      if (old != null && old != role)
        throw const FormatException('Retained identity role collision');
      roles[id] = role;
    }

    bool sameBytes(Uint8List? a, Uint8List? b) => a == null
        ? b == null
        : b != null && a.length == b.length && _sodium.memcmp(a, b);
    try {
      while (true) {
        _requireSnapshot(snapshot);
        if (++count > historyLimit ||
            !visited.add(_hex(current._head.objectId)) ||
            !snapshots.add(_hex(current._head.snapshotId))) {
          throw const FormatException('Incomplete or cyclic paged history');
        }
        reserveRole(_hex(current._head.snapshotId), 'snapshot');
        for (final doc in current.documents)
          reserveRole(_hex(doc._id), 'document');
        final registrations =
            current._recovery?.entries ??
            const <ExperimentalRecoveryRegistration>[];
        final child = childRecovery;
        if (child != null) {
          for (final entry in registrations) {
            final newer = child[_hex(entry.envelopeId)];
            if (newer == null ||
                newer.createdAtUtc != entry.createdAtUtc ||
                !sameBytes(newer.recoveryEnvelope, entry.recoveryEnvelope) ||
                !sameBytes(
                  newer.passwordBackupHeader,
                  entry.passwordBackupHeader,
                ) ||
                !sameBytes(newer.digest, entry.digest)) {
              throw const FormatException(
                'Retained recovery registration changed or missing',
              );
            }
          }
        }
        childRecovery = {
          for (final entry in registrations) _hex(entry.envelopeId): entry,
        };
        for (final object in current._objects) {
          reserveRole(_hex(object._id), 'object:${object.kind.wire}');
          final id = _hex(object._id), old = objects[id];
          if (old != null) {
            if (old.kind != object.kind ||
                old.ciphertextBytes != object.ciphertextBytes ||
                !_sodium.memcmp(old._digest, object._digest)) {
              throw const FormatException('Inconsistent retained object');
            }
          } else {
            if (objects.length >= objectLimit)
              throw const FormatException('Paged closure object budget');
            objects[id] = object;
          }
        }
        for (final leaf in current._leaves) {
          await verifyRecords(
            leaf.opened,
            readCiphertext: readObject,
            createQuarantine: _RetainedDiscard.new,
          );
          _requireSnapshot(snapshot);
        }
        final parent = current._root.parentHead;
        if (temporary) {
          temporary = false;
          _closeTemporarySnapshot(current);
        }
        if (parent == null) break;
        if (parent[4] == 1) {
          var anchor = legacyAnchor;
          if (anchor == null) {
            if (legacyRootKey == null)
              throw const FormatException(
                'Legacy ancestry requires preservation migration',
              );
            anchor = await verifyLegacyAnchor(
              rootKey: legacyRootKey,
              head: parent,
              source: snapshot._source,
              checkCurrent: () => _requireSnapshot(snapshot),
              registerKeyRevocation: registerKeyRevocation,
            );
            _requireSnapshot(snapshot);
          }
          _requireLegacyAnchor(anchor, parent, source: snapshot._source);
          if (count + anchor.snapshotCount > historyLimit)
            throw const FormatException('Mixed history budget');
          for (final id in anchor._snapshots) {
            if (!snapshots.add(id))
              throw const FormatException('Repeated mixed snapshot');
          }
          for (final entry in anchor._roles.entries)
            reserveRole(entry.key, entry.value);
          final child = childRecovery;
          for (final entry in anchor._latestRecovery) {
            final newer = child[_hex(entry.envelopeId)];
            if (newer == null ||
                newer.createdAtUtc != entry.createdAtUtc ||
                !sameBytes(newer.recoveryEnvelope, entry.recoveryEnvelope) ||
                !sameBytes(
                  newer.passwordBackupHeader,
                  entry.passwordBackupHeader,
                ) ||
                !sameBytes(newer.digest, entry.digest))
              throw const FormatException(
                'Mixed recovery registration differs',
              );
          }
          for (final object in anchor.objects) {
            final id = _hex(object._id), old = objects[id];
            if (old != null &&
                (old.kind != object.kind ||
                    old.ciphertextBytes != object.ciphertextBytes ||
                    !sameBytes(old._digest, object._digest)))
              throw const FormatException('Mixed retained object differs');
            if (old == null) {
              if (objects.length >= objectLimit)
                throw const FormatException('Mixed closure budget');
              objects[id] = object;
            }
          }
          count += anchor.snapshotCount;
          break;
        }
        if (parent[4] != 2)
          throw const FormatException('Unsupported retained head');
        current = await openSnapshot(head: parent, source: snapshot._source);
        temporary = true;
      }
      _requireSnapshot(snapshot);
      return ExperimentalVerifiedPagedSnapshot._(
        this,
        snapshot,
        count,
        objects.values.toList(),
      );
    } finally {
      if (temporary) _closeTemporarySnapshot(current);
    }
  }

  Uint8List _newPagedId(Set<String> occupied, Uint8List Function() next) {
    _checkActive();
    final id = _copyCatalogId(next());
    _checkActive();
    if (!occupied.add(_hex(id)))
      throw const FormatException('New paged identity collision');
    return id;
  }

  ExperimentalPagedReference _sealBranchCandidate(
    List<ExperimentalPagedReference> refs,
    Uint8List Function() next,
    List<ExperimentalPagedInstallObject> objects,
  ) {
    final id = next(),
        count = refs.fold<int>(0, (sum, r) => sum + r.recordCount);
    final sealed = sealManifest(
      id,
      ExperimentalPagedManifest.branch(recordCount: count, references: refs),
    );
    final bytes = sealed.ciphertext;
    objects.add(ExperimentalPagedInstallObject._(id, bytes));
    return ExperimentalPagedReference(
      kind: ExperimentalPagedObjectKind.branch,
      objectId: id,
      ciphertextBytes: bytes.length,
      digest: sealed.digest,
      recordCount: count,
      firstRecordId: refs.first.firstRecordId,
      lastRecordId: refs.last.lastRecordId,
    );
  }

  ExperimentalPagedSnapshotCandidate _finishCandidate({
    required int count,
    required List<ExperimentalPagedReference> refs,
    required DateTime created,
    required Uint8List? parent,
    required Uint8List Function() next,
    required List<ExperimentalPagedInstallObject> objects,
  }) {
    final snapshot = next(), id = next();
    final root = sealManifest(
      id,
      ExperimentalPagedManifest.root(
        snapshotId: snapshot,
        createdAtUtc: created,
        recordCount: count,
        references: refs,
        parentHead: parent,
      ),
    );
    objects.add(ExperimentalPagedInstallObject._(id, root.ciphertext));
    return ExperimentalPagedSnapshotCandidate._(sealHead(root), objects);
  }

  ExperimentalPagedSnapshotCandidate buildSnapshot({
    required List<ExperimentalCatalogDocument> documents,
    required DateTime createdAtUtc,
    required Uint8List Function() nextObjectId,
    ExperimentalPrivateHousehold? household,
    ExperimentalPrivateTrips? trips,
    ExperimentalRecoveryRegistry? recovery,
    Uint8List? parentHead,
    ExperimentalVerifiedLegacyAnchor? legacyAnchor,
  }) {
    _checkActive();
    if (documents.length > ExperimentalPagedManifest.maxRecords)
      throw const FormatException('Snapshot count');
    if (parentHead != null &&
        parentHead.length != ExperimentalPagedManifestCipher.headBytes) {
      throw ArgumentError('Parent paged head bounds');
    }
    final parent = parentHead == null ? null : Uint8List.fromList(parentHead);
    if (parent != null) {
      if (parent[4] == 1) {
        if (legacyAnchor == null)
          throw const FormatException('Legacy parent requires verified anchor');
        _requireLegacyAnchor(legacyAnchor, parent);
      } else {
        openHead(parent);
      }
    }
    final docs = List<ExperimentalCatalogDocument>.of(documents)
      ..sort((a, b) => _recordIdCompare(a._id, b._id));
    _validateMetadata(docs, household, trips, recovery);
    final occupied = <String>{};
    for (final doc in docs) {
      if (!occupied.add(_hex(doc._id)))
        throw const FormatException('Duplicate document');
    }
    for (final doc in docs) {
      for (final asset in doc.assets) {
        if (!occupied.add(_hex(asset._id)))
          throw const FormatException('Duplicate payload');
      }
    }
    for (final entry
        in recovery?.entries ?? <ExperimentalRecoveryRegistration>[]) {
      if (!occupied.add(_hex(entry.envelopeId)))
        throw const FormatException('Recovery identity collision');
    }
    Uint8List next() => _newPagedId(occupied, nextObjectId);
    final objects = <ExperimentalPagedInstallObject>[],
        refs = <ExperimentalPagedReference>[];
    final pages = packRecords(documents: docs, nextPageId: next);
    for (final page in pages)
      objects.add(
        ExperimentalPagedInstallObject._(
          page.reference.objectId,
          page.ciphertext,
        ),
      );
    for (var at = 0; at < pages.length; at += 512) {
      final end = (at + 512).clamp(0, pages.length);
      refs.add(
        _sealBranchCandidate(
          pages.sublist(at, end).map((p) => p.reference).toList(),
          next,
          objects,
        ),
      );
    }
    void metadata(ExperimentalSealedPagedPage page) {
      refs.add(page.reference);
      objects.add(
        ExperimentalPagedInstallObject._(
          page.reference.objectId,
          page.ciphertext,
        ),
      );
    }

    if (household != null) metadata(sealHousehold(next(), household));
    if (trips != null) metadata(sealTrips(next(), trips));
    if (recovery != null) metadata(sealRecovery(next(), recovery));
    return _finishCandidate(
      count: docs.length,
      refs: refs,
      created: createdAtUtc,
      parent: parent,
      next: next,
      objects: objects,
    );
  }

  ExperimentalPagedSnapshotCandidate renameDocument({
    required ExperimentalOpenedPagedSnapshot snapshot,
    required Uint8List documentId,
    required String name,
    required DateTime updatedAtUtc,
    required Uint8List Function() nextObjectId,
  }) {
    _requireSnapshot(snapshot);
    if (!updatedAtUtc.isUtc) throw ArgumentError('Updated time must be UTC');
    final id = _copyCatalogId(documentId);
    final index = snapshot._leaves.indexWhere(
      (p) => p.opened.documents.any((d) => _sodium.memcmp(d._id, id)),
    );
    if (index < 0) throw StateError('Document not found');
    final leaf = snapshot._leaves[index];
    final old = leaf.opened.documents.singleWhere(
      (d) => _sodium.memcmp(d._id, id),
    );
    final floor = old.updatedAtUtc ?? old.createdAtUtc;
    final stamp = updatedAtUtc.isBefore(floor) ? floor : updatedAtUtc;
    final replacement = ExperimentalCatalogDocument(
      documentId: old._id,
      name: name.trim(),
      kind: old.kind,
      customTypeName: old.customTypeName,
      createdAtUtc: old.createdAtUtc,
      updatedAtUtc: stamp,
      personIds: old.personIds,
      assets: old.assets,
    );
    final changed = [
      for (final doc in leaf.opened.documents)
        identical(doc, old) ? replacement : doc,
    ];
    final occupied = {
      _hex(snapshot._head.snapshotId),
      for (final o in snapshot._objects) _hex(o._id),
      for (final d in snapshot.documents) _hex(d._id),
    };
    Uint8List next() => _newPagedId(occupied, nextObjectId);
    final objects = <ExperimentalPagedInstallObject>[],
        refs = <ExperimentalPagedReference>[];
    final pages = packRecords(documents: changed, nextPageId: next);
    for (final page in pages)
      objects.add(
        ExperimentalPagedInstallObject._(
          page.reference.objectId,
          page.ciphertext,
        ),
      );
    for (final branch in snapshot._branches) {
      if (!branch.manifest.references.any(
        (r) => _sodium.memcmp(r.objectId, leaf.reference.objectId),
      )) {
        refs.add(branch.reference);
        continue;
      }
      final children = <ExperimentalPagedReference>[
        for (final ref in branch.manifest.references)
          if (_sodium.memcmp(ref.objectId, leaf.reference.objectId))
            ...pages.map((p) => p.reference)
          else
            ref,
      ];
      for (var at = 0; at < children.length; at += 512) {
        refs.add(
          _sealBranchCandidate(
            children.sublist(at, (at + 512).clamp(0, children.length)),
            next,
            objects,
          ),
        );
      }
    }
    refs.addAll(snapshot._root.references.where((r) => r.kind.wire >= 4));
    final rootTime = updatedAtUtc.isBefore(snapshot.createdAtUtc)
        ? snapshot.createdAtUtc
        : updatedAtUtc;
    return _finishCandidate(
      count: snapshot._root.recordCount,
      refs: refs,
      created: rootTime,
      parent: snapshot._head.encoded,
      next: next,
      objects: objects,
    );
  }

  void _closeTemporarySnapshot(ExperimentalOpenedPagedSnapshot snapshot) {
    try {
      snapshot.close();
    } catch (error, stack) {
      try {
        close();
      } catch (_) {
        throw ExperimentalPagedRecordCleanupRequired._(this);
      }
      Error.throwWithStackTrace(error, stack);
    }
  }

  Uint8List headForCommit(ExperimentalVerifiedPagedSnapshot proof) {
    _checkActive();
    if (!identical(proof._session, this))
      throw StateError('Foreign verified snapshot');
    _requireSnapshot(proof._snapshot);
    return proof._snapshot._head.encoded;
  }

  /// Isolated restore/migration only: caller must first accept archive EOF and
  /// exact descriptors, or complete opaque preservation. Proof authenticates files.
  Future<void> publishRestoredSnapshot(
    ExperimentalVerifiedPagedSnapshot proof, {
    required ExperimentalSyntheticCiphertextStore store,
    required void Function() checkCurrent,
  }) => _publishSnapshot(
    proof,
    store: store,
    expectedHead: null,
    checkCurrent: checkCurrent,
    restoring: true,
  );

  Future<void> publishSnapshot(
    ExperimentalVerifiedPagedSnapshot proof, {
    required ExperimentalSyntheticCiphertextStore store,
    required Uint8List? expectedHead,
    required void Function() checkCurrent,
  }) => _publishSnapshot(
    proof,
    store: store,
    expectedHead: expectedHead,
    checkCurrent: checkCurrent,
    restoring: false,
  );

  Future<void> _publishSnapshot(
    ExperimentalVerifiedPagedSnapshot proof, {
    required ExperimentalSyntheticCiphertextStore store,
    required Uint8List? expectedHead,
    required void Function() checkCurrent,
    required bool restoring,
  }) async {
    void check() {
      _checkActive();
      _requireSnapshot(proof._snapshot);
      checkCurrent();
      _requireSnapshot(proof._snapshot);
    }

    check();
    if (!identical(proof._snapshot._source, store))
      throw StateError('Publication store differs from verified source');
    if (expectedHead != null &&
        expectedHead.length != ExperimentalPagedManifestCipher.headBytes) {
      throw ArgumentError('Expected paged head bounds');
    }
    final expected = expectedHead == null
        ? null
        : Uint8List.fromList(expectedHead);
    if (!restoring && expected != null && expected[4] != 2)
      throw StateError(
        'Legacy source requires isolated preservation migration',
      );
    final next = headForCommit(proof),
        parent = proof._snapshot._root.parentHead;
    if (!restoring &&
        ((parent == null) != (expected == null) ||
            (parent != null && !_sodium.memcmp(parent, expected!)))) {
      throw StateError('Publication does not extend the expected head');
    }
    final current = await store.readHead();
    check();
    if ((current == null) != (expected == null) ||
        (current != null && !_sodium.memcmp(current, expected!))) {
      throw StateError('Stale paged publication');
    }
    try {
      await store.commitHead(
        expected == null ? null : Uint8List.fromList(expected),
        next,
      );
      check();
      final readback = await store.readHead();
      check();
      if (readback == null || !_sodium.memcmp(readback, next))
        throw StateError('Paged publication readback differs');
    } catch (error) {
      throw ExperimentalCommitOutcomeUnknown(error);
    }
  }
}
