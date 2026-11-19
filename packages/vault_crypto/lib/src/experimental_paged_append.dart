part of '../experimental_wallet_catalog.dart';

bool _appendSame(Uint8List? a, Uint8List? b) {
  if (a == null || b == null) return a == null && b == null;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) if (a[i] != b[i]) return false;
  return true;
}

bool _appendRef(ExperimentalPagedReference a, ExperimentalPagedReference b) =>
    a.kind == b.kind &&
    a.ciphertextBytes == b.ciphertextBytes &&
    a.recordCount == b.recordCount &&
    _appendSame(a.objectId, b.objectId) &&
    _appendSame(a.digest, b.digest) &&
    _appendSame(a.firstRecordId, b.firstRecordId) &&
    _appendSame(a.lastRecordId, b.lastRecordId);

/// Ephemeral, unexported facts include domain-separated payload-key bindings,
/// never content keys. Signatures count toward maxFactBytes and are wiped when
/// replaced, abandoned or revoked. Only a fully authenticated seed or checked
/// publication may establish inherited-payload authority under the same lease.
final class _AppendDocument {
  _AppendDocument(
    this.signature,
    this.kind,
    this.people,
    this.created,
    this.assets,
  );
  factory _AppendDocument.from(
    SodiumSumo sodium,
    Uint8List vault,
    ExperimentalCatalogDocument doc,
  ) {
    final writer = _Writer(), bindings = Uint8List(doc.assets.length * 32);
    var bindingOffset = 0;
    try {
      writer.bytes(doc._id);
      writer.u64(doc.createdAtUtc.millisecondsSinceEpoch);
      writer.u8(doc.updatedAtUtc == null ? 0 : 1);
      if (doc.updatedAtUtc != null)
        writer.u64(doc.updatedAtUtc!.millisecondsSinceEpoch);
      writer.u8(_kinds.indexOf(doc.kind));
      writer.text(doc.name);
      writer.text(doc.customTypeName ?? '');
      final people = doc.personIds.toList()..sort();
      writer.u8(people.length);
      for (final person in people) writer.text(person);
      writer.u8(doc.assets.length);
      final assets = <ExperimentalPagedClosureObject>[];
      for (final asset in doc.assets) {
        writer.bytes(asset._id);
        writer.u32(asset.ciphertextBytes);
        writer.bytes(asset._digest);
        final metadata = asset.fileMetadata?.encode() ?? Uint8List(0);
        writer.u32(metadata.length);
        writer.bytes(metadata);
        final binding = _appendPayloadKeyBinding(sodium, vault, doc, asset);
        try {
          bindings.setRange(bindingOffset, bindingOffset + 32, binding);
          bindingOffset += 32;
        } finally {
          binding.fillRange(0, binding.length, 0);
        }
        assets.add(
          ExperimentalPagedClosureObject._(
            ExperimentalPagedClosureKind.payload,
            asset._id,
            asset.ciphertextBytes,
            asset._digest,
          ),
        );
      }
      final canonical = writer.take();
      try {
        final signature = Uint8List(canonical.length + bindings.length)
          ..setRange(0, canonical.length, canonical)
          ..setRange(
            canonical.length,
            canonical.length + bindings.length,
            bindings,
          );
        return _AppendDocument(
          signature,
          doc.kind,
          Set.unmodifiable(doc.personIds),
          doc.createdAtUtc,
          List.unmodifiable(assets),
        );
      } finally {
        canonical.fillRange(0, canonical.length, 0);
      }
    } finally {
      writer.clear();
      bindings.fillRange(0, bindings.length, 0);
    }
  }
  void clear() => signature.fillRange(0, signature.length, 0);
  final Uint8List signature;
  final ExperimentalDocumentKind kind;
  final Set<String> people;
  final DateTime created;
  final List<ExperimentalPagedClosureObject> assets;
}

// BLAKE2b-256 domain || vault16 || document16 || payload16 || contentKey32.
// Hash only inside the borrowed key's unlocked callback; wipe the owned input
// even when hashing/validation fails. The returned digest is not exportable proof.
Uint8List _appendPayloadKeyBinding(
  SodiumSumo sodium,
  Uint8List vault,
  ExperimentalCatalogDocument doc,
  ExperimentalCatalogAsset asset,
) {
  final domain = utf8.encode('DocSafe append payload key v1');
  final input = Uint8List(domain.length + 80);
  try {
    input.setRange(0, domain.length, domain);
    input.setRange(domain.length, domain.length + 16, vault);
    input.setRange(domain.length + 16, domain.length + 32, doc._id);
    input.setRange(domain.length + 32, domain.length + 48, asset._id);
    return asset._key.runUnlockedSync((secret) {
      if (secret.length != 32) throw const FormatException('Append key bounds');
      input.setRange(domain.length + 48, input.length, secret);
      return sodium.crypto.genericHash(message: input, outLen: 32);
    });
  } finally {
    input.fillRange(0, input.length, 0);
  }
}

