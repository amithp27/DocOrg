part of '../experimental_wallet_catalog.dart';

extension ExperimentalPagedTraversalPublication
    on ExperimentalPagedWalletSession {
  /// Full streaming verification only; selected View/projection tokens cannot
  /// reach this API. Candidate must extend the exact reviewed published anchor.
  Future<void> publishTraversal(
    ExperimentalVerifiedPagedTraversal proof, {
    required ExperimentalSyntheticCiphertextStore store,
    required Uint8List? expectedHead,
    required void Function() checkCurrent,
  }) => _publishTraversal(
    proof,
    store: store,
    expectedHead: expectedHead,
    checkCurrent: checkCurrent,
    restoring: false,
  );

  /// Separate isolated restore/migration admission. Caller must have accepted
  /// full archive EOF/descriptors or byte-preserving migration before calling.
  Future<void> publishRestoredTraversal(
    ExperimentalVerifiedPagedTraversal proof, {
    required ExperimentalSyntheticCiphertextStore store,
    required void Function() checkCurrent,
  }) => _publishTraversal(
    proof,
    store: store,
    expectedHead: null,
    checkCurrent: checkCurrent,
    restoring: true,
  );

  Future<void> _publishTraversal(
    ExperimentalVerifiedPagedTraversal proof, {
    required ExperimentalSyntheticCiphertextStore store,
    required Uint8List? expectedHead,
    required void Function() checkCurrent,
    required bool restoring,
  }) async {
    final expected = expectedHead == null
        ? null
        : Uint8List.fromList(expectedHead);
    if (expected != null && expected.length != 129)
      throw ArgumentError('Traversal expected head bounds');
    void check() {
      _checkActive();
      requireTraversal(
        proof,
        source: store,
        head: proof._head,
        publishedHead: expected,
      );
      checkCurrent();
      requireTraversal(
        proof,
        source: store,
        head: proof._head,
        publishedHead: expected,
      );
    }

    bool same(Uint8List? a, Uint8List? b) => a == null
        ? b == null
        : b != null && a.length == b.length && _sodium.memcmp(a, b);
    check();
    if (!restoring &&
        ((expected != null && expected[4] != 2) ||
            !same(proof._parent, expected)))
      throw StateError('Traversal publication must extend exact paged parent');
    final before = await store.readHead();
    check();
    if (!same(before, expected))
      throw StateError('Stale traversal publication');
    final next = Uint8List.fromList(proof._head);
    try {
      await store.commitHead(
        expected == null ? null : Uint8List.fromList(expected),
        next,
      );
      check();
      final after = await store.readHead();
      check();
      if (!same(after, proof._head))
        throw StateError('Traversal publication readback differs');
    } catch (error) {
      throw ExperimentalCommitOutcomeUnknown(error);
    }
  }
}
