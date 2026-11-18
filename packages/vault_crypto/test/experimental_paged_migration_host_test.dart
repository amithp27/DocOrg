@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_preservation_copy_host_test.dart'
    show Worker, NativeTarget;
import 'support/paged_snapshot_fixture.dart';

final class NativeMigrationStore
    implements
        ExperimentalPagedMigrationSource,
        ExperimentalPagedMigrationStore {
  NativeMigrationStore(this.worker, this.source);
  final Worker worker;
  final bool source;
  @override
  void Function()? onRevoked;
  @override
  String get fixtureId => 'generated-native-migration';
  @override
  Object get storageScope => worker.scope;
  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    if (source) {
      yield* Stream.fromIterable(await worker.objects());
    } else {
      expect(await worker.command('list'), 'LIST 0');
      expect(await worker.line(), 'END');
    }
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) => worker.read(id);
  @override
  Future<Uint8List?> readHead() async {
    final reply = await worker.command('head');
    if (reply == 'HEAD -') return null;
    if (!reply.startsWith('HEAD ')) throw StateError('Native head reply');
    return base64Decode(reply.substring(5));
  }

  @override
  Future<ExperimentalPreservationTarget> beginPreservation() async {
    expect(await worker.command('preserve-begin'), 'BEGUN');
    return NativeTarget(worker);
  }

  @override
  Future<void> finishPreservation() async {
    expect(await worker.command('preserve-end'), 'ENDED');
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      NativeTarget(worker).installObject(id, bytes);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    if (expected != null)
      throw StateError('Native migration only publishes isolated destinations');
    expect(await worker.command('commit ${base64Encode(next)}'), 'COMMITTED');
  }

  @override
  Future<void> cancel() async {
    await worker.command('cancel');
    onRevoked?.call();
  }

  @override
  Future<void> close() => worker.close();
}

void main() {
  test('native preservation migration retains opaque bytes across head publication exits', () async {
    final repo = Directory.current.parent.parent,
        java =
            '${Directory.current.parent.parent.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final temp = await Directory.systemTemp.createTemp(
          'docsafe-paged-migration-',
        ),
        sodium = await SodiumSumoInit.init();
    final fixture = PagedFixture(sodium), recovery = sodium.secureRandom(32);
    final stores = <NativeMigrationStore>[];
    try {
      final classes = await Directory('${temp.path}/classes').create();
      final compile = await Process.run('$java/javac', [
        '-Xlint:all',
        '-d',
        classes.path,
        '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
        '${repo.path}/tools/storage-proof/PagedMigrationWorker.java',
      ]);
      expect(compile.exitCode, 0, reason: '${compile.stderr}');
      final legacy = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
      );
      final data = <String, Uint8List>{};
      late Uint8List head;
      try {
        final docs = await fixture.documents(3);
        data.addAll(fixture.payloads);
        final envelope = ExperimentalRecoveryEnvelope.wrap(
          sodium: sodium,
          recoveryKey: recovery,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          envelopeId: pagedId(500),
        );
        data[pagedHex(pagedId(500))] = envelope;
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
        final genesis = legacy.seal(
          snapshotId: pagedId(8000),
          catalogId: pagedId(9000),
          documents: [],
          historyGenesis: true,
        );
        final full = legacy.seal(
          snapshotId: pagedId(8001),
          catalogId: pagedId(9001),
          documents: docs,
          recovery: registry,
          previousHead: genesis.head,
        );
        final deleted = legacy.seal(
          snapshotId: pagedId(8002),
          catalogId: pagedId(9002),
          documents: docs.sublist(1),
          recovery: registry,
          previousHead: full.head,
        );
        data[pagedHex(pagedId(9000))] = genesis.catalog;
        data[pagedHex(pagedId(9001))] = full.catalog;
        data[pagedHex(pagedId(9002))] = deleted.catalog;
        data[pagedHex(pagedId(700))] = Uint8List(0);
        data[pagedHex(pagedId(701))] = Uint8List.fromList([7, 8, 9]);
        head = deleted.head;
      } finally {
        legacy.close();
        fixture.releaseInputKeys();
      }
      Future<NativeMigrationStore> open(
        Directory directory,
        bool source,
        String stop,
      ) async {
        final worker = Worker(
          await Process.start('$java/java', [
            '-cp',
            classes.path,
            'PagedMigrationWorker',
            directory.path,
            source ? 'source' : 'target',
            stop,
          ]),
        );
        final store = NativeMigrationStore(worker, source);
        stores.add(store);
        expect(await worker.line(), 'READY');
        return store;
      }

      for (final stop in ['none', 'head_synced', 'head_renamed']) {
        final sourceDir = await Directory('${temp.path}/source-$stop').create(),
            targetDir = await Directory('${temp.path}/target-$stop').create();
        for (final entry in data.entries)
          await File('${sourceDir.path}/${entry.key}.enc')
              .writeAsBytes(entry.value, flush: true);
        await File('${sourceDir.path}/head.enc')
            .writeAsBytes(head, flush: true);
        final source = await open(sourceDir, true, 'none'),
            target = await open(targetDir, false, stop);
        final migration = migrateExperimentalLegacyToPaged(
          sodium: sodium,
          rootKey: fixture.root,
          vaultId: pagedId(1),
          reviewedHead: head,
          source: source,
          target: target,
          createdAtUtc: DateTime.utc(2026, 11, 18),
          nextObjectId: fixture.nextId,
          checkCurrent: () {},
        );
        if (stop == 'none') {
          final result = await migration;
          expect(await target.readHead(), result.head);
        } else
          await expectLater(
            migration,
            throwsA(isA<ExperimentalPagedMigrationNeedsReconciliation>()),
          );
        await target.close();
        await source.close();
        expect(await File('${sourceDir.path}/head.enc').readAsBytes(), head);
        for (final entry in data.entries) {
          expect(
            await File('${sourceDir.path}/${entry.key}.enc').readAsBytes(),
            entry.value,
          );
          expect(
            await File('${targetDir.path}/${entry.key}.enc').readAsBytes(),
            entry.value,
          );
        }
        final reopened = await open(targetDir, false, 'none'),
            recovered = await reopened.readHead();
        if (stop == 'head_synced')
          expect(recovered, isNull);
        else {
          expect(recovered, isNotNull);
          final keys = fixture.session();
          try {
            final snapshot = await keys.openSnapshot(
              head: recovered!,
              source: reopened,
            );
            expect(snapshot.documents, hasLength(2));
            expect(
              (await keys.verifySnapshot(
                snapshot,
                legacyRootKey: fixture.root,
              )).historySnapshots,
              4,
            );
            snapshot.close();
          } finally {
            keys.close();
          }
        }
        await reopened.close();
      }
    } finally {
      for (final store in stores) await store.close();
      recovery.dispose();
      fixture.close();
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
