part of '../experimental_wallet_documents.dart';

/// Complete key-free metadata traversal of one exact head, not payload/history
/// authentication or publication authority. A sink must remain incomplete until
/// this future succeeds; early batches may precede a later failure/cancellation.
final class ExperimentalWalletProjectionReceipt {
  ExperimentalWalletProjectionReceipt._(
    Uint8List head,
    this.recordCount,
    this.metadata,
  ) : _head = Uint8List.fromList(head);
  final Uint8List _head;
  final int recordCount;
  final ExperimentalPagedReadMetadata metadata;
  Uint8List get head => Uint8List.fromList(_head);
}

Future<ExperimentalWalletProjectionReceipt> projectExperimentalPagedWallet({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List reviewedHead,
  required Future<void> Function(List<ExperimentalStoredDocument>) consumeBatch,
  required void Function(void Function()? revoke) registerKeyRevocation,
  int recordLimit = 100000,
}) async {
  final head = Uint8List.fromList(reviewedHead),
      session = _Session(store, registerKeyRevocation);
  try {
    session.begin();
    return await _projectPagedWallet(
      sodium: sodium,
      rootKey: rootKey,
      vaultId: vaultId,
      head: head,
      session: session,
      consumeBatch: consumeBatch,
      recordLimit: recordLimit,
    );
  } finally {
    session.close();
  }
}

Future<ExperimentalWalletProjectionReceipt> _projectPagedWallet({
  required SodiumSumo sodium,
  required SecureKey rootKey,
  required Uint8List vaultId,
  required Uint8List head,
  required _Session session,
  required int recordLimit,
  required Future<void> Function(List<ExperimentalStoredDocument>) consumeBatch,
}) async {
  if (head.length != 129 ||
      head[4] != 2 ||
      recordLimit < 1 ||
      recordLimit > 100000) {
    throw ArgumentError('Projection version/resource bounds');
  }
  session.check();
  session.paged = ExperimentalPagedWalletSession.open(
    sodium: sodium,
    rootKey: rootKey,
    vaultId: vaultId,
  );
  final directory = await session.paged!.openReadDirectory(
    head: head,
    source: session.store,
    checkCurrent: session.check,
  );
  try {
    if (directory.recordCount > recordLimit)
      throw const FormatException('Projection record budget');
    final metadata = await directory.readMetadata(),
        occupied = {...metadata.reservedIdentities};
    final people = metadata.household?.personIds ?? {'self'},
        kinds = <String, ExperimentalDocumentKind>{};
    var count = 0;
    for (var page = 0; page < directory.pageCount; page++) {
      session.check();
      final batch = await directory.withRecordPage(page, (opened) async {
        final result = <ExperimentalStoredDocument>[];
        for (final doc in opened.documents) {
          final id = _hex(doc.documentId);
          if (!occupied.add(id))
            throw const FormatException('Projection document collision');
          if (!people.containsAll(doc.personIds))
            throw const FormatException('Projection dangling owner');
          kinds[id] = doc.kind;
          for (final asset in doc.assets) {
            if (!occupied.add(_hex(asset.payloadId)))
              throw const FormatException('Projection payload collision');
          }
          result.add(ExperimentalStoredDocument._(doc));
          if (++count > recordLimit)
            throw const FormatException('Projection record budget');
        }
        return List<ExperimentalStoredDocument>.unmodifiable(result);
      });
      session.check();
      // No content key/page lease survives consumer IO or backpressure.
      await consumeBatch(batch);
      session.check();
      await session.requireHead(head);
    }
    if (count != directory.recordCount)
      throw const FormatException('Projection count mismatch');
    try {
      metadata.household?.profile.preferences?.requireDocuments(kinds);
      metadata.trips?.requireReferences(
        people: people,
        documents: kinds.keys.toSet(),
      );
    } on StateError {
      throw const FormatException('Projection dangling metadata reference');
    }
    await session.requireHead(head);
    session.check();
    return ExperimentalWalletProjectionReceipt._(head, count, metadata);
  } finally {
    directory.close();
  }
}
