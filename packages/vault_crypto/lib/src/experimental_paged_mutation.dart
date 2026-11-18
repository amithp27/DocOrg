part of '../experimental_wallet_catalog.dart';

extension ExperimentalPagedMutationOperations
    on ExperimentalPagedWalletSession {
  /// Candidate only: caller retains borrowed keys and must install, re-open,
  /// verify the complete retained closure, then publish with expected-head CAS.
  /// Unchanged record leaves/branches/metadata are shared byte-for-byte.
  ExperimentalPagedSnapshotCandidate mutateSnapshot({
    required ExperimentalOpenedPagedSnapshot snapshot,
    required List<ExperimentalCatalogDocument> documents,
    required DateTime updatedAtUtc,
    required Uint8List Function() nextObjectId,
    ExperimentalPrivateHousehold? household,
    bool replaceHousehold = false,
    ExperimentalPrivateTrips? trips,
    bool replaceTrips = false,
    ExperimentalRecoveryRegistry? recovery,
    bool replaceRecovery = false,
  }) {
    _requireSnapshot(snapshot);
    if (!updatedAtUtc.isUtc ||
        documents.length > ExperimentalPagedManifest.maxRecords)
      throw ArgumentError('Paged mutation bounds');
    final docs = List<ExperimentalCatalogDocument>.of(documents)
      ..sort((a, b) => _recordIdCompare(a._id, b._id));
    final people = (replaceHousehold || household != null)
        ? household
        : snapshot._household;
    final travel = (replaceTrips || trips != null) ? trips : snapshot._trips;
    final registry = (replaceRecovery || recovery != null)
        ? recovery
        : snapshot._recovery;
    _validateMetadata(docs, people, travel, registry);
    final ids = <String>{};
    for (final doc in docs) {
      if (!ids.add(_hex(doc._id)))
        throw const FormatException('Duplicate mutation document');
    }
    for (final doc in docs) {
      for (final asset in doc.assets) {
        if (!ids.add(_hex(asset._id)))
          throw const FormatException('Mutation payload collision');
      }
    }
    for (final entry
        in registry?.entries ?? const <ExperimentalRecoveryRegistration>[]) {
      if (!ids.add(_hex(entry.envelopeId)))
        throw const FormatException('Mutation recovery collision');
    }
    final occupied = {
      ...ids,
      _hex(snapshot._head.snapshotId),
      for (final object in snapshot._objects) _hex(object._id),
      for (final doc in snapshot.documents) _hex(doc._id),
    };
    Uint8List next() => _newPagedId(occupied, nextObjectId);
    final objects = <ExperimentalPagedInstallObject>[],
        refs = <ExperimentalPagedReference>[];
    final replacements = <String, List<ExperimentalPagedReference>>{};
    List<ExperimentalPagedReference> pack(
      List<ExperimentalCatalogDocument> values,
    ) {
      if (values.isEmpty) return [];
      final pages = packRecords(documents: values, nextPageId: next);
      for (final page in pages)
        objects.add(
          ExperimentalPagedInstallObject._(
            page.reference.objectId,
            page.ciphertext,
          ),
        );
      return pages.map((p) => p.reference).toList();
    }

    var cursor = 0;
    for (var at = 0; at < snapshot._leaves.length; at++) {
      final leaf = snapshot._leaves[at], begin = cursor;
      while (cursor < docs.length &&
          (at == snapshot._leaves.length - 1 ||
              _recordIdCompare(docs[cursor]._id, leaf.reference.lastRecordId) <=
                  0))
        cursor++;
      final values = docs.sublist(begin, cursor), old = leaf.opened.documents;
      final unchanged =
          values.length == old.length &&
          List.generate(
            values.length,
            (i) => identical(values[i], old[i]),
          ).every((v) => v);
      replacements[_hex(leaf.reference.objectId)] = unchanged
          ? [leaf.reference]
          : pack(values);
    }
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

    if (snapshot._leaves.isEmpty) {
      branches(pack(docs));
    } else {
      if (cursor != docs.length)
        throw StateError('Unassigned mutation records');
      for (final branch in snapshot._branches) {
        final children = [
          for (final child in branch.manifest.references)
            ...replacements[_hex(child.objectId)]!,
        ];
        final old = branch.manifest.references;
        final unchanged =
            children.length == old.length &&
            List.generate(
              children.length,
              (i) => identical(children[i], old[i]),
            ).every((v) => v);
        if (unchanged)
          refs.add(branch.reference);
        else
          branches(children);
      }
    }
    void metadata(
      ExperimentalPagedObjectKind kind,
      Object? old,
      Object? value,
      ExperimentalSealedPagedPage Function(Uint8List) seal,
    ) {
      final previous = snapshot._root.references
          .where((r) => r.kind == kind)
          .toList();
      if (identical(old, value)) {
        refs.addAll(previous);
        return;
      }
      if (value != null) {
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

    metadata(
      ExperimentalPagedObjectKind.household,
      snapshot._household,
      people,
      (id) => sealHousehold(id, people!),
    );
    metadata(
      ExperimentalPagedObjectKind.trips,
      snapshot._trips,
      travel,
      (id) => sealTrips(id, travel!),
    );
    metadata(
      ExperimentalPagedObjectKind.recovery,
      snapshot._recovery,
      registry,
      (id) => sealRecovery(id, registry!),
    );
    final stamp = updatedAtUtc.isBefore(snapshot.createdAtUtc)
        ? snapshot.createdAtUtc
        : updatedAtUtc;
    return _finishCandidate(
      count: docs.length,
      refs: refs,
      created: stamp,
      parent: snapshot.head,
      next: next,
      objects: objects,
    );
  }
}