final class _AppendSeed {
  _AppendSeed(
    this.root,
    List<ExperimentalPagedReference> pages,
    Map<String, _AppendDocument> documents,
    Map<String, List<String>> leaves,
  ) : pages = List.unmodifiable(pages),
      documents = Map.unmodifiable(documents),
      leaves = Map.unmodifiable({
        for (final e in leaves.entries)
          e.key: List<String>.unmodifiable(e.value),
      });
  final ExperimentalPagedManifest root;
  final List<ExperimentalPagedReference> pages;
  final Map<String, _AppendDocument> documents;
  final Map<String, List<String>> leaves;
}

final _appendReceipts = Expando<_AppendMutationReceipt>(
  'private append structure',
);
final _sessionAppendOwners = Expando<ExperimentalPagedAppendOwner>(
  'session append owner',
);

final class _AppendMutationReceipt {
  _AppendMutationReceipt(
    this.owner,
    Uint8List selected,
    this.oldLeaf,
    this.newLeaves,
  ) : selected = Uint8List.fromList(selected),
      head = Uint8List.fromList(owner._appendHead),
      epoch = owner._epoch;
  final ExperimentalPagedAppendOwner owner;
  final Uint8List selected, head;
  final int epoch;
  final ExperimentalPagedReference? oldLeaf;
  final List<ExperimentalPagedReference> newLeaves;
}

/// Set facade used only by the private mutation engine. All attempted page,
/// snapshot, document and payload allocations stay reserved even after failure.
final class _AppendOccupied extends SetBase<String> {
  _AppendOccupied(this.owner);
  final ExperimentalPagedAppendOwner owner;
  @override
  bool contains(Object? value) =>
      owner._roles.containsKey(value) || owner._attempted.contains(value);
  @override
  bool add(String value) {
    if (contains(value)) return false;
    owner._attempted.add(value);
    return true;
  }

  @override
  String? lookup(Object? value) => contains(value) ? value as String : null;
  @override
  Iterator<String> get iterator =>
      {...owner._roles.keys, ...owner._attempted}.iterator;
  @override
  int get length => {...owner._roles.keys, ...owner._attempted}.length;
  @override
  bool remove(Object? value) =>
      throw UnsupportedError('Append reservations are permanent');
  @override
  void clear() => throw UnsupportedError('Append reservations are permanent');
  @override
  Set<String> toSet() => {...owner._roles.keys, ...owner._attempted};
}

/// Distinct, private-constructed transaction delta. It is not a full media-health
/// traversal, backup proof, View proof or index receipt. One exact owner/epoch and
/// lease may publish it once. No publication method accepts caller-declared
/// inherited references.
final class ExperimentalVerifiedPagedAppend {
  ExperimentalVerifiedPagedAppend._(
    this._owner,
    this._receipt,
    this._appendHead,
    this._root,
    this._pages,
    this._documents,
    this._leaves,
    this._objects,
    this._roles,
    this.recordCount,
  );
  final ExperimentalPagedAppendOwner _owner;
  final _AppendMutationReceipt _receipt;
  final Uint8List _appendHead;
  final ExperimentalPagedManifest _root;
  final List<ExperimentalPagedReference> _pages;
  final Map<String, _AppendDocument> _documents;
  final Map<String, List<String>> _leaves;
  final Map<String, ExperimentalPagedClosureObject> _objects;
  final Map<String, String> _roles;
  final int recordCount;
  bool _used = false;
  Uint8List get head {
    _owner._check();
    return Uint8List.fromList(_appendHead);
  }
}

/// One-use import allocation, private-constructed by one exact append owner.
/// Reserved bytes/IDs grant no inherited-reference or publication authority.
final class ExperimentalPagedAppendImportTicket {
  ExperimentalPagedAppendImportTicket._(
    this._owner,
    this._epoch,
    this._head,
    this._document,
    this._payload,
    this._inserting,
  );
  final ExperimentalPagedAppendOwner _owner;
  final int _epoch;
  final Uint8List _head, _document, _payload;
  final bool _inserting;
  bool _used = false;
  Uint8List get documentId => Uint8List.fromList(_document);
  Uint8List get payloadId => Uint8List.fromList(_payload);
}

