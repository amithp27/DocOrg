import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'support/paged_snapshot_fixture.dart';
import 'experimental_paged_records_test.dart' show CopyFaultSodium;

final class PayloadHookStore implements ExperimentalSyntheticCiphertextStore {
  PayloadHookStore(this.inner, this.beforePayload);
  final PagedMemoryStore inner;
  final void Function() beforePayload;
  int payloadChunks = 0;
  @override
  String get fixtureId => inner.fixtureId;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? callback) => inner.onRevoked = callback;
  @override
  Future<Uint8List?> readHead() => inner.readHead();
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final payload =
        ByteData.sublistView(id).getUint32(12, Endian.big) == 100000;
    await for (final bytes in inner.readObject(id)) {
      if (payload) {
        payloadChunks++;
        beforePayload();
      }
      yield bytes;
    }
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      inner.installObject(id, bytes);
  @override
  Future<void> commitHead(Uint8List? old, Uint8List next) =>
      inner.commitHead(old, next);
  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() => inner.close();
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  final sessions = <ExperimentalPagedWalletSession>[];
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    fixture = PagedFixture(sodium);
    store = PagedMemoryStore();
  });
  tearDown(() {
    for (final s in sessions) s.close();
    sessions.clear();
    fixture.close();
  });
  ExperimentalPagedWalletSession session({int keyBudget = 128}) {
    final s = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: keyBudget,
    );
    sessions.add(s);
    return s;
  }

  Future<ExperimentalPagedSnapshotCandidate> seed(
    ExperimentalPagedWalletSession s,
    int count,
  ) async {
    final docs = await fixture.documents(count);
    final c = s.buildSnapshot(
      documents: docs,
      createdAtUtc: DateTime.utc(2026),
      nextObjectId: fixture.nextId,
    );
    await fixture.installPayloads(store);
    await fixture.install(store, c);
    fixture.releaseInputKeys();
    return c;
  }

  test('full 10000 original verification fits 128-key budget without input keys', () async {
    final s = session(), c = await seed(s, 10000);
    store.head = c.head;
    final clock = Stopwatch()..start();
    final proof = await s.verifyTraversal(
      head: c.head,
      publishedHead: c.head,
      source: store,
      checkCurrent: () {},
    );
    clock.stop();
    expect(proof.recordCount, 10000);
    expect(proof.historySnapshots, 1);
    expect(
      proof.objects.where(
        (o) => o.kind == ExperimentalPagedClosureKind.payload,
      ),
      hasLength(10000),
    );
    expect(
      proof.identityRoles.values.where((role) => role == 'document'),
      hasLength(10000),
    );
    s.requireTraversal(
      proof,
      source: store,
      head: c.head,
      publishedHead: c.head,
    );
    expect(() => proof.identityRoles['x'] = 'document', throwsUnsupportedError);
    print(
      'FULL_TRAVERSAL originals=10000 key_budget=128 us=${clock.elapsedMicroseconds} provider=memory',
    );
  }, timeout: Timeout(Duration(minutes: 2)));
  test(
    'closure agrees with eager verifier and pins empty destination',
    () async {
      final s = session(keyBudget: 512), c = await seed(s, 129);
      final eager = await s.openSnapshot(head: c.head, source: store);
      try {
        final old = await s.verifySnapshot(eager),
            fresh = await s.verifyTraversal(
              head: c.head,
              publishedHead: null,
              source: store,
              checkCurrent: () {},
            );
        expect(fresh.recordCount, 129);
        expect(fresh.parentHead, isNull);
        expect(
          {
            for (final o in fresh.objects)
              pagedHex(o.objectId): [
                o.kind,
                o.ciphertextBytes,
                pagedHex(o.digest),
              ],
          },
          {
            for (final o in old.objects)
              pagedHex(o.objectId): [
                o.kind,
                o.ciphertextBytes,
                pagedHex(o.digest),
              ],
          },
        );
        expect(
          () => s.requireTraversal(
            fresh,
            source: store,
            head: c.head,
            publishedHead: c.head,
          ),
          throwsStateError,
        );
      } finally {
        eager.close();
      }
    },
  );
  test(
    'candidate and ancestor pin latest published head without relaxing reads',
    () async {
      final s = session(keyBudget: 512), c = await seed(s, 129);
      store.head = c.head;
      final old = await s.openSnapshot(head: c.head, source: store);
      final candidate = s.renameDocument(
        snapshot: old,
        documentId: pagedId(1000),
        name: 'Changed',
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      old.close();
      await fixture.install(store, candidate);
      final proof = await s.verifyTraversal(
        head: candidate.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      );
      expect(proof.historySnapshots, 2);
      expect(proof.parentHead, c.head);
      store.head = candidate.head;
      final ancestor = await s.verifyTraversal(
        head: c.head,
        publishedHead: candidate.head,
        source: store,
        checkCurrent: () {},
      );
      expect(ancestor.historySnapshots, 1);
      await expectLater(
        s.openReadDirectory(head: c.head, source: store, checkCurrent: () {}),
        throwsStateError,
      );
    },
  );
  test('missing and corrupted originals refuse full proof', () async {
    final s = session(), c = await seed(s, 129);
    store.head = c.head;
    final id = pagedHex(pagedId(100128)), saved = store.objects.remove(id)!;
    await expectLater(
      s.verifyTraversal(
        head: c.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    store.objects[id] = Uint8List.fromList(saved)..[saved.length - 1] ^= 1;
    await expectLater(
      s.verifyTraversal(
        head: c.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsA(anyOf(isA<FormatException>(), isA<SodiumException>())),
    );
  });
  test(
    'resource exhaustion, foreign owner/source and revocation refuse',
    () async {
      final s = session(), c = await seed(s, 129);
      store.head = c.head;
      await expectLater(
        s.verifyTraversal(
          head: c.head,
          publishedHead: c.head,
          source: store,
          checkCurrent: () {},
          objectLimit: 1,
        ),
        throwsFormatException,
      );
      final proof = await s.verifyTraversal(
        head: c.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      );
      expect(
        () => session().requireTraversal(
          proof,
          source: store,
          head: c.head,
          publishedHead: c.head,
        ),
        throwsStateError,
      );
      expect(
        () => s.requireTraversal(
          proof,
          source: PagedMemoryStore(),
          head: c.head,
          publishedHead: c.head,
        ),
        throwsStateError,
      );
      s.close();
      expect(
        () => s.requireTraversal(
          proof,
          source: store,
          head: c.head,
          publishedHead: c.head,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'external cancellation stops at first payload chunk, not end of leaf',
    () async {
      final s = session(),
          docs = await fixture.documents(
            1,
            plaintextStreamFor: (_) =>
                Stream.fromIterable(List.generate(3, (_) => Uint8List(65536))),
          );
      final candidate = s.buildSnapshot(
        documents: docs,
        createdAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      await fixture.installPayloads(store);
      await fixture.install(store, candidate);
      fixture.releaseInputKeys();
      store.head = candidate.head;
      var active = true;
      final hooked = PayloadHookStore(store, () {
        active = false;
      });
      await expectLater(
        s.verifyTraversal(
          head: candidate.head,
          publishedHead: candidate.head,
          source: hooked,
          checkCurrent: () {
            if (!active) throw StateError('Generated authority revoked');
          },
        ),
        throwsStateError,
      );
      expect(hooked.payloadChunks, 1);
      active = true;
      final retry = await s.verifyTraversal(
        head: candidate.head,
        publishedHead: candidate.head,
        source: store,
        checkCurrent: () {},
      );
      expect(retry.recordCount, 1);
    },
  );
  test('anchor change and callback revocation refuse partial proof', () async {
    final s = session(), c = await seed(s, 129);
    store.head = c.head;
    var calls = 0;
    store.beforeReadHead = () {
      if (++calls == 7) store.head = null;
    };
    await expectLater(
      s.verifyTraversal(
        head: c.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    store.beforeReadHead = null;
    store.head = c.head;
    calls = 0;
    await expectLater(
      s.verifyTraversal(
        head: c.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {
          if (++calls == 20) s.close();
        },
      ),
      throwsStateError,
    );
  });
  test(
    'streaming complete proof publishes initial and append with exact parent',
    () async {
      final s = session(keyBudget: 512), c = await seed(s, 129);
      final first = await s.verifyTraversal(
        head: c.head,
        publishedHead: null,
        source: store,
        checkCurrent: () {},
      );
      await s.publishTraversal(
        first,
        store: store,
        expectedHead: null,
        checkCurrent: () {},
      );
      final old = await s.openSnapshot(head: c.head, source: store);
      final edit = s.renameDocument(
        snapshot: old,
        documentId: pagedId(1000),
        name: 'Published change',
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      old.close();
      await fixture.install(store, edit);
      final proof = await s.verifyTraversal(
        head: edit.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      );
      await expectLater(
        s.publishTraversal(
          proof,
          store: store,
          expectedHead: null,
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      final expected = Uint8List.fromList(c.head);
      await s.publishTraversal(
        proof,
        store: store,
        expectedHead: expected,
        checkCurrent: () {
          expected[0] ^= 1;
        },
      );
      expect(store.head, edit.head);
      expect(store.commits, 2);
      await expectLater(
        s.publishTraversal(
          proof,
          store: store,
          expectedHead: c.head,
          checkCurrent: () {},
        ),
        throwsStateError,
      );
    },
  );
  test('foreign proof and precommit revocation never commit; postcommit error is uncertain', () async {
    final s = session(), c = await seed(s, 1);
    final proof = await s.verifyTraversal(
      head: c.head,
      publishedHead: null,
      source: store,
      checkCurrent: () {},
    );
    final foreign = PagedMemoryStore()..objects.addAll(store.objects);
    await expectLater(
      s.publishTraversal(
        proof,
        store: foreign,
        expectedHead: null,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    expect(foreign.commits, 0);
    var active = true;
    store.beforeReadHead = () {
      active = false;
    };
    await expectLater(
      s.publishTraversal(
        proof,
        store: store,
        expectedHead: null,
        checkCurrent: () {
          if (!active) throw StateError('Revoked');
        },
      ),
      throwsStateError,
    );
    expect(store.commits, 0);
    store.beforeReadHead = null;
    store.failAfterCommit = true;
    final before = {
      for (final e in store.objects.entries) e.key: Uint8List.fromList(e.value),
    };
    await expectLater(
      s.publishTraversal(
        proof,
        store: store,
        expectedHead: null,
        checkCurrent: () {},
      ),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    expect(store.head, c.head);
    expect(store.objects, before);
  });
  test(
    'restored historical parent requires separate isolated publication',
    () async {
      final s = session(keyBudget: 512), c = await seed(s, 3);
      store.head = c.head;
      final old = await s.openSnapshot(head: c.head, source: store);
      final edit = s.renameDocument(
        snapshot: old,
        documentId: pagedId(1000),
        name: 'Restored history',
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      old.close();
      await fixture.install(store, edit);
      // Generated already-copied destination fixture; not native adoption evidence.
      final destination = PagedMemoryStore()..objects.addAll(store.objects);
      final proof = await s.verifyTraversal(
        head: edit.head,
        publishedHead: null,
        source: destination,
        checkCurrent: () {},
      );
      expect(proof.historySnapshots, 2);
      await expectLater(
        s.publishTraversal(
          proof,
          store: destination,
          expectedHead: null,
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      expect(destination.commits, 0);
      await s.publishRestoredTraversal(
        proof,
        store: destination,
        checkCurrent: () {},
      );
      expect(destination.head, edit.head);
      expect(store.head, c.head);
    },
  );
  test('retired document cannot become child snapshot and deleted old payload remains required', () async {
    final s = session(), c = await seed(s, 1);
    store.head = c.head;
    var first = true;
    final collision = s.buildSnapshot(
      documents: [],
      createdAtUtc: DateTime.utc(2026),
      parentHead: c.head,
      nextObjectId: () {
        if (first) {
          first = false;
          return pagedId(1000);
        }
        return fixture.nextId();
      },
    );
    await fixture.install(store, collision);
    await expectLater(
      s.verifyTraversal(
        head: collision.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsFormatException,
    );
    final deletion = s.buildSnapshot(
      documents: [],
      createdAtUtc: DateTime.utc(2026),
      parentHead: c.head,
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, deletion);
    final preserved = await s.verifyTraversal(
      head: deletion.head,
      publishedHead: c.head,
      source: store,
      checkCurrent: () {},
    );
    expect(preserved.recordCount, 0);
    expect(preserved.historySnapshots, 2);
    expect(preserved.identityRoles[pagedHex(pagedId(1000))], 'document');
    store.objects.remove(pagedHex(pagedId(100000)));
    await expectLater(
      s.verifyTraversal(
        head: deletion.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
  });
  test('failed page key disposal retains retry owner and issues no traversal proof', () async {
    final c = await seed(session(), 129);
    store.head = c.head;
    final faulty = CopyFaultSodium(sodium)..failClose = true;
    final s = ExperimentalPagedWalletSession.open(
      sodium: faulty,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
    ExperimentalPagedRecordCleanupRequired? held;
    try {
      await s.verifyTraversal(
        head: c.head,
        publishedHead: c.head,
        source: store,
        checkCurrent: () {},
      );
      fail('Failed disposal must refuse proof');
    } on ExperimentalPagedRecordCleanupRequired catch (error) {
      held = error;
    }
    try {
      expect(held, isNotNull);
      for (final key in faulty.keys) key.failClose = false;
      held.retryClose();
      expect(faulty.keys.every((key) => key.closes > 0), isTrue);
    } finally {
      for (final key in faulty.keys) key.failClose = false;
      s.close();
    }
  });
}
