import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_restore_archive_input.dart';
import 'package:vault_crypto/experimental_enrollment_restore.dart';

import 'experimental_archive_export_test.dart' show Destination;
import 'experimental_restore_archive_input_test.dart' show Source;
import 'experimental_user_restore_test.dart' show FreshPort;
import 'experimental_paged_backup_test.dart' show FaultStore;
import 'experimental_recovery_check_test.dart' show KitSource;

import 'package:vault_crypto/experimental_user_restore.dart';

import 'experimental_enrolled_wallet_session_test.dart' show PrivateSink;
import 'experimental_original_document_copy_test.dart' show Target;
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';
import 'support/paged_snapshot_fixture.dart' show pagedId;

void main() {
  late MemoryPort port;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    // Test-only empty-format fixture. This is NOT the production migration or
    // enrollment adoption path; no user document is discarded or overwritten.
    final sodium = await SodiumSumoInit.init(),
        root = sodium.secureCopy(port.root!),
        keys = ExperimentalPagedWalletSession.open(
          sodium: await SodiumSumoInit.init(),
          rootKey: root,
          vaultId: pagedId(1),
        ),
        store = await port.openStore(create: false);
    try {
      final candidate = keys.buildSnapshot(
        documents: [],
        createdAtUtc: DateTime.utc(2026),
        nextObjectId: () => sodium.randombytes.buf(16),
      );
      for (final object in candidate.objects)
        await store.installObject(
          object.objectId,
          Stream.value(object.ciphertext),
        );
      await store.commitHead(await store.readHead(), candidate.head);
    } finally {
      keys.close();
      root.dispose();
      await store.close();
    }
  });
  tearDown(() => port.dispose());
  test(
    'paged recovery setup and registration work beyond128 histories',
    () async {
      await seedPagedEnrollment(port, 1, historySnapshots: 129);
      final session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      Uint8List? saved;
      try {
        final candidate = await session.createRecoveryKitCandidate(
          reviewedHead: (await session.documents()).head,
        );
        saved = candidate.encodeForSave();
        candidate.checkSavedCopy(saved);
        await session.registerRecoveryKitCandidate(candidate);
        final listing = await session.documents();
        expect(listing.recovery!.entries, hasLength(1));
        await session.verifySavedRecoveryKit(
          reviewedHead: listing.head,
          encodedKit: saved,
        );
        final sodium = await SodiumSumoInit.init(),
            root = sodium.secureCopy(port.root!);
        final keys = ExperimentalPagedWalletSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: pagedId(1),
        );
        try {
          final proof = await keys.verifyTraversal(
            head: listing.head,
            publishedHead: listing.head,
            source: await port.openStore(create: false),
            checkCurrent: () {},
          );
          expect(proof.historySnapshots, 130);
        } finally {
          keys.close();
          root.dispose();
        }
      } finally {
        saved?.fillRange(0, saved.length, 0);
        await session.close();
      }
    },
  );
  test('10000 enrolled documents permit recovery setup, verified kit and lazy original Download', () async {
    await seedPagedEnrollment(port, 10000);
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: port.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    Uint8List? saved;
    try {
      final candidate = await session.createRecoveryKitCandidate(
        reviewedHead: (await session.documents()).head,
      );
      saved = candidate.encodeForSave();
      candidate.checkSavedCopy(saved);
      await session.registerRecoveryKitCandidate(candidate);
      final listing = await session.documents();
      await session.verifySavedRecoveryKit(
        reviewedHead: listing.head,
        encodedKit: saved,
      );
      final target = Target();
      final receipt = await session.copyOriginalDocument(
        documentId: pagedId(10999),
        payloadId: pagedId(109999),
        reviewedHead: listing.head,
        target: target,
        isCurrent: () => true,
      );
      expect(receipt.bytes, 2);
      expect(target.bytes, [9999 % 256, 10000 % 256]);
    } finally {
      saved?.fillRange(0, saved.length, 0);
      await session.close();
    }
  }, timeout: Timeout(Duration(minutes: 2)));
  test('existing enrolled API imports, privately views and downloads paged originals', () async {
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: port.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    try {
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'Generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final listing = await session.documents(),
          doc = listing.documents.single,
          sink = PrivateSink();
      final view = await session.stageDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: listing.head,
        createQuarantine: () => sink,
      );
      view.checkActive();
      expect(sink.read(), [7, 8, 9]);
      await view.close();
      expect(sink.revoked, isTrue);
      final target = Target(),
          receipt = await session.copyOriginalDocument(
            documentId: doc.documentId,
            payloadId: doc.payloadIds.single,
            reviewedHead: listing.head,
            target: target,
            isCurrent: () => true,
          );
      expect(receipt.bytes, 3);
      expect(target.bytes, [7, 8, 9]);
      expect((await session.documents()).head, listing.head);
    } finally {
      await session.close();
    }
  });
  for (final failStoreClose in [false, true])
    test(
      'paged recovery setup exports and restores; store-close fault=$failStoreClose',
      () async {
        final session = await ExperimentalEnrolledWalletSession.unlock(
              port: port,
              locator: port.enrollmentId!,
              registerKeyRevocation: (_) {},
            ),
            fresh = FreshPort();
        ExperimentalRestoreArchiveInput? input;
        try {
          await session.importDocument(
            plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
            sourceDisplayName: 'Generated backup.bin',
            kind: ExperimentalDocumentKind.custom,
            personIds: {'self'},
            knownPeople: {'self'},
          );
          final candidate = await session.createRecoveryKitCandidate(
                reviewedHead: (await session.documents()).head,
              ),
              saved = candidate.encodeForSave();
          candidate.checkSavedCopy(saved);
          await session.registerRecoveryKitCandidate(candidate);
          final listing = await session.documents();
          await session.verifySavedRecoveryKit(
            encodedKit: saved,
            reviewedHead: listing.head,
          );
          final sodium = await SodiumSumoInit.init(),
              material = ExperimentalRecoveryKitCodec.decode(
                sodium: sodium,
                encoded: saved,
              ),
              secret = material.takeSecret();
          final destination = Destination();
          try {
            final receipt = await session.exportRetainedArchive(
              reviewedHead: listing.head,
              recoveryKey: secret,
              envelopeId: material.envelopeId,
              recoveryEnvelope:
                  listing.recovery!.entries.single.recoveryEnvelope,
              requireRegisteredEnvelope: true,
              createDestination:
                  ({required isCurrent, required registerOwner}) async {
                    registerOwner(destination);
                    return destination;
                  },
            );
            expect(receipt.bytes, destination.bytes.length);
            expect(destination.published, isTrue);
            Stream<Uint8List> chunks() async* {
              final bytes = destination.bytes;
              for (var i = 0; i < bytes.length; i += 65536)
                yield Uint8List.fromList(
                  bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
                );
            }

            input = ExperimentalRestoreArchiveInput(
              source: Source(chunks),
              isCurrent: () => true,
            );
            final header = await input.inspect();
            expect(header.formatVersion, 2);
            expect(header.vaultId, pagedId(1));
            expect(() => header.snapshotId, throwsStateError);
            if (failStoreClose) {
              final retryPort = FreshPort();
              late FaultStore owned;
              retryPort.decorateStore = (store) =>
                  owned = FaultStore(store)..failClose = true;
              final operation = ExperimentalUserRestore(
                lockExistingWallet: () async {},
                chooseKey: () async => KitSource(Uint8List.fromList(saved)),
                chooseArchive: () async => Source(chunks),
                cancelKeySelection: () async {},
                cancelArchiveSelection: () async {},
                waitForForeground: () async {},
                isCurrent: () => true,
                createFreshPort: () => retryPort,
              );
              try {
                await expectLater(
                  operation.start(),
                  throwsA(
                    isA<ExperimentalUserRestoreFailure>().having(
                      (e) => e.cleanupRequired,
                      'cleanup',
                      isTrue,
                    ),
                  ),
                );
                expect(
                  operation.phase,
                  ExperimentalUserRestorePhase.cleanupRequired,
                );
                expect(retryPort.memory.wraps, 1);
                final attempts = owned.closeAttempts;
                owned.failClose = false;
                await operation.cancel();
                expect(owned.closeAttempts, greaterThan(attempts));
                expect(retryPort.memory.wraps, 1);
                expect(
                  operation.phase,
                  ExperimentalUserRestorePhase.reconciliationRequired,
                );
              } finally {
                owned.failClose = false;
                await operation.dispose();
                retryPort.memory.dispose();
              }
              return;
            }
            await restoreExperimentalDeviceEnrollment(
              sodium: sodium,
              port: fresh,
              recoveryKey: secret,
              expectedVaultId: header.vaultId,
              expectedSnapshotId: null,
              expectedEnvelopeId: header.envelopeId,
              archiveVersion: header.formatVersion,
              archive: input.stream(),
              registerKeyRevocation: (_) {},
            );
            expect((await session.documents()).head, listing.head);
            final restored = await ExperimentalEnrolledWalletSession.unlock(
              port: fresh,
              locator: fresh.enrollmentId!,
              registerKeyRevocation: (_) {},
            );
            try {
              final recovered = await restored.documents();
              expect(recovered.documents.single.name, 'Generated backup.bin');
              expect(recovered.head, listing.head);
              final sink = PrivateSink(),
                  doc = recovered.documents.single,
                  view = await restored.stageDocument(
                    documentId: doc.documentId,
                    payloadId: doc.payloadIds.single,
                    reviewedHead: recovered.head,
                    createQuarantine: () => sink,
                  );
              expect(sink.read(), [7, 8, 9]);
              await view.close();
            } finally {
              await restored.close();
            }
          } finally {
            secret.dispose();
            material.dispose();
            saved.fillRange(0, saved.length, 0);
          }
        } finally {
          await input?.close();
          await session.close();
          fresh.memory.dispose();
        }
      },
    );
  test(
    'lock revokes a staged paged view and clears its private bytes',
    () async {
      final session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'Generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final listing = await session.documents(),
          doc = listing.documents.single,
          sink = PrivateSink();
      final view = await session.stageDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: listing.head,
        createQuarantine: () => sink,
      );
      expect(sink.read(), [7]);
      await session.close();
      expect(() => view.checkActive(), throwsStateError);
      expect(sink.revoked, isTrue);
      expect(sink.bytes?.every((v) => v == 0), isTrue);
    },
  );
}
