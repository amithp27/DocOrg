import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/paged_snapshot_fixture.dart';

void main() {
  test(
    'family removal cannot orphan a document in an untouched leaf',
    () async {
      final sodium = await SodiumSumoInit.init(),
          fixture = PagedFixture(sodium),
          store = PagedMemoryStore();
      final keys = fixture.session();
      try {
        final docs = await fixture.documents(129), last = docs.last;
        docs[128] = ExperimentalCatalogDocument(
          documentId: last.documentId,
          name: last.name,
          kind: last.kind,
          customTypeName: last.customTypeName,
          createdAtUtc: last.createdAtUtc,
          updatedAtUtc: last.updatedAtUtc,
          personIds: {'family'},
          assets: last.assets,
        );
        final profile = ExperimentalPrivateProfile(
              officialName: 'Generated Owner',
            ),
            household = ExperimentalPrivateHousehold(
              profile: profile,
              members: [
                ExperimentalFamilyMember(
                  id: 'family',
                  name: 'Generated Family',
                ),
              ],
            );
        final candidate = keys.buildSnapshot(
          documents: docs,
          household: household,
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        await fixture.installPayloads(store);
        await fixture.install(store, candidate);
        fixture.releaseInputKeys();
        final full = await keys.verifyTraversal(
          head: candidate.head,
          publishedHead: null,
          source: store,
          checkCurrent: () {},
        );
        await keys.publishTraversal(
          full,
          store: store,
          expectedHead: null,
          checkCurrent: () {},
        );
        final original = {
              for (final e in store.objects.entries)
                e.key: Uint8List.fromList(e.value),
            },
            commits = store.commits;
        await expectLater(
          updateExperimentalPrivateHousehold(
            sodium: sodium,
            rootKey: fixture.root,
            vaultId: pagedId(1),
            store: store,
            expectedHead: candidate.head,
            household: ExperimentalPrivateHousehold(profile: profile),
            registerKeyRevocation: (_) {},
          ),
          throwsFormatException,
        );
        expect(store.head, candidate.head);
        expect(store.commits, commits);
        for (final e in original.entries) expect(store.objects[e.key], e.value);
        final listing = await readExperimentalWalletDocuments(
          sodium: sodium,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          store: store,
          personId: 'family',
          registerKeyRevocation: (_) {},
        );
        expect(listing.documents.single.documentId, last.documentId);
        expect(listing.household!.people['family'], 'Generated Family');
      } finally {
        keys.close();
        fixture.close();
      }
    },
  );
}
