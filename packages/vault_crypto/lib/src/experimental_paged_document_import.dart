part of '../experimental_document_import.dart';

final class ExperimentalPagedImportCleanupRequired implements Exception {
  ExperimentalPagedImportCleanupRequired._(
    this._owner,
    this.cause,
    this.publicationMayHaveOccurred,
    Uint8List? head,
  ) : _head = head == null ? null : Uint8List.fromList(head);
  final _PagedImportOwner _owner;
  final Object cause;
  final bool publicationMayHaveOccurred;
  final Uint8List? _head;
  Uint8List? get expectedHead =>
      _head == null ? null : Uint8List.fromList(_head);
  void retryClose() => _owner.close();
  @override
  String toString() => 'Document import requires retained cleanup';
}

// Key-free replacement facts; original asset keys are borrowed only inside the
// later mutation callback, never retained while the new file is being read.
final class _PagedReplacementMetadata {
  _PagedReplacementMetadata(ExperimentalCatalogDocument record)
    : documentId = record.documentId,
      name = record.name,
      kind = record.kind,
      customTypeName = record.customTypeName,
      createdAtUtc = record.createdAtUtc,
      updatedAtUtc = record.updatedAtUtc,
      personIds = record.personIds,
      payloadIds = [for (final asset in record.assets) asset.payloadId];
  final Uint8List documentId;
  final String name;
  final String? customTypeName;
  final ExperimentalDocumentKind kind;
  final DateTime createdAtUtc;
  final DateTime? updatedAtUtc;
  final Set<String> personIds;
  final List<Uint8List> payloadIds;
}

final class _PagedImportOwner {
  _PagedImportOwner(this.externalCheck);
  final void Function() externalCheck;
  ExperimentalPagedWalletSession? keys;
  ExperimentalPagedReadDirectory? previous;
  SecureKey? content;
  void Function()? child;
  bool active = true;
  void check() {
    if (!active) throw StateError('Paged import revoked');
    externalCheck();
    if (!active) throw StateError('Paged import revoked');
  }

  void close() {
    active = false;
    Object? error;
    StackTrace? trace;
    void attempt(void Function() action) {
      try {
        action();
      } catch (e, s) {
        error ??= e;
        trace ??= s;
      }
    }

    attempt(() {
      child?.call();
      child = null;
    });
    attempt(() {
      previous?.close();
      previous = null;
    });
    attempt(() {
      keys?.close();
      keys = null;
    });
    attempt(() {
      content?.dispose();
      content = null;
    });
    if (error != null) Error.throwWithStackTrace(error!, trace!);
  }
}

