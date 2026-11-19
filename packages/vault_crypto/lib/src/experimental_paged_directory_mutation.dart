part of '../experimental_wallet_catalog.dart';

extension ExperimentalPagedDirectoryMutation on ExperimentalPagedWalletSession {
  /// Path-copy candidate with one borrowed leaf. Full candidate traversal and
  /// expected-head publication are still required after installing its objects.
  /// [change] is synchronous: it must not retain the borrowed current record.
  Future<ExperimentalPagedSnapshotCandidate> mutateDirectory({
    required ExperimentalPagedReadDirectory directory,
    required ExperimentalVerifiedPagedTraversal baseline,
    required DateTime updatedAtUtc,
    required Uint8List Function() nextObjectId,
    Uint8List? documentId,
    ExperimentalCatalogDocument? Function(ExperimentalCatalogDocument? current)?
    change,
    bool allowInsert = false,
    ExperimentalPrivateHousehold? household,
    bool replaceHousehold = false,
    ExperimentalPrivateTrips? trips,
    bool replaceTrips = false,
    ExperimentalRecoveryRegistry? recovery,
    bool replaceRecovery = false,
  }) => _mutateDirectory(
    directory: directory,
    baseline: baseline,
    updatedAtUtc: updatedAtUtc,
    nextObjectId: nextObjectId,
    documentId: documentId,
    change: change,
    allowInsert: allowInsert,
    household: household,
    replaceHousehold: replaceHousehold,
    trips: trips,
    replaceTrips: replaceTrips,
    recovery: recovery,
    replaceRecovery: replaceRecovery,
  );

