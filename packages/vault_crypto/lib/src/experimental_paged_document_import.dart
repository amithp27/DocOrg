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

final class _PagedImportOwner {
  _PagedImportOwner(this.externalCheck);
  final void Function() externalCheck;
  ExperimentalPagedWalletSession? keys;
  ExperimentalOpenedPagedSnapshot? previous, installed;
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
      installed?.close();
      installed = null;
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
}) async {
  final owner = _PagedImportOwner(checkCurrent), prior = store.onRevoked;
  var attempted = false;
  Uint8List? nextHead;
  Object? failure;
  void revoke() {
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
    owner.keys = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    owner.check();
    owner.previous = await owner.keys!.openSnapshot(
      head: previous,
      source: store,
    );
    owner.check();
    final snapshot = owner.previous!,
        proof = await owner.keys!.verifySnapshot(
          owner.previous!,
          legacyRootKey: rootKey,
          registerKeyRevocation: child,
        );
    owner.check();
    if (proof.historySnapshots >= 128 || proof.objects.length + 8 >= 16384)
      throw const ExperimentalHistoryCapacityReached();
    var retainedBytes = 0;
    for (final object in proof.objects) retainedBytes += object.ciphertextBytes;
    final room =
        ExperimentalPagedArchive.maxAggregateBytes -
        retainedBytes -
        1024 * 1024;
    if (room < 1) throw const ExperimentalHistoryCapacityReached();
    final docs = snapshot.documents;
    ExperimentalCatalogDocument? replacing;
    if (replacementDocument != null) {
      final matches = docs
          .where((d) => sodium.memcmp(d.documentId, replacementDocument))
          .toList();
      if (matches.length != 1)
        throw StateError('Reviewed document unavailable');
      replacing = matches.single;
      if (replacing.assets
              .where((a) => sodium.memcmp(a.payloadId, replacementPayload!))
              .length !=
          1)
        throw StateError('Reviewed document file unavailable');
    }
    if (replacing == null && docs.length >= 100000)
      throw const ExperimentalHistoryCapacityReached();
    final name = replacing?.name ?? newMetadata!.name,
        kind = replacing?.kind ?? newMetadata!.kind,
        people = replacing?.personIds ?? newMetadata!.people;
    if (!(snapshot.household?.personIds ?? {'self'}).containsAll(people))
      throw StateError('Unknown document owner');
    final used = {
      _hex(vault),
      for (final o in proof.objects) _hex(o.objectId),
      for (final d in docs) _hex(d.documentId),
    };
    Uint8List fresh() {
      owner.check();
      for (var attempt = 0; attempt < 8; attempt++) {
        final id = sodium.randombytes.buf(16);
        if (id.any((b) => b != 0) && used.add(_hex(id))) return id;
      }
      throw StateError('Cannot allocate unique document context');
    }

    final documentId = replacing?.documentId ?? fresh(), payloadId = fresh();
    var household = snapshot.household;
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
    ) => ExperimentalCatalogDocument(
      documentId: documentId,
      name: name,
      kind: kind,
      customTypeName: replacing?.customTypeName ?? newMetadata?.customTypeName,
      createdAtUtc: created,
      updatedAtUtc: updated,
      personIds: people,
      assets: replacing == null
          ? [asset]
          : [
              for (final original in replacing.assets)
                if (sodium.memcmp(original.payloadId, replacementPayload!))
                  asset
                else
                  original,
            ],
    );
    List<ExperimentalCatalogDocument> records(
      ExperimentalCatalogDocument value,
    ) => [
      for (final old in docs)
        if (replacing != null && sodium.memcmp(old.documentId, documentId))
          value
        else
          old,
      if (replacing == null) value,
    ];
    ExperimentalPagedSnapshotCandidate candidate(
      ExperimentalCatalogAsset asset,
      DateTime created,
    ) => owner.keys!.mutateSnapshot(
      snapshot: snapshot,
      documents: records(record(asset, created)),
      household: household,
      replaceHousehold: true,
      updatedAtUtc: DateTime.now().toUtc(),
      nextObjectId: fresh,
    );
    // Preflight exact record fields/page bounds before reading a potentially250MiB
    // source. Preview ciphertext is neither installed nor a publication proof.
    candidate(
      ExperimentalCatalogAsset(
        payloadId: payloadId,
        ciphertextBytes: 1,
        digest: Uint8List(32),
        contentKey: owner.content!,
        fileMetadata: fileMetadata,
      ),
      replacing?.createdAtUtc ?? DateTime.utc(2026),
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
    final sealed = candidate(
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
    for (final object in sealed.objects) {
      await store.installObject(
        object.objectId,
        Stream.value(object.ciphertext),
      );
      owner.check();
    }
    owner.installed = await owner.keys!.openSnapshot(
      head: sealed.head,
      source: store,
    );
    owner.check();
    final complete = await owner.keys!.verifySnapshot(
      owner.installed!,
      legacyRootKey: rootKey,
      registerKeyRevocation: child,
    );
    owner.check();
    try {
      await owner.keys!.publishSnapshot(
        complete,
        store: store,
        expectedHead: previous,
        checkCurrent: owner.check,
      );
      attempted = true;
    } on ExperimentalCommitOutcomeUnknown {
      attempted = true;
      rethrow;
    }
    owner.check();
    return ExperimentalImportedDocument._(
      documentId,
      name,
      created,
      plainBytes,
    );
  } catch (error) {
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
      throw ExperimentalPagedImportCleanupRequired._(
        owner,
        failure ?? error,
        attempted,
        nextHead,
      );
    } finally {
      if (released) {
        if (identical(store.onRevoked, nativeRevoke)) store.onRevoked = prior;
        registerKeyRevocation(null);
      }
    }
  }
}
