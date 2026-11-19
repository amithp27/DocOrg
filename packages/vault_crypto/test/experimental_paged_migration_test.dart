import 'dart:typed_data';
import 'dart:async';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_paged_backup.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/paged_snapshot_fixture.dart';
import 'experimental_paged_records_test.dart' show CopyFaultSodium;

final class MigrationStore
    implements
        ExperimentalPagedMigrationSource,
        ExperimentalPagedMigrationStore {
  final inner = PagedMemoryStore();
  Future<void> Function(Uint8List)? beforeRead;
  final Object scope = Object();
  @override
  Object get storageScope => scope;
  @override
  String get fixtureId => 'generated-migration';
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? callback) => inner.onRevoked = callback;
  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    inner.check();
    for (final entry in inner.objects.entries) {
      yield ExperimentalPreservationObject(
        id: Uint8List.fromList([
          for (var i = 0; i < 32; i += 2)
            int.parse(entry.key.substring(i, i + 2), radix: 16),
        ]),
        length: entry.value.length,
      );
    }
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    await beforeRead?.call(id);
    yield* inner.readObject(id);
  }

  @override
  Future<Uint8List?> readHead() => inner.readHead();
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> stream) =>
      inner.installObject(id, stream);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) =>
      inner.commitHead(expected, next);
  @override
  Future<ExperimentalPreservationTarget> beginPreservation() async => this;
  @override
  Future<void> finishPreservation() async {}
  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() => inner.close();
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late MigrationStore source, target;
  late SecureKey recovery;
  late Uint8List envelope;
  final sessions = <ExperimentalPagedWalletSession>[];
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    fixture = PagedFixture(sodium);
    source = MigrationStore();
    target = MigrationStore();
    recovery = sodium.secureRandom(32);
    envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      envelopeId: pagedId(500),
    );
  });
  tearDown(() {
    for (final s in sessions) s.close();
    sessions.clear();
    recovery.dispose();
    fixture.close();
  });
  ExperimentalPagedWalletSession session() {
    final s = fixture.session();
    sessions.add(s);
    return s;
  }

  Future<void> prepare({int snapshots = 3}) async {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
    );
    try {
      final docs = await fixture.documents(3);
      await fixture.installPayloads(source);
      await source.installObject(pagedId(500), Stream.value(envelope));
      final registry = ExperimentalRecoveryRegistry(
        vaultId: pagedId(1),
        registrations: [
          ExperimentalRecoveryRegistration.create(
            sodium: sodium,
            vaultId: pagedId(1),
            envelopeId: pagedId(500),
            recoveryEnvelope: envelope,
            createdAtUtc: DateTime.utc(2026),
          ),
        ],
      );
      final household = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Generated Profile'),
      );
      final genesis = keys.seal(
        snapshotId: pagedId(8000),
        catalogId: pagedId(9000),
        documents: [],
        historyGenesis: true,
      );
      final full = keys.seal(
        snapshotId: pagedId(8001),
        catalogId: pagedId(9001),
        documents: docs,
        previousHead: genesis.head,
        household: household,
        recovery: registry,
      );
      final current = keys.seal(
        snapshotId: pagedId(8002),
        catalogId: pagedId(9002),
        documents: docs.sublist(1),
        previousHead: full.head,
        household: household,
        recovery: registry,
      );
      for (final item in [
        (9000, genesis.catalog),
        (9001, full.catalog),
        (9002, current.catalog),
      ])
        await source.installObject(pagedId(item.$1), Stream.value(item.$2));
      await source.installObject(pagedId(700), const Stream.empty());
      await source.installObject(
        pagedId(701),
        Stream.value(Uint8List.fromList([7, 8, 9])),
      );
      var head = current.head;
      for (var index = 3; index < snapshots; index++) {
        final next = keys.seal(
          snapshotId: pagedId(8000 + index),
          catalogId: pagedId(9000 + index),
          documents: docs.sublist(1),
          previousHead: head,
          household: household,
          recovery: registry,
        );
        await source.installObject(
          pagedId(9000 + index),
          Stream.value(next.catalog),
        );
        head = next.head;
      }
      source.inner.head = head;
    } finally {
      keys.close();
      fixture.releaseInputKeys();
    }
  }

  Future<ExperimentalPagedMigrationResult> migrate({void Function()? check}) =>
      migrateExperimentalLegacyToPaged(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        reviewedHead: source.inner.head!,
        source: source,
        target: target,
        createdAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
        checkCurrent: check ?? () {},
      );
  Future<Uint8List> collect(Stream<Uint8List> input) async {
    final bytes = BytesBuilder();
    await for (final chunk in input) bytes.add(chunk);
    return bytes.takeBytes();
  }

  Stream<Uint8List> chunks(Uint8List wire) async* {
    for (var i = 0; i < wire.length; i += 65536)
      yield Uint8List.fromList(
        wire.sublist(i, (i + 65536).clamp(0, wire.length)),
      );
  }

  test('migration preserves every opaque byte, metadata and complete legacy history', () async {
    await prepare();
    final old = Uint8List.fromList(source.inner.head!),
        original = {
          for (final e in source.inner.objects.entries)
            e.key: Uint8List.fromList(e.value),
        };
    final result = await migrate();
    expect(result.originalHead, old);
    expect(source.inner.head, old);
    expect(target.inner.head, result.head);
    expect(result.head[4], 2);
    expect(result.preservation.objects, hasLength(original.length));
    for (final entry in original.entries) {
      expect(source.inner.objects[entry.key], entry.value);
      expect(target.inner.objects[entry.key], entry.value);
    }
    final s = session(),
        opened = await s.openSnapshot(head: result.head, source: target);
    expect(opened.documents, hasLength(2));
    expect(opened.household!.profile.officialName, 'Generated Profile');
    final proof = await s.verifySnapshot(opened, legacyRootKey: fixture.root);
    expect(proof.historySnapshots, 4);
    expect(
      proof.objects.where(
        (o) => o.kind == ExperimentalPagedClosureKind.legacyCatalog,
      ),
      hasLength(3),
    );
    expect(
      proof.objects.where(
        (o) => o.kind == ExperimentalPagedClosureKind.payload,
      ),
      hasLength(3),
    );
    opened.close();
  });
  test(
    'mixed backup restores historical-only payloads and legacy catalog bytes',
    () async {
      await prepare();
      await migrate();
      final wire = await collect(
        writeExperimentalPagedBackup(
          sodium: sodium,
          rootKey: fixture.root,
          recoveryKey: recovery,
          vaultId: pagedId(1),
          envelopeId: pagedId(500),
          recoveryEnvelope: envelope,
          reviewedHead: target.inner.head!,
          source: target,
          checkActive: () {},
        ),
      );
      final restored = MigrationStore();
      await restoreExperimentalPagedBackup(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: pagedId(1),
        expectedEnvelopeId: pagedId(500),
        archive: chunks(wire),
        createIsolated: (_, __) async => restored,
        checkActive: () {},
      );
      expect(restored.inner.head, target.inner.head);
      expect(
        restored.inner.objects[pagedHex(pagedId(100000))],
        source.inner.objects[pagedHex(pagedId(100000))],
      );
      for (final i in [9000, 9001, 9002])
        expect(
          restored.inner.objects[pagedHex(pagedId(i))],
          source.inner.objects[pagedHex(pagedId(i))],
        );
      expect(
        restored.inner.objects.containsKey(pagedHex(pagedId(700))),
        isFalse,
      );
      expect(target.inner.objects.containsKey(pagedHex(pagedId(700))), isTrue);
      restored.inner.closed = false;
      final s = session(),
          opened = await s.openSnapshot(
            head: restored.inner.head!,
            source: restored,
          );
      expect(
        (await s.verifySnapshot(
          opened,
          legacyRootKey: fixture.root,
        )).historySnapshots,
        4,
      );
      opened.close();
    },
  );
  test('128 retained legacy snapshots migrate, accept a paged edit and round-trip intact', () async {
    await prepare(snapshots: 128);
    final oldHead = Uint8List.fromList(source.inner.head!);
    final original = {
      for (final e in source.inner.objects.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final result = await migrate();
    expect(source.inner.head, oldHead);
    await renameExperimentalDocument(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      store: target,
      expectedHead: result.head,
      documentId: pagedId(1001),
      name: 'Generated migrated record',
      registerKeyRevocation: (_) {},
    );
    for (final entry in original.entries) {
      expect(source.inner.objects[entry.key], entry.value);
      expect(target.inner.objects[entry.key], entry.value);
    }
    final proof = await session().verifyTraversal(
      head: target.inner.head!,
      publishedHead: target.inner.head!,
      source: target,
      legacyRootKey: fixture.root,
      checkCurrent: () {},
    );
    expect(proof.historySnapshots, 130);
    final wire = await collect(
      writeExperimentalPagedBackup(
        sodium: sodium,
        rootKey: fixture.root,
        recoveryKey: recovery,
        vaultId: pagedId(1),
        envelopeId: pagedId(500),
        recoveryEnvelope: envelope,
        reviewedHead: target.inner.head!,
        source: target,
        checkActive: () {},
      ),
    );
    final restored = MigrationStore();
    await restoreExperimentalPagedBackup(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: pagedId(1),
      expectedEnvelopeId: pagedId(500),
      archive: chunks(wire),
      createIsolated: (_, __) async => restored,
      checkActive: () {},
    );
    restored.inner.closed = false;
    final restoredProof = await session().verifyTraversal(
      head: restored.inner.head!,
      publishedHead: restored.inner.head!,
      source: restored,
      legacyRootKey: fixture.root,
      checkCurrent: () {},
    );
    expect(restored.inner.head, target.inner.head);
    expect(restoredProof.historySnapshots, 130);
    for (var index = 0; index < 128; index++) {
      final id = pagedHex(pagedId(9000 + index));
      expect(restored.inner.objects[id], original[id]);
    }
    expect(
      restored.inner.objects[pagedHex(pagedId(100000))],
      original[pagedHex(pagedId(100000))],
    );
  });
  test('missing old ancestry refuses before any destination copy', () async {
    await prepare();
    source.inner.objects.remove(pagedHex(pagedId(9000)));
    final head = Uint8List.fromList(source.inner.head!);
    await expectLater(migrate(), throwsStateError);
    expect(target.inner.head, isNull);
    expect(target.inner.objects, isEmpty);
    expect(source.inner.head, head);
  });
  test(
    'wrong root and foreign-source anchors never authorize a mixed proof',
    () async {
      await prepare();
      final s = session(), wrong = sodium.secureRandom(32);
      try {
        await expectLater(
          s.verifyLegacyAnchor(
            rootKey: wrong,
            head: source.inner.head!,
            source: source,
            checkCurrent: () {},
          ),
          throwsA(isA<Exception>()),
        );
      } finally {
        wrong.dispose();
      }
      final anchor = await s.verifyLegacyAnchor(
        rootKey: fixture.root,
        head: source.inner.head!,
        source: source,
        checkCurrent: () {},
      );
      await migrate();
      final opened = await s.openSnapshot(
        head: target.inner.head!,
        source: target,
      );
      await expectLater(
        s.verifySnapshot(opened, legacyAnchor: anchor),
        throwsStateError,
      );
      opened.close();
    },
  );
  test(
    'post-CAS uncertainty retains original and complete destination',
    () async {
      await prepare();
      target.inner.failAfterCommit = true;
      final old = Uint8List.fromList(source.inner.head!);
      await expectLater(
        migrate(),
        throwsA(isA<ExperimentalPagedMigrationNeedsReconciliation>()),
      );
      expect(source.inner.head, old);
      expect(target.inner.head, isNotNull);
      final s = session(),
          opened = await s.openSnapshot(
            head: target.inner.head!,
            source: target,
          );
      await s.verifySnapshot(opened, legacyRootKey: fixture.root);
      opened.close();
    },
  );
  test('stale or nonempty destination never overwrites its head', () async {
    await prepare();
    target.inner.head = Uint8List.fromList([7, 8, 9]);
    await expectLater(migrate(), throwsStateError);
    expect(target.inner.head, [7, 8, 9]);
    expect(target.inner.objects, isEmpty);
  });
  test(
    'headless destination with unknown objects is refused before copying',
    () async {
      await prepare();
      await target.installObject(
        pagedId(600),
        Stream.value(Uint8List.fromList([7])),
      );
      await expectLater(migrate(), throwsStateError);
      expect(target.inner.head, isNull);
      expect(target.inner.objects, hasLength(1));
      expect(target.inner.objects[pagedHex(pagedId(600))], [7]);
    },
  );
  test('revocation during stalled legacy payload read immediately disposes owned keys', () async {
    await prepare();
    final fault = CopyFaultSodium(sodium),
        s = ExperimentalPagedWalletSession.open(
          sodium: fault,
          rootKey: fixture.root,
          vaultId: pagedId(1),
        );
    sessions.add(s);
    final before = fault.keys.length;
    final entered = Completer<void>(), release = Completer<void>();
    source.beforeRead = (id) async {
      if (pagedHex(id) == pagedHex(pagedId(100001))) {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      }
    };
    final outcome = expectLater(
      s.verifyLegacyAnchor(
        rootKey: fixture.root,
        head: source.inner.head!,
        source: source,
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    try {
      await entered.future.timeout(const Duration(seconds: 5));
      expect(fault.keys.skip(before), isNotEmpty);
      source.onRevoked!();
      expect(fault.keys.skip(before).every((key) => key.closes > 0), isTrue);
      expect(fixture.root.runUnlockedSync((bytes) => bytes.length), 32);
    } finally {
      release.complete();
      await outcome;
    }
  });
  test('external restore cancellation reaches nested legacy key owners during stalled IO', () async {
    await prepare();
    await migrate();
    final wire = await collect(
      writeExperimentalPagedBackup(
        sodium: sodium,
        rootKey: fixture.root,
        recoveryKey: recovery,
        vaultId: pagedId(1),
        envelopeId: pagedId(500),
        recoveryEnvelope: envelope,
        reviewedHead: target.inner.head!,
        source: target,
        checkActive: () {},
      ),
    );
    final fault = CopyFaultSodium(sodium),
        restored = MigrationStore(),
        entered = Completer<void>(),
        release = Completer<void>();
    restored.beforeRead = (id) async {
      if (pagedHex(id) == pagedHex(pagedId(100000))) {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      }
    };
    void Function()? revoke;
    final outcome = expectLater(
      restoreExperimentalPagedBackup(
        sodium: fault,
        recoveryKey: recovery,
        expectedVaultId: pagedId(1),
        expectedEnvelopeId: pagedId(500),
        archive: chunks(wire),
        createIsolated: (_, __) async => restored,
        checkActive: () {},
        registerKeyRevocation: (value) => revoke = value,
      ),
      throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
    );
    try {
      await entered.future.timeout(const Duration(seconds: 5));
      expect(fault.keys, isNotEmpty);
      revoke!();
      expect(fault.keys.every((key) => key.closes > 0), isTrue);
      expect(restored.inner.head, isNull);
    } finally {
      release.complete();
      await outcome;
    }
    expect(revoke, isNull);
  });
  test(
    'changed password header deep in legacy ancestry rejects a mixed anchor',
    () async {
      await prepare();
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
      );
      try {
        final current = keys.openCatalog(
          keys.openHead(source.inner.head!),
          source.inner.objects[pagedHex(pagedId(9002))]!,
        );
        // Opaque, nonrecoverable password-header bodies are used only as a
        // metadata immutability oracle; this is not a password-backup fixture.
        ExperimentalRecoveryRegistry registry(int marker) {
          final header = Uint8List(225)
            ..setRange(0, 8, [0x44, 0x53, 0x50, 0x42, 1, 1, 1, 2])
            ..[224] = marker;
          return ExperimentalRecoveryRegistry(
            vaultId: pagedId(1),
            registrations: [
              ExperimentalRecoveryRegistration.create(
                sodium: sodium,
                vaultId: pagedId(1),
                envelopeId: pagedId(500),
                recoveryEnvelope: envelope,
                createdAtUtc: DateTime.utc(2026),
                passwordBackupHeader: header,
              ),
            ],
          );
        }

        final genesis = keys.seal(
          snapshotId: pagedId(8100),
          catalogId: pagedId(9100),
          documents: [],
          historyGenesis: true,
        );
        final old = keys.seal(
          snapshotId: pagedId(8101),
          catalogId: pagedId(9101),
          documents: keys.documents(current),
          previousHead: genesis.head,
          recovery: registry(1),
        );
        final changed = keys.seal(
          snapshotId: pagedId(8102),
          catalogId: pagedId(9102),
          documents: keys.documents(current),
          previousHead: old.head,
          recovery: registry(2),
        );
        for (final item in [
          (9100, genesis.catalog),
          (9101, old.catalog),
          (9102, changed.catalog),
        ])
          await source.installObject(pagedId(item.$1), Stream.value(item.$2));
        source.inner.head = changed.head;
        final s = session();
        await expectLater(
          s.verifyLegacyAnchor(
            rootKey: fixture.root,
            head: changed.head,
            source: source,
            checkCurrent: () {},
          ),
          throwsFormatException,
        );
      } finally {
        keys.close();
      }
    },
  );
  test(
    'ordinary publication cannot bypass isolated migration for a legacy source',
    () async {
      await prepare();
      final old = Uint8List.fromList(source.inner.head!),
          s = session(),
          legacy = ExperimentalWalletCatalogSession.open(
            sodium: sodium,
            rootKey: fixture.root,
            vaultId: pagedId(1),
          );
      try {
        final anchor = await s.verifyLegacyAnchor(
              rootKey: fixture.root,
              head: old,
              source: source,
              checkCurrent: () {},
            ),
            opened = legacy.openCatalog(
              legacy.openHead(old),
              source.inner.objects[pagedHex(pagedId(9002))]!,
            );
        final candidate = s.buildSnapshot(
          documents: legacy.documents(opened),
          household: legacy.household(opened),
          trips: legacy.trips(opened),
          recovery: legacy.recovery(opened),
          parentHead: old,
          legacyAnchor: anchor,
          createdAtUtc: DateTime.utc(2026, 11, 18),
          nextObjectId: fixture.nextId,
        );
        await fixture.install(source, candidate);
        final snapshot = await s.openSnapshot(
          head: candidate.head,
          source: source,
        );
        final proof = await s.verifySnapshot(snapshot, legacyAnchor: anchor);
        await expectLater(
          s.publishSnapshot(
            proof,
            store: source,
            expectedHead: old,
            checkCurrent: () {},
          ),
          throwsStateError,
        );
        expect(source.inner.head, old);
        expect(source.inner.commits, 0);
        snapshot.close();
      } finally {
        legacy.close();
      }
    },
  );
  test(
    'cancelled preservation leaves source intact and destination unpublished',
    () async {
      await prepare();
      final old = Uint8List.fromList(source.inner.head!);
      var checks = 0;
      await expectLater(
        migrate(
          check: () {
            if (++checks == 40) throw StateError('Synthetic cancellation');
          },
        ),
        throwsStateError,
      );
      expect(source.inner.head, old);
      expect(target.inner.head, isNull);
    },
  );
  test(
    'streaming full proof agrees across migrated legacy and deleted originals',
    () async {
      await prepare();
      final migrated = await migrate(), s = session();
      final complete = await s.verifyTraversal(
        head: migrated.head,
        publishedHead: migrated.head,
        source: target,
        checkCurrent: () {},
        legacyRootKey: fixture.root,
      );
      expect(complete.historySnapshots, 4);
      expect(complete.recordCount, 2);
      expect(
        complete.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.legacyCatalog,
        ),
        hasLength(3),
      );
      expect(
        complete.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.payload,
        ),
        hasLength(3),
      );
      expect(complete.identityRoles[pagedHex(pagedId(1000))], 'document');
      final opened = await s.openSnapshot(head: migrated.head, source: target);
      try {
        final eager = await s.verifySnapshot(
          opened,
          legacyRootKey: fixture.root,
        );
        expect(
          {
            for (final o in complete.objects)
              pagedHex(o.objectId): [
                o.kind,
                o.ciphertextBytes,
                pagedHex(o.digest),
              ],
          },
          {
            for (final o in eager.objects)
              pagedHex(o.objectId): [
                o.kind,
                o.ciphertextBytes,
                pagedHex(o.digest),
              ],
          },
        );
      } finally {
        opened.close();
      }
      target.inner.objects.remove(pagedHex(pagedId(100000)));
      await expectLater(
        s.verifyTraversal(
          head: migrated.head,
          publishedHead: migrated.head,
          source: target,
          checkCurrent: () {},
          legacyRootKey: fixture.root,
        ),
        throwsStateError,
      );
      expect(
        source.inner.objects.containsKey(pagedHex(pagedId(100000))),
        isTrue,
      );
    },
  );
}
