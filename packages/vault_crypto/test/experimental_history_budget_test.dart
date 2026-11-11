import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_history_budget.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/document_store_fixture.dart';
import 'support/enrollment_memory_port.dart';

Uint8List id(int value) => Uint8List(16)
  ..[14] = value >> 8
  ..[15] = value & 255;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late Store store;
  var active = true;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    store = Store();
    active = true;
  });
  tearDown(() => root.dispose());
  void check() {
    if (!active) throw StateError('Generated revocation');
  }

  void seed(int depth, {bool legacy = false, bool repeatSnapshot = false}) {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      for (var n = 0; n < depth; n++) {
        final catalog = id(1000 + n),
            sealed = keys.seal(
              snapshotId: id(repeatSnapshot && n == 2 ? 2000 : 2000 + n),
              catalogId: catalog,
              previousHead: store.head,
              historyGenesis: n == 0 && !legacy,
              documents: [],
            );
        store.files[hex(catalog)] = sealed.catalog;
        store.head = sealed.head;
      }
    } finally {
      keys.close();
    }
  }

  Future<void> guard({Stream<Uint8List> Function(Uint8List)? read}) =>
      requireExperimentalHistoryCapacity(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        head: store.head!,
        readObject: read ?? store.readObject,
        checkActive: check,
      );
  Future<void> import() async {
    await importExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: store,
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      sourceDisplayName: 'Generated',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
      registerKeyRevocation: (_) {},
    );
  }

  test('127 authenticated snapshots leave room for one new commit', () async {
    seed(ExperimentalRetainedCut.maxSnapshots - 1);
    await guard();
    expect(store.reads, hasLength(127));
    expect(store.installs, 0);
    expect(store.commits, 0);
  });
  test(
    '128 authenticated snapshots refuse growth with all source bytes retained',
    () async {
      seed(ExperimentalRetainedCut.maxSnapshots);
      final before = Uint8List.fromList(store.head!),
          files = Map.of(store.files);
      await expectLater(
        guard(),
        throwsA(isA<ExperimentalHistoryCapacityReached>()),
      );
      expect(store.reads, hasLength(128));
      expect(store.head, before);
      expect(store.files, files);
      expect(store.installs, 0);
      expect(store.commits, 0);
    },
  );
  test('import can publish the last supported revision and full retained verification still works', () async {
    seed(127);
    await import();
    final cut = await verifyExperimentalRetainedHistory(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      head: store.head!,
      readObject: store.readObject,
      checkActive: check,
      registerKeyRevocation: (_) {},
    );
    expect(cut.snapshots, hasLength(128));
    expect(cut.payloads, hasLength(1));
  });
  test('refused import consumes no source and stages no new file', () async {
    seed(128);
    final before = Uint8List.fromList(store.head!), files = Map.of(store.files);
    var consumed = 0;
    Stream<Uint8List> input() async* {
      consumed++;
      yield Uint8List.fromList([7]);
    }

    await expectLater(
      importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        plaintext: input(),
        sourceDisplayName: 'Generated',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
        registerKeyRevocation: (_) {},
      ),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    expect(consumed, 0);
    expect(store.installs, 0);
    expect(store.commits, 0);
    expect(store.head, before);
    expect(store.files, files);
  });
  test('metadata change refuses before staging and retains original profile/head/history', () async {
    seed(128);
    final before = Uint8List.fromList(store.head!), files = Map.of(store.files);
    await expectLater(
      updateExperimentalPrivateHousehold(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: before,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(preferredName: 'Generated'),
        ),
        registerKeyRevocation: (_) {},
      ),
      throwsA(isA<ExperimentalHistoryCapacityReached>()),
    );
    expect(store.installs, 0);
    expect(store.commits, 0);
    expect(store.head, before);
    expect(store.files, files);
  });
  test(
    'legacy anchor remains untracked and cannot become a complete backup',
    () async {
      seed(4, legacy: true);
      final before = Uint8List.fromList(store.head!);
      await guard();
      expect(store.reads, hasLength(4));
      expect(store.head, before);
      await expectLater(
        verifyExperimentalRetainedHistory(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          head: before,
          readObject: store.readObject,
          checkActive: check,
          registerKeyRevocation: (_) {},
        ),
        throwsA(isA<ExperimentalLegacyHistoryUnavailable>()),
      );
    },
  );
  test(
    'repeated authenticated snapshot identity refuses even below capacity',
    () async {
      seed(3, repeatSnapshot: true);
      await expectLater(guard(), throwsFormatException);
      expect(store.installs, 0);
      expect(store.commits, 0);
    },
  );
  test('missing or corrupt ancestor cannot authorize another commit', () async {
    seed(4);
    final key = hex(id(1001)),
        before = Uint8List.fromList(store.head!),
        old = store.files.remove(key)!;
    await expectLater(guard(), throwsStateError);
    store.files[key] = Uint8List.fromList(old)..[20] ^= 1;
    await expectLater(guard(), throwsA(anything));
    expect(store.head, before);
    expect(store.installs, 0);
  });
  test('untrusted empty oversized or over-budget catalog frames reject before copying unbounded data', () async {
    seed(1);
    for (final frames in [
      <Uint8List>[Uint8List(0)],
      <Uint8List>[Uint8List(65537)],
      <Uint8List>[Uint8List(65536), Uint8List(1000)],
    ]) {
      await expectLater(
        guard(read: (_) => Stream.fromIterable(frames)),
        throwsFormatException,
      );
    }
    expect(store.installs, 0);
  });
  test(
    'revocation during metadata IO rejects before touching disposed root again',
    () async {
      seed(2);
      Stream<Uint8List> read(Uint8List value) async* {
        active = false;
        root.dispose();
        yield Uint8List.fromList(store.files[hex(value)]!);
      }

      await expectLater(guard(read: read), throwsStateError);
      expect(store.installs, 0);
    },
  );
  test('stale reviewed head refuses before ancestry or input reads', () async {
    seed(3);
    var consumed = 0;
    Stream<Uint8List> input() async* {
      consumed++;
      yield Uint8List.fromList([7]);
    }

    await expectLater(
      importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        plaintext: input(),
        sourceDisplayName: 'Generated',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
        reviewedHead: Uint8List.fromList(store.head!)..[0] ^= 1,
        registerKeyRevocation: (_) {},
      ),
      throwsStateError,
    );
    expect(store.reads, isEmpty);
    expect(consumed, 0);
    expect(store.installs, 0);
  });
  test(
    'recovery candidate refuses before secret/envelope creation at capacity',
    () async {
      final memory = MemoryPort();
      ExperimentalEnrolledWalletSession? session;
      try {
        await prepareSyntheticDeviceEnrollment(
          port: memory,
          registerKeyRevocation: (_) {},
        );
        final vault = ExperimentalDeviceEnrollment.inspect(memory.record!)
                .vaultId,
            borrowed = sodium.secureCopy(memory.root!),
            keys = ExperimentalWalletCatalogSession.open(
              sodium: sodium,
              rootKey: borrowed,
              vaultId: vault,
            );
        try {
          for (var n = 1; n < 128; n++) {
            final catalog = id(3000 + n),
                sealed = keys.seal(
                  previousHead: memory.data!.head,
                  snapshotId: id(4000 + n),
                  catalogId: catalog,
                  documents: [],
                );
            memory.data!.files[hex(catalog)] = sealed.catalog;
            memory.data!.head = sealed.head;
          }
        } finally {
          keys.close();
          borrowed.dispose();
        }
        session = await ExperimentalEnrolledWalletSession.unlock(
          port: memory,
          locator: memory.enrollmentId!,
          registerKeyRevocation: (_) {},
        );
        final before = Uint8List.fromList(memory.data!.head!),
            files = Map.of(memory.data!.files);
        await expectLater(
          session.createRecoveryKitCandidate(reviewedHead: before),
          throwsA(isA<ExperimentalHistoryCapacityReached>()),
        );
        expect(memory.data!.head, before);
        expect(memory.data!.files, files);
        await session.close();
        session = null;
        final controller = ExperimentalWalletController(
          locator: memory.enrollmentId!,
          createPort: () => memory,
        );
        try {
          await controller.unlock();
          await expectLater(
            controller.createRecoveryKitCandidate(
              reviewedHead: before,
              action: controller.beginAction(),
            ),
            throwsA(isA<ExperimentalHistoryCapacityReached>()),
          );
          await controller.lock();
          expect(controller.problem, ExperimentalWalletProblem.historyCapacity);
          expect(memory.data!.head, before);
          expect(memory.data!.files, files);
        } finally {
          await controller.dispose();
        }
      } finally {
        await session?.close();
        memory.dispose();
      }
    },
  );
  test('authenticated ancestry matches full parser across schema1 through5 and returns copied parents', () {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      Uint8List? genesis;
      for (var version = 1; version <= 5; version++) {
        final encoded = keys.seal(
          snapshotId: id(6000 + version),
          catalogId: id(7000 + version),
          documents: [],
          household: version == 2 || version == 5
              ? ExperimentalPrivateHousehold(
                  profile: ExperimentalPrivateProfile(
                    preferredName: 'Generated',
                  ),
                )
              : null,
          trips: version == 3 ? ExperimentalPrivateTrips([]) : null,
          historyGenesis: version == 4,
          previousHead: version == 5 ? genesis : null,
          recovery: version == 5
              ? ExperimentalRecoveryRegistry(vaultId: id(1), registrations: [])
              : null,
        );
        expect(encoded.catalog[4], version);
        if (version == 4) genesis = encoded.head;
        final head = keys.openHead(encoded.head),
            full = keys.openCatalog(head, encoded.catalog),
            ancestry = keys.inspectAuthenticatedAncestry(head, encoded.catalog);
        expect(ancestry.tracksHistory, keys.tracksHistory(full));
        expect(ancestry.parentHead, keys.parentHead(full));
        final copy = ancestry.parentHead;
        if (copy != null) copy[0] ^= 1;
        expect(ancestry.parentHead, keys.parentHead(full));
      }
    } finally {
      keys.close();
    }
  });
  test('ancestry rejects corrupt bytes foreign head ownership and closed keys without fallback', () {
    seed(2);
    final keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
        ),
        other = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
        );
    try {
      final head = keys.openHead(store.head!),
          bytes = store.files[hex(head.catalogId)]!,
          corrupt = Uint8List.fromList(bytes)..[bytes.length - 1] ^= 1;
      expect(
        () => keys.inspectAuthenticatedAncestry(head, corrupt),
        throwsFormatException,
      );
      expect(
        () => other.inspectAuthenticatedAncestry(head, bytes),
        throwsStateError,
      );
      keys.close();
      expect(
        () => keys.inspectAuthenticatedAncestry(head, bytes),
        throwsStateError,
      );
    } finally {
      keys.close();
      other.close();
    }
  });
}