/// Externally owned by the enrolled session in a FUTURE adapter integration.
/// close revokes immediately and clears authority. Paged session stays borrowed;
/// closing it also makes every operation fail. Source must hold an uninterrupted
/// immutable lease; corruption of inherited bytes is not rescanned by append.
/// Full verification, View, backup and restore retain their existing semantics.
final class ExperimentalPagedAppendOwner {
  static const maxFactBytes = 64 * 1024 * 1024;
  ExperimentalPagedAppendOwner._(
    this._session,
    this._store,
    this._leaseStore,
    this._lease,
    ExperimentalVerifiedPagedTraversal proof,
    this._checkCurrent,
  ) : _appendHead = Uint8List.fromList(proof._head),
      _root = proof._appendSeed!.root,
      _pages = List.of(proof._appendSeed.pages),
      _metadata = proof._metadata,
      _documents = Map.of(proof._appendSeed.documents),
      _leafDocuments = Map.of(proof._appendSeed.leaves),
      _roles = Map.of(proof.identityRoles),
      _objects = {for (final object in proof.objects) _hex(object._id): object},
      _history = proof.historySnapshots {
    for (final entry in _documents.entries)
      for (final asset in entry.value.assets)
        _payloadOwners[_hex(asset._id)] = entry.key;
    for (final object in _objects.values) _bytes += object.ciphertextBytes;
    for (final doc in _documents.values) _factBytes += doc.signature.length;
    if (_bytes > 8 * 1024 * 1024 * 1024)
      throw const FormatException('Append retained byte budget');
  }
  final ExperimentalPagedWalletSession _session;
  final ExperimentalSyntheticCiphertextStore _store;
  final ExperimentalAppendLeaseStore _leaseStore;
  final ExperimentalAppendLease _lease;
  final void Function() _checkCurrent;
  Uint8List _appendHead;
  ExperimentalPagedManifest _root;
  List<ExperimentalPagedReference> _pages;
  final ExperimentalPagedReadMetadata _metadata;
  final Map<String, _AppendDocument> _documents;
  final Map<String, List<String>> _leafDocuments;
  final Map<String, String> _roles;
  final Map<String, ExperimentalPagedClosureObject> _objects;
  final _attempted = <String>{}, _payloadOwners = <String, String>{};
  final _pendingFacts = <_AppendDocument>{};
  int _pendingFactBytes = 0;
  int _epoch = 0, _history, _bytes = 0, _factBytes = 0;
  bool _closed = false, _busy = false;
  ExperimentalPagedAppendImportTicket? _spendingImport;
  Uint8List get head {
    _check();
    return Uint8List.fromList(_appendHead);
  }

  int get recordCount {
    _check();
    return _documents.length;
  }

  int get historySnapshots {
    _check();
    return _history;
  }

  int get retainedObjectCount {
    _check();
    return _objects.length;
  }

  int get retainedCiphertextBytes {
    _check();
    return _bytes;
  }

  ExperimentalPagedReadMetadata get metadata {
    _check();
    return _metadata;
  }

  bool get isClosed => _closed;
  void checkCurrent() => _check();

  /// Trusted import boundary: exact source/vault/head, plus native lease/head IO.
  Future<void> requireImportContext({
    required ExperimentalSyntheticCiphertextStore store,
    required Uint8List vaultId,
    required Uint8List head,
  }) async {
    _check();
    try {
      if (!identical(store, _store) ||
          !_appendSame(vaultId, _session._vault) ||
          !_appendSame(head, _appendHead))
        throw StateError('Foreign append import context');
      await _pin();
    } catch (_) {
      close();
      rethrow;
    }
  }

  /// Checked arithmetic only; caller-supplied counts never create a proof.
  /// Import passes its actual fresh payload/page delta before publication.
  bool hasImportCapacity({required int objects, required int ciphertextBytes}) {
    _check();
    if (objects < 0 || ciphertextBytes < 0)
      throw ArgumentError('Negative import delta');
    return objects <= 100000 - _objects.length &&
        ciphertextBytes <= 8 * 1024 * 1024 * 1024 - _bytes;
  }

  bool isIdentityAvailable(Uint8List id) {
    _check();
    final key = _hex(_copyCatalogId(id));
    return !_appendSame(id, _session._vault) &&
        !_appendSame(id, _spendingImport?._document) &&
        !_roles.containsKey(key) &&
        !_attempted.contains(key);
  }

  ExperimentalPagedAppendImportTicket reserveImport({
    Uint8List? replacementDocument,
    required Uint8List Function() nextId,
  }) {
    _check();
    if (_busy) throw StateError('Append operation in progress');
    Uint8List fresh() {
      for (var attempt = 0; attempt < 8; attempt++) {
        final id = Uint8List.fromList(nextId());
        if (id.length == 16 &&
            id.any((b) => b != 0) &&
            isIdentityAvailable(id)) {
          _attempted.add(_hex(id));
          return id;
        }
      }
      throw StateError('Cannot reserve append import identity');
    }

    try {
      final document = replacementDocument == null
          ? fresh()
          : _copyCatalogId(replacementDocument);
      if (replacementDocument != null &&
          !_documents.containsKey(_hex(document)))
        throw StateError('Unknown replacement document');
      return ExperimentalPagedAppendImportTicket._(
        this,
        _epoch,
        Uint8List.fromList(_appendHead),
        document,
        fresh(),
        replacementDocument == null,
      );
    } catch (_) {
      close();
      rethrow;
    }
  }