  Future<ExperimentalPagedSnapshotCandidate> _mutateDirectory({
    required ExperimentalPagedReadDirectory directory,
    ExperimentalVerifiedPagedTraversal? baseline,
    ExperimentalPagedAppendOwner? append,
    required DateTime updatedAtUtc,
    required Uint8List Function() nextObjectId,
    Uint8List? documentId,
    ExperimentalCatalogDocument? Function(ExperimentalCatalogDocument? current)?
    change,
    bool allowInsert = false,
    ExperimentalPrivateHousehold? household,
    bool replaceHousehold = false,
    ExperimentalPrivateTrips? trips,
    bool replaceTrips = false,
    ExperimentalRecoveryRegistry? recovery,
    bool replaceRecovery = false,
  }) async {
    final selected = documentId == null ? null : _copyCatalogId(documentId);
    void check() {
      _checkActive();
      directory._check();
      if (!identical(directory._session, this))
        throw StateError('Foreign mutation directory');
      if (append != null) {
        append._check();
        if (!identical(append._session, this) ||
            !identical(append._store, directory._source) ||
            !_appendSame(append._appendHead, directory._head))
          throw StateError('Foreign append directory');
      } else {
        requireTraversal(
          baseline!,
          source: directory._source,
          head: directory._head,
          publishedHead: directory._head,
        );
      }
    }

    check();
    if (!updatedAtUtc.isUtc || (selected == null) != (change == null))
      throw ArgumentError('Directory mutation arguments');
    await directory._requireHead();
    check();
    // The complete baseline already authenticates these immutable current
    // values. Preserve identity so unchanged metadata references stay shared.
    final metadata = append?._metadata ?? baseline!.metadata;
    check();
    final people = replaceHousehold || household != null
            ? household
            : metadata.household,
        travel = replaceTrips || trips != null ? trips : metadata.trips,
        registry = replaceRecovery || recovery != null
            ? recovery
            : metadata.recovery;
    final roles = append == null
            ? Map<String, String>.of(baseline!.identityRoles)
            : <String, String>{},
        occupied = append == null
            ? baseline!.identityRoles.keys.toSet()
            : _AppendOccupied(append),
        objects = <ExperimentalPagedInstallObject>[];
    void reserve(String id, String role) {
      final old = roles[id] ?? append?._roles[id];
      if (old != null && old != role)
        throw const FormatException('Mutation identity role collision');
      roles[id] = role;
      occupied.add(id);
    }

    for (final entry
        in registry?.entries ?? <ExperimentalRecoveryRegistration>[]) {
      reserve(
        _hex(entry.envelopeId),
        'object:${ExperimentalPagedClosureKind.envelope.wire}',
      );
    }
    Uint8List next() {
      check();
      final raw = Uint8List.fromList(nextObjectId());
      check();
      return _newPagedId(occupied, () => raw);
    }

    List<ExperimentalPagedReference> pack(
      List<ExperimentalCatalogDocument> docs,
    ) {
      final pages = packRecords(documents: docs, nextPageId: next);
      for (final page in pages)
        objects.add(
          ExperimentalPagedInstallObject._(
            page.reference.objectId,
            page.ciphertext,
          ),
        );
      return pages.map((page) => page.reference).toList();
    }

    var index = -1, delta = 0;
    List<ExperimentalPagedReference>? changed;
    if (selected != null) {
      if (directory._pages.isNotEmpty) {
        var low = 0, high = directory._pages.length;
        while (low < high) {
          final middle = (low + high) ~/ 2;
          if (_recordIdCompare(
                directory._pages[middle].lastRecordId,
                selected,
              ) <
              0)
            low = middle + 1;
          else
            high = middle;
        }
        index = low == directory._pages.length ? low - 1 : low;
      }
      List<ExperimentalPagedReference> transform(
        List<ExperimentalCatalogDocument> input,
      ) {
        final found = input
            .where((doc) => _sodium.memcmp(doc._id, selected))
            .toList();
        if (found.isEmpty && !allowInsert)
          throw const FormatException('Unknown mutation document');
        if (found.isEmpty && occupied.contains(_hex(selected)))
          throw const FormatException(
            'New document reuses historical identity',
          );
        final previous = found.isEmpty ? null : found.single,
            replacement = change!(previous);
        check();
        if (replacement != null &&
            (!_sodium.memcmp(replacement._id, selected) ||
                (previous != null &&
                    replacement.createdAtUtc != previous.createdAtUtc)))
          throw const FormatException('Mutation identity/creation changed');
        if (previous == null && replacement == null)
          throw const FormatException('Empty insertion');
        if (replacement != null) {
          reserve(_hex(replacement._id), 'document');
          for (final asset in replacement.assets) {
            reserve(
              _hex(asset._id),
              'object:${ExperimentalPagedClosureKind.payload.wire}',
            );
          }
        }
        delta = (replacement == null ? 0 : 1) - (previous == null ? 0 : 1);
        final docs = [
          for (final doc in input)
            if (!_sodium.memcmp(doc._id, selected)) doc,
          if (replacement != null) replacement,
        ]..sort((a, b) => _recordIdCompare(a._id, b._id));
        return pack(docs);
      }

      changed = index < 0
          ? transform([])
          : await directory.withRecordPage(
              index,
              (page) async => transform(page.documents),
            );
      check();
    }
    final count = directory.recordCount + delta;
    if (count < 0 || count > ExperimentalPagedManifest.maxRecords)
      throw const FormatException('Directory mutation count');
    final refs = <ExperimentalPagedReference>[];
    void branches(List<ExperimentalPagedReference> leaves) {
      for (var at = 0; at < leaves.length; at += 512)
        refs.add(
          _sealBranchCandidate(
            leaves.sublist(at, (at + 512).clamp(0, leaves.length)),
            next,
            objects,
          ),
        );
    }

    if (selected != null && index < 0) branches(changed!);
    for (final ref in directory._root.references.where(
      (ref) => ref.kind == ExperimentalPagedObjectKind.branch,
    )) {
      final selectedLeaf = index < 0 ? null : directory._pages[index];
      if (selectedLeaf == null ||
          _recordIdCompare(selectedLeaf.firstRecordId, ref.firstRecordId) < 0 ||
          _recordIdCompare(selectedLeaf.lastRecordId, ref.lastRecordId) > 0) {
        refs.add(ref);
        continue;
      }
      final bytes = await _readPage(
        ref.objectId,
        ref.ciphertextBytes,
        directory._source.readObject,
      );
      await directory._requireHead();
      check();
      final branch = openBranch(ref, bytes);
      final children = <ExperimentalPagedReference>[];
      var replaced = false;
      for (final child in branch.references) {
        if (_sodium.memcmp(child.objectId, selectedLeaf.objectId)) {
          children.addAll(changed!);
          replaced = true;
        } else
          children.add(child);
      }
      if (!replaced) throw const FormatException('Mutation parent lost leaf');
      branches(children);
    }
    void metadataPage(
      ExperimentalPagedObjectKind kind,
      Object? old,
      Object? value,
      ExperimentalSealedPagedPage Function(Uint8List) seal,
    ) {
      if (identical(old, value)) {
        refs.addAll(
          directory._root.references.where((ref) => ref.kind == kind),
        );
      } else if (value != null) {
        final page = seal(next());
        refs.add(page.reference);
        objects.add(
          ExperimentalPagedInstallObject._(
            page.reference.objectId,
            page.ciphertext,
          ),
        );
      }
    }

    metadataPage(
      ExperimentalPagedObjectKind.household,
      metadata.household,
      people,
      (id) => sealHousehold(id, people!),
    );
    metadataPage(
      ExperimentalPagedObjectKind.trips,
      metadata.trips,
      travel,
      (id) => sealTrips(id, travel!),
    );
    metadataPage(
      ExperimentalPagedObjectKind.recovery,
      metadata.recovery,
      registry,
      (id) => sealRecovery(id, registry!),
    );
    await directory._requireHead();
    check();
    final created = directory._root.createdAtUtc!;
    final candidate = _finishCandidate(
      count: count,
      refs: refs,
      created: updatedAtUtc.isBefore(created) ? created : updatedAtUtc,
      parent: directory.head,
      next: next,
      objects: objects,
    );
    if (append != null) {
      _appendReceipts[candidate] = _AppendMutationReceipt(
        append,
        selected!,
        index < 0 ? null : directory._pages[index],
        List.unmodifiable(changed!),
      );
    }
    return candidate;
  }
}
