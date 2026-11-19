/// Streaming document-import application slice. Experimental, not real-intake
/// admission: caller must supply an authenticated, exclusive private store lease.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';

import 'experimental_context.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_pipeline.dart';
import 'experimental_stream_encryption.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_paged_manifest.dart';
import 'experimental_history_budget.dart';
import 'experimental_paged_archive.dart';

part 'src/experimental_paged_document_import.dart';

final class ExperimentalImportedDocument {
  ExperimentalImportedDocument._(
    this._id,
    this.name,
    this.createdAtUtc,
    this.plaintextBytes,
  );
  ExperimentalImportProjectionReceipt? _projection;
  _ImportProjectionFacts? _pendingProjection;

  /// Metadata projection only; never a publication or backup proof.
  ExperimentalImportProjectionReceipt? get projectionReceipt => _projection;
  final Uint8List _id;
  final String name;
  final DateTime createdAtUtc;
  final int plaintextBytes;
  Uint8List get documentId => Uint8List.fromList(_id);
}

/// Bounded key-free metadata copied from the exact saved record.
final class ExperimentalImportProjectionRow {
  ExperimentalImportProjectionRow._(ExperimentalCatalogDocument doc)
    : _id = doc.documentId,
      name = doc.name,
      kind = doc.kind,
      customTypeName = doc.customTypeName,
      createdAtUtc = doc.createdAtUtc,
      updatedAtUtc = doc.updatedAtUtc,
      personIds = Set.unmodifiable(doc.personIds),
      _payloads = [for (final asset in doc.assets) asset.payloadId],
      fileMetadata = List.unmodifiable([for (final asset in doc.assets) asset.fileMetadata]),
      storedSizes = List.unmodifiable([for (final asset in doc.assets) asset.ciphertextBytes]);
  final Uint8List _id;
  final List<Uint8List> _payloads;
  final String name;
  final ExperimentalDocumentKind kind;
  final String? customTypeName;
  final DateTime createdAtUtc;
  final DateTime? updatedAtUtc;
  final Set<String> personIds;
  final List<ExperimentalDocumentFileMetadata?> fileMetadata;
  final List<int> storedSizes;
  Uint8List get documentId => Uint8List.fromList(_id);
  List<Uint8List> get payloadIds => [for (final id in _payloads) Uint8List.fromList(id)];
}

// Weak owner lookup: receipts retain an opaque token, never the key-owning
// append owner. A later seed/lease cannot inherit this projection capability.
final _projectionOwnerTokens = Expando<Object>('import projection owner');
final _projectionStoreTokens = Expando<Object>('import projection store');

final class _ImportProjectionFacts {
  _ImportProjectionFacts(ExperimentalSyntheticCiphertextStore store, this.ownerToken, Uint8List vault,
      Uint8List before, Uint8List after, this.recordCount, this.row)
    : storeToken = _projectionStoreTokens[store] ??= Object(),
      vault = Uint8List.fromList(vault), before = Uint8List.fromList(before),
      after = Uint8List.fromList(after);
  final Object storeToken;
  final Object ownerToken;
  final Uint8List vault, before, after;
  final int recordCount;
  final ExperimentalImportProjectionRow row;
}

/// Unforgeable evidence for one unchanged-metadata append import. Retains no
/// content key, catalog record or root. Application requires the live owner.
final class ExperimentalImportProjectionReceipt {
  ExperimentalImportProjectionReceipt._(this._facts);
  final _ImportProjectionFacts _facts;
  Uint8List get beforeHead => Uint8List.fromList(_facts.before);
  Uint8List get afterHead => Uint8List.fromList(_facts.after);
  int get recordCount => _facts.recordCount;
  ExperimentalImportProjectionRow get row => _facts.row;
  void requireContext({required ExperimentalSyntheticCiphertextStore store,
      required ExperimentalPagedAppendOwner owner, required Uint8List vaultId,
      required Uint8List committedHead}) {
    bool same(Uint8List a, Uint8List b) {
      if (a.length != b.length) return false;
      for (var i = 0; i < a.length; i++) {
        if (a[i] != b[i]) return false;
      }
      return true;
    }
    if (!identical(_projectionStoreTokens[store], _facts.storeToken) ||
        !identical(_projectionOwnerTokens[owner], _facts.ownerToken) ||
        !same(vaultId, _facts.vault) || !same(committedHead, _facts.after) ||
        !same(owner.head, _facts.after) || owner.recordCount != recordCount)
      throw StateError('Foreign import projection context');
    owner.checkCurrent();
  }
}