  /// Borrow a selected page only inside the callback; returned values MUST be
  /// key-free. Persistent session remains owned by the enrolled parent.
  Future<T> withDocument<T>(
    Uint8List documentId,
    Future<T> Function(ExperimentalCatalogDocument) read,
  ) async {
    final selected = _copyCatalogId(documentId);
    _check();
    if (_busy) throw StateError('Append operation in progress');
    _busy = true;
    ExperimentalPagedReadDirectory? directory;
    try {
      await _pin();
      directory = _directory();
      final result = await directory.withDocument(selected, read);
      directory.close();
      directory = null;
      await _pin();
      return result;
    } catch (_) {
      close();
      rethrow;
    } finally {
      try {
        directory?.close();
      } catch (_) {
        close();
        rethrow;
      } finally {
        _busy = false;
      }
    }
  }

  String? identityRole(Uint8List id) {
    _check();
    return _roles[_hex(_copyCatalogId(id))];
  }

  ExperimentalPagedClosureObject? retainedObject(Uint8List id) {
    _check();
    return _objects[_hex(_copyCatalogId(id))];
  }

  void _check() {
    if (_closed) throw StateError('Append owner revoked');
    try {
      _session._checkActive();
      _lease.checkCurrent();
      _checkCurrent();
      _session._checkActive();
      _lease.checkCurrent();
      if (!identical(_sessionAppendOwners[_session], this) ||
          !identical(_leaseStore.appendLease, _lease))
        throw StateError('Append owner/lease replaced');
    } catch (_) {
      close();
      rethrow;
    }
  }

  Future<void> _pin([Uint8List? head]) async {
    _check();
    final expected = Uint8List.fromList(head ?? _appendHead);
    // Trusted admission performs a fresh authoritative head read and exact
    // comparison. Keep every admission/readback boundary without repeating IO.
    await _leaseStore.requireAppendLease(_lease, expected);
    _check();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _epoch++;
    for (final fact in _documents.values) fact.clear();
    for (final fact in _pendingFacts) fact.clear();
    _pendingFacts.clear();
    _pendingFactBytes = 0;
    _documents.clear();
    _leafDocuments.clear();
    _roles.clear();
    _objects.clear();
    _spendingImport = null;
    _attempted.clear();
    _payloadOwners.clear();
    _pages = [];
    if (identical(_sessionAppendOwners[_session], this))
      _sessionAppendOwners[_session] = null;
  }

  ExperimentalPagedReadDirectory _directory() {
    final reserved = <String>{_hex(_session.openHead(_appendHead).snapshotId)};
    final objects = <ExperimentalPagedClosureObject>[];
    void add(ExperimentalPagedClosureObject object) {
      reserved.add(_hex(object._id));
      objects.add(object);
    }

    add(_objects[_hex(_session.openHead(_appendHead).objectId)]!);
    for (final ref in [..._root.references, ..._pages])
      add(_objects[_hex(ref.objectId)]!);
    return ExperimentalPagedReadDirectory._(
      _session,
      _store,
      Uint8List.fromList(_appendHead),
      Uint8List.fromList(_appendHead),
      _root,
      List.unmodifiable(_pages),
      Set.unmodifiable(reserved),
      List.unmodifiable(objects),
      _check,
    );
  }

  /// Single-document import/replace/name/owner/delete. Global metadata is fixed in
  /// this first slice; other writes require revocation and a new full seed.
  Future<ExperimentalPagedSnapshotCandidate> mutate({
    required Uint8List documentId,
    required ExperimentalCatalogDocument? Function(ExperimentalCatalogDocument?)
    change,
    required DateTime updatedAtUtc,
    required Uint8List Function() nextObjectId,
    bool allowInsert = false,
    ExperimentalPagedAppendImportTicket? importTicket,
  }) async {
    final selectedDocument = _copyCatalogId(documentId);
    _check();
    if (_busy) throw StateError('Append operation in progress');
    _busy = true;
    ExperimentalPagedReadDirectory? directory;
    try {
      if (importTicket != null) {
        if (!identical(importTicket._owner, this) ||
            importTicket._used ||
            importTicket._epoch != _epoch ||
            !_appendSame(importTicket._head, _appendHead) ||
            !_appendSame(importTicket._document, selectedDocument) ||
            importTicket._inserting != allowInsert)
          throw StateError('Foreign/consumed append import allocation');
        importTicket._used = true;
        _spendingImport = importTicket;
        // Sole one-shot exception for THIS ticket's reserved incoming document.
        // No await/interleaving before _busy admission; mutation reserves it again
        // before allocating pages, and finally retains it after every failure.
        if (importTicket._inserting) _attempted.remove(_hex(selectedDocument));
      }
      ExperimentalCatalogDocument? transform(
        ExperimentalCatalogDocument? current,
      ) {
        final next = change(current), ticket = importTicket;
        if (ticket != null &&
            (next == null ||
                next.assets
                        .where((a) => _appendSame(a._id, ticket._payload))
                        .length !=
                    1 ||
                (ticket._inserting && next.assets.length != 1)))
          throw StateError('Import must use exact reserved payload');
        return next;
      }

      await _pin();
      directory = _directory();
      final candidate = await _session._mutateDirectory(
        directory: directory,
        append: this,
        documentId: selectedDocument,
        change: transform,
        updatedAtUtc: updatedAtUtc,
        nextObjectId: nextObjectId,
        allowInsert: allowInsert,
      );
      directory.close();
      directory = null;
      await _pin();
      return candidate;
    } catch (_) {
      close();
      rethrow;
    } finally {
      try {
        directory?.close();
      } catch (_) {
        close();
        rethrow;
      } finally {
        if (importTicket != null && !_closed)
          _attempted.add(_hex(importTicket._document));
        _spendingImport = null;
        _busy = false;
      }
    }
  }