Future<ExperimentalImportedDocument> _writePagedDocument({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vault,
  required ExperimentalSyntheticCiphertextStore store,
  required Stream<Uint8List> plaintext,
  required ({
    String name,
    ExperimentalDocumentKind kind,
    Set<String> people,
    String? customTypeName,
  })?
  newMetadata,
  required Uint8List previous,
  required void Function(void Function()? revoke) registerKeyRevocation,
  required void Function() checkCurrent,
  ExperimentalDocumentFileMetadata? fileMetadata,
  DocumentReminderDraft? reminder,
  Uint8List? replacementDocument,
  Uint8List? replacementPayload,
  DateTime Function()? now,
  ExperimentalPagedAppendOwner? append,
}) async {
  // Metadata-changing imports deliberately retain the full/default path.
  if (reminder != null) append?.close();
  final appendOwner = reminder == null ? append : null;
  final owner = _PagedImportOwner(() {
        checkCurrent();
        appendOwner?.checkCurrent();
      }),
      prior = store.onRevoked;
  var attempted = false;
  Uint8List? nextHead;
  Object? failure;
  void revoke() {
    appendOwner?.close();
    try {
      owner.close();
    } catch (error) {
      throw ExperimentalPagedImportCleanupRequired._(
        owner,
        error,
        attempted,
        nextHead,
      );
    }
  }

  void nativeRevoke() {
    Object? error;
    try {
      revoke();
    } catch (e) {
      error = e;
    }
    try {
      prior?.call();
    } catch (e) {
      error ??= e;
    }
    if (error != null) throw error;
  }

  void child(void Function()? callback) {
    owner.child = callback;
    if (!owner.active) callback?.call();
  }

  try {
    registerKeyRevocation(revoke);
    store.onRevoked = nativeRevoke;
    owner.check();
    ExperimentalVerifiedPagedTraversal? proof;
    if (appendOwner == null) {
      owner.keys = ExperimentalPagedWalletSession.open(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vault,
      );
      owner.check();
      proof = await owner.keys!.verifyTraversal(
        head: previous,
        publishedHead: previous,
        source: store,
        checkCurrent: owner.check,
        legacyRootKey: rootKey,
        registerKeyRevocation: child,
      );
      owner.previous = await owner.keys!.openReadDirectory(
        head: previous,
        source: store,
        checkCurrent: owner.check,
      );
    } else {
      await appendOwner.requireImportContext(
        store: store,
        vaultId: vault,
        head: previous,
      );
    }
    owner.check();
    final metadata = appendOwner?.metadata ?? proof!.metadata;
    final retainedCount =
        appendOwner?.retainedObjectCount ?? proof!.objects.length;
    if ((appendOwner?.historySnapshots ?? proof!.historySnapshots) >=
            ExperimentalPagedManifest.maxHistorySnapshots ||
        (appendOwner == null
            ? retainedCount + 8 >= 16384
            : retainedCount >= 100000))
      throw const ExperimentalHistoryCapacityReached();
    var retainedBytes = 0;
    if (appendOwner != null)
      retainedBytes = appendOwner.retainedCiphertextBytes;
    else
      for (final object in proof!.objects)
        retainedBytes += object.ciphertextBytes;
    final room =
        ExperimentalPagedArchive.maxAggregateBytes -
        retainedBytes -
        1024 * 1024;
    if (room < 1) throw const ExperimentalHistoryCapacityReached();
    _PagedReplacementMetadata? replacing;
    if (replacementDocument != null) {
      replacing = appendOwner == null
          ? await owner.previous!.withDocument(
              replacementDocument,
              (record) async => _PagedReplacementMetadata(record),
            )
          : await appendOwner.withDocument(
              replacementDocument,
              (record) async => _PagedReplacementMetadata(record),
            );
      owner.check();
      if (replacing!.payloadIds
              .where((id) => sodium.memcmp(id, replacementPayload!))
              .length !=
          1) {
        throw StateError('Reviewed document file unavailable');
      }
    }
    if (replacing == null &&
        (appendOwner?.recordCount ?? proof!.recordCount) >= 100000)
      throw const ExperimentalHistoryCapacityReached();
    final name = replacing?.name ?? newMetadata!.name,
        kind = replacing?.kind ?? newMetadata!.kind,
        people = replacing?.personIds ?? newMetadata!.people;
    if (!(metadata.household?.personIds ?? {'self'}).containsAll(people))
      throw StateError('Unknown document owner');
    final used = {
      _hex(vault),
      if (appendOwner == null) ...proof!.identityRoles.keys,
    };
    Uint8List fresh() {
      owner.check();
      for (var attempt = 0; attempt < 8; attempt++) {
        final id = sodium.randombytes.buf(16);
        if (id.any((b) => b != 0) &&
            used.add(_hex(id)) &&
            (appendOwner == null || appendOwner.isIdentityAvailable(id)))
          return id;
      }
      throw StateError('Cannot allocate unique document context');
    }

    final allocation = appendOwner?.reserveImport(
      replacementDocument: replacing?.documentId,
      nextId: () => sodium.randombytes.buf(16),
    );
    final documentId =
            allocation?.documentId ?? replacing?.documentId ?? fresh(),
        payloadId = allocation?.payloadId ?? fresh();
    var household = metadata.household;
    if (reminder != null) {
      if (replacing != null || !kind.supportsDocumentReminder)
        throw ArgumentError('Reminder requires new eligible document');
      final prior =
          household ??
          ExperimentalPrivateHousehold(profile: ExperimentalPrivateProfile());
      var preferences =
          prior.profile.preferences ?? ExperimentalUserPreferences();
      preferences = preferences.withExpiry(
        DocumentExpiryReminder.fromDraft(
          documentId: _hex(documentId),
          sourceAssetIds: {_hex(payloadId)},
          draft: reminder,
        ),
      );
      if (reminder.enablePhoneNotifications != null)
        preferences = preferences.copyWith(
          phoneNotificationsRequested: reminder.enablePhoneNotifications,
        );
      household = prior.withProfile(
        prior.profile.copyWith(preferences: preferences),
      );
    }
    owner.content = sodium.secureRandom(32);
    owner.check();
    final editTime = DateTime.now().toUtc(),
        floor = replacing?.updatedAtUtc ?? replacing?.createdAtUtc;
    final updated = floor == null
        ? null
        : editTime.isBefore(floor)
        ? floor
        : editTime;
    ExperimentalCatalogDocument record(
      ExperimentalCatalogAsset asset,
      DateTime created,
      ExperimentalCatalogDocument? originalRecord,
    ) => ExperimentalCatalogDocument(
      documentId: documentId,
      name: name,
      kind: kind,
      customTypeName: replacing?.customTypeName ?? newMetadata?.customTypeName,
      createdAtUtc: created,
      updatedAtUtc: updated,
      personIds: people,
      assets: originalRecord == null
          ? [asset]
          : [
              for (final original in originalRecord.assets)
                if (sodium.memcmp(original.payloadId, replacementPayload!))
                  asset
                else
                  original,
            ],
    );
    Future<ExperimentalPagedSnapshotCandidate> candidate(
      ExperimentalCatalogAsset asset,
      DateTime created,
    ) => appendOwner == null
        ? owner.keys!.mutateDirectory(
            directory: owner.previous!,
            baseline: proof!,
            documentId: documentId,
            allowInsert: replacing == null,
            change: (current) => record(asset, created, current),
            household: household,
            replaceHousehold: true,
            updatedAtUtc: DateTime.now().toUtc(),
            nextObjectId: fresh,
          )
        : appendOwner.mutate(
            documentId: documentId,
            allowInsert: replacing == null,
            change: (current) => record(asset, created, current),
            updatedAtUtc: DateTime.now().toUtc(),
            nextObjectId: fresh,
            importTicket: allocation,
          );
    // Default path preflights exact page bounds. Append validates record fields
    // here and consumes its one-use allocation only for the actual candidate;
    // later page-bound failure retains orphan ciphertext and invalidates append.
    if (appendOwner == null)
      await candidate(
        ExperimentalCatalogAsset(
          payloadId: payloadId,
          ciphertextBytes: 1,
          digest: Uint8List(32),
          contentKey: owner.content!,
          fileMetadata: fileMetadata,
        ),
        replacing?.createdAtUtc ?? DateTime.utc(2026),
      );
    if (appendOwner != null)
      record(
        ExperimentalCatalogAsset(
          payloadId: payloadId,
          ciphertextBytes: 1,
          digest: Uint8List(32),
          contentKey: owner.content!,
          fileMetadata: fileMetadata,
        ),
        replacing?.createdAtUtc ?? DateTime.utc(2026),
        null,
      );
    var plainBytes = 0, cipherBytes = 0;
    Stream<Uint8List> counted() async* {
      await for (final chunk in plaintext) {
        owner.check();
        if (chunk.isEmpty ||
            chunk.length > 65536 ||
            plainBytes + chunk.length >
                ExperimentalStreamEncryption.maxFileBytes)
          throw ArgumentError('Document source bounds');
        plainBytes += chunk.length;
        yield chunk;
      }
      owner.check();
      if (plainBytes == 0) throw ArgumentError('Empty document');
    }

    final hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
    var hashClosed = false;
    late Uint8List digest;
    Stream<Uint8List> encrypted() async* {
      await for (final chunk in ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: owner.content!,
        context: ExperimentalPayloadContext(
          vaultId: vault,
          documentId: documentId,
          payloadId: payloadId,
        ),
        plaintext: counted(),
        checkActive: owner.check,
      )) {
        owner.check();
        if (cipherBytes + chunk.length > room)
          throw const ExperimentalHistoryCapacityReached();
        cipherBytes += chunk.length;
        hash.add(chunk);
        yield chunk;
      }
    }

    try {
      await store.installObject(payloadId, encrypted());
      owner.check();
      digest = await hash.close();
      hashClosed = true;
      owner.check();
    } finally {
      if (!hashClosed) await hash.close();
    }
    final created = replacing?.createdAtUtc ?? (now ?? DateTime.now)().toUtc();
    final sealed = await candidate(
      ExperimentalCatalogAsset(
        payloadId: payloadId,
        ciphertextBytes: cipherBytes,
        digest: digest,
        contentKey: owner.content!,
        fileMetadata: fileMetadata,
      ),
      created,
    );
    nextHead = sealed.head;
    owner.content!.dispose();
    owner.content = null;
    owner.check();
    // Exact delta accounting after construction, before any head publication.
    // Allocated payload/pages are fresh, so no full retained-map copy is needed.
    if (appendOwner != null &&
        !appendOwner.hasImportCapacity(
          objects: sealed.objects.length + 1,
          ciphertextBytes:
              cipherBytes +
              sealed.objects.fold<int>(
                0,
                (sum, o) => sum + o.ciphertext.length,
              ),
        ))
      throw const ExperimentalHistoryCapacityReached();
    for (final object in sealed.objects) {
      await store.installObject(
        object.objectId,
        Stream.value(object.ciphertext),
      );
      owner.check();
    }
    try {
      if (appendOwner != null) {
        await appendOwner.requireImportContext(
          store: store,
          vaultId: vault,
          head: previous,
        );
        final complete = await appendOwner.verify(sealed);
        owner.check();
        await appendOwner.publish(complete);
      } else {
        final complete = await owner.keys!.verifyTraversal(
          head: sealed.head,
          publishedHead: previous,
          source: store,
          checkCurrent: owner.check,
          legacyRootKey: rootKey,
          registerKeyRevocation: child,
        );
        owner.check();
        await owner.keys!.publishTraversal(
          complete,
          store: store,
          expectedHead: previous,
          checkCurrent: owner.check,
        );
      }
      attempted = true;
    } on ExperimentalCommitOutcomeUnknown {
      attempted = true;
      rethrow;
    }
    owner.check();
    final result = ExperimentalImportedDocument._(
      documentId, name, created, plainBytes,
    );
    if (appendOwner != null && replacing == null) {
      // Decode only the changed leaf after exact publication. Saved timestamps
      // and file metadata may be canonicalized by the record codec; input
      // objects must not stand in for the actual authenticated saved row.
      final savedProjection = await appendOwner.withDocument(
        documentId, (saved) async => ExperimentalImportProjectionRow._(saved),
      );
      owner.check();
      result._pendingProjection = _ImportProjectionFacts(
        store, _projectionOwnerTokens[appendOwner] ??= Object(),
        vault, previous, appendOwner.head,
        appendOwner.recordCount, savedProjection,
      );
    }
    return result;
  } catch (error) {
    appendOwner?.close();
    failure = error;
    if (attempted && error is! ExperimentalCommitOutcomeUnknown)
      throw ExperimentalCommitOutcomeUnknown(error);
    rethrow;
  } finally {
    var released = false;
    try {
      owner.close();
      released = true;
    } catch (error) {
      appendOwner?.close();
      throw ExperimentalPagedImportCleanupRequired._(
        owner,
        failure ?? error,
        attempted,
        nextHead,
      );
    } finally {
      if (released) {
        try {
          if (identical(store.onRevoked, nativeRevoke)) store.onRevoked = prior;
          registerKeyRevocation(null);
        } catch (error) {
          appendOwner?.close();
          throw ExperimentalPagedImportCleanupRequired._(
            owner,
            error,
            attempted,
            nextHead,
          );
        }
      }
    }
  }
}
