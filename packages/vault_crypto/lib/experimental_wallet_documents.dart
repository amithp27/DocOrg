/// Authenticated metadata listing and logical deletion. Not production UI/admission.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';

import 'experimental_stream_decryption.dart';
import 'experimental_recovery_registry.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_history_budget.dart';
import 'experimental_storage_compatibility.dart';

part 'src/experimental_wallet_projection.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class ExperimentalStoredDocument {
  ExperimentalStoredDocument._(ExperimentalCatalogDocument doc)
    : _id = doc.documentId,
      name = doc.name,
      customTypeName = doc.customTypeName,
      _fileMetadata = List.unmodifiable([
        for (final asset in doc.assets) asset.fileMetadata,
      ]),
      _storedSizes = List.unmodifiable([
        for (final asset in doc.assets) asset.ciphertextBytes,
      ]),
      kind = doc.kind,
      createdAtUtc = doc.createdAtUtc,
      updatedAtUtc = doc.updatedAtUtc,
      personIds = Set.unmodifiable(doc.personIds),
      fileCount = doc.assets.length,
      _payloads = [for (final asset in doc.assets) asset.payloadId];
  final Uint8List _id;
  final List<Uint8List> _payloads;
  final String name;
  final String? customTypeName;
  final List<ExperimentalDocumentFileMetadata?> _fileMetadata;
  final List<int> _storedSizes;

  /// Published encrypted file lengths, not a claim about total app disk use.
  int get storedBytes => _storedSizes.fold(0, (total, size) => total + size);
  int storedBytesFor(Uint8List payloadId) {
    final index = _payloads.indexWhere((id) => _hex(id) == _hex(payloadId));
    if (index < 0) throw ArgumentError('Unknown document file');
    return _storedSizes[index];
  }

  ExperimentalDocumentFileMetadata? metadataFor(Uint8List payloadId) {
    final index = _payloads.indexWhere((id) => _hex(id) == _hex(payloadId));
    if (index < 0) throw ArgumentError('Unknown document file');
    return _fileMetadata[index];
  }

  final ExperimentalDocumentKind kind;
  final DateTime createdAtUtc;
  final DateTime? updatedAtUtc;
  final Set<String> personIds;
  final int fileCount;
  Uint8List get documentId => Uint8List.fromList(_id);
  List<Uint8List> get payloadIds =>
      List.unmodifiable([for (final id in _payloads) Uint8List.fromList(id)]);
}

final class ExperimentalDocumentList {
  ExperimentalDocumentList._(
    Uint8List head,
    List<ExperimentalStoredDocument> docs,
    this.household,
    this.trips,
    this.recovery,
  ) : _head = Uint8List.fromList(head),
      documents = List.unmodifiable(docs);
  final Uint8List _head;
  final List<ExperimentalStoredDocument> documents;
  final ExperimentalPrivateHousehold? household;
  final ExperimentalPrivateTrips? trips;
  final ExperimentalRecoveryRegistry? recovery;

  /// Bind a destructive action to the exact encrypted revision the UI reviewed.
  Uint8List get head => Uint8List.fromList(_head);
}

final class _Discard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List bytes) async {}
  @override
  Future<void> discard() async {}
}

/// Borrowed authenticated records, valid only while their owning read session
/// is live. This is metadata projection, never a publication/asset proof.
final class _ReadSnapshot {
  _ReadSnapshot(
    this.head,
    this.documents,
    this.household,
    this.trips,
    this.recovery,
  );
  final Uint8List head;
  final List<ExperimentalCatalogDocument> documents;
  final ExperimentalPrivateHousehold? household;
  final ExperimentalPrivateTrips? trips;
  final ExperimentalRecoveryRegistry? recovery;
}

final class _Session {
  _Session(this.store, void Function(void Function()? revoke) register)
    : _register = register,
      previous = store.onRevoked;
  final ExperimentalSyntheticCiphertextStore store;
  final void Function(void Function()? revoke) _register;
  final void Function()? previous;
  ExperimentalWalletCatalogSession? keys, candidate;
  ExperimentalPagedWalletSession? paged;
  ExperimentalOpenedPagedSnapshot? pagedSnapshot;
  bool active = true;
  void Function()? budgetRevocation;
  late final void Function() _handler = () {
    revoke();
    previous?.call();
  };
  void begin() {
    _register(revoke);
    store.onRevoked = _handler;
    check();
  }

