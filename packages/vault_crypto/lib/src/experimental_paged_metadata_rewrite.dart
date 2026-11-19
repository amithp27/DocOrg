part of '../experimental_wallet_documents.dart';

Future<void> _rewritePagedWallet({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required _Session session,
  required Uint8List expected,
  required _CatalogRewrite rewrite,
  required Uint8List? selectedDocumentId,
  ExperimentalRecoveryRegistry Function(ExperimentalRecoveryRegistry?)?
  rewriteRecovery,
  required void Function() beforePublication,
}) async {
  session.check();
  final keys = session.paged = ExperimentalPagedWalletSession.open(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
  );
  void register(void Function()? callback) {
    session.budgetRevocation = callback;
    if (!session.active) callback?.call();
  }

  final previous = await keys.verifyTraversal(
    head: expected,
    publishedHead: expected,
    source: session.store,
    checkCurrent: session.check,
    legacyRootKey: rootKey,
    registerKeyRevocation: register,
    objectLimit: 16384,
  );
  session.check();
  if (previous.historySnapshots >=
      ExperimentalPagedManifest.maxHistorySnapshots)
    throw const ExperimentalHistoryCapacityReached();
  final directory = await keys.openReadDirectory(
    head: expected,
    source: session.store,
    checkCurrent: session.check,
  );
  try {
    final metadata = previous.metadata;
    void validate(List<ExperimentalCatalogDocument> docs) {
      if (selectedDocumentId == null) {
        if (docs.isNotEmpty)
          throw StateError('Metadata rewrite introduced documents');
      } else if (docs.length > 1 ||
          (docs.isNotEmpty &&
              !sodium.memcmp(docs.single.documentId, selectedDocumentId)))
        throw StateError('Targeted rewrite changed another identity');
    }

    Future<
      ({
        ExperimentalPrivateHousehold? household,
        ExperimentalPrivateTrips? trips,
      })
    >
    plan() async {
      if (selectedDocumentId == null) {
        final result = rewrite(const [], metadata.household, metadata.trips);
        validate(result.documents);
        return (household: result.household, trips: result.trips);
      }
      return directory.withDocument(selectedDocumentId, (doc) async {
        final result = rewrite([doc], metadata.household, metadata.trips);
        validate(result.documents);
        // Keyed records never leave this page callback.
        return (household: result.household, trips: result.trips);
      });
    }

    final replacement = await plan();
    session.check();
    final registry = rewriteRecovery == null
        ? metadata.recovery
        : rewriteRecovery(metadata.recovery);
    final occupied = previous.identityRoles.keys.toSet();
    Uint8List next() {
      session.check();
      final id = sodium.randombytes.buf(16);
      if (!occupied.add(_hex(id)))
        throw StateError('New metadata identity collision');
      return id;
    }

    final candidate = await keys.mutateDirectory(
      directory: directory,
      baseline: previous,
      documentId: selectedDocumentId,
      change: selectedDocumentId == null
          ? null
          : (doc) {
              final result = rewrite(
                [doc!],
                metadata.household,
                metadata.trips,
              );
              validate(result.documents);
              return result.documents.isEmpty ? null : result.documents.single;
            },
      household: replacement.household,
      replaceHousehold: true,
      trips: replacement.trips,
      replaceTrips: true,
      recovery: registry,
      replaceRecovery: true,
      updatedAtUtc: DateTime.now().toUtc(),
      nextObjectId: next,
    );
    session.check();
    for (final object in candidate.objects) {
      await session.store.installObject(
        object.objectId,
        Stream.value(object.ciphertext),
      );
      session.check();
    }
    final complete = await keys.verifyTraversal(
      head: candidate.head,
      publishedHead: expected,
      source: session.store,
      checkCurrent: session.check,
      legacyRootKey: rootKey,
      registerKeyRevocation: register,
      objectLimit: 16384,
    );
    session.check();
    await session.requireHead(expected);
    try {
      await keys.publishTraversal(
        complete,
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
    directory.close();
  }
}