// Keep these typed field accesses outside the async finally state machine.
// dart2js can otherwise emit missing getter/setter dispatch for the nullable
// result, although the generated document class contains only direct fields.
// The wrapper invokes this only after the complete owned Future succeeds.
void _completeImportProjection(
  ExperimentalImportedDocument result,
  ExperimentalPagedAppendOwner? append,
) {
  final pending = result._pendingProjection;
  if (pending == null) return;
  try {
    // The wrapper's await is a cancellation boundary after publication/cleanup.
    // Recheck the live owner before issuing; failure cannot imply rollback.
    if (append == null) throw StateError('Import projection owner unavailable');
    append.checkCurrent();
    result._projection = ExperimentalImportProjectionReceipt._(pending);
    result._pendingProjection = null;
  } catch (error) {
    throw ExperimentalCommitOutcomeUnknown(error);
  }
}

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class _Discard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List bytes) async {}
  @override
  Future<void> discard() async {}
}

/// Root is borrowed; every generated content/derived key is owned and disposed.
/// Caller must bind revocation synchronously to lock/background and serialize
/// operations under its native lease. Expected-head CAS additionally rejects a
/// stale writer. Never automatically erase unreferenced ciphertext or retry an
/// ambiguous commit. Provider/gallery cleanup and reviewed real intake are separate.
Future<ExperimentalImportedDocument> importExperimentalDocument({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Stream<Uint8List> plaintext,
  required String sourceDisplayName,
  String? friendlyName,
  String? customTypeName,
  DocumentReminderDraft? reminder,
  ExperimentalDocumentFileMetadata? fileMetadata,
  required ExperimentalDocumentKind kind,
  required Set<String> personIds,
  required Set<String> knownPeople,
  required void Function(void Function()? revoke) registerKeyRevocation,
  DateTime Function()? now,
  Uint8List? reviewedHead,
  ExperimentalPagedAppendOwner? append,
}) async {
  final expected = reviewedHead == null
      ? null
      : Uint8List.fromList(reviewedHead);
  if (expected != null &&
      expected.length != ExperimentalWalletCatalogSession.headBytes)
    throw ArgumentError('Reviewed import head bounds');
  if (reminder != null && !kind.supportsDocumentReminder)
    throw ArgumentError('Document kind has no reminder');
  final chosen = friendlyName?.trim();
  final name = chosen == null || chosen.isEmpty
      ? sourceDisplayName.trim()
      : chosen;
  if (name.isEmpty ||
      name.runes.length > 120 ||
      utf8.encode(name).length > 480 ||
      utf8.decode(utf8.encode(name)) != name ||
      name.runes.any((r) => r < 32 || r == 127)) {
    throw ArgumentError('Document name bounds');
  }
  final custom = customTypeName == null
      ? null
      : experimentalDocumentTypeName(customTypeName);
  if (custom != null && kind != ExperimentalDocumentKind.custom)
    throw ArgumentError('Custom type requires custom document');
  final people = Set<String>.unmodifiable(personIds),
      known = Set<String>.of(knownPeople);
  // Reuse classification/one-owner policy before consuming any source bytes.
  final draft = ExperimentalDocumentDraft(
    id: 'pending',
    kind: kind,
    name: name,
    personIds: people,
  );
  if (!draft.mayPrepareAsset || !people.every(known.contains))
    throw StateError('Deferred type or unknown document owner');
  return _writeExperimentalDocument(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
    store: store,
    plaintext: plaintext,
    reminder: reminder,
    newMetadata: (
      name: name,
      kind: kind,
      people: people,
      customTypeName: custom,
    ),
    fileMetadata: fileMetadata,
    registerKeyRevocation: registerKeyRevocation,
    now: now,
    reviewedHead: expected,
    append: append,
  );
}

/// Replace exactly one reviewed asset, preserving document identity, metadata,
/// original entry date, other assets and trip/person links. Old ciphertext is
/// retained through authenticated history; never overwrite or delete it.
Future<ExperimentalImportedDocument> replaceExperimentalDocumentAsset({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Stream<Uint8List> plaintext,
  required Uint8List documentId,
  required Uint8List payloadId,
  required Uint8List reviewedHead,
  ExperimentalDocumentFileMetadata? fileMetadata,
  required void Function(void Function()? revoke) registerKeyRevocation,
  ExperimentalPagedAppendOwner? append,
}) async {
  final document = Uint8List.fromList(documentId),
      payload = Uint8List.fromList(payloadId),
      head = Uint8List.fromList(reviewedHead);
  if (document.length != 16 ||
      document.every((b) => b == 0) ||
      payload.length != 16 ||
      payload.every((b) => b == 0) ||
      head.length != ExperimentalWalletCatalogSession.headBytes) {
    throw ArgumentError('Document replacement context bounds');
  }
  return _writeExperimentalDocument(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
    store: store,
    plaintext: plaintext,
    newMetadata: null,
    fileMetadata: fileMetadata,
    reviewedHead: head,
    replacementDocument: document,
    replacementPayload: payload,
    append: append,
    registerKeyRevocation: registerKeyRevocation,
  );
}