  void check() {
    if (!active) throw StateError('Wallet operation revoked');
    keys?.checkActive();
    candidate?.checkActive();
  }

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
      budgetRevocation?.call();
      budgetRevocation = null;
    });
    attempt(() => pagedSnapshot?.close());
    attempt(() => paged?.close());
    attempt(() => keys?.close());
    attempt(() => candidate?.close());
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
  }

  void close() {
    var released = false;
    try {
      revoke();
      released = true;
    } finally {
      if (released) {
        try {
          _register(null);
        } finally {
          if (identical(store.onRevoked, _handler)) store.onRevoked = previous;
        }
      }
    }
  }

  Future<_ReadSnapshot> readCurrent({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
  }) async {
    check();
    final observed = await store.readHead();
    check();
    if (observed == null)
      throw StateError('Missing committed wallet; recovery required');
    rejectExperimentalFutureStorageHeader(
      bytes: observed,
      magic: const [0x44, 0x53, 0x57, 0x48],
      maximumVersion: 2,
      component: ExperimentalStorageComponent.head,
    );
    if (observed.length != 129)
      throw const FormatException('Wallet head bounds');
    final head = Uint8List.fromList(observed);
    if (head[4] == 2) {
      paged = ExperimentalPagedWalletSession.open(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vaultId,
      );
      check();
      pagedSnapshot = await paged!.openSnapshot(head: head, source: store);
      check();
      final snapshot = pagedSnapshot!;
      return _ReadSnapshot(
        head,
        snapshot.documents,
        snapshot.household,
        snapshot.trips,
        snapshot.recovery,
      );
    }
    keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vaultId,
    );
    check();
    final authenticated = keys!.openHead(head);
    final snapshot = keys!.openCatalog(
      authenticated,
      await catalog(authenticated.catalogId),
    );
    check();
    return _ReadSnapshot(
      head,
      keys!.documents(snapshot),
      keys!.household(snapshot),
      keys!.trips(snapshot),
      keys!.recovery(snapshot),
    );
  }

  Future<void> requireHead(Uint8List expected) async {
    final actual = await store.readHead();
    check();
    if (actual == null ||
        actual.length != expected.length ||
        !_sameBytes(actual, expected))
      throw StateError('Wallet changed during metadata read');
  }

  bool _sameBytes(Uint8List a, Uint8List b) {
    for (var i = 0; i < a.length; i++) if (a[i] != b[i]) return false;
    return true;
  }

  Future<Uint8List> catalog(Uint8List id) async {
    final bytes = BytesBuilder();
    await for (final part in store.readObject(id)) {
      check();
      if (part.isEmpty ||
          part.length > 65536 ||
          bytes.length + part.length >
              ExperimentalWalletCatalogSession.maxPlaintextBytes + 93)
        throw const FormatException('Catalog bounds');
      bytes.add(part);
    }
    check();
    return bytes.takeBytes();
  }
}

