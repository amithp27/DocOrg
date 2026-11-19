part of '../experimental_wallet_catalog.dart';

/// Adapter must hold one exact immutable source lease for both enumeration and
/// ciphertext reads; wrappers around unrelated namespaces are not admissible.
abstract interface class ExperimentalPagedMigrationSource
    implements ExperimentalCiphertextSource, ExperimentalPreservationSource {}

abstract interface class ExperimentalPagedMigrationStore
    implements
        ExperimentalSyntheticCiphertextStore,
        ExperimentalPreservationTarget {
  Stream<ExperimentalPreservationObject> enumerateObjects();
  Future<ExperimentalPreservationTarget> beginPreservation();
  Future<void> finishPreservation();
}

final class ExperimentalPagedMigrationResult {
  ExperimentalPagedMigrationResult._(
    this.fixtureId,
    Uint8List oldHead,
    Uint8List head,
    this.preservation,
  ) : _old = Uint8List.fromList(oldHead),
      _head = Uint8List.fromList(head);
  final String fixtureId;
  final Uint8List _old, _head;
  final ExperimentalPreservationCopyReceipt preservation;
  Uint8List get originalHead => Uint8List.fromList(_old);
  Uint8List get head => Uint8List.fromList(_head);
}

final class ExperimentalPagedMigrationNeedsReconciliation implements Exception {
  ExperimentalPagedMigrationNeedsReconciliation._(
    this.fixtureId,
    Uint8List head,
    this.cause,
  ) : _head = Uint8List.fromList(head);
  final String fixtureId;
  final Uint8List _head;
  final Object cause;
  Uint8List get expectedHead => Uint8List.fromList(_head);
  @override
  String toString() => 'Migration destination retained for reconciliation';
}

