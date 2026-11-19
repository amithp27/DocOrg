part of '../experimental_wallet_catalog.dart';

/// Full original/history authentication with at most one record page's keys.
/// Separate from selected View/metadata receipts. Publication requires exact
/// source/anchor/parent admission; immutable-lease durability is the adapter's job.
final class ExperimentalVerifiedPagedTraversal {
  ExperimentalVerifiedPagedTraversal._(
    this._session,
    this._source,
    this._head,
    this._publishedHead,
    this._parent,
    this.historySnapshots,
    this.recordCount,
    this._metadata,
    List<ExperimentalPagedClosureObject> objects,
    Map<String, String> roles,
    this._appendSeed,
  ) : objects = List.unmodifiable(objects),
      identityRoles = Map.unmodifiable(roles);
  final _AppendSeed? _appendSeed;
  final ExperimentalPagedWalletSession _session;
  final ExperimentalCiphertextSource _source;
  final Uint8List _head;
  final Uint8List? _publishedHead, _parent;
  final int historySnapshots, recordCount;
  final ExperimentalPagedReadMetadata _metadata;
  ExperimentalPagedReadMetadata get metadata {
    _session._checkActive();
    return _metadata;
  }

  final List<ExperimentalPagedClosureObject> objects;

  /// Includes retired document/snapshot identities, not just stored object IDs.
  final Map<String, String> identityRoles;
  Uint8List? get parentHead {
    _session._checkActive();
    return _parent == null ? null : Uint8List.fromList(_parent);
  }

  Uint8List get head {
    _session._checkActive();
    return Uint8List.fromList(_head);
  }
}

