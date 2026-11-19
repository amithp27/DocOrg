import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_paged_archive.dart';
import 'package:vault_crypto/experimental_paged_backup.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'package:vault_crypto/experimental_enrollment_restore.dart';

import 'experimental_user_restore_test.dart' show FreshPort;

import 'experimental_paged_records_test.dart' show CopyFaultSodium;

import 'support/paged_snapshot_fixture.dart';

final class FaultStore implements ExperimentalSyntheticCiphertextStore {
  FaultStore(this.inner);
  final ExperimentalSyntheticCiphertextStore inner;
  bool failClose = false, failInstall = false;
  int closeAttempts = 0;
  void Function()? afterInstall, beforeCommit;
  @override
  String get fixtureId => inner.fixtureId;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? value) => inner.onRevoked = value;
  @override
  Stream<Uint8List> readObject(Uint8List id) => inner.readObject(id);
  @override
  Future<Uint8List?> readHead() => inner.readHead();
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) async {
    if (failInstall) throw StateError('Synthetic no space on install');
    await inner.installObject(id, bytes);
    afterInstall?.call();
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    beforeCommit?.call();
    await inner.commitHead(expected, next);
  }

  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() async {
    closeAttempts++;
    if (failClose) throw StateError('Synthetic lease release failure');
    await inner.close();
  }
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late SecureKey recovery;
  late Uint8List envelope;
  late PagedMemoryStore source;
  final sessions = <ExperimentalPagedWalletSession>[];
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    fixture = PagedFixture(sodium);
    recovery = sodium.secureRandom(32);
    source = PagedMemoryStore();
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

  Future<void> prepare({int count = 3, bool history = true}) async {
    final s = session(), docs = await fixture.documents(count);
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
    final candidate = s.buildSnapshot(
      documents: docs,
      createdAtUtc: DateTime.utc(2026),
      nextObjectId: fixture.nextId,
      recovery: registry,
    );
    await fixture.install(source, candidate);
    fixture.releaseInputKeys();
    final complete = await s.verifyTraversal(
      head: candidate.head,
      publishedHead: null,
      source: source,
      checkCurrent: () {},
    );
    await s.publishTraversal(
      complete,
      store: source,
      expectedHead: null,
      checkCurrent: () {},
    );
    if (history) {
      final opened = await s.openSnapshot(head: candidate.head, source: source);
      final edit = s.renameDocument(
        snapshot: opened,
        documentId: docs.first.documentId,
        name: 'Generated retained rename',
        updatedAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
      );
      await fixture.install(source, edit);
      final next = await s.openSnapshot(head: edit.head, source: source);
      final proof = await s.verifySnapshot(next);
      await s.publishSnapshot(
        proof,
        store: source,
        expectedHead: opened.head,
        checkCurrent: () {},
      );
      next.close();
      opened.close();
    }
    s.close();
    fixture.releaseInputKeys();
  }

  Future<Uint8List> collect(Stream<Uint8List> input) async {
    final b = BytesBuilder();
    await for (final chunk in input) b.add(chunk);
    return b.takeBytes();
  }

  Stream<Uint8List> chunks(Uint8List wire) async* {
    for (var at = 0; at < wire.length; at += 65536)
      yield Uint8List.fromList(
        wire.sublist(at, (at + 65536).clamp(0, wire.length)),
      );
  }

  Stream<Uint8List> backup({void Function(void Function()?)? register}) =>
      writeExperimentalPagedBackup(
        sodium: sodium,
        rootKey: fixture.root,
        recoveryKey: recovery,
        vaultId: pagedId(1),
        envelopeId: pagedId(500),
        recoveryEnvelope: envelope,
        reviewedHead: source.head!,
        source: source,
        checkActive: () {},
        registerKeyRevocation: register,
      );
  Future<ExperimentalPagedRestoreResult> restore(
    Uint8List wire,
    PagedMemoryStore target, {
    void Function(void Function()?)? register,
    SecureKey? key,
  }) => restoreExperimentalPagedBackup(
    sodium: sodium,
    recoveryKey: key ?? recovery,
    expectedVaultId: pagedId(1),
    expectedEnvelopeId: pagedId(500),
    archive: chunks(wire),
    createIsolated: (root, vault) async {
      expect(vault, pagedId(1));
      expect(
        root.runUnlockedSync(
          (a) => fixture.root.runUnlockedSync((b) => sodium.memcmp(a, b)),
        ),
        isTrue,
      );
      return target;
    },
    checkActive: () {},
    registerKeyRevocation: register,
  );
  PagedMemoryStore reopen(PagedMemoryStore old) => PagedMemoryStore()
    ..head = old.head == null ? null : Uint8List.fromList(old.head!)
    ..objects.addAll({
      for (final e in old.objects.entries) e.key: Uint8List.fromList(e.value),
    });
  test(
    '129 actual files and retained rename restore into a separate empty wallet',
    () async {
      await prepare(count: 129);
      final original = {
            for (final e in source.objects.entries)
              e.key: Uint8List.fromList(e.value),
          },
          oldHead = Uint8List.fromList(source.head!);
      final wire = await collect(backup());
      final target = PagedMemoryStore();
      final result = await restore(wire, target);
      expect(result.head, oldHead);
      expect(target.closed, isTrue);
      expect(target.objects.keys.toSet(), source.objects.keys.toSet());
      for (final entry in original.entries) {
        expect(source.objects[entry.key], entry.value);
        expect(target.objects[entry.key], entry.value);
      }
      expect(source.head, oldHead);
      final fresh = reopen(target), s = session();
      final opened = await s.openSnapshot(head: fresh.head!, source: fresh);
      expect(opened.documents, hasLength(129));
      expect(opened.documents.first.name, 'Generated retained rename');
      expect((await s.verifySnapshot(opened)).historySnapshots, 2);
      opened.close();
    },
  );
  test('truncation or trailing bytes retains staged objects without a published head', () async {
    await prepare();
    final wire = await collect(backup());
    for (final bad in [
      Uint8List.sublistView(wire, 0, wire.length - 1),
      Uint8List.fromList([...wire, 0]),
    ]) {
      final target = PagedMemoryStore();
      await expectLater(
        restore(bad, target),
        throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
      );
      expect(target.head, isNull);
      expect(target.objects, isNotEmpty);
      expect(target.closed, isTrue);
    }
  });
  test(
    'wrong recovery key refuses archive before a destination is allocated',
    () async {
      await prepare();
      final wire = await collect(backup()), wrong = sodium.secureRandom(32);
      var created = 0;
      try {
        await expectLater(
          restoreExperimentalPagedBackup(
            sodium: sodium,
            recoveryKey: wrong,
            expectedVaultId: pagedId(1),
            expectedEnvelopeId: pagedId(500),
            archive: chunks(wire),
            createIsolated: (_, __) async {
              created++;
              return PagedMemoryStore();
            },
            checkActive: () {},
          ),
          throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
        );
        expect(created, 0);
      } finally {
        wrong.dispose();
      }
    },
  );
  test('nonempty destination is never overwritten', () async {
    await prepare();
    final wire = await collect(backup()),
        target = PagedMemoryStore()..head = Uint8List.fromList([7, 8, 9]);
    await expectLater(
      restore(wire, target),
      throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
    );
    expect(target.head, [7, 8, 9]);
    expect(target.commits, 0);
    expect(target.objects, isEmpty);
  });
  test(
    'post-publication failure requires reconciliation and retains destination',
    () async {
      await prepare();
      final wire = await collect(backup()),
          target = PagedMemoryStore()..failAfterCommit = true;
      await expectLater(
        restore(wire, target),
        throwsA(isA<ExperimentalPagedRestoreNeedsReconciliation>()),
      );
      expect(target.head, source.head);
      expect(target.objects, isNotEmpty);
      final fresh = reopen(target),
          s = session(),
          opened = await s.openSnapshot(head: target.head!, source: fresh);
      await s.verifySnapshot(opened);
      opened.close();
    },
  );
  test('revocation never publishes', () async {
    await prepare();
    final wire = await collect(backup()), target = PagedMemoryStore();
    void Function()? revoke;
    var checks = 0;
    await expectLater(
      restoreExperimentalPagedBackup(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: pagedId(1),
        expectedEnvelopeId: pagedId(500),
        archive: chunks(wire),
        createIsolated: (_, __) async => target,
        registerKeyRevocation: (value) => revoke = value,
        checkActive: () {
          if (++checks == 30) revoke?.call();
        },
      ),
      throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
    );
    expect(target.head, isNull);
    expect(revoke, isNull);
  });
  test('valid authenticated archive with an extra object fails exact closure equality', () async {
    await prepare();
    final wire = await collect(backup()),
        entries = <ExperimentalPagedArchiveObject>[];
    final key = sodium.crypto.kdf.deriveFromKey(
      masterKey: fixture.root,
      context: 'DSPINV02',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    try {
      await ExperimentalPagedArchive.read(
        sodium: sodium,
        archive: chunks(wire),
        bootstrap: (_) async => key,
        consume: (entry, input) async {
          final bytes = await collect(input);
          entries.add(
            ExperimentalPagedArchiveObject(entry, () => Stream.value(bytes)),
          );
        },
        checkActive: () {},
      );
      final extra = Uint8List.fromList([7]);
      entries.add(
        ExperimentalPagedArchiveObject(
          ExperimentalPagedArchiveEntry(
            objectId: pagedId(999999),
            kind: 7,
            ciphertextBytes: 1,
            digest: sodium.crypto.genericHash.call(message: extra, outLen: 32),
          ),
          () => Stream.value(extra),
        ),
      );
      final changed = await collect(
        ExperimentalPagedArchive.write(
          sodium: sodium,
          inventoryKey: key,
          vaultId: pagedId(1),
          envelopeId: pagedId(500),
          envelope: envelope,
          head: source.head!,
          objects: entries,
          checkActive: () {},
        ),
      );
      final target = PagedMemoryStore();
      await expectLater(
        restore(changed, target),
        throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
      );
      expect(target.head, isNull);
      expect(target.objects, isNotEmpty);
    } finally {
      key.dispose();
    }
  });
  test(
    'enrollment wrapper retains failed key cleanup and joins port close',
    () async {
      await prepare(history: false);
      final wire = await collect(backup()),
          fault = CopyFaultSodium(sodium)..failClose = true,
          fresh = FreshPort();
      void Function()? parent;
      ExperimentalPagedBackupCleanupRequired? held;
      try {
        await restoreExperimentalDeviceEnrollment(
          sodium: fault,
          port: fresh,
          recoveryKey: recovery,
          expectedVaultId: pagedId(1),
          expectedSnapshotId: null,
          expectedEnvelopeId: pagedId(500),
          archiveVersion: 2,
          archive: chunks(wire),
          registerKeyRevocation: (value) => parent = value,
        );
        fail('Expected retained key cleanup');
      } on ExperimentalPagedBackupCleanupRequired catch (error) {
        held = error;
      }
      try {
        expect(held, isNotNull);
        expect(parent, isNotNull);
        expect(fresh.memory.closes, greaterThan(0));
        expect(fresh.memory.wraps, 1);
        expect(
          () => parent!(),
          throwsA(isA<ExperimentalPagedBackupCleanupRequired>()),
        );
        for (final key in fault.keys) key.failClose = false;
        await held.retryClose();
        parent!();
        expect(fresh.memory.wraps, 1);
        expect(fault.keys.every((key) => key.closes > 0), isTrue);
      } finally {
        for (final key in fault.keys) key.failClose = false;
        await held.retryClose();
        fresh.memory.dispose();
      }
    },
  );
  test('failed destination close retains a supported retry owner', () async {
    await prepare();
    final wire = await collect(backup()),
        inner = PagedMemoryStore(),
        target = FaultStore(inner)..failClose = true;
    ExperimentalPagedBackupCleanupRequired? held;
    try {
      await restoreExperimentalPagedBackup(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: pagedId(1),
        expectedEnvelopeId: pagedId(500),
        archive: chunks(wire),
        createIsolated: (_, __) async => target,
        checkActive: () {},
      );
      fail('Expected retained cleanup');
    } on ExperimentalPagedBackupCleanupRequired catch (error) {
      held = error;
    }
    expect(held.fixtureId, target.fixtureId);
    expect(held.publicationMayHaveOccurred, isTrue);
    expect(held.expectedHead, source.head);
    expect(held.cleanupErrors, hasLength(1));
    expect(inner.closed, isFalse);
    target.failClose = false;
    await held.retryClose();
    expect(inner.closed, isTrue);
    expect(target.closeAttempts, 2);
    expect(inner.head, source.head);
  });
  test(
    'commit uncertainty and key cleanup failure preserve both outcomes',
    () async {
      await prepare(history: false);
      final wire = await collect(backup()),
          fault = CopyFaultSodium(sodium),
          inner = PagedMemoryStore()..failAfterCommit = true;
      final target = FaultStore(inner)
        ..beforeCommit = () {
          // Streaming verification must close leaves before publication. Inject
          // this different failure at the actual commit boundary, not earlier.
          fault.failClose = true;
          for (final key in fault.keys) key.failClose = true;
        };
      ExperimentalPagedBackupCleanupRequired? held;
      void Function()? parentRevoke;
      try {
        await restoreExperimentalPagedBackup(
          sodium: fault,
          registerKeyRevocation: (value) => parentRevoke = value,
          recoveryKey: recovery,
          expectedVaultId: pagedId(1),
          expectedEnvelopeId: pagedId(500),
          archive: chunks(wire),
          createIsolated: (_, __) async => target,
          checkActive: () {},
        );
        fail('Expected retained cleanup');
      } on ExperimentalPagedBackupCleanupRequired catch (error) {
        held = error;
      }
      expect(parentRevoke, isNotNull);
      expect(
        () => parentRevoke!(),
        throwsA(isA<ExperimentalPagedBackupCleanupRequired>()),
      );
      expect(parentRevoke, isNotNull);
      expect(fault.keys, isNotEmpty);
      expect(held.cleanupErrors, isNotEmpty);
      expect(held.publicationMayHaveOccurred, isTrue);
      expect(held.expectedHead, source.head);
      expect(held.cause, isA<ExperimentalCommitOutcomeUnknown>());
      expect(inner.head, source.head);
      for (final key in fault.keys) key.failClose = false;
      await held.retryClose();
      expect(parentRevoke, isNull);
      expect(fault.keys.every((key) => key.closes > 0), isTrue);
    },
  );
  test(
    'low-storage installation failure retains original and no destination head',
    () async {
      await prepare();
      final wire = await collect(backup()),
          inner = PagedMemoryStore(),
          target = FaultStore(inner)..failInstall = true,
          old = Uint8List.fromList(source.head!);
      await expectLater(
        restoreExperimentalPagedBackup(
          sodium: sodium,
          recoveryKey: recovery,
          expectedVaultId: pagedId(1),
          expectedEnvelopeId: pagedId(500),
          archive: chunks(wire),
          createIsolated: (_, __) async => target,
          checkActive: () {},
        ),
        throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
      );
      expect(inner.head, isNull);
      expect(inner.closed, isTrue);
      expect(source.head, old);
      expect(source.closed, isFalse);
    },
  );
  test('revocation while destination creation or install completes never publishes', () async {
    await prepare();
    final wire = await collect(backup());
    for (final duringCreate in [true, false]) {
      void Function()? revoke;
      final inner = PagedMemoryStore(), target = FaultStore(PagedMemoryStore());
      target.afterInstall = () => revoke?.call();
      await expectLater(
        restoreExperimentalPagedBackup(
          sodium: sodium,
          recoveryKey: recovery,
          expectedVaultId: pagedId(1),
          expectedEnvelopeId: pagedId(500),
          archive: chunks(wire),
          createIsolated: (_, __) async {
            if (duringCreate) {
              revoke?.call();
              return inner;
            }
            return target;
          },
          registerKeyRevocation: (value) => revoke = value,
          checkActive: () {},
        ),
        throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
      );
      expect(inner.head, isNull);
      expect((target.inner as PagedMemoryStore).head, isNull);
      expect(revoke, isNull);
    }
  });
  test(
    'authenticated archive missing a retained dependency cannot publish',
    () async {
      await prepare();
      final wire = await collect(backup()),
          entries = <ExperimentalPagedArchiveObject>[];
      final key = sodium.crypto.kdf.deriveFromKey(
        masterKey: fixture.root,
        context: 'DSPINV02',
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      try {
        // Valid transport with a missing payload must still fail closure proof.
        var removed = false;
        await ExperimentalPagedArchive.read(
          sodium: sodium,
          archive: chunks(wire),
          bootstrap: (_) async => key,
          consume: (entry, input) async {
            final bytes = await collect(input);
            if (entry.kind == 7 && !removed) {
              removed = true;
              return;
            }
            entries.add(
              ExperimentalPagedArchiveObject(entry, () => Stream.value(bytes)),
            );
          },
          checkActive: () {},
        );
        final changed = await collect(
          ExperimentalPagedArchive.write(
            sodium: sodium,
            inventoryKey: key,
            vaultId: pagedId(1),
            envelopeId: pagedId(500),
            envelope: envelope,
            head: source.head!,
            objects: entries,
            checkActive: () {},
          ),
        );
        final target = PagedMemoryStore();
        await expectLater(
          restore(changed, target),
          throwsA(isA<ExperimentalPagedRestoreIncomplete>()),
        );
        expect(target.head, isNull);
        expect(target.objects, isNotEmpty);
      } finally {
        key.dispose();
      }
    },
  );
  test(
    'backup restores files that exist only in retained deleted history',
    () async {
      await prepare();
      final s = session(),
          opened = await s.openSnapshot(head: source.head!, source: source);
      final deletion = s.buildSnapshot(
        documents: opened.documents.sublist(1),
        recovery: opened.recovery,
        parentHead: opened.head,
        createdAtUtc: DateTime.utc(2026, 11, 18),
        nextObjectId: fixture.nextId,
      );
      await fixture.install(source, deletion);
      final next = await s.openSnapshot(head: deletion.head, source: source);
      final proof = await s.verifySnapshot(next);
      expect(
        proof.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.payload,
        ),
        hasLength(3),
      );
      await s.publishSnapshot(
        proof,
        store: source,
        expectedHead: opened.head,
        checkCurrent: () {},
      );
      next.close();
      opened.close();
      s.close();
      final wire = await collect(backup()), target = PagedMemoryStore();
      await restore(wire, target);
      expect(target.objects.containsKey(pagedHex(pagedId(100000))), isTrue);
      final fresh = reopen(target),
          newSession = session(),
          restored = await newSession.openSnapshot(
            head: fresh.head!,
            source: fresh,
          );
      expect(restored.documents, hasLength(2));
      expect((await newSession.verifySnapshot(restored)).historySnapshots, 3);
      restored.close();
    },
  );
  test(
    'backup revocation removes callbacks and never completes archive',
    () async {
      await prepare();
      void Function()? revoke;
      final subscription = backup(register: (value) => revoke = value);
      var got = false;
      await expectLater(
        collect(
          subscription.map((chunk) {
            if (!got) {
              got = true;
              revoke!();
            }
            return chunk;
          }),
        ),
        throwsStateError,
      );
      expect(revoke, isNull);
      expect(source.onRevoked, isNull);
      expect(source.closed, isFalse);
    },
  );
  test('10000 original backup restores full verified destination before publication', () async {
    await prepare(count: 10000, history: false);
    final originalHead = Uint8List.fromList(source.head!),
        target = PagedMemoryStore();
    final timer = Stopwatch()..start(), wire = await collect(backup());
    timer.stop();
    final exportUs = timer.elapsedMicroseconds;
    timer
      ..reset()
      ..start();
    final result = await restoreExperimentalPagedBackup(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: pagedId(1),
      expectedEnvelopeId: pagedId(500),
      archive: chunks(wire),
      createIsolated: (root, vault) async => target,
      checkActive: () {},
    );
    timer.stop();
    expect(result.head, originalHead);
    expect(target.head, originalHead);
    expect(target.objects, source.objects);
    expect(source.head, originalHead);
    expect(target.commits, 1);
    final reopened = PagedMemoryStore()
      ..objects.addAll(target.objects)
      ..head = target.head;
    final fresh = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
    try {
      final proof = await fresh.verifyTraversal(
        head: originalHead,
        publishedHead: originalHead,
        source: reopened,
        checkCurrent: () {},
      );
      expect(proof.recordCount, 10000);
      expect(
        proof.objects.where(
          (o) => o.kind == ExperimentalPagedClosureKind.payload,
        ),
        hasLength(10000),
      );
    } finally {
      fresh.close();
    }
    print(
      'SCALE_BACKUP originals=10000 archive_bytes=${wire.length} export_us=$exportUs restore_us=${timer.elapsedMicroseconds} provider=memory',
    );
  }, timeout: Timeout(Duration(minutes: 2)));
}