Future<ExperimentalImportedDocument> _writeExperimentalDocument({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Stream<Uint8List> plaintext,
  required ({
    String name,
    ExperimentalDocumentKind kind,
    Set<String> people,
    String? customTypeName,
  })?
  newMetadata,
  required void Function(void Function()? revoke) registerKeyRevocation,
  required Uint8List? reviewedHead,
  ExperimentalDocumentFileMetadata? fileMetadata,
  DocumentReminderDraft? reminder,
  Uint8List? replacementDocument,
  Uint8List? replacementPayload,
  DateTime Function()? now,
  ExperimentalPagedAppendOwner? append,
}) async {
  // Await the complete owned operation, including both nested cleanup layers.
  // Receipt completion must not mutate a result captured by async finally:
  // dart2js can lose that state even when VM execution returns it correctly.
  final result = await _writeExperimentalDocumentOwned(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
    store: store,
    plaintext: plaintext,
    newMetadata: newMetadata,
    registerKeyRevocation: registerKeyRevocation,
    reviewedHead: reviewedHead,
    fileMetadata: fileMetadata,
    reminder: reminder,
    replacementDocument: replacementDocument,
    replacementPayload: replacementPayload,
    now: now,
    append: append,
  );
  _completeImportProjection(result, append);
  return result;
}