/// Metadata only: no original payload is read, decrypted or OCR-processed.
/// Returned strings are the caller's UI/index data and must be cleared on lock;
/// previously returned managed objects cannot be revoked by this function.
Future<ExperimentalDocumentList> readExperimentalWalletDocuments({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required void Function(void Function()? revoke) registerKeyRevocation,
  String query = '',
  String? personId,
  Map<String, String> personLabels = const {},
  bool newestFirst = true,
}) async {
  if (query.length > 256 ||
      personLabels.length > 1024 ||
      (personId != null && (personId.isEmpty || personId.length > 128)))
    throw ArgumentError('Search bounds');
  final labels = Map<String, String>.of(personLabels),
      normalized = query.trim().toLowerCase();
  if (labels.entries.any(
    (e) => e.key.isEmpty || e.key.length > 128 || e.value.length > 128,
  ))
    throw ArgumentError('Person-label bounds');
  final session = _Session(store, registerKeyRevocation);
  try {
    session.begin();
    final observed = await store.readHead();
    session.check();
    if (observed != null && observed.length == 129 && observed[4] == 2) {
      final projected = <ExperimentalStoredDocument>[];
      final receipt = await _projectPagedWallet(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vaultId,
        head: Uint8List.fromList(observed),
        session: session,
        recordLimit: 100000,
        consumeBatch: (batch) async => projected.addAll(batch),
      );
      final household = receipt.metadata.household;
      if (household != null) {
        labels
          ..clear()
          ..addAll(household.people);
        if (personId != null && !labels.containsKey(personId))
          throw StateError('Unknown family member');
      }
      final selected =
          projected
              .where(
                (doc) =>
                    (personId == null || doc.personIds.contains(personId)) &&
                    (doc.name.toLowerCase().contains(normalized) ||
                        (doc.customTypeName?.toLowerCase().contains(
                              normalized,
                            ) ??
                            false) ||
                        doc.personIds.any(
                          (id) => (labels[id] ?? '').toLowerCase().contains(
                            normalized,
                          ),
                        )),
              )
              .toList()
            ..sort((a, b) {
              final time = a.createdAtUtc.compareTo(b.createdAtUtc);
              final order = time != 0
                  ? time
                  : _hex(a._id).compareTo(_hex(b._id));
              return newestFirst ? -order : order;
            });
      session.check();
      await session.requireHead(receipt.head);
      return ExperimentalDocumentList._(
        receipt.head,
        selected,
        household,
        receipt.metadata.trips,
        receipt.metadata.recovery,
      );
    }
    final snapshot = await session.readCurrent(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vaultId,
    );
    final household = snapshot.household;
    if (household != null) {
      labels
        ..clear()
        ..addAll(household.people);
      if (personId != null && !labels.containsKey(personId))
        throw StateError('Unknown family member');
    }
    final selected = snapshot.documents
        .where(
          (doc) =>
              (personId == null || doc.personIds.contains(personId)) &&
              (doc.name.toLowerCase().contains(normalized) ||
                  (doc.customTypeName?.toLowerCase().contains(normalized) ??
                      false) ||
                  doc.personIds.any(
                    (id) =>
                        (labels[id] ?? '').toLowerCase().contains(normalized),
                  )),
        )
        .map(ExperimentalStoredDocument._)
        .toList();
    selected.sort((a, b) {
      final date = a.createdAtUtc.compareTo(b.createdAtUtc);
      final order = date != 0 ? date : _hex(a._id).compareTo(_hex(b._id));
      return newestFirst ? -order : order;
    });
    session.check();
    await session.requireHead(snapshot.head);
    return ExperimentalDocumentList._(
      snapshot.head,
      selected,
      household,
      snapshot.trips,
      snapshot.recovery,
    );
  } finally {
    session.close();
  }
}