final class ExperimentalPagedMigrationCleanupRequired implements Exception {
  ExperimentalPagedMigrationCleanupRequired._(
    this._owners,
    this.cause,
    this.fixtureId,
    Uint8List? head,
  ) : _head = head == null ? null : Uint8List.fromList(head);
  final _LegacyOwners _owners;
  final Object cause;
  final String fixtureId;
  final Uint8List? _head;
  bool get publicationMayHaveOccurred => _head != null;
  Uint8List? get expectedHead =>
      _head == null ? null : Uint8List.fromList(_head);
  Future<void> Function()? _finishPreservation;
  Future<void> retryClose() async {
    Object? failure;
    StackTrace? trace;
    try {
      await _finishPreservation?.call();
      _finishPreservation = null;
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    try {
      _owners.close();
    } catch (error, stack) {
      failure ??= error;
      trace ??= stack;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  @override
  String toString() => 'Migration requires retained key cleanup';
}

/// Borrowed leases: caller must release/join both ports after return/failure.
/// Never deletes source/partial destination or adopts its enrollment. Publication
/// is permitted only in the distinct empty destination after preservation,
/// complete mixed-history verification and expected-head readback.
Future<ExperimentalPagedMigrationResult> migrateExperimentalLegacyToPaged({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required Uint8List reviewedHead,
  required ExperimentalPagedMigrationSource source,
  required ExperimentalPagedMigrationStore target,
  required DateTime createdAtUtc,
  required Uint8List Function() nextObjectId,
  required void Function() checkCurrent,
}) async {
  if (vaultId.length != 16 ||
      reviewedHead.length != 129 ||
      reviewedHead[4] != 1 ||
      identical(source, target) ||
      identical(source.storageScope, target.storageScope))
    throw ArgumentError('Distinct legacy migration scope required');
  final head = Uint8List.fromList(reviewedHead),
      vault = Uint8List.fromList(vaultId),
      owners = _LegacyOwners();
  var active = true, attempted = false, preservationActive = false;
  Uint8List? candidateHead;
  Object? failure;
  final previousSource = source.onRevoked, previousTarget = target.onRevoked;
  void check() {
    if (!active) throw StateError('Migration revoked');
    checkCurrent();
    if (!active) throw StateError('Migration revoked');
  }

  void revoke(void Function()? previous) {
    active = false;
    Object? error;
    try {
      owners.close();
    } catch (e) {
      error = e;
    }
    try {
      previous?.call();
    } catch (e) {
      error ??= e;
    }
    if (error != null)
      throw ExperimentalPagedMigrationCleanupRequired._(
        owners,
        error,
        target.fixtureId,
        attempted ? candidateHead : null,
      );
  }

  void revokeSource() => revoke(previousSource);
  void revokeTarget() => revoke(previousTarget);
  void Function()? childRevoke;
  void registerChild(void Function()? child) {
    if (childRevoke != null) owners._closers.remove(childRevoke);
    childRevoke = child;
    if (child != null) owners._closers.add(child);
  }

  Future<void> pin() async {
    check();
    final actual = await source.readHead();
    check();
    if (actual == null ||
        actual.length != head.length ||
        !sodium.memcmp(actual, head))
      throw StateError('Legacy source changed');
  }

  try {
    source.onRevoked = revokeSource;
    target.onRevoked = revokeTarget;
    check();
    await pin();
    await for (final _ in target.enumerateObjects()) {
      check();
      throw StateError('Migration destination contains objects');
    }
    check();
    if (await target.readHead() != null)
      throw StateError('Migration destination not empty');
    check();
    final paged = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    owners._closers.add(paged.close);
    final anchor = await paged.verifyLegacyAnchor(
      rootKey: rootKey,
      head: head,
      source: source,
      checkCurrent: check,
      registerKeyRevocation: registerChild,
    );
    check();
    final preservation = await target.beginPreservation();
    preservationActive = true;
    check();
    if (!identical(preservation.storageScope, target.storageScope))
      throw StateError('Foreign preservation destination');
    final copy = await copyExperimentalPreservationObjects(
      sodium: sodium,
      source: source,
      target: preservation,
      objectLimit: 100000,
      expectedHead: head,
      checkActive: check,
    );
    check();
    await target.finishPreservation();
    preservationActive = false;
    check();
    await pin();
    if (await target.readHead() != null)
      throw StateError('Migration destination changed');
    check();
    final targetAnchor = await paged.verifyLegacyAnchor(
      rootKey: rootKey,
      head: head,
      source: target,
      checkCurrent: check,
      registerKeyRevocation: registerChild,
    );
    check();
    final legacy = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vault,
    );
    owners._closers.add(legacy.close);
    final authenticated = legacy.openHead(head),
        bytes = await paged._readPage(
          authenticated.catalogId,
          anchor.objects
              .singleWhere(
                (o) =>
                    o.kind == ExperimentalPagedClosureKind.legacyCatalog &&
                    sodium.memcmp(o._id, authenticated.catalogId),
              )
              .ciphertextBytes,
          source.readObject,
        );
    check();
    final opened = legacy.openCatalog(authenticated, bytes);
    final reserved = {
      ...targetAnchor._roles.keys,
      for (final object in copy.objects) _hex(object.object.id),
    };
    Uint8List next() {
      check();
      final id = _copyCatalogId(nextObjectId());
      check();
      if (!reserved.add(_hex(id)))
        throw const FormatException('Migration object identity collision');
      return id;
    }

    final candidate = paged.buildSnapshot(
      documents: legacy.documents(opened),
      household: legacy.household(opened),
      trips: legacy.trips(opened),
      recovery: legacy.recovery(opened),
      parentHead: head,
      legacyAnchor: targetAnchor,
      createdAtUtc: createdAtUtc,
      nextObjectId: next,
    );
    legacy.close();
    owners._closers.remove(legacy.close);
    check();
    candidateHead = candidate.head;
    for (final object in candidate.objects) {
      await target.installObject(
        object.objectId,
        Stream.value(object.ciphertext),
      );
      check();
    }
    final snapshot = await paged.openSnapshot(
      head: candidate.head,
      source: target,
    );
    owners._closers.add(snapshot.close);
    check();
    final proof = await paged.verifySnapshot(
      snapshot,
      legacyAnchor: targetAnchor,
      historyLimit: ExperimentalPagedManifest.maxHistorySnapshots,
    );
    check();
    await pin();
    try {
      await paged.publishRestoredSnapshot(
        proof,
        store: target,
        checkCurrent: check,
      );
      attempted = true;
    } on ExperimentalCommitOutcomeUnknown {
      attempted = true;
      rethrow;
    }
    check();
    await pin();
    return ExperimentalPagedMigrationResult._(
      target.fixtureId,
      head,
      candidate.head,
      copy,
    );
  } catch (error) {
    failure = error;
    if (attempted && candidateHead != null)
      throw ExperimentalPagedMigrationNeedsReconciliation._(
        target.fixtureId,
        candidateHead,
        error,
      );
    rethrow;
  } finally {
    active = false;
    Object? cleanup;
    try {
      if (preservationActive) {
        await target.finishPreservation();
        preservationActive = false;
      }
    } catch (error) {
      cleanup = error;
    }
    try {
      owners.close();
    } catch (error) {
      cleanup ??= error;
    }
    if (identical(source.onRevoked, revokeSource))
      source.onRevoked = previousSource;
    if (identical(target.onRevoked, revokeTarget))
      target.onRevoked = previousTarget;
    if (cleanup != null) {
      final held = ExperimentalPagedMigrationCleanupRequired._(
        owners,
        failure ?? cleanup,
        target.fixtureId,
        attempted ? candidateHead : null,
      );
      if (preservationActive)
        held._finishPreservation = target.finishPreservation;
      throw held;
    }
  }
}
