/// Public synthetic compatibility vectors only. No real keys or vault files.
/// Recovery envelopes/header bodies are opaque non-recoverable placeholders:
/// this fixture tests metadata bytes, not backup readiness or recovery crypto.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List _id(int n) => Uint8List(16)..[15] = n;
String fixtureHex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class _FixtureRandom implements Randombytes {
  _FixtureRandom(this.counter);
  int counter;
  @override
  Uint8List buf(int size) {
    if (size < 4) throw StateError('Unexpected fixture nonce size');
    return Uint8List(size)
      ..buffer.asByteData().setUint32(0, counter++, Endian.big);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected fixture random operation');
}

final class _FixtureSodium implements SodiumSumo {
  _FixtureSodium(this.inner, int version)
    : randombytes = _FixtureRandom(version * 100);
  final SodiumSumo inner;
  @override
  final Randombytes randombytes;
  @override
  CryptoSumo get crypto => inner.crypto;
  @override
  SecureKey secureCopy(Uint8List data) => inner.secureCopy(data);
  @override
  bool memcmp(Uint8List left, Uint8List right) => inner.memcmp(left, right);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected fixture sodium operation');
}

/// Uses the unmodified public legacy API; callers compare the plaintext against
/// a fixed baseline captured before record-codec extraction.
Uint8List legacyCatalogPlaintext(SodiumSumo sodium, int version) {
  if (version < 1 || version > 10) throw ArgumentError('Fixture version');
  final sdk = _FixtureSodium(sodium, version);
  final root = sodium.secureCopy(
    Uint8List.fromList(List.generate(32, (i) => i)),
  );
  final keys = [
    sodium.secureCopy(Uint8List(32)..fillRange(0, 32, 77)),
    sodium.secureCopy(Uint8List(32)..fillRange(0, 32, 78)),
  ];
  final session = ExperimentalWalletCatalogSession.open(
    sodium: sdk,
    rootKey: root,
    vaultId: _id(1),
  );
  final derived = sodium.crypto.kdf.deriveFromKey(
    masterKey: root,
    context: 'DSCATA01',
    subkeyId: BigInt.zero,
    subkeyLen: 32,
  );
  try {
    final date = DateTime.utc(2026, 11, 17);
    const member = '11111111111111111111111111111111';
    final documents = [
      ExperimentalCatalogDocument(
        documentId: _id(4),
        name: 'Fictional policy • കുടുംബം',
        kind: version >= 6
            ? ExperimentalDocumentKind.custom
            : ExperimentalDocumentKind.insurance,
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: version >= 7 ? date : null,
        customTypeName: version >= 6 ? 'Family agreement' : null,
        personIds: version >= 2 ? {'self', member} : {'self'},
        assets: [
          for (var i = 0; i < 2; i++)
            ExperimentalCatalogAsset(
              payloadId: _id(5 + i),
              ciphertextBytes: 100 + i,
              digest: Uint8List(32)..fillRange(0, 32, 30 + i),
              contentKey: keys[i],
              fileMetadata: version >= 6
                  ? ExperimentalDocumentFileMetadata(
                      sourceName: 'Fictional page $i.pdf',
                      declaredMediaType: 'application/pdf',
                      importedAtUtc: date,
                    )
                  : null,
            ),
        ],
      ),
    ];
    final household = version >= 2
        ? ExperimentalPrivateHousehold(
            profile: ExperimentalPrivateProfile(
              officialName: 'Fictional Person',
              languageTag: 'ml',
              preferences: version >= 8
                  ? ExperimentalUserPreferences(
                      sort: PreferredDocumentSort.oldestFirst,
                      backupReminder: BackupReminderFrequency.weekly,
                      remindersEnabledAtUtc: date,
                    )
                  : null,
            ),
            members: [
              ExperimentalFamilyMember(
                id: member,
                name: 'Fictional Relative',
                relationship: 'Sibling',
              ),
            ],
          )
        : null;
    final trips = version >= 3
        ? ExperimentalPrivateTrips([
            ExperimentalPrivateTrip(
              id: '22222222222222222222222222222222',
              name: 'Fictional trip',
              createdAtUtc: date,
              updatedAtUtc: date,
              travelerIds: {'self', member},
              documentIds: {fixtureHex(_id(4))},
              schedule: version >= 9
                  ? ExperimentalTripSchedule(
                      start: ReminderDay(2026, 12, 1),
                      end: ReminderDay(2026, 12, 5),
                      remindBeforeDays: 1,
                    )
                  : null,
              tasks: version >= 9
                  ? [
                      ExperimentalTripTask(
                        id: '33333333333333333333333333333333',
                        title: 'Fictional booking',
                        reminder: DocumentReminderDraft(
                          date: ReminderDay(2026, 11, 28),
                        ),
                      ),
                    ]
                  : [],
            ),
          ])
        : null;
    final tracked = version == 4 || version == 5 || version == 10;
    final parent = tracked
        ? session
              .seal(
                snapshotId: _id(10),
                catalogId: _id(11),
                documents: [],
                historyGenesis: true,
              )
              .head
        : null;
    ExperimentalRecoveryRegistry? recovery;
    if (version == 5 || version == 10) {
      final envelope = Uint8List(ExperimentalRecoveryEnvelope.encodedBytes)
        ..setRange(0, 7, [0x44, 0x53, 0x52, 0x45, 1, 1, 1])
        ..setRange(7, 23, _id(1))
        ..setRange(23, 39, _id(7));
      final header = Uint8List(225)
        ..setRange(0, 8, [0x44, 0x53, 0x50, 0x42, 1, 1, 1, 2]);
      recovery = ExperimentalRecoveryRegistry(
        vaultId: _id(1),
        registrations: [
          if (version == 10)
            ExperimentalRecoveryRegistration.create(
              sodium: sodium,
              vaultId: _id(1),
              envelopeId: _id(7),
              recoveryEnvelope: envelope,
              createdAtUtc: date,
              passwordBackupHeader: header,
            ),
        ],
      );
    }
    final sealed = session.seal(
      snapshotId: _id(2),
      catalogId: _id(3),
      documents: documents,
      household: household,
      trips: trips,
      previousHead: parent,
      recovery: recovery,
    );
    if (sealed.catalog[4] != version)
      throw StateError('Wrong captured catalog version');
    final opened = session.openCatalog(
      session.openHead(sealed.head),
      sealed.catalog,
    );
    if (session.documents(opened).single.assets.length != 2)
      throw StateError('Fixture decode');
    return sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(sealed.catalog, 77),
      nonce: Uint8List.sublistView(sealed.catalog, 53, 77),
      key: derived,
      additionalData: Uint8List.sublistView(sealed.catalog, 0, 77),
    );
  } finally {
    session.close();
    derived.dispose();
    for (final key in keys) key.dispose();
    root.dispose();
  }
}
