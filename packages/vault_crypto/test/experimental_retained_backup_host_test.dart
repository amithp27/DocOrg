@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_retained_backup.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'experimental_isolated_restore_host_test.dart' show NativeStore;

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
void main() {
  test('native retained restore survives publication exits with exact history and original preservation', () async {
    final repo = Directory.current.parent.parent,
        sodium = await SodiumSumoInit.init();
    final temporary = await Directory.systemTemp.createTemp(
      'docsafe-retained-native-',
    );
    final temp = Directory(await temporary.resolveSymbolicLinks());
    final java = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    final recovery = sodium.secureRandom(32);
    SecureKey? root = sodium.secureRandom(32);
    NativeStore? active;
    try {
      final classes = await Directory('${temp.path}/classes').create();
      final compilation = await Process.run('$java/javac', [
        '-Xlint:all',
        '-d',
        classes.path,
        '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
        '${repo.path}/tools/storage-proof/CatalogPublicationWorker.java',
      ]);
      expect(compilation.exitCode, 0, reason: '${compilation.stderr}');
      Future<NativeStore> open(
        Directory directory,
        Directory fixtures, [
        String stop = 'none',
      ]) async {
        final owner = NativeStore(
          directory,
          fixtures,
          await Process.start('$java/java', [
            '-cp',
            classes.path,
            'CatalogPublicationWorker',
            directory.path,
            fixtures.path,
            stop,
          ]),
        );
        active = owner;
        expect(await owner.line(), 'READY');
        return owner;
      }

      final original = await Directory('${temp.path}/source').create(),
          sourceFixtures = await Directory('${temp.path}/source-fixtures')
              .create();
      var source = await open(original, sourceFixtures);
      var keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      final initial = keys.seal(
        historyGenesis: true,
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      keys.close();
      await source.installObject(id(3), Stream.value(initial.catalog));
      await source.commitHead(null, initial.head);
      await updateExperimentalPrivateHousehold(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        expectedHead: (await source.readHead())!,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            preferredName: 'Generated native owner',
          ),
        ),
        registerKeyRevocation: (_) {},
      );
      final first = await importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        plaintext: Stream.value(Uint8List(8193)..fillRange(0, 8193, 7)),
        sourceDisplayName: 'Generated old record',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
        registerKeyRevocation: (_) {},
      );
      await putExperimentalPrivateTrip(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        expectedHead: (await source.readHead())!,
        registerKeyRevocation: (_) {},
        trip: ExperimentalPrivateTrip(
          id: hex(id(9)),
          name: 'Generated native trip',
          createdAtUtc: DateTime.utc(2026),
          updatedAtUtc: DateTime.utc(2026),
          travelerIds: {'self'},
          documentIds: {hex(first.documentId)},
        ),
      );
      await importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'Generated current record',
        customTypeName: 'Rental agreement',
        fileMetadata: ExperimentalDocumentFileMetadata(
          sourceName: 'Generated agreement.pdf',
          declaredMediaType: 'application/pdf',
          importedAtUtc: DateTime.utc(2026, 11, 11),
        ),
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
        registerKeyRevocation: (_) {},
      );
      await deleteExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        expectedHead: (await source.readHead())!,
        documentId: first.documentId,
        registerKeyRevocation: (_) {},
      );
      final envelope = ExperimentalRecoveryEnvelope.wrap(
        sodium: sodium,
        recoveryKey: recovery,
        rootKey: root,
        vaultId: id(1),
        envelopeId: id(10),
      );
      await registerExperimentalRecoveryEnvelope(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        expectedHead: (await source.readHead())!,
        registration: ExperimentalRecoveryRegistration.create(
          sodium: sodium,
          vaultId: id(1),
          envelopeId: id(10),
          recoveryEnvelope: envelope,
          createdAtUtc: DateTime.utc(2026, 11, 11),
        ),
        registerKeyRevocation: (_) {},
      );
      final expectedHead = (await source.readHead())!;
      keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      final snapshot = keys.openHead(expectedHead).snapshotId;
      keys.close();
      final archive = await writeExperimentalRetainedArchive(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: source,
        reviewedHead: expectedHead,
        recoveryKey: recovery,
        envelopeId: id(10),
        recoveryEnvelope: envelope,
        registerKeyRevocation: (_) {},
      ).toList();
      await source.close();
      active = null;
      root.dispose();
      root = null;
      await original.delete(recursive: true);
      await sourceFixtures.delete(recursive: true);
      final sentinel = File('${temp.path}/existing-wallet-sentinel');
      await sentinel.writeAsBytes([7, 8, 9], flush: true);
      for (final stop in ['none', 'head_synced', 'head_renamed', 'truncated']) {
        final directory = await Directory('${temp.path}/restore-$stop')
                .create(),
            fixtures = await Directory('${temp.path}/fixtures-$stop').create();
        final chunks = archive.map(Uint8List.fromList).toList();
        if (stop == 'truncated') chunks.removeLast();
        var cleaned = false;
        final result = restoreExperimentalCatalogArchive(
          sodium: sodium,
          recoveryKey: recovery,
          expectedVaultId: id(1),
          expectedSnapshotId: snapshot,
          expectedEnvelopeId: id(10),
          archive: Stream.fromIterable(chunks),
          requireRetainedHistory: true,
          createIsolated: () =>
              open(directory, fixtures, stop == 'truncated' ? 'none' : stop),
          checkActive: () {},
          cleanupIncomplete: (_) async {
            cleaned = true;
            await directory.delete(recursive: true);
          },
        );
        if (stop == 'none') {
          expect(await result, directory.path);
        } else if (stop == 'truncated') {
          await expectLater(result, throwsFormatException);
        } else {
          await expectLater(
            result,
            throwsA(isA<ExperimentalRestoreNeedsReconciliation>()),
          );
        }
        await active?.close();
        active = null;
        expect(await sentinel.readAsBytes(), [7, 8, 9]);
        expect(cleaned, stop == 'truncated');
        if (stop == 'truncated') {
          expect(await directory.exists(), isFalse);
          continue;
        }
        final reopened = await open(directory, fixtures);
        final head = await reopened.readHead();
        if (stop == 'head_synced') {
          expect(head, isNull);
        } else {
          expect(head, expectedHead);
          final restored = ExperimentalRecoveryEnvelope.unwrap(
            sodium: sodium,
            recoveryKey: recovery,
            expectedVaultId: id(1),
            expectedEnvelopeId: id(10),
            encoded: envelope,
          );
          try {
            final cut = await verifyExperimentalRetainedHistory(
              sodium: sodium,
              rootKey: restored,
              vaultId: id(1),
              head: head!,
              readObject: reopened.readObject,
              checkActive: () {},
              registerKeyRevocation: (_) {},
            );
            expect(cut.snapshots.length, 7);
            expect(cut.payloads.length, 2);
            final listing = await readExperimentalWalletDocuments(
              sodium: sodium,
              rootKey: restored,
              vaultId: id(1),
              store: reopened,
              registerKeyRevocation: (_) {},
            );
            expect(listing.documents.single.name, 'Generated current record');
            expect(listing.documents.single.customTypeName, 'Rental agreement');
            expect(
              listing.documents.single
                  .metadataFor(listing.documents.single.payloadIds.single)!
                  .sourceName,
              'Generated agreement.pdf',
            );
            expect(
              listing.household!.profile.preferredName,
              'Generated native owner',
            );
            expect(listing.trips!.trips.single.name, 'Generated native trip');
            expect(listing.trips!.trips.single.documentIds, isEmpty);
            expect(listing.recovery!.entries.single.recoveryEnvelope, envelope);
            expect(
              await reopened.readObject(id(10)).expand((part) => part).toList(),
              envelope,
            );
          } finally {
            restored.dispose();
          }
        }
        await reopened.close();
        active = null;
      }
    } finally {
      await active?.close();
      root?.dispose();
      recovery.dispose();
      await temp.delete(recursive: true);
    }
  });
}