extension ExperimentalPagedTraversalOperations
    on ExperimentalPagedWalletSession {
  void requireTraversal(
    ExperimentalVerifiedPagedTraversal proof, {
    required ExperimentalCiphertextSource source,
    required Uint8List head,
    required Uint8List? publishedHead,
  }) {
    final expected = Uint8List.fromList(head),
        anchor = publishedHead == null
            ? null
            : Uint8List.fromList(publishedHead);
    _checkActive();
    if (!identical(proof._session, this) ||
        !identical(proof._source, source) ||
        expected.length != proof._head.length ||
        !_sodium.memcmp(expected, proof._head) ||
        (anchor == null) != (proof._publishedHead == null) ||
        (anchor != null &&
            (anchor.length != proof._publishedHead!.length ||
                !_sodium.memcmp(anchor, proof._publishedHead)))) {
      throw StateError('Foreign traversal proof');
    }
  }

  /// [publishedHead] is the exact head (or empty destination) pinned throughout
  /// traversal, while [head] can be a candidate or one of its retained ancestors.
  Future<ExperimentalVerifiedPagedTraversal> verifyTraversal({
    required Uint8List head,
    required Uint8List? publishedHead,
    required ExperimentalCiphertextSource source,
    required void Function() checkCurrent,
    int historyLimit = ExperimentalPagedManifest.maxHistorySnapshots,
    int objectLimit = 1000000,
    bool deduplicatePayloads = true,
    // Invocation-local full-leaf verification reuse. Zero disables; payload
    // deduplication=false also disables leaf reuse for the full-read oracle.
    int leafMemoByteLimit = 8 * 1024 * 1024,
    int leafMemoPageLimit = 256,
    // Key-free bounded seed facts only; does not grant append authority.
    bool captureAppendFacts = false,
    SecureKey? legacyRootKey,
    // Registers only the extra borrowed-root legacy-anchor key owner. The paged
    // session remains caller-owned; checkCurrent runs at each payload boundary.
    void Function(void Function()? revoke)? registerKeyRevocation,
    void Function(Future<void> Function() close, bool retain)?
    registerVerificationCleanup,
  }) async {
    final frozen = Uint8List.fromList(head),
        anchor = publishedHead == null
            ? null
            : Uint8List.fromList(publishedHead);
    if (historyLimit < 1 ||
        historyLimit > ExperimentalPagedManifest.maxHistorySnapshots ||
        objectLimit < 1 ||
        objectLimit > 1000000 ||
        leafMemoByteLimit < 0 ||
        leafMemoByteLimit > 64 * 1024 * 1024 ||
        leafMemoPageLimit < 0 ||
        leafMemoPageLimit > 1024 ||
        frozen.length != 129 ||
        (anchor != null && anchor.length != 129))
      throw ArgumentError('Traversal bounds');
    void check() {
      _checkActive();
      checkCurrent();
      _checkActive();
    }

    bool same(Uint8List? a, Uint8List? b) => a == null
        ? b == null
        : b != null && a.length == b.length && _sodium.memcmp(a, b);
    Future<void> pin() async {
      check();
      final current = await source.readHead();
      check();
      if (!same(current, anchor))
        throw StateError('Traversal source head changed');
    }

    final objects = <String, ExperimentalPagedClosureObject>{},
        roles = <String, String>{},
        snapshots = <String>{},
        roots = <String>{};
    void role(String id, String value) {
      final old = roles[id];
      if (old != null && old != value)
        throw const FormatException('Traversal identity role collision');
      roles[id] = value;
    }

    void add(ExperimentalPagedClosureObject object) {
      final id = _hex(object._id);
      role(id, 'object:${object.kind.wire}');
      final old = objects[id];
      if (old != null) {
        if (old.kind != object.kind ||
            old.ciphertextBytes != object.ciphertextBytes ||
            !same(old._digest, object._digest))
          throw const FormatException('Traversal retained object differs');
      } else {
        if (objects.length >= objectLimit)
          throw const FormatException('Traversal object budget');
        objects[id] = object;
      }
    }

    _AppendSeed? appendSeed;
    final capturedAppendFacts = <_AppendDocument>[];
    var appendFactsTransferred = false;
    var appendFactBytes = 0;
    Map<String, ExperimentalRecoveryRegistration>? childRecovery;
    void recovery(List<ExperimentalRecoveryRegistration> entries) {
      final child = childRecovery;
      if (child != null)
        for (final entry in entries) {
          final newer = child[_hex(entry.envelopeId)];
          if (newer == null ||
              newer.createdAtUtc != entry.createdAtUtc ||
              !same(newer.recoveryEnvelope, entry.recoveryEnvelope) ||
              !same(newer.passwordBackupHeader, entry.passwordBackupHeader) ||
              !same(newer.digest, entry.digest))
            throw const FormatException('Traversal recovery history differs');
        }
      childRecovery = {
        for (final entry in entries) _hex(entry.envelopeId): entry,
      };
    }

    final leafMemo = _TraversalLeafMemo(
      deduplicatePayloads ? leafMemoByteLimit : 0,
      deduplicatePayloads ? leafMemoPageLimit : 0,
    );
    final verifiedPayloads = <String, Uint8List>{};
    Uint8List binding(
      ExperimentalCatalogDocument doc,
      ExperimentalCatalogAsset asset,
    ) {
      final input = Uint8List(88);
      try {
        input.setRange(0, 8, const [
          68,
          83,
          80,
          86,
          70,
          89,
          48,
          49,
        ]); // DSPVFY01
        input.setRange(8, 24, _vault);
        input.setRange(24, 40, doc._id);
        input.setRange(40, 56, asset._id);
        asset._key.runUnlockedSync((secret) {
          if (secret.length != 32)
            throw const FormatException('Payload binding key bounds');
          input.setRange(56, 88, secret);
        });
        return _sodium.crypto.genericHash(message: input, outLen: 32);
      } finally {
        input.fillRange(0, input.length, 0);
      }
    }

    try {
      await pin();
      var current = frozen, count = 0, recordCount = 0;
      Uint8List? parent;
      late final ExperimentalPagedReadMetadata latestMetadata;
      while (true) {
        check();
        if (++count > historyLimit)
          throw const FormatException('Traversal history budget');
        final directory = await _openReadDirectory(
          head: current,
          publishedHead: anchor,
          source: source,
          checkCurrent: check,
        );
        try {
          final authenticated = openHead(current);
          if (!roots.add(_hex(authenticated.objectId)) ||
              !snapshots.add(_hex(authenticated.snapshotId)))
            throw const FormatException('Traversal cyclic history');
          role(_hex(authenticated.snapshotId), 'snapshot');
          final metadata = await directory.readMetadata();
          check();
          final people = metadata.household?.personIds ?? {'self'},
              used = {...metadata.reservedIdentities},
              kinds = <String, ExperimentalDocumentKind>{};
          for (final object in directory._objects) add(object);
          final registrations =
              metadata.recovery?.entries ??
              <ExperimentalRecoveryRegistration>[];
          recovery(registrations);
          for (final entry in registrations)
            add(
              ExperimentalPagedClosureObject._(
                ExperimentalPagedClosureKind.envelope,
                entry.envelopeId,
                entry.recoveryEnvelope.length,
                entry.digest,
              ),
            );
          final latestFacts = <String, _AppendDocument>{};
          final latestLeaves = <String, List<String>>{};
          var records = 0;
          Uint8List? previous;
          void replay(_TraversalLeafDocument doc) {
            check();
            final id = doc.identity;
            if (directory._reserved.contains(id) ||
                !used.add(id) ||
                (previous != null && _recordIdCompare(previous!, doc.id) >= 0))
              throw const FormatException('Traversal document identity/order');
            previous = Uint8List.fromList(doc.id);
            role(id, 'document');
            kinds[id] = doc.kind;
            if (doc.people.isEmpty || !people.containsAll(doc.people))
              throw const FormatException('Traversal dangling owner');
            metadata.household?.requireReferences([doc.people]);
            for (final asset in doc.assets) {
              final payload = _hex(asset._id);
              if (directory._reserved.contains(payload) || !used.add(payload))
                throw const FormatException('Traversal payload collision');
              add(asset);
            }
            records++;
          }

          for (var page = 0; page < directory.pageCount; page++) {
            check();
            final reference = directory._pages[page];
            final cached = count == 1 && captureAppendFacts
                ? null
                : leafMemo.find(reference);
            if (cached != null) {
              for (final doc in cached.documents) replay(doc);
              check();
              continue;
            }
            final summary = await directory.withRecordPage(page, (
              opened,
            ) async {
              final documents = <_TraversalLeafDocument>[];
              for (final doc in opened.documents) {
                final id = _hex(doc._id);
                if (count == 1 && captureAppendFacts) {
                  final fact = _AppendDocument.from(_sodium, _vault, doc);
                  capturedAppendFacts.add(fact);
                  appendFactBytes += fact.signature.length;
                  if (appendFactBytes >
                      ExperimentalPagedAppendOwner.maxFactBytes)
                    throw const FormatException('Append key-free fact budget');
                  latestFacts[id] = fact;
                  (latestLeaves[_hex(directory._pages[page].objectId)] ??= [])
                      .add(id);
                }
                final facts = _TraversalLeafDocument(doc);
                replay(facts);
                documents.add(facts);
              }
              for (final doc in opened.documents) {
                for (final asset in doc.assets) {
                  check();
                  opened._keys.checkActive();
                  Uint8List? fingerprint;
                  try {
                    if (deduplicatePayloads) {
                      fingerprint = binding(doc, asset);
                      check();
                      opened._keys.checkActive();
                      final previous = verifiedPayloads[_hex(asset._id)];
                      if (previous != null) {
                        // Object kind/length/digest were checked by add() above.
                        if (!_sodium.memcmp(previous, fingerprint))
                          throw const FormatException(
                            'Retained payload crypto context changed',
                          );
                        check();
                        opened._keys.checkActive();
                        continue;
                      }
                    }
                    await _verifyCatalogAssetBytes(
                      sodium: _sodium,
                      vault: _vault,
                      checkActive: opened._keys.checkActive,
                      extraCheck: check,
                      doc: doc,
                      asset: asset,
                      readCiphertext: source.readObject,
                      quarantine: _VerificationSink(_RetainedDiscard()),
                      keepOnSuccess: false,
                      registerVerificationCleanup: registerVerificationCleanup,
                    );

                    check();
                    opened._keys.checkActive();
                    if (fingerprint != null) {
                      verifiedPayloads[_hex(asset._id)] = fingerprint;
                      fingerprint = null;
                    }
                  } finally {
                    fingerprint?.fillRange(0, fingerprint.length, 0);
                  }
                }
              }
              check();
              return _TraversalLeafSummary(reference, documents);
            });
            // withRecordPage has now acknowledged actual key close AND its
            // final source-head/liveness check. Failed close never admits a hit.
            check();
            leafMemo.admit(summary);
          }
          if (records != directory.recordCount)
            throw const FormatException('Traversal record count');
          try {
            metadata.household?.profile.preferences?.requireDocuments(kinds);
            metadata.trips?.requireReferences(
              people: people,
              documents: kinds.keys.toSet(),
            );
          } on StateError {
            throw const FormatException(
              'Traversal dangling metadata reference',
            );
          }
          if (count == 1) {
            latestMetadata = metadata;
            recordCount = records;
            parent = directory._root.parentHead;
            if (captureAppendFacts)
              appendSeed = _AppendSeed(
                directory._root,
                directory._pages,
                latestFacts,
                latestLeaves,
              );
          }
          final older = directory._root.parentHead;
          if (older == null) break;
          if (older[4] == 1) {
            if (legacyRootKey == null)
              throw const FormatException('Traversal needs legacy root');
            final legacy = await verifyLegacyAnchor(
              rootKey: legacyRootKey,
              head: older,
              source: source,
              checkCurrent: check,
              registerKeyRevocation: registerKeyRevocation,
              registerVerificationCleanup: registerVerificationCleanup,
            );
            check();
            if (count + legacy.snapshotCount > historyLimit)
              throw const FormatException('Traversal mixed history budget');
            for (final id in legacy._snapshots)
              if (!snapshots.add(id))
                throw const FormatException(
                  'Traversal repeated mixed snapshot',
                );
            for (final entry in legacy._roles.entries)
              role(entry.key, entry.value);
            recovery(legacy._latestRecovery);
            for (final object in legacy.objects) add(object);
            count += legacy.snapshotCount;
            break;
          }
          if (older[4] != 2)
            throw const FormatException('Traversal unsupported parent');
          current = Uint8List.fromList(older);
        } finally {
          directory.close();
        }
      }
      await pin();
      check();
      final proof = ExperimentalVerifiedPagedTraversal._(
        this,
        source,
        frozen,
        anchor,
        parent,
        count,
        recordCount,
        latestMetadata,
        objects.values.toList(),
        roles,
        appendSeed,
      );
      appendFactsTransferred = true;
      return proof;
    } finally {
      leafMemo.clear();
      if (!appendFactsTransferred)
        for (final fact in capturedAppendFacts) fact.clear();
      for (final fingerprint in verifiedPayloads.values)
        fingerprint.fillRange(0, fingerprint.length, 0);
      verifiedPayloads.clear();
    }
  }
}
