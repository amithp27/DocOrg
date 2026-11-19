import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'experimental_paged_records_test.dart' show CopyFaultSodium;
import 'experimental_paged_wallet_read_test.dart' show ReadStore;
import 'support/paged_snapshot_fixture.dart';

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late ReadStore store;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    fixture = PagedFixture(sodium);
    store = ReadStore(PagedMemoryStore());
  });
  tearDown(() => fixture.close());
  Future<void> seed(int count) async {
    final docs = await fixture.documents(count), writer = fixture.session();
    try {
      final candidate = writer.buildSnapshot(
        documents: docs,
        createdAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      await fixture.installPayloads(store);
      await fixture.install(store, candidate);
      // Synthetic source fixture only; no migration or native publication claim.
      await store.commitHead(null, candidate.head);
    } finally {
      writer.close();
      fixture.releaseInputKeys();
    }
  }

  test(
    'projection sends key-free batches after releasing each record-page lease',
    () async {
      await seed(129);
      final observed = <ExperimentalStoredDocument>[],
          fault = CopyFaultSodium(sodium);
      var batches = 0;
      final receipt = await projectExperimentalPagedWallet(
        sodium: fault,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        store: store,
        reviewedHead: store.inner.head!,
        registerKeyRevocation: (_) {},
        consumeBatch: (batch) async {
          batches++;
          expect(fault.keys.every((key) => key.closes > 0), isTrue);
          expect(batch.length, lessThanOrEqualTo(128));
          observed.addAll(batch);
        },
      );
      expect(receipt.recordCount, 129);
      expect(batches, greaterThan(1));
      expect(
        observed.map((d) => d.name),
        List.generate(129, (i) => 'Generated $i'),
      );
      expect(
        store.readIds.toSet().intersection(fixture.payloads.keys.toSet()),
        isEmpty,
      );
    },
  );
  test('cancellation while sink is awaiting prevents further batches or completion', () async {
    await seed(129);
    void Function()? revoke;
    var calls = 0;
    await expectLater(
      projectExperimentalPagedWallet(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        store: store,
        reviewedHead: store.inner.head!,
        registerKeyRevocation: (v) => revoke = v,
        consumeBatch: (_) async {
          calls++;
          revoke!();
        },
      ),
      throwsStateError,
    );
    expect(calls, 1);
    expect(revoke, isNull);
  });
  test('changed source head after a batch leaves sink incomplete', () async {
    await seed(129);
    final old = Uint8List.fromList(store.inner.head!);
    var complete = false, calls = 0;
    await expectLater(() async {
      await projectExperimentalPagedWallet(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        store: store,
        reviewedHead: old,
        registerKeyRevocation: (_) {},
        consumeBatch: (_) async {
          calls++;
          store.inner.head = Uint8List.fromList(old)..[20] ^= 1;
        },
      );
      complete = true;
    }(), throwsStateError);
    expect(complete, isFalse);
    expect(calls, 1);
    store.inner.head = old;
  });
  test(
    'record admission limit refuses before any batch or original-file read',
    () async {
      await seed(129);
      var calls = 0;
      await expectLater(
        projectExperimentalPagedWallet(
          sodium: sodium,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          store: store,
          reviewedHead: store.inner.head!,
          registerKeyRevocation: (_) {},
          recordLimit: 128,
          consumeBatch: (_) async {
            calls++;
          },
        ),
        throwsFormatException,
      );
      expect(calls, 0);
      expect(
        store.readIds.toSet().intersection(fixture.payloads.keys.toSet()),
        isEmpty,
      );
    },
  );
  test(
    '4097-file metadata listing reopens without retaining 4097 content keys',
    () async {
      await seed(4097);
      final listing = await readExperimentalWalletDocuments(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        store: store,
        registerKeyRevocation: (_) {},
        newestFirst: false,
      );
      expect(listing.documents.length, 4097);
      expect(listing.documents.first.name, 'Generated 0');
      expect(listing.documents.last.name, 'Generated 4096');
      expect(
        listing.documents.every((d) => d.createdAtUtc == DateTime.utc(2020)),
        isTrue,
      );
      expect(
        store.readIds.toSet().intersection(fixture.payloads.keys.toSet()),
        isEmpty,
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