Future<ExperimentalImportedDocument> _writeExperimentalDocumentOwned({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Stream<Uint8List> plaintext,
  required ({
    String name,
    ExperimentalDocumentKind kind,
    Set<String> people,
    String? customTypeName,
  })?
  newMetadata,
  required void Function(void Function()? revoke) registerKeyRevocation,
  required Uint8List? reviewedHead,
  ExperimentalDocumentFileMetadata? fileMetadata,
  DocumentReminderDraft? reminder,
  Uint8List? replacementDocument,
  Uint8List? replacementPayload,
  DateTime Function()? now,
  ExperimentalPagedAppendOwner? append,
}) async {
  final expected = reviewedHead;
  final vault = Uint8List.fromList(vaultId);
  if (vault.length != 16 || vault.every((b) => b == 0) || rootKey.length != 32)
    throw ArgumentError('Vault context bounds');
  ExperimentalWalletCatalogSession? oldKeys, candidateKeys;
  SecureKey? content;
  var active = true, publicationAttempted = false;
  void Function()? revokeBudget;
  void Function()? revokePaged;
  final previousRevocation = store.onRevoked;
  void revoke() {
    active = false;
    Object? failure;
    StackTrace? trace;
    void attempt(void Function() close) {
      try {
        close();
      } catch (error, stack) {
        failure ??= error;
        trace ??= stack;
      }
    }

    attempt(() {
      revokeBudget?.call();
      revokeBudget = null;
    });
    attempt(() {
      revokePaged?.call();
      revokePaged = null;
    });
    attempt(() => oldKeys?.close());
    attempt(() => candidateKeys?.close());
    attempt(() {
      content?.dispose();
      content = null;
    });
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
  }

  void check() {
    if (!active) throw StateError('Document import revoked');
    oldKeys?.checkActive();
    candidateKeys?.checkActive();
  }

  void nativeRevocation() {
    revoke();
    previousRevocation?.call();
  }

  Future<Uint8List> metadata(Uint8List id) async {
    final bytes = BytesBuilder();
    await for (final part in store.readObject(id)) {
      check();
      if (part.isEmpty ||
          part.length > 65536 ||
          bytes.length + part.length >
              ExperimentalWalletCatalogSession.maxPlaintextBytes + 93) {
        throw const FormatException('Catalog source bounds');
      }
      bytes.add(part);
    }
    check();
    return bytes.takeBytes();
  }

  try {
    registerKeyRevocation(revoke);
    store.onRevoked = nativeRevocation;
    check();
    final previous = await store.readHead();
    check();
    if (previous == null)
      throw StateError('Missing committed wallet; recovery required');
    if (expected != null && !sodium.memcmp(expected, previous))
      throw StateError('Wallet changed; review before importing');
    if (previous.length == 129 && previous[4] == 2) {
      try {
        final result = await _writePagedDocument(
          sodium: sodium,
          rootKey: rootKey,
          vault: vault,
          store: store,
          plaintext: plaintext,
          newMetadata: newMetadata,
          previous: previous,
          append: append,
          fileMetadata: fileMetadata,
          reminder: reminder,
          replacementDocument: replacementDocument,
          replacementPayload: replacementPayload,
          now: now,
          registerKeyRevocation: (callback) {
            revokePaged = callback;
            if (!active) callback?.call();
          },
          checkCurrent: check,
        );
        publicationAttempted = true;
        return result;
      } on ExperimentalPagedImportCleanupRequired catch (error) {
        if (error.publicationMayHaveOccurred) {
          publicationAttempted = true;
          throw ExperimentalCommitOutcomeUnknown(error);
        }
        rethrow;
      } on ExperimentalCommitOutcomeUnknown {
        publicationAttempted = true;
        rethrow;
      }
    }
    append?.close(); // Legacy/default write cannot retain an append baseline.
    oldKeys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    final budget = await requireExperimentalHistoryCapacity(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
      head: previous,
      readObject: store.readObject,
      checkActive: check,
      registerKeyRevocation: (callback) {
        revokeBudget = callback;
        if (!active) callback?.call();
      },
    );
    check();
    final previousHead = oldKeys.openHead(previous);
    final opened = oldKeys.openCatalog(
      previousHead,
      await metadata(previousHead.catalogId),
    );
    final documents = oldKeys.documents(opened);
    ExperimentalCatalogDocument? selectedReplacement;
    if (replacementDocument != null) {
      final selected = documents.where(
        (doc) => sodium.memcmp(doc.documentId, replacementDocument),
      );
      if (selected.length != 1)
        throw StateError('Reviewed document unavailable');
      selectedReplacement = selected.single;
      if (selectedReplacement.assets
              .where(
                (asset) => sodium.memcmp(asset.payloadId, replacementPayload!),
              )
              .length !=
          1) {
        throw StateError('Reviewed document file unavailable');
      }
    }
    final replacing = selectedReplacement;
    final name = replacing?.name ?? newMetadata!.name,
        kind = replacing?.kind ?? newMetadata!.kind,
        people = replacing?.personIds ?? newMetadata!.people;
    var household = oldKeys.household(opened);
    final trips = oldKeys.trips(opened);
    final recovery = oldKeys.recovery(opened);
    final assets = documents.fold<int>(0, (n, doc) => n + doc.assets.length);
    if (replacing == null &&
        (documents.length >= ExperimentalWalletCatalogSession.maxDocuments ||
            assets >= ExperimentalWalletCatalogSession.maxAssets)) {
      throw StateError('Experimental catalog capacity reached');
    }
    final used = <String>{
      _hex(vault),
      _hex(previousHead.catalogId),
      _hex(previousHead.snapshotId),
      if (recovery != null)
        for (final entry in recovery.entries) _hex(entry.envelopeId),
      for (final doc in documents) _hex(doc.documentId),
      for (final doc in documents)
        for (final asset in doc.assets) _hex(asset.payloadId),
    };
    Uint8List fresh() {
      for (var attempt = 0; attempt < 8; attempt++) {
        final id = sodium.randombytes.buf(16);
        if (id.any((b) => b != 0) &&
            !budget.containsIdentity(id) &&
            used.add(_hex(id)))
          return id;
      }
      throw StateError('Cannot allocate unique document context');
    }

    final documentId = replacing?.documentId ?? fresh(),
        payloadId = fresh(),
        catalogId = fresh(),
        snapshotId = fresh();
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
    content = sodium.secureRandom(32);
    candidateKeys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    // Capture once before exact-length preflight; final sealing must use the
    // same schema and marker size even when the source takes a long time.
    final editNow = DateTime.now().toUtc();
    final priorUpdate = replacing?.updatedAtUtc ?? replacing?.createdAtUtc;
    final replacementUpdated = priorUpdate == null
        ? null
        : (editNow.isBefore(priorUpdate) ? priorUpdate : editNow);
    ExperimentalCatalogDocument candidate(
      ExperimentalCatalogAsset asset,
      DateTime created,
    ) => ExperimentalCatalogDocument(
      documentId: documentId,
      name: name,
      kind: kind,
      customTypeName: replacing != null
          ? replacing.customTypeName
          : newMetadata!.customTypeName,
      createdAtUtc: created,
      updatedAtUtc: replacementUpdated,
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
    List<ExperimentalCatalogDocument> updated(
      ExperimentalCatalogDocument next,
    ) => [
      for (final original in documents)
        if (replacing != null && sodium.memcmp(original.documentId, documentId))
          next
        else
          original,
      if (replacing == null) next,
    ];
    // Fixed-size placeholder fields preflight exact metadata serialization before
    // reading a large source. This ciphertext is never published or persisted.
    final preview = candidateKeys.seal(
      previousHead: previous,
      household: household,
      trips: trips,
      recovery: recovery,
      snapshotId: snapshotId,
      catalogId: catalogId,
      documents: updated(
        candidate(
          ExperimentalCatalogAsset(
            payloadId: payloadId,
            ciphertextBytes: 1,
            digest: Uint8List(32),
            contentKey: content!,
            fileMetadata: fileMetadata,
          ),
          replacing?.createdAtUtc ?? DateTime.utc(2026),
        ),
      ),
    );
    final room = budget.remainingCiphertextBytes(
      catalogBytes: preview.catalog.length,
      newPayloads: 1,
    );
    if (room < 1) throw const ExperimentalHistoryCapacityReached();
    var size = 0, ciphertextBytes = 0;
    Stream<Uint8List> counted() async* {
      await for (final part in plaintext) {
        check();
        if (part.isEmpty || part.length > 65536)
          throw ArgumentError('Source chunk bounds');
        size += part.length;
        if (size > ExperimentalStreamEncryption.maxFileBytes)
          throw ArgumentError('Document exceeds configured size limit');
        yield part;
      }
      check();
      if (size == 0) throw ArgumentError('Empty document');
    }

    final hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
    var hashClosed = false;
    late Uint8List digest;
    Stream<Uint8List> encrypted() async* {
      check();
      await for (final part in ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: content!,
        context: ExperimentalPayloadContext(
          vaultId: vault,
          documentId: documentId,
          payloadId: payloadId,
        ),
        plaintext: counted(),
        checkActive: check,
      )) {
        check();
        if (ciphertextBytes + part.length > room)
          throw const ExperimentalHistoryCapacityReached();
        hash.add(part);
        ciphertextBytes += part.length;
        yield part;
      }
    }

    try {
      await store.installObject(payloadId, encrypted());
      check();
      digest = await hash.close();
      hashClosed = true;
      check();
    } finally {
      if (!hashClosed) await hash.close();
    }
    final created = replacing?.createdAtUtc ?? (now ?? DateTime.now)().toUtc();
    final sealed = candidateKeys.seal(
      previousHead: previous,
      household: household,
      trips: trips,
      recovery: recovery,
      snapshotId: snapshotId,
      catalogId: catalogId,
      documents: updated(
        candidate(
          ExperimentalCatalogAsset(
            payloadId: payloadId,
            ciphertextBytes: ciphertextBytes,
            digest: digest,
            contentKey: content!,
            fileMetadata: fileMetadata,
          ),
          created,
        ),
      ),
    );
    if (sealed.catalog.length != preview.catalog.length ||
        ciphertextBytes >
            budget.remainingCiphertextBytes(
              catalogBytes: sealed.catalog.length,
              newPayloads: 1,
            ))
      throw const ExperimentalHistoryCapacityReached();
    content!.dispose();
    content = null;
    await store.installObject(catalogId, Stream.value(sealed.catalog));
    check();
    final installed = candidateKeys.openCatalog(
      candidateKeys.openHead(sealed.head),
      await metadata(catalogId),
    );
    // Candidate currently re-verifies all referenced payloads. This is a bounded
    // correctness slice; incremental immutable proofs/indexing are not admitted.
    final proof = await candidateKeys.verifyAll(
      installed,
      readCiphertext: store.readObject,
      createQuarantine: _Discard.new,
    );
    check();
    final next = candidateKeys.headForCommit(proof, sealed.head);
    publicationAttempted = true;
    await store.commitHead(previous, next);
    check();
    final actual = await store.readHead();
    check();
    if (actual == null || !sodium.memcmp(actual, next))
      throw StateError('Committed document requires reconciliation');
    return ExperimentalImportedDocument._(documentId, name, created, size);
  } catch (error) {
    append?.close();
    if (publicationAttempted && error is! ExperimentalCommitOutcomeUnknown)
      throw ExperimentalCommitOutcomeUnknown(error);
    rethrow;
  } finally {
    var released = false;
    try {
      revoke();
      released = true;
    } catch (error) {
      if (publicationAttempted) throw ExperimentalCommitOutcomeUnknown(error);
      rethrow;
    } finally {
      if (released) {
        try {
          registerKeyRevocation(null);
        } catch (error) {
          if (publicationAttempted)
            throw ExperimentalCommitOutcomeUnknown(error);
          rethrow;
        } finally {
          if (identical(store.onRevoked, nativeRevocation))
            store.onRevoked = previousRevocation;
        }
      }
    }
  }
}
