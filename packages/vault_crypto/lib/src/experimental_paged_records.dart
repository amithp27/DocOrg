part of '../experimental_wallet_catalog.dart';

/// Candidate ciphertext, not a verified-snapshot or publication capability.
final class ExperimentalSealedPagedPage {
  ExperimentalSealedPagedPage._(this.reference, this._ciphertext);
  final ExperimentalPagedReference reference;
  final Uint8List _ciphertext;
  Uint8List get ciphertext => Uint8List.fromList(_ciphertext);
}

final class ExperimentalOpenedPagedRecords {
  ExperimentalOpenedPagedRecords._(this._keys, this._documents);
  final _RecordKeyOwner _keys;
  final List<ExperimentalCatalogDocument> _documents;
  List<ExperimentalCatalogDocument> get documents {
    _keys.checkActive();
    return _documents;
  }

  void close() => _keys.close();
}

/// File authentication for one leaf only. Never accepted as a commit proof.
final class ExperimentalVerifiedPagedRecords {
  ExperimentalVerifiedPagedRecords._(this._session, this._page);
  final ExperimentalPagedWalletSession _session;
  final ExperimentalOpenedPagedRecords _page;
}

final class ExperimentalPagedRecordCleanupRequired implements Exception {
  ExperimentalPagedRecordCleanupRequired._(this._session);
  final ExperimentalPagedWalletSession _session;
  void retryClose() => _session.close();
  @override
  String toString() => 'Paged record operation requires cleanup';
}

final class _RecordKeyOwner {
  _RecordKeyOwner(this.session);
  final ExperimentalPagedWalletSession session;
  final _keys = <SecureKey>[];
  bool _active = true, _closing = false;
  void checkActive() {
    session._checkActive();
    if (!_active) throw StateError('Record page closed');
  }

  void checkBudget() {
    checkActive();
    if (_keys.length >= 1024 || session._openKeyCount >= session._keyBudget) {
      throw const FormatException('Paged record key budget');
    }
  }

  SecureKey allocate(Uint8List secret) {
    checkBudget();
    final key = session._sodium.secureCopy(secret);
    // Register before any subsequent parsing or liveness check can throw.
    _keys.add(key);
    session._owners.add(this);
    session._openKeyCount++;
    checkActive();
    return key;
  }

  void close() {
    _active = false;
    if (_closing) throw StateError('Record cleanup already running');
    _closing = true;
    Object? failure;
    StackTrace? trace;
    final retained = <SecureKey>[];
    try {
      for (final key in _keys) {
        try {
          key.dispose();
          session._openKeyCount--;
        } catch (error, stack) {
          retained.add(key);
          failure ??= error;
          trace ??= stack;
        }
      }
      _keys
        ..clear()
        ..addAll(retained);
      if (_keys.isEmpty) session._owners.remove(this);
    } finally {
      _closing = false;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }
}

int _recordIdCompare(Uint8List left, Uint8List right) {
  for (var at = 0; at < 16; at++) {
    if (left[at] != right[at]) return left[at].compareTo(right[at]);
  }
  return 0;
}

void _validatePagedRecords(
  List<ExperimentalCatalogDocument> documents,
  Uint8List pageId,
) {
  if (documents.isEmpty || documents.length > 128)
    throw const FormatException('Record page count');
  final identities = <String>{_hex(pageId)};
  Uint8List? previous;
  for (final doc in documents) {
    if (!identities.add(_hex(doc._id)) ||
        (previous != null && _recordIdCompare(previous, doc._id) >= 0)) {
      throw const FormatException('Record page identities/order');
    }
    previous = doc._id;
  }
  for (final doc in documents) {
    for (final asset in doc.assets) {
      if (!identities.add(_hex(asset._id)))
        throw const FormatException('Record payload identity collision');
    }
  }
}

/// Generated-store paging candidate. Does not replace legacy storage or raise
/// its limits. Opened pages are not complete-snapshot verification capabilities.
final class ExperimentalPagedWalletSession {
  ExperimentalPagedWalletSession._(
    this._sodium,
    this._vault,
    this._cipher,
    this._keyBudget,
  );
  static const maxOpenKeys = 4096; // Explicit first-slice budget, not capacity.
  final SodiumSumo _sodium;
  final Uint8List _vault;
  final ExperimentalPagedManifestCipher _cipher;
  final int _keyBudget;
  final _owners = <_RecordKeyOwner>{};
  final _replayReleases = <void Function()>{};
  final _replaySnapshots = <void Function(), ExperimentalOpenedPagedSnapshot>{};
  bool _preparingReplay = false;
  int _openKeyCount = 0;
  bool _closed = false;

