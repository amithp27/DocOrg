import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'support/paged_snapshot_fixture.dart';

final class CountedTraversalSource implements ExperimentalCiphertextSource {
  CountedTraversalSource(this.store, this.payloads);
  final PagedMemoryStore store;
  final Set<String> payloads;
  int reads = 0, bytes = 0;
  void Function()? beforePayload;
  @override
  void Function()? onRevoked;
  @override
  Future<Uint8List?> readHead() => store.readHead();
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final payload = payloads.contains(pagedHex(id));
    if (payload) {
      reads++;
      beforePayload?.call();
    }
    await for (final chunk in store.readObject(id)) {
      if (payload) bytes += chunk.length;
      yield chunk;
    }
  }

  void reset() {
    reads = 0;
    bytes = 0;
  }
}

Future<Uint8List> installRepeatedHistory(
  PagedFixture fixture,
  PagedMemoryStore store,
  ExperimentalPagedWalletSession keys,
  int count,
  int history,
) async {
  final docs = await fixture.documents(count);
  await fixture.installPayloads(store);
  Uint8List? head;
  for (var i = 0; i < history; i++) {
    final c = keys.buildSnapshot(
      documents: docs,
      createdAtUtc: DateTime.utc(2020 + i),
      parentHead: head,
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, c);
    head = c.head;
  }
  fixture.releaseInputKeys();
  store.head = head;
  return head!;
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  late ExperimentalPagedWalletSession keys;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    fixture = PagedFixture(sodium);
    store = PagedMemoryStore();
    keys = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
  });
  tearDown(() {
    keys.close();
    fixture.close();
  });
  test(
    'same context reads once per invocation and full proof matches baseline',
    () async {
      final head = await installRepeatedHistory(fixture, store, keys, 129, 6),
          source = CountedTraversalSource(store, fixture.payloads.keys.toSet());
      final baseline = await keys.verifyTraversal(
        head: head,
        publishedHead: head,
        source: source,
        checkCurrent: () {},
        deduplicatePayloads: false,
      );
      expect(source.reads, 774);
      final baselineBytes = source.bytes;
      source.reset();
      final candidate = await keys.verifyTraversal(
        head: head,
        publishedHead: head,
        source: source,
        checkCurrent: () {},
        deduplicatePayloads: true,
      );
      expect(source.reads, 129);
      expect(source.bytes * 6, baselineBytes);
      expect(candidate.historySnapshots, 6);
      expect(candidate.identityRoles, baseline.identityRoles);
      expect(
        {
          for (final o in candidate.objects)
            pagedHex(o.objectId): [
              o.kind,
              o.ciphertextBytes,
              pagedHex(o.digest),
            ],
        },
        {
          for (final o in baseline.objects)
            pagedHex(o.objectId): [
              o.kind,
              o.ciphertextBytes,
              pagedHex(o.digest),
            ],
        },
      );
      source.reset();
      await keys.verifyTraversal(
        head: head,
        publishedHead: head,
        source: source,
        checkCurrent: () {},
        deduplicatePayloads: true,
      );
      expect(source.reads, 129); // No completed-proof/call cache reuse.
      store.objects[pagedHex(pagedId(100000))]![50] ^= 1;
      await expectLater(
        keys.verifyTraversal(
          head: head,
          publishedHead: head,
          source: source,
          checkCurrent: () {},
          deduplicatePayloads: true,
        ),
        throwsA(anyOf(isA<FormatException>(), isA<SodiumException>())),
      );
    },
  );
  for (final change in ['key', 'document', 'digest'])
    test('retained $change substitution cannot become memo hit', () async {
      final docs = await fixture.documents(1),
          good = docs.single,
          asset = good.assets.single,
          wrong = sodium.secureRandom(32);
      try {
        final oldAsset = change == 'document'
            ? asset
            : ExperimentalCatalogAsset(
                payloadId: asset.payloadId,
                ciphertextBytes: asset.ciphertextBytes,
                digest: change == 'digest'
                    ? (Uint8List.fromList(asset.digest)..[0] ^= 1)
                    : asset.digest,
                contentKey: change == 'key' ? wrong : fixture.keys.first,
              );
        final bad = ExperimentalCatalogDocument(
          documentId: change == 'document' ? pagedId(999) : good.documentId,
          name: good.name,
          kind: good.kind,
          customTypeName: good.customTypeName,
          createdAtUtc: good.createdAtUtc,
          updatedAtUtc: good.updatedAtUtc,
          personIds: good.personIds,
          assets: [oldAsset],
        );
        final old = keys.buildSnapshot(
          documents: [bad],
          createdAtUtc: DateTime.utc(2020),
          nextObjectId: fixture.nextId,
        );
        await fixture.installPayloads(store);
        await fixture.install(store, old);
        final current = keys.buildSnapshot(
          documents: docs,
          parentHead: old.head,
          createdAtUtc: DateTime.utc(2021),
          nextObjectId: fixture.nextId,
        );
        await fixture.install(store, current);
        fixture.releaseInputKeys();
        store.head = current.head;
        final source = CountedTraversalSource(
          store,
          fixture.payloads.keys.toSet(),
        );
        for (final enabled in [false, true]) {
          source.reset();
          await expectLater(
            keys.verifyTraversal(
              head: current.head,
              publishedHead: current.head,
              source: source,
              checkCurrent: () {},
              deduplicatePayloads: enabled,
            ),
            throwsA(anyOf(isA<FormatException>(), isA<SodiumException>())),
          );
          if (enabled) expect(source.reads, 1);
        }
      } finally {
        wrong.dispose();
      }
    });
  test(
    'cancelled verification retains no memo for a later invocation',
    () async {
      final head = await installRepeatedHistory(fixture, store, keys, 2, 3),
          source = CountedTraversalSource(store, fixture.payloads.keys.toSet());
      var active = true;
      source.beforePayload = () {
        if (source.reads == 2) active = false;
      };
      await expectLater(
        keys.verifyTraversal(
          head: head,
          publishedHead: head,
          source: source,
          checkCurrent: () {
            if (!active) throw StateError('Generated cancellation');
          },
          deduplicatePayloads: true,
        ),
        throwsStateError,
      );
      source.beforePayload = null;
      source.reset();
      active = true;
      final proof = await keys.verifyTraversal(
        head: head,
        publishedHead: head,
        source: source,
        checkCurrent: () {},
        deduplicatePayloads: true,
      );
      expect(proof.historySnapshots, 3);
      expect(source.reads, 2);
    },
  );
}
