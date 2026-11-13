import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
void main() {
  late SodiumSumo sodium;
  late SecureKey root, content;
  late ExperimentalWalletCatalogSession session;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    root = sodium.secureRandom(32);
    content = sodium.secureRandom(32);
    session = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
  });
  tearDown(() {
    session.close();
    content.dispose();
    root.dispose();
  });
  ExperimentalCatalogDocument document({
    bool metadata = true,
    bool custom = true,
    DateTime? updated,
    int number = 4,
  }) => ExperimentalCatalogDocument(
    documentId: id(number),
    name: 'Fictional agreement',
    kind: ExperimentalDocumentKind.custom,
    createdAtUtc: DateTime.utc(2026),
    updatedAtUtc: updated,
    personIds: {'self'},
    customTypeName: custom ? 'Rental agreement' : null,
    assets: [
      ExperimentalCatalogAsset(
        payloadId: id(number + 1),
        ciphertextBytes: 100,
        digest: Uint8List(32),
        contentKey: content,
        fileMetadata: metadata
            ? ExperimentalDocumentFileMetadata(
                sourceName: 'Fictional agreement.pdf',
                declaredMediaType: 'application/pdf',
                importedAtUtc: DateTime.utc(2026, 11, 11),
              )
            : null,
      ),
    ],
  );
  for (var base = 1; base <= 5; base++) {
    test(
      'V6 source facts and custom type preserve base$base and reseal unchanged facts',
      () {
        final genesis = session.seal(
          snapshotId: id(10),
          catalogId: id(11),
          documents: [],
          historyGenesis: true,
        );
        final encoded = session.seal(
          snapshotId: id(12),
          catalogId: id(13),
          documents: [document()],
          household: base == 2
              ? ExperimentalPrivateHousehold(
                  profile: ExperimentalPrivateProfile(),
                )
              : null,
          trips: base == 3 ? ExperimentalPrivateTrips([]) : null,
          previousHead: base >= 4 ? genesis.head : null,
          recovery: base == 5
              ? ExperimentalRecoveryRegistry(vaultId: id(1), registrations: [])
              : null,
        );
        expect(encoded.catalog[4], 6);
        final opened = session.openCatalog(
          session.openHead(encoded.head),
          encoded.catalog,
        );
        final decoded = session.documents(opened).single;
        expect(decoded.customTypeName, 'Rental agreement');
        expect(
          decoded.assets.single.fileMetadata!.sourceName,
          'Fictional agreement.pdf',
        );
        expect(
          decoded.assets.single.fileMetadata!.importedAtUtc,
          DateTime.utc(2026, 11, 11),
        );
        expect(session.tracksHistory(opened), base >= 4);
        final ancestry = session.inspectAuthenticatedAncestry(
          session.openHead(encoded.head),
          encoded.catalog,
        );
        expect(ancestry.tracksHistory, base >= 4);
        final resealed = session.seal(
          snapshotId: id(14),
          catalogId: id(15),
          documents: session.documents(opened),
          previousHead: encoded.head,
          household: session.household(opened),
          trips: session.trips(opened),
          recovery: session.recovery(opened),
        );
        final again = session.openCatalog(
          session.openHead(resealed.head),
          resealed.catalog,
        );
        expect(
          session.documents(again).single.customTypeName,
          decoded.customTypeName,
        );
        expect(
          session.documents(again).single.assets.single.fileMetadata!.encode(),
          decoded.assets.single.fileMetadata!.encode(),
        );
      },
    );
  }
  for (var base = 1; base <= 5; base++) {
    test(
      'V7 nullable Updated preserves base$base, source facts and ancestry',
      () {
        final genesis = session.seal(
          snapshotId: id(10),
          catalogId: id(11),
          documents: [],
          historyGenesis: true,
        );
        final date = DateTime.utc(2027, 2, 3, 4, 5, 6, 789);
        final encoded = session.seal(
          snapshotId: id(12),
          catalogId: id(13),
          documents: [
            document(updated: date),
            document(number: 6),
          ],
          household: base == 2
              ? ExperimentalPrivateHousehold(
                  profile: ExperimentalPrivateProfile(),
                )
              : null,
          trips: base == 3 ? ExperimentalPrivateTrips([]) : null,
          previousHead: base >= 4 ? genesis.head : null,
          recovery: base == 5
              ? ExperimentalRecoveryRegistry(vaultId: id(1), registrations: [])
              : null,
        );
        expect(encoded.catalog[4], 7);
        final opened = session.openCatalog(
          session.openHead(encoded.head),
          encoded.catalog,
        );
        final docs = session.documents(opened);
        expect(docs[0].updatedAtUtc, date);
        expect(docs[1].updatedAtUtc, isNull);
        expect(docs[0].createdAtUtc, DateTime.utc(2026));
        expect(docs[0].customTypeName, 'Rental agreement');
        expect(
          docs[0].assets.single.fileMetadata!.sourceName,
          'Fictional agreement.pdf',
        );
        expect(
          session
              .inspectAuthenticatedAncestry(
                session.openHead(encoded.head),
                encoded.catalog,
              )
              .tracksHistory,
          base >= 4,
        );
        final resealed = session.seal(
          snapshotId: id(14),
          catalogId: id(15),
          documents: docs,
          previousHead: encoded.head,
          household: session.household(opened),
          trips: session.trips(opened),
          recovery: session.recovery(opened),
        );
        final again = session.openCatalog(
          session.openHead(resealed.head),
          resealed.catalog,
        );
        expect(session.documents(again)[0].updatedAtUtc, date);
        expect(session.documents(again)[1].updatedAtUtc, isNull);
      },
    );
  }
  test(
    'V7 Updated alone includes empty extended fields and rejects invalid dates',
    () {
      final value = DateTime.utc(2026, 2);
      final encoded = session.seal(
        snapshotId: id(10),
        catalogId: id(11),
        documents: [document(metadata: false, custom: false, updated: value)],
      );
      expect(encoded.catalog[4], 7);
      final decoded = session
          .documents(
            session.openCatalog(
              session.openHead(encoded.head),
              encoded.catalog,
            ),
          )
          .single;
      expect(decoded.updatedAtUtc, value);
      expect(decoded.customTypeName, isNull);
      expect(decoded.assets.single.fileMetadata, isNull);
      expect(() => document(updated: DateTime.utc(2025)), throwsArgumentError);
      expect(() => document(updated: DateTime(2027)), throwsArgumentError);
      expect(() => document(updated: DateTime.utc(10000)), throwsArgumentError);
    },
  );
  test('no optional metadata retains old wire version and absent facts remain unknown', () {
    final encoded = session.seal(
      snapshotId: id(10),
      catalogId: id(11),
      documents: [document(metadata: false, custom: false)],
    );
    expect(encoded.catalog[4], 1);
    final decoded = session
        .documents(
          session.openCatalog(session.openHead(encoded.head), encoded.catalog),
        )
        .single;
    expect(decoded.customTypeName, isNull);
    expect(decoded.assets.single.fileMetadata, isNull);
  });
  test(
    'a custom label alone selects extended schema with absent asset facts',
    () {
      final encoded = session.seal(
        snapshotId: id(10),
        catalogId: id(11),
        documents: [document(metadata: false)],
      );
      final decoded = session
          .documents(
            session.openCatalog(
              session.openHead(encoded.head),
              encoded.catalog,
            ),
          )
          .single;
      expect(encoded.catalog[4], 6);
      expect(decoded.customTypeName, 'Rental agreement');
      expect(decoded.assets.single.fileMetadata, isNull);
    },
  );
  test(
    'source facts alone select extended schema with absent custom label',
    () {
      final encoded = session.seal(
        snapshotId: id(10),
        catalogId: id(11),
        documents: [document(custom: false)],
      );
      final decoded = session
          .documents(
            session.openCatalog(
              session.openHead(encoded.head),
              encoded.catalog,
            ),
          )
          .single;
      expect(encoded.catalog[4], 6);
      expect(decoded.customTypeName, isNull);
      expect(decoded.assets.single.fileMetadata, isNotNull);
    },
  );
  test('predefined IDs cannot carry a custom type label', () {
    expect(
      () => ExperimentalCatalogDocument(
        documentId: id(8),
        name: 'Passport',
        kind: ExperimentalDocumentKind.passport,
        createdAtUtc: DateTime.utc(2026),
        personIds: {'self'},
        assets: document().assets,
        customTypeName: 'Custom passport',
      ),
      throwsArgumentError,
    );
  });
}
