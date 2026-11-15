import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late ExperimentalWalletCatalogSession keys;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
  });
  tearDown(() {
    keys.close();
    root.dispose();
  });

  test('legacy household catalog stays readable without an automatic format upgrade', () {
    final sealed = keys.seal(
      snapshotId: id(2),
      catalogId: id(3),
      documents: [],
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Save'),
      ),
    );
    expect(sealed.catalog[4], 2);
    final opened = keys.openCatalog(keys.openHead(sealed.head), sealed.catalog);
    expect(keys.household(opened)!.profile.officialName, 'Save');
    expect(keys.household(opened)!.profile.preferences, isNull);
  });

  test(
    'private preferences use authenticated V8 and older version gate refuses',
    () {
      final sealed = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Never translate my saved name',
            languageTag: 'ml',
            preferences: ExperimentalUserPreferences(
              sort: PreferredDocumentSort.oldestFirst,
            ),
          ),
        ),
      );
      expect(sealed.catalog[4], 8);
      final before = Uint8List.fromList(sealed.catalog);
      final opened = keys.openCatalog(
        keys.openHead(sealed.head),
        sealed.catalog,
      );
      expect(
        keys.household(opened)!.profile.preferences!.sort,
        PreferredDocumentSort.oldestFirst,
      );
      expect(
        keys.household(opened)!.profile.officialName,
        'Never translate my saved name',
      );
      expect(
        utf8.decode(sealed.catalog, allowMalformed: true),
        isNot(contains('Never translate my saved name')),
      );
      expect(
        () => rejectExperimentalFutureStorageHeader(
          bytes: sealed.catalog,
          magic: const [0x44, 0x53, 0x57, 0x43],
          maximumVersion: 7,
          component: ExperimentalStorageComponent.catalog,
        ),
        throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
      );
      expect(sealed.catalog, before);
      final altered = Uint8List.fromList(sealed.catalog)..[4] = 7;
      expect(
        () => keys.openCatalog(keys.openHead(sealed.head), altered),
        throwsFormatException,
      );
      expect(sealed.catalog, before);
    },
  );

  test('deleting a document removes its reminder in the same encrypted publication', () async {
    final port = MemoryPort();
    ExperimentalWalletController? wallet;
    try {
      await prepareSyntheticDeviceEnrollment(
        port: port,
        registerKeyRevocation: (_) {},
      );
      wallet = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await wallet.unlock();
      for (final item in [
        ('Save', ExperimentalDocumentKind.passport),
        ('Keep', ExperimentalDocumentKind.custom),
      ]) {
        await wallet.importDocument(
          plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
          sourceDisplayName: item.$1,
          kind: item.$2,
          personIds: {'self'},
          knownPeople: {'self'},
        );
      }
      final doc = wallet.reviewedListing!.documents.singleWhere(
        (d) => d.name == 'Save',
      );
      final reminder = DocumentExpiryReminder(
        documentId: hex(doc.documentId),
        sourceAssetIds: doc.payloadIds.map(hex),
        expiresOn: ReminderDay(2027, 1, 1),
      );
      await wallet.updateHousehold(
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Owner',
            preferences: ExperimentalUserPreferences(
              expiryReminders: [reminder],
            ),
          ),
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.deleteDocument(
        documentId: doc.documentId,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      expect(wallet.reviewedListing!.documents.map((d) => d.name), ['Keep']);
      expect(
        wallet.reviewedListing!.household!.profile.preferences!.expiryReminders,
        isEmpty,
      );
      await wallet.lock();
      await wallet.unlock();
      expect(wallet.reviewedListing!.documents.map((d) => d.name), ['Keep']);
      expect(
        wallet.reviewedListing!.household!.profile.preferences!.expiryReminders,
        isEmpty,
      );
    } finally {
      await wallet?.dispose();
      port.dispose();
    }
  });
}