/// Removes only the current catalog reference. Old snapshots/payloads stay on disk
/// for an explicitly admitted retention/GC policy; this is not secure erasure.
Future<void> deleteExperimentalDocument({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List documentId,
  required Uint8List expectedHead,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) async {
  if (documentId.length != 16 ||
      documentId.every((b) => b == 0) ||
      expectedHead.length != ExperimentalWalletCatalogSession.headBytes)
    throw ArgumentError('Delete context bounds');
  final selected = Uint8List.fromList(documentId);
  return _rewriteExperimentalWallet(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
    store: store,
    expectedHead: expectedHead,
    registerKeyRevocation: registerKeyRevocation,
    rewrite: (documents, household, trips) {
      final remaining = documents
          .where((doc) => !sodium.memcmp(doc.documentId, selected))
          .toList();
      if (remaining.length != documents.length - 1)
        throw StateError('Document missing; refresh before delete');
      final preferences = household?.profile.preferences;
      return (
        documents: remaining,
        household: preferences == null
            ? household
            : household!.withProfile(
                household.profile.copyWith(
                  preferences: preferences.withoutDocument(_hex(selected)),
                ),
              ),
        trips: trips?.withoutDocument(
          _hex(selected),
          changedAtUtc: DateTime.now().toUtc(),
        ),
      );
    },
  );
}

/// Atomically encrypt profile/family metadata in the same catalog head as all
/// active references. This does not sign in a provider or delete retained history.
/// Atomic name/owner edit; preserve creation, keys/assets/links and record Updated.
Future<void> renameExperimentalDocument({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List expectedHead,
  required Uint8List documentId,
  required String name,
  Set<String>? personIds,
  bool updateReminder = false,
  DocumentReminderDraft? reminder,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) {
  if (documentId.length != 16 || name.trim().isEmpty)
    throw ArgumentError('Document rename bounds');
  final selectedPeople = personIds == null ? null : Set<String>.of(personIds);
  final id = _hex(Uint8List.fromList(documentId)), chosen = name.trim();
  return _rewriteExperimentalWallet(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
    store: store,
    expectedHead: expectedHead,
    registerKeyRevocation: registerKeyRevocation,
    rewrite: (documents, household, trips) {
      if (!documents.any((doc) => _hex(doc.documentId) == id))
        throw StateError('Document changed');
      final original = documents.singleWhere(
        (doc) => _hex(doc.documentId) == id,
      );
      var nextHousehold = household;
      if (updateReminder) {
        if (reminder != null && !original.kind.supportsDocumentReminder)
          throw ArgumentError('Document kind has no reminder');
        final prior =
            household ??
            ExperimentalPrivateHousehold(profile: ExperimentalPrivateProfile());
        var preferences =
            prior.profile.preferences ?? ExperimentalUserPreferences();
        preferences = reminder == null
            ? preferences.withoutDocument(id)
            : preferences.withExpiry(
                DocumentExpiryReminder.fromDraft(
                  documentId: id,
                  sourceAssetIds: original.assets.map((a) => _hex(a.payloadId)),
                  draft: reminder,
                ),
              );
        if (reminder?.enablePhoneNotifications != null)
          preferences = preferences.copyWith(
            phoneNotificationsRequested: reminder!.enablePhoneNotifications,
          );
        nextHousehold = prior.withProfile(
          prior.profile.copyWith(preferences: preferences),
        );
      }
      final changed =
          updateReminder ||
          chosen != original.name ||
          (selectedPeople != null &&
              (selectedPeople.length != original.personIds.length ||
                  !selectedPeople.containsAll(original.personIds)));
      final now = DateTime.now().toUtc();
      final floor = original.updatedAtUtc ?? original.createdAtUtc;
      final updated = changed
          ? (now.isBefore(floor) ? floor : now)
          : original.updatedAtUtc;
      if (selectedPeople != null) {
        ExperimentalDocumentDraft(
          id: id,
          kind: original.kind,
          name: chosen,
          personIds: selectedPeople,
        );
        final known = household?.personIds ?? {'self'};
        if (!known.containsAll(selectedPeople))
          throw StateError('Unknown family member');
      }
      return (
        documents: [
          for (final doc in documents)
            if (_hex(doc.documentId) != id)
              doc
            else
              ExperimentalCatalogDocument(
                documentId: doc.documentId,
                name: chosen,
                kind: doc.kind,
                createdAtUtc: doc.createdAtUtc,
                updatedAtUtc: updated,
                personIds: selectedPeople ?? doc.personIds,
                assets: doc.assets,
                customTypeName: doc.customTypeName,
              ),
        ],
        household: nextHousehold,
        trips: trips,
      );
    },
  );
}

Future<void> updateExperimentalPrivateHousehold({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List expectedHead,
  required ExperimentalPrivateHousehold household,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) => _rewriteExperimentalWallet(
  sodium: sodium,
  rootKey: rootKey,
  vaultId: vaultId,
  store: store,
  expectedHead: expectedHead,
  registerKeyRevocation: registerKeyRevocation,
  rewrite: (documents, previous, trips) {
    household.requireReferences(documents.map((doc) => doc.personIds));
    return (documents: documents, household: household, trips: trips);
  },
);

/// Trip metadata and links share the catalog's exact-head publication boundary.
Future<void> putExperimentalPrivateTrip({
  bool? phoneNotificationsRequested,
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List expectedHead,
  required ExperimentalPrivateTrip trip,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) => _rewriteExperimentalWallet(
  sodium: sodium,
  rootKey: rootKey,
  vaultId: vaultId,
  store: store,
  expectedHead: expectedHead,
  registerKeyRevocation: registerKeyRevocation,
  rewrite: (documents, household, trips) => (
    documents: documents,
    household: phoneNotificationsRequested == null
        ? household
        : (household ??
                  ExperimentalPrivateHousehold(
                    profile: ExperimentalPrivateProfile(),
                  ))
              .withProfile(
                (household?.profile ?? ExperimentalPrivateProfile()).copyWith(
                  preferences:
                      (household?.profile.preferences ??
                              ExperimentalUserPreferences())
                          .copyWith(
                            phoneNotificationsRequested:
                                phoneNotificationsRequested,
                          ),
                ),
              ),
    trips: (trips ?? ExperimentalPrivateTrips([])).put(trip),
  ),
);

/// Unlink a trip only; its documents and all retained bytes remain untouched.
Future<void> deleteExperimentalPrivateTrip({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List expectedHead,
  required String tripId,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) => _rewriteExperimentalWallet(
  sodium: sodium,
  rootKey: rootKey,
  vaultId: vaultId,
  store: store,
  expectedHead: expectedHead,
  registerKeyRevocation: registerKeyRevocation,
  rewrite: (documents, household, trips) => (
    documents: documents,
    household: household,
    trips: (trips ?? ExperimentalPrivateTrips([])).remove(tripId),
  ),
);

/// Append the immutable public envelope inside root-encrypted catalog metadata.
/// Installed catalog and every asset are verified before CAS, then head readback
/// confirms the exact result. Unknown publication never retries or deletes data.
Future<void> registerExperimentalRecoveryEnvelope({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List expectedHead,
  required ExperimentalRecoveryRegistration registration,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) => _rewriteExperimentalWallet(
  sodium: sodium,
  rootKey: rootKey,
  vaultId: vaultId,
  store: store,
  expectedHead: expectedHead,
  registerKeyRevocation: registerKeyRevocation,
  rewrite: (documents, household, trips) =>
      (documents: documents, household: household, trips: trips),
  rewriteRecovery: (previous) =>
      (previous ??
              ExperimentalRecoveryRegistry(
                vaultId: vaultId,
                registrations: const [],
              ))
          .add(registration),
);

typedef _CatalogRewrite =
    ({
      List<ExperimentalCatalogDocument> documents,
      ExperimentalPrivateHousehold? household,
      ExperimentalPrivateTrips? trips,
    })
    Function(
      List<ExperimentalCatalogDocument> documents,
      ExperimentalPrivateHousehold? previous,
      ExperimentalPrivateTrips? trips,
    );

Future<void> _rewriteExperimentalWallet({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List expectedHead,
  required void Function(void Function()? revoke) registerKeyRevocation,
  required _CatalogRewrite rewrite,
  ExperimentalRecoveryRegistry Function(ExperimentalRecoveryRegistry?)?
  rewriteRecovery,
}) async {
  if (expectedHead.length != ExperimentalWalletCatalogSession.headBytes)
    throw ArgumentError('Metadata context bounds');
  final expected = Uint8List.fromList(expectedHead);
  final session = _Session(store, registerKeyRevocation);
  var publicationAttempted = false;
  try {
    session.begin();
    final current = await store.readHead();
    session.check();
    if (current == null || !sodium.memcmp(current, expected))
      throw StateError('Wallet changed; refresh before change');
    if (current.length == 129 && current[4] == 2) {
      await _rewritePagedWallet(
        sodium: sodium,
        rootKey: rootKey,
        vaultId: vaultId,
        session: session,
        expected: expected,
        rewrite: rewrite,
        rewriteRecovery: rewriteRecovery,
        beforePublication: () => publicationAttempted = true,
      );
      return;
    }
    session.keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vaultId,
    );
    final budget = await requireExperimentalHistoryCapacity(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vaultId,
      head: current,
      readObject: store.readObject,
      checkActive: session.check,
      registerKeyRevocation: (callback) {
        session.budgetRevocation = callback;
        if (!session.active) callback?.call();
      },
    );
    session.check();
    final head = session.keys!.openHead(current);
    final opened = session.keys!.openCatalog(
      head,
      await session.catalog(head.catalogId),
    );
    final original = session.keys!.documents(opened);
    final previousRecovery = session.keys!.recovery(opened);
    final recovery = rewriteRecovery == null
        ? previousRecovery
        : rewriteRecovery(previousRecovery);
    final replacement = rewrite(
      original,
      session.keys!.household(opened),
      session.keys!.trips(opened),
    );
    final occupied = <String>{
      _hex(head.catalogId),
      _hex(head.snapshotId),
      _hex(vaultId),
      if (recovery != null)
        for (final entry in recovery.entries) _hex(entry.envelopeId),
      for (final doc in original) _hex(doc.documentId),
      for (final doc in original)
        for (final asset in doc.assets) _hex(asset.payloadId),
    };
    Uint8List fresh() {
      for (var i = 0; i < 8; i++) {
        final value = sodium.randombytes.buf(16);
        if (value.any((b) => b != 0) &&
            !budget.containsIdentity(value) &&
            occupied.add(_hex(value)))
          return value;
      }
      throw StateError('Cannot allocate catalog identity');
    }

    session.candidate = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vaultId,
    );
    final catalogId = fresh();
    final sealed = session.candidate!.seal(
      previousHead: current,
      household: replacement.household,
      trips: replacement.trips,
      recovery: recovery,
      snapshotId: fresh(),
      catalogId: catalogId,
      documents: replacement.documents,
    );
    budget.remainingCiphertextBytes(catalogBytes: sealed.catalog.length);
    await store.installObject(catalogId, Stream.value(sealed.catalog));
    session.check();
    final installed = session.candidate!.openCatalog(
      session.candidate!.openHead(sealed.head),
      await session.catalog(catalogId),
    );
    final proof = await session.candidate!.verifyAll(
      installed,
      readCiphertext: store.readObject,
      createQuarantine: _Discard.new,
    );
    session.check();
    publicationAttempted = true;
    final next = session.candidate!.headForCommit(proof, sealed.head);
    await store.commitHead(current, next);
    session.check();
    final actual = await store.readHead();
    session.check();
    if (actual == null || !sodium.memcmp(actual, next))
      throw StateError('Metadata change requires reconciliation');
  } catch (error) {
    if (publicationAttempted && error is! ExperimentalCommitOutcomeUnknown)
      throw ExperimentalCommitOutcomeUnknown(error);
    rethrow;
  } finally {
    try {
      session.close();
    } catch (error) {
      if (publicationAttempted) throw ExperimentalCommitOutcomeUnknown(error);
      rethrow;
    }
  }
}

Future<void> _rewritePagedWallet({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required _Session session,
  required Uint8List expected,
  required _CatalogRewrite rewrite,
  ExperimentalRecoveryRegistry Function(ExperimentalRecoveryRegistry?)?
  rewriteRecovery,
  required void Function() beforePublication,
}) async {
  final opened = await session.readCurrent(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
  );
  session.check();
  if (!_sameHead(opened.head, expected))
    throw StateError('Wallet changed; refresh before change');
  final keys = session.paged!, snapshot = session.pagedSnapshot!;
  void register(void Function()? callback) {
    session.budgetRevocation = callback;
    if (!session.active) callback?.call();
  }

  final previous = await keys.verifySnapshot(
    snapshot,
    legacyRootKey: rootKey,
    registerKeyRevocation: register,
  );
  session.check();
  if (previous.historySnapshots >= 128)
    throw const ExperimentalHistoryCapacityReached();
  final replacement = rewrite(opened.documents, opened.household, opened.trips);
  final registry = rewriteRecovery == null
      ? opened.recovery
      : rewriteRecovery(opened.recovery);
  final occupied = {
    for (final object in previous.objects) _hex(object.objectId),
  };
  Uint8List next() {
    session.check();
    final id = sodium.randombytes.buf(16);
    if (!occupied.add(_hex(id)))
      throw StateError('New metadata identity collision');
    return id;
  }

  final candidate = keys.mutateSnapshot(
    snapshot: snapshot,
    documents: replacement.documents,
    household: replacement.household,
    replaceHousehold: true,
    trips: replacement.trips,
    replaceTrips: true,
    recovery: registry,
    replaceRecovery: true,
    updatedAtUtc: DateTime.now().toUtc(),
    nextObjectId: next,
  );
  for (final object in candidate.objects) {
    await session.store.installObject(
      object.objectId,
      Stream.value(object.ciphertext),
    );
    session.check();
  }
  final installed = await keys.openSnapshot(
    head: candidate.head,
    source: session.store,
  );
  session.check();
  try {
    final proof = await keys.verifySnapshot(
      installed,
      legacyRootKey: rootKey,
      registerKeyRevocation: register,
    );
    session.check();
    await session.requireHead(expected);
    try {
      await keys.publishSnapshot(
        proof,
        store: session.store,
        expectedHead: expected,
        checkCurrent: session.check,
      );
      beforePublication();
    } on ExperimentalCommitOutcomeUnknown {
      beforePublication();
      rethrow;
    }
    session.check();
  } finally {
    installed.close();
  }
}

bool _sameHead(Uint8List a, Uint8List b) =>
    a.length == b.length && _hex(a) == _hex(b);