  static ExperimentalPagedWalletSession open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
    int keyBudget = maxOpenKeys,
  }) {
    if (keyBudget < 1 || keyBudget > maxOpenKeys)
      throw ArgumentError('Paged key budget bounds');
    final vault = _copyCatalogId(vaultId);
    return ExperimentalPagedWalletSession._(
      sodium,
      vault,
      ExperimentalPagedManifestCipher.open(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vault,
      ),
      keyBudget,
    );
  }

  void checkActive() => _checkActive();

  void _checkActive() {
    if (_closed) throw StateError('Paged wallet session closed');
  }

  void close() {
    _closed = true;
    Object? failure;
    StackTrace? trace;
    for (final release in _replayReleases.toList()) {
      try {
        release();
        _replayReleases.remove(release);
        _replaySnapshots.remove(release);
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    for (final owner in _owners.toList()) {
      try {
        owner.close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }
    try {
      _cipher.close();
    } catch (error, stack) {
      failure ??= error;
      trace ??= stack;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  ExperimentalSealedPagedPage sealRecords({
    required Uint8List objectId,
    required List<ExperimentalCatalogDocument> documents,
  }) {
    _checkActive();
    final id = _copyCatalogId(objectId);
    _validatePagedRecords(documents, id);
    final writer = _Writer();
    Uint8List? plain;
    try {
      writer.bytes([0x44, 0x53, 0x50, 0x52, 1]); // DSPR v1
      writer.u16(documents.length);
      for (final doc in documents) {
        _writeCatalogDocument(
          writer,
          doc,
          const _CatalogRecordLayout.pagedV1(),
        );
      }
      plain = writer.take();
      final sealed = _cipher.sealObject(
        objectId: id,
        kind: ExperimentalPagedObjectKind.records,
        plaintext: plain,
      );
      return ExperimentalSealedPagedPage._(
        ExperimentalPagedReference(
          kind: ExperimentalPagedObjectKind.records,
          objectId: id,
          ciphertextBytes: sealed.ciphertextBytes,
          digest: sealed.digest,
          recordCount: documents.length,
          firstRecordId: documents.first._id,
          lastRecordId: documents.last._id,
        ),
        sealed.ciphertext,
      );
    } finally {
      plain?.fillRange(0, plain.length, 0);
      writer.clear();
    }
  }

  Future<ExperimentalVerifiedPagedRecords> verifyRecords(
    ExperimentalOpenedPagedRecords page, {
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required ExperimentalPlaintextQuarantine Function() createQuarantine,
  }) async {
    _checkActive();
    if (!identical(page._keys.session, this))
      throw StateError('Foreign record page');
    page._keys.checkActive();
    for (final doc in page._documents) {
      for (final asset in doc.assets) {
        await _verifyCatalogAssetBytes(
          sodium: _sodium,
          vault: _vault,
          checkActive: page._keys.checkActive,
          doc: doc,
          asset: asset,
          readCiphertext: readCiphertext,
          quarantine: _VerificationSink(createQuarantine()),
          keepOnSuccess: false,
        );
      }
    }
    page._keys.checkActive();
    return ExperimentalVerifiedPagedRecords._(this, page);
  }

  void requireVerifiedRecords(
    ExperimentalVerifiedPagedRecords proof,
    ExperimentalOpenedPagedRecords page,
  ) {
    _checkActive();
    if (!identical(proof._session, this) || !identical(proof._page, page)) {
      throw StateError('Foreign verified record page');
    }
    page._keys.checkActive();
  }

  ExperimentalOpenedPagedRecords openRecords({
    required ExperimentalPagedReference reference,
    required Uint8List ciphertext,
  }) {
    _checkActive();
    if (reference.kind != ExperimentalPagedObjectKind.records)
      throw const FormatException('Expected record page');
    final owner = _RecordKeyOwner(this);
    _owners.add(owner);
    Uint8List? plain;
    try {
      plain = _cipher.openObject(reference: reference, ciphertext: ciphertext);
      final reader = _Reader(plain);
      final prefix = reader.bytes(5);
      if (!_sodium.memcmp(
        prefix,
        Uint8List.fromList([0x44, 0x53, 0x50, 0x52, 1]),
      )) {
        throw const FormatException('Record page version');
      }
      final count = reader.u16();
      if (count < 1 || count > 128 || count != reference.recordCount)
        throw const FormatException('Record page count');
      final documents = <ExperimentalCatalogDocument>[];
      for (var at = 0; at < count; at++) {
        documents.add(
          _readCatalogDocument(
            reader,
            const _CatalogRecordLayout.pagedV1(),
            checkAssetBudget: owner.checkBudget,
            allocateKey: owner.allocate,
          ),
        );
      }
      if (!reader.done) throw const FormatException('Trailing record fields');
      _validatePagedRecords(documents, reference.objectId);
      if (!_sodium.memcmp(documents.first._id, reference.firstRecordId) ||
          !_sodium.memcmp(documents.last._id, reference.lastRecordId)) {
        throw const FormatException('Record page range');
      }
      _checkActive();
      return ExperimentalOpenedPagedRecords._(
        owner,
        List.unmodifiable(documents),
      );
    } catch (error, stack) {
      try {
        owner.close();
      } catch (_) {
        try {
          close();
        } catch (_) {
          throw ExperimentalPagedRecordCleanupRequired._(this);
        }
      }
      if (error is ArgumentError)
        throw const FormatException('Invalid record fields');
      Error.throwWithStackTrace(error, stack);
    } finally {
      plain?.fillRange(0, plain.length, 0);
    }
  }

  /// Initial bulk packing; no object is installed/published by this method.
  /// Boundaries account for encoded bytes as well as the per-leaf record count.
  List<ExperimentalSealedPagedPage> packRecords({
    required List<ExperimentalCatalogDocument> documents,
    required Uint8List Function() nextPageId,
  }) {
    _checkActive();
    if (documents.length > ExperimentalPagedManifest.maxRecords) {
      throw const FormatException('Paged snapshot count limit');
    }
    final occupied = <String>{};
    Uint8List? previous;
    for (final doc in documents) {
      if (!occupied.add(_hex(doc._id)) ||
          (previous != null && _recordIdCompare(previous, doc._id) >= 0)) {
        throw const FormatException('Snapshot record ordering');
      }
      previous = doc._id;
    }
    for (final doc in documents) {
      for (final asset in doc.assets) {
        if (!occupied.add(_hex(asset._id)))
          throw const FormatException('Snapshot payload collision');
      }
    }
    final pages = <ExperimentalSealedPagedPage>[],
        pending = <ExperimentalCatalogDocument>[];
    var bytes = 7;
    void flush() {
      if (pending.isEmpty) return;
      _checkActive();
      final id = _copyCatalogId(nextPageId());
      _checkActive();
      if (!occupied.add(_hex(id)))
        throw const FormatException('Packed page identity collision');
      pages.add(sealRecords(objectId: id, documents: List.of(pending)));
      pending.clear();
      bytes = 7;
    }

    for (final doc in documents) {
      final writer = _Writer();
      Uint8List? encoded;
      try {
        _writeCatalogDocument(
          writer,
          doc,
          const _CatalogRecordLayout.pagedV1(),
        );
        encoded = writer.take();
        if (encoded.length + 7 >
            ExperimentalWalletCatalogSession.maxPlaintextBytes) {
          throw const FormatException('Single record cannot fit page');
        }
        if (pending.length == 128 ||
            bytes + encoded.length >
                ExperimentalWalletCatalogSession.maxPlaintextBytes)
          flush();
        pending.add(doc);
        bytes += encoded.length;
      } finally {
        encoded?.fillRange(0, encoded.length, 0);
        writer.clear();
      }
    }
    flush();
    return List.unmodifiable(pages);
  }

  ExperimentalSealedPagedPage _sealMetadata(
    Uint8List id,
    ExperimentalPagedObjectKind kind,
    Uint8List bytes,
  ) {
    try {
      final sealed = _cipher.sealObject(
        objectId: id,
        kind: kind,
        plaintext: bytes,
      );
      return ExperimentalSealedPagedPage._(
        ExperimentalPagedReference(
          kind: kind,
          objectId: id,
          ciphertextBytes: sealed.ciphertextBytes,
          digest: sealed.digest,
          recordCount: 0,
        ),
        sealed.ciphertext,
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  ExperimentalSealedPagedPage sealHousehold(
    Uint8List id,
    ExperimentalPrivateHousehold value,
  ) {
    _checkActive();
    return _sealMetadata(
      id,
      ExperimentalPagedObjectKind.household,
      value.encode(),
    );
  }

  ExperimentalSealedPagedPage sealTrips(
    Uint8List id,
    ExperimentalPrivateTrips value,
  ) {
    _checkActive();
    return _sealMetadata(id, ExperimentalPagedObjectKind.trips, value.encode());
  }

  ExperimentalSealedPagedPage sealRecovery(
    Uint8List id,
    ExperimentalRecoveryRegistry value,
  ) {
    _checkActive();
    if (!_sodium.memcmp(value.vaultId, _vault))
      throw ArgumentError('Foreign recovery metadata');
    return _sealMetadata(
      id,
      ExperimentalPagedObjectKind.recovery,
      value.encode(),
    );
  }

  T _openMetadata<T>(
    ExperimentalPagedReference ref,
    Uint8List bytes,
    ExperimentalPagedObjectKind kind,
    T Function(Uint8List) decode,
  ) {
    _checkActive();
    if (ref.kind != kind) throw const FormatException('Metadata kind');
    final plain = _cipher.openObject(reference: ref, ciphertext: bytes);
    try {
      return decode(plain);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  ExperimentalPrivateHousehold openHousehold(
    ExperimentalPagedReference ref,
    Uint8List bytes,
  ) => _openMetadata(
    ref,
    bytes,
    ExperimentalPagedObjectKind.household,
    ExperimentalPrivateHousehold.decode,
  );
  ExperimentalPrivateTrips openTrips(
    ExperimentalPagedReference ref,
    Uint8List bytes,
  ) => _openMetadata(
    ref,
    bytes,
    ExperimentalPagedObjectKind.trips,
    ExperimentalPrivateTrips.decode,
  );
  ExperimentalRecoveryRegistry openRecovery(
    ExperimentalPagedReference ref,
    Uint8List bytes,
  ) => _openMetadata(
    ref,
    bytes,
    ExperimentalPagedObjectKind.recovery,
    (plain) => ExperimentalRecoveryRegistry.decode(
      sodium: _sodium,
      encoded: plain,
      expectedVaultId: _vault,
    ),
  );

  ExperimentalSealedPagedManifest sealManifest(
    Uint8List id,
    ExperimentalPagedManifest manifest,
  ) {
    _checkActive();
    return _cipher.seal(objectId: id, manifest: manifest);
  }

  Uint8List sealHead(ExperimentalSealedPagedManifest root) {
    _checkActive();
    return _cipher.sealHead(root);
  }

  ExperimentalAuthenticatedPagedHead openHead(Uint8List bytes) {
    _checkActive();
    return _cipher.openHead(bytes);
  }

  ExperimentalPagedManifest openRoot(
    ExperimentalAuthenticatedPagedHead head,
    Uint8List bytes,
  ) {
    _checkActive();
    return _cipher.openRoot(head: head, ciphertext: bytes);
  }

  ExperimentalPagedManifest openBranch(
    ExperimentalPagedReference ref,
    Uint8List bytes,
  ) {
    _checkActive();
    if (ref.kind != ExperimentalPagedObjectKind.branch)
      throw const FormatException('Expected branch');
    return _cipher.openManifest(
      objectId: ref.objectId,
      isRoot: false,
      ciphertextBytes: ref.ciphertextBytes,
      digest: ref.digest,
      ciphertext: bytes,
    );
  }
}
