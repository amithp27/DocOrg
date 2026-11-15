import 'dart:typed_data';
import 'dart:async';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_reminder_values.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_enrollment_restore.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_retained_backup.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/enrollment_memory_port.dart';

Uint8List id(int n) => Uint8List(16)
  ..[14] = n >> 8
  ..[15] = n & 255;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class HeldEnrollmentPort implements ExperimentalEnrollmentRootPort {
  final memory = MemoryPort();
  final started = Completer<void>(), reply = Completer<Uint8List>();
  Uint8List? received;
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) async {
    received = root;
    started.complete();
    return reply.future;
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) =>
      memory.unwrap(envelope, vault);
  @override
  Future<Uint8List> loadEnrollment(String id) => memory.loadEnrollment(id);
  @override
  Future<void> publishEnrollment(Uint8List encoded) =>
      memory.publishEnrollment(encoded);
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) => memory.openStore(create: create);
  @override
  Future<void> cancel() => memory.cancel();
  @override
  Future<void> close() => memory.close();
}

final class Store implements ExperimentalSyntheticCiphertextStore {
  @override
  String get fixtureId => 'generated-retained';
  @override
  void Function()? onRevoked;
  final files = <String, Uint8List>{};
  Uint8List? head;
  bool complete = false, restoring = false, cleaned = false;
  int commits = 0;
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> stream) async {
    if (files.containsKey(hex(id))) throw StateError('Immutable object exists');
    final bytes = BytesBuilder();
    await for (final part in stream) {
      bytes.add(part);
    }
    files[hex(id)] = bytes.takeBytes();
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final bytes = files[hex(id)] ?? (throw StateError('Missing object'));
    for (var n = 0; n < bytes.length; n += 65536) {
      yield Uint8List.fromList(
        bytes.sublist(n, (n + 65536).clamp(0, bytes.length)),
      );
    }
  }

  @override
  Future<Uint8List?> readHead() async =>
      head == null ? null : Uint8List.fromList(head!);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    if ((expected == null) != (head == null) ||
        (head != null && hex(expected!) != hex(head!)))
      throw StateError('Stale head');
    if (restoring)
      expect(complete, isTrue, reason: 'Archive EOF before publication');
    commits++;
    head = Uint8List.fromList(next);
  }

  @override
  Future<void> close() async {}
  @override
  Future<void> cancel() async {
    onRevoked?.call();
  }
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root, recovery;
  late Store source, destination;
  late Uint8List envelope, snapshot;
  late List<Uint8List> historicalHeads;
  void Function()? revoke;
  var destinationCreates = 0;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    root = sodium.secureRandom(32);
    recovery = sodium.secureRandom(32);
    source = Store();
    destination = Store()..restoring = true;
    destinationCreates = 0;
    historicalHeads = [];
    revoke = null;
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final initial = keys.seal(
        historyGenesis: true,
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      source.files[hex(id(3))] = initial.catalog;
      source.head = initial.head;
      historicalHeads.add(initial.head);
    } finally {
      keys.close();
    }
    Future<void> profile(String name) async {
      await updateExperimentalPrivateHousehold(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        expectedHead: source.head!,
        registerKeyRevocation: (_) {},
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            preferredName: name,
            birthDate: '2000-02-29',
            address: 'Generated address',
          ),
          members: [
            ExperimentalFamilyMember(id: 'family', name: 'Fictional traveler'),
          ],
        ),
      );
      historicalHeads.add(Uint8List.fromList(source.head!));
    }

    await profile('Fictional before');
    for (final kind in [
      ExperimentalDocumentKind.passport,
      ExperimentalDocumentKind.insurance,
    ]) {
      await importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        plaintext: Stream.value(Uint8List(8193)..fillRange(0, 8193, 7)),
        sourceDisplayName: 'generated.bin',
        friendlyName: kind == ExperimentalDocumentKind.passport
            ? 'Historical passport'
            : 'Current policy',
        kind: kind,
        personIds: kind == ExperimentalDocumentKind.passport
            ? {'self'}
            : {'self', 'family'},
        knownPeople: {'self', 'family'},
        registerKeyRevocation: (_) {},
      );
      historicalHeads.add(Uint8List.fromList(source.head!));
    }
    final listing = await readExperimentalWalletDocuments(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: source,
      registerKeyRevocation: (_) {},
    );
    await putExperimentalPrivateTrip(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: source,
      expectedHead: source.head!,
      registerKeyRevocation: (_) {},
      trip: ExperimentalPrivateTrip(
        id: hex(id(9)),
        name: 'Fictional holiday',
        schedule: ExperimentalTripSchedule(
          start: ReminderDay(2027, 2, 20),
          end: ReminderDay(2027, 2, 24),
          remindBeforeDays: 7,
        ),
        tasks: [
          ExperimentalTripTask(
            id: hex(id(10)),
            title: 'Collect fictional visa',
            reminder: DocumentReminderDraft(date: ReminderDay(2027, 2, 10)),
          ),
        ],
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
        travelerIds: {'self', 'family'},
        documentIds: {for (final d in listing.documents) hex(d.documentId)},
      ),
    );
    historicalHeads.add(Uint8List.fromList(source.head!));
    await profile('Fictional after');
    await deleteExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: source,
      documentId: listing.documents
          .firstWhere((d) => d.kind == ExperimentalDocumentKind.passport)
          .documentId,
      expectedHead: source.head!,
      registerKeyRevocation: (_) {},
    );
    historicalHeads.add(Uint8List.fromList(source.head!));
    final finalKeys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      snapshot = finalKeys.openHead(source.head!).snapshotId;
    } finally {
      finalKeys.close();
    }
    envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: root,
      vaultId: id(1),
      envelopeId: id(10),
    );
  });
  tearDown(() {
    root.dispose();
    recovery.dispose();
  });
  Future<List<Uint8List>> export({SecureKey? key}) =>
      writeExperimentalRetainedArchive(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        reviewedHead: source.head!,
        recoveryKey: key ?? recovery,
        envelopeId: id(10),
        recoveryEnvelope: envelope,
        registerKeyRevocation: (callback) => revoke = callback,
      ).toList();
  Future<String> restore(List<Uint8List> chunks, {SecureKey? key}) {
    Stream<Uint8List> input() async* {
      for (final chunk in chunks) {
        yield chunk;
      }
      destination.complete = true;
    }

    return restoreExperimentalCatalogArchive(
      sodium: sodium,
      recoveryKey: key ?? recovery,
      expectedVaultId: id(1),
      expectedSnapshotId: snapshot,
      expectedEnvelopeId: id(10),
      archive: input(),
      createIsolated: () async {
        destinationCreates++;
        return destination;
      },
      cleanupIncomplete: (_) async {
        destination.cleaned = true;
        destination.files.clear();
      },
      checkActive: () {},
    );
  }

  Future<ExperimentalRetainedCut> inspect(Store store, SecureKey key) =>
      verifyExperimentalRetainedHistory(
        sodium: sodium,
        rootKey: key,
        vaultId: id(1),
        head: store.head!,
        readObject: store.readObject,
        checkActive: () {},
        registerKeyRevocation: (_) {},
      );

  test('restore revocation blocks publication while waiting for more archive input', () async {
    final chunks = await export(), input = StreamController<Uint8List>();
    final created = Completer<void>();
    void Function()? cancel;
    final future = restoreExperimentalCatalogArchive(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: id(1),
      expectedSnapshotId: snapshot,
      expectedEnvelopeId: id(10),
      archive: input.stream,
      createFromRecoveredRoot: (root, vault) async {
        created.complete();
        return destination;
      },
      cleanupIncomplete: (_) async {
        destination.cleaned = true;
      },
      checkActive: () {},
      registerKeyRevocation: (callback) => cancel = callback,
    );
    final rejected = expectLater(future, throwsA(anything));
    for (final chunk in chunks.take(3)) {
      input.add(chunk);
    }
    await created.future;
    cancel!();
    await input.close();
    await rejected;
    expect(destination.commits, 0);
    expect(cancel, isNull);
  });
  test('enrollment cancellation immediately clears its owned pending root transfer', () async {
    final archive = await export(), before = Uint8List.fromList(source.head!);
    final port = HeldEnrollmentPort();
    void Function()? cancel;
    final operation = restoreExperimentalDeviceEnrollment(
      sodium: sodium,
      port: port,
      recoveryKey: recovery,
      expectedVaultId: id(1),
      expectedSnapshotId: snapshot,
      expectedEnvelopeId: id(10),
      archive: Stream.fromIterable(archive),
      registerKeyRevocation: (callback) => cancel = callback,
    );
    final rejected = expectLater(operation, throwsA(anything));
    await port.started.future;
    expect(port.received, hasLength(32));
    cancel!();
    expect(port.received, everyElement(0));
    port.reply.completeError(StateError('Generated authentication cancelled'));
    await rejected;
    expect(port.memory.storeOpens, isEmpty);
    expect(port.memory.record, isNull);
    expect(port.memory.closes, 1);
    expect(cancel, isNull);
    expect(source.head, before);
    port.memory.dispose();
  });
  test('wrong kit refuses restore before creating a destination', () async {
    final archive = await export(), wrong = sodium.secureRandom(32);
    try {
      await expectLater(restore(archive, key: wrong), throwsA(anything));
    } finally {
      wrong.dispose();
    }
    expect(destinationCreates, 0);
    expect(destination.files, isEmpty);
    expect(destination.cleaned, isFalse);
  });
  test('verified archive enrolls a fresh device port and reopens profile/trip/document data', () async {
    final archive = await export();
    final fresh = MemoryPort();
    MemoryPort? reopenedPort;
    ExperimentalEnrolledWalletSession? session;
    try {
      final locator = await restoreExperimentalDeviceEnrollment(
        sodium: sodium,
        port: fresh,
        recoveryKey: recovery,
        expectedVaultId: id(1),
        expectedSnapshotId: snapshot,
        expectedEnvelopeId: id(10),
        archive: Stream.fromIterable(archive),
        registerKeyRevocation: (_) {},
      );
      expect(locator, fresh.enrollmentId);
      expect(fresh.wraps, 1);
      expect(fresh.storeOpens, [true]);
      expect(fresh.transfer, everyElement(0));
      expect(fresh.record, isNotNull);
      reopenedPort = MemoryPort()
        ..root = Uint8List.fromList(fresh.root!)
        ..record = Uint8List.fromList(fresh.record!)
        ..data = fresh.data;
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: reopenedPort,
        locator: locator,
        registerKeyRevocation: (_) {},
      );
      final listing = await session.documents();
      expect(listing.documents.single.name, 'Current policy');
      expect(listing.household!.profile.preferredName, 'Fictional after');
      expect(listing.trips!.trips.single.name, 'Fictional holiday');
      final trip = listing.trips!.trips.single;
      expect(trip.schedule!.start, ReminderDay(2027, 2, 20));
      expect(trip.schedule!.end, ReminderDay(2027, 2, 24));
      expect(trip.schedule!.remindBeforeDays, 7);
      expect(trip.tasks.single.title, 'Collect fictional visa');
      expect(trip.tasks.single.reminder!.date, ReminderDay(2027, 2, 10));
      expect(reopenedPort.storeOpens, [false]);
    } finally {
      await session?.close();
      fresh.dispose();
      reopenedPort?.dispose();
    }
  });
  test('failed enrollment publication retains verified destination and source archive', () async {
    final archive = await export(), original = Uint8List.fromList(source.head!);
    final fresh = MemoryPort()..failPublish = true;
    try {
      await expectLater(
        restoreExperimentalDeviceEnrollment(
          sodium: sodium,
          port: fresh,
          recoveryKey: recovery,
          expectedVaultId: id(1),
          expectedSnapshotId: snapshot,
          expectedEnvelopeId: id(10),
          archive: Stream.fromIterable(archive),
          registerKeyRevocation: (_) {},
        ),
        throwsA(isA<ExperimentalRestoreNeedsReconciliation>()),
      );
      expect(fresh.record, isNull);
      expect(fresh.data, isNotNull);
      expect(fresh.storeOpens, [true]);
      expect(fresh.transfer, everyElement(0));
      expect(source.head, original);
      expect(archive, isNotEmpty);
    } finally {
      fresh.dispose();
    }
  });
  test('kit and archive restore complete retained metadata and deleted originals without source state', () async {
    final archive = await export();
    final expected = historicalHeads.reversed.toList();
    final expectedHead = Uint8List.fromList(source.head!);
    root.dispose();
    source.files.clear();
    source.head = null;
    expect(await restore(archive), destination.fixtureId);
    expect(destination.head, expectedHead);
    expect(destination.commits, 1);
    final recovered = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: id(1),
      expectedEnvelopeId: id(10),
      encoded: envelope,
    );
    try {
      final cut = await inspect(destination, recovered);
      expect(cut.snapshots.length, expected.length);
      expect(cut.payloads.length, 2);
      for (var n = 0; n < expected.length; n++) {
        expect(cut.snapshots[n].head, expected[n]);
      }
      final current = await readExperimentalWalletDocuments(
        sodium: sodium,
        rootKey: recovered,
        vaultId: id(1),
        store: destination,
        registerKeyRevocation: (_) {},
      );
      expect(current.documents.single.name, 'Current policy');
      expect(current.household!.profile.preferredName, 'Fictional after');
      expect(current.household!.members.single.name, 'Fictional traveler');
      expect(current.trips!.trips.single.documentIds.length, 1);
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: recovered,
        vaultId: id(1),
      );
      try {
        final previous = cut.snapshots[1];
        final opened = keys.openCatalog(
          keys.openHead(previous.head),
          previous.catalog,
        );
        expect(
          keys.documents(opened).map((d) => d.name),
          contains('Historical passport'),
        );
        expect(keys.trips(opened)!.trips.single.documentIds.length, 2);
      } finally {
        keys.close();
      }
    } finally {
      recovered.dispose();
    }
  });
  test(
    'missing or tampered historical-only payload prevents any archive output',
    () async {
      final cut = await inspect(source, root);
      final old = cut.snapshots[1];
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      late String historical;
      try {
        final opened = keys.openCatalog(keys.openHead(old.head), old.catalog);
        historical = hex(
          keys
              .documents(opened)
              .firstWhere((d) => d.name == 'Historical passport')
              .assets
              .single
              .payloadId,
        );
      } finally {
        keys.close();
      }
      final saved = source.files.remove(historical)!;
      var emitted = 0;
      await expectLater(
        writeExperimentalRetainedArchive(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: source,
          reviewedHead: source.head!,
          recoveryKey: recovery,
          envelopeId: id(10),
          recoveryEnvelope: envelope,
          registerKeyRevocation: (_) {},
        ).map((chunk) {
          emitted++;
          return chunk;
        }).toList(),
        throwsStateError,
      );
      expect(emitted, 0);
      source.files[historical] = Uint8List.fromList(saved)
        ..[saved.length - 1] ^= 1;
      await expectLater(export(), throwsA(anything));
      expect(source.head, historicalHeads.last);
    },
  );
  test(
    'wrong recovery secret and stale reviewed head never produce output',
    () async {
      final wrong = sodium.secureRandom(32);
      try {
        await expectLater(export(key: wrong), throwsA(anything));
      } finally {
        wrong.dispose();
      }
      await expectLater(
        writeExperimentalRetainedArchive(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: source,
          reviewedHead: historicalHeads.first,
          recoveryKey: recovery,
          envelopeId: id(10),
          recoveryEnvelope: envelope,
          registerKeyRevocation: (_) {},
        ).toList(),
        throwsStateError,
      );
      expect(revoke, isNull);
      expect(source.head, historicalHeads.last);
    },
  );
  test('truncated or appended archive never publishes restored head', () async {
    final chunks = await export();
    for (final extra in [false, true]) {
      destination = Store()..restoring = true;
      final altered = chunks.map(Uint8List.fromList).toList();
      if (extra) {
        altered.add(Uint8List.fromList([1]));
      } else {
        altered.removeLast();
      }
      await expectLater(restore(altered), throwsA(anything));
      expect(destination.commits, 0);
      expect(destination.head, isNull);
      expect(destination.cleaned, isTrue);
    }
  });
  test(
    'legacy ancestry is retained but cannot be labelled complete backup',
    () async {
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        final legacy = keys.seal(
          snapshotId: id(30),
          catalogId: id(31),
          documents: [],
        );
        source.head = legacy.head;
        source.files[hex(id(31))] = legacy.catalog;
      } finally {
        keys.close();
      }
      final preserved = Uint8List.fromList(source.head!);
      final count = source.files.length;
      await expectLater(
        export(),
        throwsA(isA<ExperimentalLegacyHistoryUnavailable>()),
      );
      expect(source.head, preserved);
      expect(source.files.length, count);
    },
  );
  test('revocation after the first transport chunk withholds later bytes and restores ownership', () async {
    var priorCalls = 0, emitted = 0;
    void prior() {
      priorCalls++;
    }

    source.onRevoked = prior;
    final before = Uint8List.fromList(source.head!);
    final output =
        writeExperimentalRetainedArchive(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: source,
          reviewedHead: before,
          recoveryKey: recovery,
          envelopeId: id(10),
          recoveryEnvelope: envelope,
          registerKeyRevocation: (callback) => revoke = callback,
        ).map((chunk) {
          emitted++;
          if (emitted == 1) source.onRevoked?.call();
          return chunk;
        }).toList();
    await expectLater(output, throwsStateError);
    expect(emitted, 1);
    expect(priorCalls, 1);
    expect(identical(source.onRevoked, prior), isTrue);
    expect(revoke, isNull);
    expect(source.head, before);
  });
  test(
    'history cap refuses an over-budget chain without modifying it',
    () async {
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        final first = keys.seal(
          historyGenesis: true,
          snapshotId: id(100),
          catalogId: id(101),
          documents: [],
        );
        source.files[hex(id(101))] = first.catalog;
        source.head = first.head;
        for (var n = 0; n < ExperimentalRetainedCut.maxSnapshots; n++) {
          final next = keys.seal(
            previousHead: source.head,
            snapshotId: id(200 + n * 2),
            catalogId: id(201 + n * 2),
            documents: [],
          );
          source.files[hex(id(201 + n * 2))] = next.catalog;
          source.head = next.head;
        }
      } finally {
        keys.close();
      }
      final before = Uint8List.fromList(source.head!);
      final count = source.files.length;
      await expectLater(export(), throwsFormatException);
      expect(source.head, before);
      expect(source.files.length, count);
    },
  );
  test('retained bundle refuses truncation, trailing data, excessive counts and old decoder', () async {
    final cut = await inspect(source, root);
    final bytes = ExperimentalRestoreCatalogBundle.encodeRetained(
      cut.snapshots,
    );
    expect(
      ExperimentalRestoreCatalogBundle.decodeSnapshots(bytes).length,
      cut.snapshots.length,
    );
    for (final malformed in [
      Uint8List.fromList(bytes.sublist(0, bytes.length - 1)),
      Uint8List.fromList([...bytes, 0]),
      Uint8List.fromList(bytes)
        ..[5] = 255
        ..[6] = 255,
    ]) {
      expect(
        () => ExperimentalRestoreCatalogBundle.decodeSnapshots(malformed),
        throwsFormatException,
      );
    }
    expect(
      () => ExperimentalRestoreCatalogBundle.decode(bytes),
      throwsFormatException,
    );
  });
  test('validly authenticated transport with missing or reordered ancestry is rejected', () async {
    final cut = await inspect(source, root);
    for (final omitted in [false, true]) {
      final records = [...cut.snapshots];
      if (omitted) {
        records.removeAt(1);
      } else {
        final value = records[1];
        records[1] = records[2];
        records[2] = value;
      }
      final bundle = ExperimentalRestoreCatalogBundle.encodeRetained(records);
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      late Uint8List catalogId;
      try {
        catalogId = keys.openHead(source.head!).catalogId;
      } finally {
        keys.close();
      }
      Uint8List hash(Uint8List bytes) =>
          sodium.crypto.genericHash.call(message: bytes, outLen: 32);
      final catalog = ExperimentalBackupEntry(
        id: catalogId,
        kind: 2,
        length: bundle.length,
        digest: hash(bundle),
      );
      final inventoryKey = sodium.crypto.kdf.deriveFromKey(
        masterKey: root,
        context: 'DSINV001',
        subkeyId: BigInt.one,
        subkeyLen: 32,
      );
      late Uint8List inventory;
      try {
        inventory = ExperimentalBackupInventory.seal(
          sodium: sodium,
          inventoryKey: inventoryKey,
          vaultId: id(1),
          snapshotId: snapshot,
          envelopeId: id(10),
          entries: [
            ExperimentalBackupEntry(
              id: id(10),
              kind: 1,
              length: envelope.length,
              digest: hash(envelope),
            ),
            catalog,
            ...cut.payloads,
          ],
        );
      } finally {
        inventoryKey.dispose();
      }
      final altered = await ExperimentalBackupArchive.write(
        sodium: sodium,
        vaultId: id(1),
        snapshotId: snapshot,
        envelopeId: id(10),
        envelope: envelope,
        inventory: inventory,
        objects: [
          ExperimentalArchiveObject(
            entry: catalog,
            openRead: () => Stream.value(bundle),
          ),
          for (final payload in cut.payloads)
            ExperimentalArchiveObject(
              entry: payload,
              openRead: () => source.readObject(payload.id),
            ),
        ],
        checkActive: () {},
      ).toList();
      destination = Store()..restoring = true;
      await expectLater(restore(altered), throwsA(anything));
      expect(destination.head, isNull);
      expect(destination.cleaned, isTrue);
    }
  });
}