  void _receipt(_AppendMutationReceipt receipt) {
    _check();
    if (!identical(receipt.owner, this) ||
        receipt.epoch != _epoch ||
        !_appendSame(receipt.head, _appendHead))
      throw StateError('Foreign/stale append construction');
  }

  /// Authenticate candidate bytes, changed topology and all selected/new payloads.
  /// An unchanged sibling may inherit only exact key-bound facts and retained
  /// descriptor/ownership from this uninterrupted lease/epoch. This deliberately
  /// does not rescan newly corrupted sibling media; View/full health/backup do.
  Future<ExperimentalVerifiedPagedAppend> verify(
    ExperimentalPagedSnapshotCandidate candidate,
  ) async {
    _check();
    if (_busy) throw StateError('Append operation in progress');
    _busy = true;
    try {
      final receipt = _appendReceipts[candidate];
      if (receipt == null)
        throw StateError('Append requires private structural receipt');
      _receipt(receipt);
      await _pin();
      if (_history >= ExperimentalPagedManifest.maxHistorySnapshots)
        throw const FormatException('Append history budget');
      final changedObjects = <String, ExperimentalPagedClosureObject>{},
          changedRoles = <String, String>{};
      var addedBytes = 0, addedObjects = 0;
      void role(String id, String value) {
        final old = changedRoles[id] ?? _roles[id];
        if (old != null && old != value)
          throw const FormatException('Append historical identity collision');
        changedRoles[id] = value;
      }

      void add(ExperimentalPagedClosureObject object) {
        final id = _hex(object._id);
        role(id, 'object:${object.kind.wire}');
        final old = changedObjects[id] ?? _objects[id];
        if (old != null) {
          if (old.kind != object.kind ||
              old.ciphertextBytes != object.ciphertextBytes ||
              !_appendSame(old._digest, object._digest))
            throw const FormatException('Append historical object differs');
        } else {
          if (_objects.length + addedObjects >= 1000000 ||
              object.ciphertextBytes >
                  8 * 1024 * 1024 * 1024 - _bytes - addedBytes)
            throw const FormatException('Append retained object/byte budget');
          addedBytes += object.ciphertextBytes;
          addedObjects++;
        }
        changedObjects[id] = object;
      }

      void page(ExperimentalPagedReference ref) => add(
        ExperimentalPagedClosureObject._(
          ExperimentalPagedClosureKind.values.singleWhere(
            (k) => k.wire == ref.kind.wire,
          ),
          ref.objectId,
          ref.ciphertextBytes,
          ref.digest,
        ),
      );
      final authenticated = _session.openHead(candidate.head);
      final snapshotId = _hex(authenticated.snapshotId),
          rootId = _hex(authenticated.objectId);
      if (_roles.containsKey(snapshotId) ||
          _roles.containsKey(rootId) ||
          snapshotId == rootId)
        throw const FormatException('Append reuses historical root/snapshot');
      role(snapshotId, 'snapshot');
      add(
        ExperimentalPagedClosureObject._(
          ExperimentalPagedClosureKind.root,
          authenticated.objectId,
          authenticated.ciphertextBytes,
          authenticated.digest,
        ),
      );
      final rootBytes = await _session._readPage(
        authenticated.objectId,
        authenticated.ciphertextBytes,
        _store.readObject,
      );
      await _pin();
      _receipt(receipt);
      final root = _session.openRoot(authenticated, rootBytes);
      if (!_appendSame(root.parentHead, _appendHead) ||
          root.createdAtUtc!.isBefore(_root.createdAtUtc!))
        throw const FormatException('Append exact parent/time');
      final oldBranches = {
        for (final ref in _root.references.where(
          (r) => r.kind == ExperimentalPagedObjectKind.branch,
        ))
          _hex(ref.objectId): ref,
      };
      final oldLeaves = {for (final ref in _pages) _hex(ref.objectId): ref};
      final newLeaves = {
        for (final ref in receipt.newLeaves) _hex(ref.objectId): ref,
      };
      final seenLeaves = <String>{}, seenBranches = <String>{};
      final pages = <ExperimentalPagedReference>[];
      var replacedBranches = 0;
      for (final ref in root.references.where(
        (r) => r.kind == ExperimentalPagedObjectKind.branch,
      )) {
        final old = oldBranches[_hex(ref.objectId)];
        if (old != null) {
          if (!_appendRef(old, ref) || !seenBranches.add(_hex(ref.objectId)))
            throw const FormatException('Append inherited branch differs');
          for (final leaf in _pages.where(
            (leaf) =>
                _recordIdCompare(leaf.firstRecordId, old.firstRecordId) >= 0 &&
                _recordIdCompare(leaf.lastRecordId, old.lastRecordId) <= 0,
          )) {
            if (receipt.oldLeaf != null &&
                _appendSame(leaf.objectId, receipt.oldLeaf!.objectId))
              throw const FormatException('Append lost changed branch');
            seenLeaves.add(_hex(leaf.objectId));
            pages.add(leaf);
          }
          continue;
        }
        replacedBranches++;
        page(ref);
        final bytes = await _session._readPage(
          ref.objectId,
          ref.ciphertextBytes,
          _store.readObject,
        );
        await _pin();
        _receipt(receipt);
        final branch = _session.openBranch(ref, bytes);
        if (branch.recordCount != ref.recordCount ||
            !_appendSame(
              branch.references.first.firstRecordId,
              ref.firstRecordId,
            ) ||
            !_appendSame(branch.references.last.lastRecordId, ref.lastRecordId))
          throw const FormatException('Append branch bounds');
        for (final leaf in branch.references) {
          final id = _hex(leaf.objectId),
              inherited = oldLeaves[id],
              fresh = newLeaves[id];
          if (!seenLeaves.add(id) ||
              (inherited == null && fresh == null) ||
              (inherited != null &&
                  (!_appendRef(inherited, leaf) ||
                      (receipt.oldLeaf != null &&
                          _appendSame(
                            leaf.objectId,
                            receipt.oldLeaf!.objectId,
                          )))) ||
              (fresh != null && !_appendRef(fresh, leaf)))
            throw const FormatException('Append leaf substitution');
          pages.add(leaf);
        }
      }
      final oldLeafId = receipt.oldLeaf == null
          ? null
          : _hex(receipt.oldLeaf!.objectId);
      for (final leaf in _pages)
        if (_hex(leaf.objectId) != oldLeafId &&
            !seenLeaves.contains(_hex(leaf.objectId)))
          throw const FormatException('Append omitted inherited leaf');
      if (!seenLeaves.containsAll(newLeaves.keys) || replacedBranches > 2)
        throw const FormatException('Append changed topology budget');
      // Metadata is deliberately immutable in this first single-document slice.
      final oldMetadata = _root.references
              .where((r) => r.kind.wire >= 4)
              .toList(),
          metadata = root.references.where((r) => r.kind.wire >= 4).toList();
      if (oldMetadata.length != metadata.length)
        throw const FormatException('Append metadata changed');
      for (var i = 0; i < metadata.length; i++)
        if (!_appendRef(oldMetadata[i], metadata[i]))
          throw const FormatException('Append metadata substitution');
      final docs = <String, _AppendDocument>{},
          leaves = <String, List<String>>{},
          usedPayloads = <String>{};
      final selected = _hex(receipt.selected),
          oldIds = oldLeafId == null ? <String>[] : _leafDocuments[oldLeafId]!;
      final people = _metadata.household?.personIds ?? {'self'};
      for (final ref in receipt.newLeaves) {
        page(ref);
        final bytes = await _session._readPage(
          ref.objectId,
          ref.ciphertextBytes,
          _store.readObject,
        );
        await _pin();
        _receipt(receipt);
        final opened = _session.openRecords(reference: ref, ciphertext: bytes);
        try {
          final ids = <String>[];
          for (final doc in opened.documents) {
            _check();
            final id = _hex(doc._id),
                fact = _AppendDocument.from(
                  _session._sodium,
                  _session._vault,
                  doc,
                ),
                old = _documents[id];
            _pendingFacts.add(fact); // Before any validation/await can fail.
            _pendingFactBytes += fact.signature.length;
            if (_factBytes + _pendingFactBytes > maxFactBytes)
              throw const FormatException('Append retained fact budget');
            final inherited =
                id != selected &&
                oldIds.contains(id) &&
                old != null &&
                _appendSame(old.signature, fact.signature);
            if (docs.containsKey(id) ||
                (id != selected &&
                    (!oldIds.contains(id) ||
                        old == null ||
                        !_appendSame(old.signature, fact.signature))) ||
                (id == selected && old == null && _roles.containsKey(id)) ||
                (old != null && old.created != fact.created))
              throw const FormatException(
                'Append changed unrelated/retired document',
              );
            if (!people.containsAll(fact.people))
              throw const FormatException('Append dangling owner');
            _metadata.household?.requireReferences([fact.people]);
            role(id, 'document');
            docs[id] = fact;
            ids.add(id);
            for (final asset in doc.assets) {
              final payload = _hex(asset._id), owner = _payloadOwners[payload];
              if (!usedPayloads.add(payload) ||
                  (owner != null && owner != id) ||
                  _metadata._identities.contains(payload) ||
                  _metadata._identities.contains(id))
                throw const FormatException('Append global identity collision');
              add(
                ExperimentalPagedClosureObject._(
                  ExperimentalPagedClosureKind.payload,
                  asset._id,
                  asset.ciphertextBytes,
                  asset._digest,
                ),
              );
              final retained = _objects[payload];
              if (inherited) {
                if (owner != id ||
                    retained == null ||
                    retained.kind != ExperimentalPagedClosureKind.payload ||
                    !_appendSame(retained._id, asset._id) ||
                    retained.ciphertextBytes != asset.ciphertextBytes ||
                    !_appendSame(retained._digest, asset._digest))
                  throw const FormatException(
                    'Append inherited payload differs',
                  );
              } else {
                await _verifyCatalogAssetBytes(
                  sodium: _session._sodium,
                  vault: _session._vault,
                  checkActive: opened._keys.checkActive,
                  extraCheck: _check,
                  doc: doc,
                  asset: asset,
                  readCiphertext: _store.readObject,
                  quarantine: _VerificationSink(_RetainedDiscard()),
                  keepOnSuccess: false,
                );
              }
              await _pin();
              _receipt(receipt);
              opened._keys.checkActive();
            }
          }
          leaves[_hex(ref.objectId)] = ids;
        } finally {
          try {
            opened.close();
          } catch (_) {
            throw ExperimentalPagedRecordCleanupRequired._(_session);
          }
        }
        _check();
      }
      for (final id in oldIds)
        if (id != selected && !docs.containsKey(id))
          throw const FormatException('Append dropped unrelated document');
      if (!_documents.containsKey(selected) && !docs.containsKey(selected))
        throw const FormatException('Append empty insert');
      final count = _documents.length - (oldIds.length) + docs.length;
      var factBytes = _factBytes;
      for (final id in oldIds) factBytes -= _documents[id]!.signature.length;
      for (final doc in docs.values) factBytes += doc.signature.length;
      if (factBytes > maxFactBytes)
        throw const FormatException('Append key-free fact budget');
      if (root.recordCount != count ||
          count < 0 ||
          count > ExperimentalPagedManifest.maxRecords)
        throw const FormatException('Append global count');
      // Validate global FKs with a read-only transaction overlay, without copying
      // the entire current-document map on every operation.
      final kinds = _AppendKinds(_documents, docs, oldIds.toSet());
      _metadata.household?.profile.preferences?.requireDocuments(kinds);
      _metadata.trips?.requireReferences(
        people: people,
        documents: _AppendDocumentIds(kinds),
      );
      await _pin();
      _receipt(receipt);
      return ExperimentalVerifiedPagedAppend._(
        this,
        receipt,
        Uint8List.fromList(candidate._head),
        root,
        List.unmodifiable(pages),
        docs,
        leaves,
        changedObjects,
        changedRoles,
        count,
      );
    } catch (_) {
      close();
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// CAS is attempted once. Any stale lease, failure, uncertain result or failed
  /// readback revokes this owner; reopen/full verification is the recovery path.
  Future<void> publish(ExperimentalVerifiedPagedAppend proof) async {
    _check();
    if (_busy) throw StateError('Append operation in progress');
    _busy = true;
    var attempted = false;
    try {
      if (!identical(proof._owner, this) || proof._used)
        throw StateError('Foreign/consumed append proof');
      _receipt(proof._receipt);
      await _pin();
      proof._used = true;
      final expected = Uint8List.fromList(_appendHead),
          next = Uint8List.fromList(proof._appendHead);
      attempted = true;
      await _store.commitHead(expected, next);
      await _pin(next);
      _receipt(proof._receipt);
      final oldLeaf = proof._receipt.oldLeaf,
          oldLeafId = oldLeaf == null ? null : _hex(oldLeaf.objectId);
      if (oldLeafId != null) {
        for (final id in _leafDocuments.remove(oldLeafId)!) {
          final old = _documents.remove(id)!;
          _factBytes -= old.signature.length;
          old.clear();
          for (final asset in old.assets)
            _payloadOwners.remove(_hex(asset._id));
        }
      }
      for (final doc in proof._documents.values) {
        _factBytes += doc.signature.length;
        if (_pendingFacts.remove(doc))
          _pendingFactBytes -= doc.signature.length;
      }
      _documents.addAll(proof._documents);
      _leafDocuments.addAll(proof._leaves);
      for (final entry in proof._documents.entries)
        for (final asset in entry.value.assets)
          _payloadOwners[_hex(asset._id)] = entry.key;
      _roles.addAll(proof._roles);
      for (final entry in proof._objects.entries)
        if (!_objects.containsKey(entry.key)) {
          _objects[entry.key] = entry.value;
          _bytes += entry.value.ciphertextBytes;
        }
      _appendHead = next;
      _root = proof._root;
      _pages = proof._pages;
      _history++;
      _epoch++;
      // Every other verified delta is stale at the new epoch. Its private proof
      // may remain reachable, so wipe its fingerprints now rather than await GC.
      for (final fact in _pendingFacts) fact.clear();
      _pendingFacts.clear();
      _pendingFactBytes = 0;
    } catch (error) {
      close();
      if (attempted) throw ExperimentalCommitOutcomeUnknown(error);
      rethrow;
    } finally {
      _busy = false;
    }
  }
}

final class _AppendDocumentIds extends SetBase<String> {
  _AppendDocumentIds(this.kinds);
  final Map<String, ExperimentalDocumentKind> kinds;
  @override
  bool contains(Object? value) => kinds[value] != null;
  @override
  Iterator<String> get iterator => kinds.keys.iterator;
  @override
  int get length => kinds.length;
  @override
  String? lookup(Object? value) => contains(value) ? value as String : null;
  @override
  bool add(String value) => throw UnsupportedError('Read-only append IDs');
  @override
  bool remove(Object? value) => throw UnsupportedError('Read-only append IDs');
  @override
  void clear() => throw UnsupportedError('Read-only append IDs');
  @override
  Set<String> toSet() => kinds.keys.toSet();
}

final class _AppendKinds extends MapBase<String, ExperimentalDocumentKind> {
  _AppendKinds(this.base, this.delta, this.removed);
  final Map<String, _AppendDocument> base, delta;
  final Set<String> removed;
  @override
  ExperimentalDocumentKind? operator [](Object? key) =>
      delta[key]?.kind ?? (removed.contains(key) ? null : base[key]?.kind);
  @override
  Iterable<String> get keys sync* {
    for (final key in base.keys)
      if (!removed.contains(key) && !delta.containsKey(key)) yield key;
    yield* delta.keys;
  }

  @override
  void operator []=(String key, ExperimentalDocumentKind value) =>
      throw UnsupportedError('Read-only append overlay');
  @override
  void clear() => throw UnsupportedError('Read-only append overlay');
  @override
  ExperimentalDocumentKind? remove(Object? key) =>
      throw UnsupportedError('Read-only append overlay');
}

extension ExperimentalPagedAppendOperations on ExperimentalPagedWalletSession {
  /// Seed only from a successful complete traversal of the exact published head,
  /// while an adapter attests an uninterrupted immutable namespace lease. A
  /// traversal produced before lease acquisition must NOT seed a later lease;
  /// use seedAppend to run verification inside the exact lease boundary.
  Future<ExperimentalPagedAppendOwner> seedAppend({
    required ExperimentalSyntheticCiphertextStore store,
    required Uint8List head,
    required void Function() checkCurrent,
    SecureKey? legacyRootKey,
    void Function(void Function()? revoke)? registerKeyRevocation,
  }) async {
    _checkActive();
    if (store is! ExperimentalAppendLeaseStore)
      throw StateError('Store has no continuous append lease');
    _sessionAppendOwners[this]?.close();
    final leaseStore = store as ExperimentalAppendLeaseStore,
        lease = leaseStore.appendLease,
        frozen = Uint8List.fromList(head);
    void check() {
      _checkActive();
      lease.checkCurrent();
      checkCurrent();
      _checkActive();
      lease.checkCurrent();
      if (!identical(leaseStore.appendLease, lease))
        throw StateError('Append lease replaced');
    }

    check();
    await leaseStore.requireAppendLease(lease, frozen);
    check();
    final proof = await verifyTraversal(
      head: frozen,
      publishedHead: frozen,
      source: store,
      checkCurrent: check,
      legacyRootKey: legacyRootKey,
      registerKeyRevocation: registerKeyRevocation,
      captureAppendFacts: true,
    );
    try {
      check();
      await leaseStore.requireAppendLease(lease, frozen);
      check();
      final owner = ExperimentalPagedAppendOwner._(
        this,
        store,
        leaseStore,
        lease,
        proof,
        checkCurrent,
      );
      _sessionAppendOwners[this] = owner;
      owner._check();
      return owner;
    } catch (_) {
      for (final fact in proof._appendSeed!.documents.values) fact.clear();
      rethrow;
    }
  }
}
