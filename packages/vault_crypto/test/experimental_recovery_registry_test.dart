import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_recovery_candidate.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';

import 'support/enrollment_memory_port.dart';
import 'experimental_archive_export_test.dart' show Destination;
import 'experimental_retained_backup_test.dart' show Store;

Uint8List id(int value) => Uint8List(16)..[15] = value;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late SodiumSumo sodium;
  late MemoryPort port;
  ExperimentalEnrolledWalletSession? session;
  ExperimentalWalletController? controller;
  final saved = <Uint8List>[];
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    port = MemoryPort();
    session = null;
    controller = null;
    saved.clear();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
  });
  tearDown(() async {
    for (final bytes in saved) {
      bytes.fillRange(0, bytes.length, 0);
    }
    await controller?.dispose();
    await session?.close();
    port.dispose();
  });
  Future<ExperimentalEnrolledWalletSession> open() async =>
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
  Future<ExperimentalRecoveryKitCandidate> setup(
    ExperimentalEnrolledWalletSession wallet,
  ) async {
    final kit = await wallet.createRecoveryKitCandidate(
      reviewedHead: (await wallet.documents()).head,
    );
    final bytes = kit.encodeForSave();
    saved.add(bytes);
    kit.checkSavedCopy(bytes);
    kit.checkEnvelopeReadback(kit.recoveryEnvelope);
    return kit;
  }

  Future<void> add(ExperimentalEnrolledWalletSession wallet) => wallet
      .importDocument(
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'Fictional.txt',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      )
      .then((_) {});
  ExperimentalRecoveryRegistration registration(int n) {
    final root = sodium.secureCopy(port.root!),
        secret = sodium.secureRandom(32),
        vault = ExperimentalDeviceEnrollment.inspect(port.record!).vaultId;
    try {
      return ExperimentalRecoveryRegistration.create(
        sodium: sodium,
        vaultId: vault,
        envelopeId: id(n),
        recoveryEnvelope: ExperimentalRecoveryEnvelope.wrap(
          sodium: sodium,
          rootKey: root,
          recoveryKey: secret,
          vaultId: vault,
          envelopeId: id(n),
        ),
        createdAtUtc: DateTime.utc(2026, 11, n),
      );
    } finally {
      root.dispose();
      secret.dispose();
    }
  }

  test('registration survives close/reopen with exact immutable bytes and timestamp', () async {
    final wallet = await open(), original = (await wallet.documents()).head;
    final kit = await setup(wallet),
        envelope = kit.recoveryEnvelope,
        identity = kit.envelopeId;
    await wallet.registerRecoveryKitCandidate(kit);
    expect(kit.isDisposed, isTrue);
    final listing = await wallet.documents(),
        entry = listing.recovery!.entries.single;
    expect(entry.envelopeId, identity);
    expect(entry.recoveryEnvelope, envelope);
    expect(
      entry.digest,
      sodium.crypto.genericHash.call(message: envelope, outLen: 32),
    );
    expect(entry.createdAtUtc.isUtc, isTrue);
    expect(listing.head, isNot(original));
    await wallet.close();
    final reopened = await open();
    final stored = (await reopened.documents()).recovery!.entries.single;
    expect(stored.createdAtUtc, entry.createdAtUtc);
    expect(stored.recoveryEnvelope, envelope);
    final copy = stored.recoveryEnvelope..[0] ^= 1;
    expect(copy, isNot(stored.recoveryEnvelope));
    final root = sodium.secureCopy(port.root!),
        vault = ExperimentalDeviceEnrollment.inspect(port.record!).vaultId;
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: vault,
    );
    try {
      final h = keys.openHead(listing.head),
          encoded = port.data!.files[hex(h.catalogId)]!;
      expect(encoded[4], 5);
      expect(keys.parentHead(keys.openCatalog(h, encoded)), original);
    } finally {
      keys.close();
      root.dispose();
    }
  });

  test(
    'every document household and trip mutation preserves registrations',
    () async {
      final wallet = await open(), kit = await setup(wallet);
      await wallet.registerRecoveryKitCandidate(kit);
      final expected = (await wallet.documents()).recovery!.encode();
      Future<void> preserved() async =>
          expect((await wallet.documents()).recovery!.encode(), expected);
      await add(wallet);
      await preserved();
      final household = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Fictional relative'),
        ],
      );
      await wallet.updateHousehold(
        household: household,
        reviewedHead: (await wallet.documents()).head,
      );
      await preserved();
      final trip = ExperimentalPrivateTrip(
        id: hex(id(101)),
        name: 'Fictional trip',
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
        travelerIds: {'self', 'family'},
      );
      await wallet.putTrip(
        trip: trip,
        reviewedHead: (await wallet.documents()).head,
      );
      await preserved();
      final snapshot = await wallet.documents();
      await wallet.deleteDocument(
        documentId: snapshot.documents.single.documentId,
        reviewedHead: snapshot.head,
      );
      await preserved();
      await wallet.deleteTrip(
        tripId: trip.id,
        reviewedHead: (await wallet.documents()).head,
      );
      await preserved();
      await wallet.updateHousehold(
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(),
          members: [],
        ),
        reviewedHead: (await wallet.documents()).head,
      );
      await preserved();
    },
  );

  test(
    'replacement registration appends and keeps both original kit pairs usable',
    () async {
      final wallet = await open(),
          first = await setup(wallet),
          firstEnvelope = first.recoveryEnvelope;
      await wallet.registerRecoveryKitCandidate(first);
      final second = await setup(wallet),
          secondEnvelope = second.recoveryEnvelope;
      await wallet.registerRecoveryKitCandidate(second);
      final registry = (await wallet.documents()).recovery!;
      expect(registry.entries, hasLength(2));
      for (var i = 0; i < 2; i++) {
        final material = ExperimentalRecoveryKitCodec.decode(
              sodium: sodium,
              encoded: saved[i],
            ),
            secret = material.takeSecret();
        try {
          final root = ExperimentalRecoveryEnvelope.unwrap(
            sodium: sodium,
            recoveryKey: secret,
            expectedVaultId: material.vaultId,
            expectedEnvelopeId: material.envelopeId,
            encoded: i == 0 ? firstEnvelope : secondEnvelope,
          );
          try {
            expect(
              root.runUnlockedSync((bytes) => sodium.memcmp(bytes, port.root!)),
              isTrue,
            );
          } finally {
            root.dispose();
          }
        } finally {
          material.dispose();
          secret.dispose();
        }
      }
    },
  );

  test('unverified disposed or foreign candidate cannot register', () async {
    final wallet = await open(), head = (await wallet.documents()).head;
    final kit = await wallet.createRecoveryKitCandidate(reviewedHead: head);
    expect(() => wallet.registerRecoveryKitCandidate(kit), throwsStateError);
    kit.dispose();
    expect(() => wallet.registerRecoveryKitCandidate(kit), throwsStateError);
    final root = sodium.secureCopy(port.root!);
    final foreign = ExperimentalRecoveryKitCandidate.create(
      sodium: sodium,
      rootKey: root,
      vaultId: ExperimentalDeviceEnrollment.inspect(port.record!).vaultId,
      reviewedHead: head,
    );
    try {
      final bytes = foreign.encodeForSave();
      saved.add(bytes);
      foreign.checkSavedCopy(bytes);
      foreign.checkEnvelopeReadback(foreign.recoveryEnvelope);
      expect(
        () => wallet.registerRecoveryKitCandidate(foreign),
        throwsStateError,
      );
    } finally {
      foreign.dispose();
      root.dispose();
    }
    expect((await wallet.documents()).head, head);
  });

  test('registry canonical codec bounds rejects corruption duplicates and foreign contexts', () {
    final first = registration(1),
        second = registration(2),
        vault = first.vaultId;
    final registry = ExperimentalRecoveryRegistry(
      vaultId: vault,
      registrations: [second, first],
    );
    final encoded = registry.encode(),
        copied = Uint8List(encoded.length + 11)
          ..setRange(5, 5 + encoded.length, encoded);
    final parsed = ExperimentalRecoveryRegistry.decode(
      sodium: sodium,
      encoded: Uint8List.sublistView(copied, 5, 5 + encoded.length),
      expectedVaultId: vault,
    );
    expect(parsed.encode(), encoded);
    expect(parsed.entries.first.envelopeId, id(1));
    final entryBytes = (encoded.length - 22) ~/ 2;
    final reversed = Uint8List.fromList(encoded)
      ..setRange(22, 22 + entryBytes, encoded.sublist(22 + entryBytes))
      ..setRange(
        22 + entryBytes,
        encoded.length,
        encoded.sublist(22, 22 + entryBytes),
      );
    expect(
      () => ExperimentalRecoveryRegistry.decode(
        sodium: sodium,
        encoded: reversed,
        expectedVaultId: vault,
      ),
      throwsFormatException,
    );
    expect(() => registry.add(first), throwsFormatException);
    expect(
      () =>
          ExperimentalRecoveryRegistry(vaultId: id(90), registrations: [first]),
      throwsFormatException,
    );
    for (final offset in [0, 4, 5, 21, 22, 46, encoded.length - 1]) {
      final bad = Uint8List.fromList(encoded)..[offset] ^= 1;
      expect(
        () => ExperimentalRecoveryRegistry.decode(
          sodium: sodium,
          encoded: bad,
          expectedVaultId: vault,
        ),
        throwsA(anything),
      );
    }
    for (final bad in [
      Uint8List(0),
      Uint8List.fromList(encoded.sublist(0, encoded.length - 1)),
      Uint8List.fromList([...encoded, 0]),
      Uint8List(ExperimentalRecoveryRegistry.maxEncodedBytes + 1),
    ]) {
      expect(
        () => ExperimentalRecoveryRegistry.decode(
          sodium: sodium,
          encoded: bad,
          expectedVaultId: vault,
        ),
        throwsFormatException,
      );
    }
    final overflow = Uint8List.fromList(encoded)..fillRange(38, 46, 255);
    expect(
      () => ExperimentalRecoveryRegistry.decode(
        sodium: sodium,
        encoded: overflow,
        expectedVaultId: vault,
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalRecoveryRegistry(
        vaultId: vault,
        registrations: [for (var n = 1; n <= 17; n++) registration(n)],
      ),
      throwsFormatException,
    );
  });

  for (final version in [1, 2, 3, 4]) {
    test(
      'V$version to V5 preserves actual documents metadata and original files',
      () async {
        var wallet = await open();
        await add(wallet);
        await wallet.close();
        final root = sodium.secureCopy(port.root!),
            vault = ExperimentalDeviceEnrollment.inspect(port.record!).vaultId;
        final keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: vault,
        );
        late Uint8List legacyHead;
        late Map<String, Uint8List> originals;
        try {
          final previous = Uint8List.fromList(port.data!.head!),
              h = keys.openHead(previous),
              opened = keys.openCatalog(h, port.data!.files[hex(h.catalogId)]!);
          final legacy = keys.seal(
            snapshotId: id(70 + version),
            catalogId: id(80 + version),
            documents: keys.documents(opened),
            household: version >= 2
                ? ExperimentalPrivateHousehold(
                    profile: ExperimentalPrivateProfile(
                      preferredName: 'Preserved owner',
                    ),
                    members: [],
                  )
                : null,
            trips: version >= 3
                ? ExperimentalPrivateTrips([
                    ExperimentalPrivateTrip(
                      id: hex(id(120)),
                      name: 'Preserved trip',
                      createdAtUtc: DateTime.utc(2026),
                      updatedAtUtc: DateTime.utc(2026),
                      travelerIds: {'self'},
                    ),
                  ])
                : null,
            previousHead: version == 4 ? previous : null,
          );
          expect(legacy.catalog[4], version);
          legacyHead = legacy.head;
          port.data!.files[hex(id(80 + version))] = legacy.catalog;
          port.data!.head = legacy.head;
          originals = {
            for (final entry in port.data!.files.entries)
              entry.key: Uint8List.fromList(entry.value),
          };
        } finally {
          keys.close();
          root.dispose();
        }
        wallet = await open();
        final kit = await setup(wallet);
        await wallet.registerRecoveryKitCandidate(kit);
        final listing = await wallet.documents();
        expect(listing.documents.single.name, 'Fictional.txt');
        if (version >= 2)
          expect(listing.household!.profile.preferredName, 'Preserved owner');
        if (version >= 3)
          expect(listing.trips!.trips.single.name, 'Preserved trip');
        expect(listing.recovery!.entries, hasLength(1));
        for (final entry in originals.entries)
          expect(port.data!.files[entry.key], entry.value);
        final verifier = sodium.secureCopy(port.root!);
        try {
          final read = verifyExperimentalRetainedHistory(
            sodium: sodium,
            rootKey: verifier,
            vaultId: vault,
            head: listing.head,
            readObject: (id) => Stream.value(port.data!.files[hex(id)]!),
            checkActive: () {},
            registerKeyRevocation: (_) {},
          );
          if (version < 4)
            await expectLater(
              read,
              throwsA(isA<ExperimentalLegacyHistoryUnavailable>()),
            );
          else {
            final cut = await read;
            expect(
              cut.snapshots.any((s) => sodium.memcmp(s.head, legacyHead)),
              isTrue,
            );
          }
        } finally {
          verifier.dispose();
        }
      },
    );
  }

  test('controller registration refreshes metadata and rejects a later stale action', () async {
    final ui = controller = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    await ui.unlock();
    final action = ui.beginAction();
    final kit = await ui.createRecoveryKitCandidate(
      reviewedHead: ui.reviewedListing!.head,
      action: action,
    );
    final bytes = kit.encodeForSave();
    saved.add(bytes);
    kit.checkSavedCopy(bytes);
    kit.checkEnvelopeReadback(kit.recoveryEnvelope);
    await ui.registerRecoveryKitCandidate(candidate: kit, action: action);
    expect(ui.reviewedListing!.recovery!.entries, hasLength(1));
    await ui.lock();
    await ui.unlock();
    expect(
      () => ui.registerRecoveryKitCandidate(candidate: kit, action: action),
      throwsStateError,
    );
  });

  test('registered V5 archive restores registry after source and original keys are removed', () async {
    final wallet = await open();
    await add(wallet);
    final kit = await setup(wallet),
        envelope = kit.recoveryEnvelope,
        identity = kit.envelopeId;
    await wallet.registerRecoveryKitCandidate(kit);
    final listing = await wallet.documents(),
        expectedRegistry = listing.recovery!.encode();
    final vault = ExperimentalDeviceEnrollment.inspect(port.record!).vaultId,
        root = sodium.secureCopy(port.root!);
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: vault,
    );
    final snapshot = keys.openHead(listing.head).snapshotId;
    keys.close();
    root.dispose();
    final material = ExperimentalRecoveryKitCodec.decode(
          sodium: sodium,
          encoded: saved.single,
        ),
        secret = material.takeSecret();
    material.dispose();
    final destination = Destination();
    try {
      await wallet.exportRetainedArchive(
        requireRegisteredEnvelope: true,
        reviewedHead: listing.head,
        recoveryKey: secret,
        envelopeId: identity,
        recoveryEnvelope: envelope,
        createDestination:
            ({required isCurrent, required registerOwner}) async {
              registerOwner(destination);
              return destination;
            },
      );
    } finally {
      secret.dispose();
    }
    await wallet.close();
    port.dispose();
    port.data!.files.clear();
    port.data!.head = null;
    final imported = ExperimentalRecoveryKitCodec.decode(
          sodium: sodium,
          encoded: saved.single,
        ),
        recovery = imported.takeSecret();
    imported.dispose();
    final restored = Store()..restoring = true;
    Stream<Uint8List> input() async* {
      final bytes = destination.bytes;
      for (var i = 0; i < bytes.length; i += 65536) {
        yield Uint8List.fromList(
          bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
        );
      }
      restored.complete = true;
    }

    try {
      await restoreExperimentalCatalogArchive(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedEnvelopeId: identity,
        expectedSnapshotId: snapshot,
        archive: input(),
        createIsolated: () async => restored,
        cleanupIncomplete: (_) async => restored.cleaned = true,
        checkActive: () {},
        requireRetainedHistory: true,
      );
      expect(restored.head, listing.head);
      expect(
        restored.files[hex(identity)],
        envelope,
        reason:
            'Restore materializes the public wrapper for later local repair',
      );
      final recovered = ExperimentalRecoveryEnvelope.unwrap(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedEnvelopeId: identity,
        encoded: envelope,
      );
      final reader = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: recovered,
        vaultId: vault,
      );
      try {
        final h = reader.openHead(restored.head!),
            opened = reader.openCatalog(h, restored.files[hex(h.catalogId)]!);
        expect(reader.recovery(opened)!.encode(), expectedRegistry);
        expect(reader.documents(opened).single.name, 'Fictional.txt');
      } finally {
        reader.close();
        recovered.dispose();
      }
    } finally {
      recovery.dispose();
    }
  });

  for (final changedTime in [false, true]) {
    test(
      'retained history refuses ${changedTime ? 'changed' : 'dropped'} recovery registration',
      () async {
        final wallet = await open(), kit = await setup(wallet);
        await wallet.registerRecoveryKitCandidate(kit);
        final listing = await wallet.documents(),
            entry = listing.recovery!.entries.single,
            root = sodium.secureCopy(port.root!),
            vault = listing.recovery!.vaultId;
        final keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: vault,
        );
        try {
          final h = keys.openHead(listing.head),
              opened = keys.openCatalog(h, port.data!.files[hex(h.catalogId)]!);
          final replacement = ExperimentalRecoveryRegistry(
            vaultId: vault,
            registrations: changedTime
                ? [
                    ExperimentalRecoveryRegistration.create(
                      sodium: sodium,
                      vaultId: vault,
                      envelopeId: entry.envelopeId,
                      recoveryEnvelope: entry.recoveryEnvelope,
                      createdAtUtc: entry.createdAtUtc.add(
                        const Duration(milliseconds: 1),
                      ),
                    ),
                  ]
                : [],
          );
          final child = keys.seal(
            previousHead: listing.head,
            snapshotId: id(201),
            catalogId: id(202),
            documents: keys.documents(opened),
            household: keys.household(opened),
            trips: keys.trips(opened),
            recovery: replacement,
          );
          port.data!.files[hex(id(202))] = child.catalog;
          await expectLater(
            verifyExperimentalRetainedHistory(
              sodium: sodium,
              rootKey: root,
              vaultId: vault,
              head: child.head,
              readObject: (id) => Stream.value(port.data!.files[hex(id)]!),
              checkActive: () {},
              registerKeyRevocation: (_) {},
            ),
            throwsFormatException,
          );
          expect(port.data!.head, listing.head);
        } finally {
          keys.close();
          root.dispose();
        }
      },
    );
  }
}
