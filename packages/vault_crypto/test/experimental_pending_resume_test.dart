import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_enrollment_publication.dart';
import 'package:vault_crypto/experimental_enrollment_restore.dart';
import 'package:vault_crypto/experimental_paged_backup.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_retained_backup.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_creation.dart';
import 'package:vault_crypto/experimental_wallet_preference.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_enrolled_preference_test.dart' show PreferencePort;
import 'experimental_wallet_creation_test.dart' show CreationPort;
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';
import 'support/paged_snapshot_fixture.dart';

Uint8List digest(Uint8List? bytes) =>
    ExperimentalPendingWalletSelection.observedSelectionDigest(bytes);

final class PublicationHook implements ExperimentalBeforeEnrollmentPublication {
  PublicationHook(this.port);
  final CreationPort port;
  final entered = Completer<void>();
  Completer<void>? gate;
  Uint8List? record, head;
  bool fail = false, failClose = false, revoked = false;
  @override
  Future<void> beforePublication(
    Uint8List enrollment,
    Uint8List verifiedHead,
  ) async {
    port.events.add('hint');
    record = Uint8List.fromList(enrollment);
    head = Uint8List.fromList(verifiedHead);
    expect(port.memory.record, isNull);
    expect(port.store!.closed, isTrue);
    expect(head, port.memory.data!.head);
    entered.complete();
    await gate?.future;
    if (fail || revoked) throw StateError('Generated hint outcome uncertain');
  }

  @override
  void revoke() {
    revoked = true;
  }

  @override
  Future<void> close() async {
    port.events.add('hint-close');
    if (failClose) throw StateError('Generated metadata owner still running');
    if (revoked && gate?.isCompleted == false) gate!.complete();
  }
}

void main() {
  group('verified enrollment publication hook', () {
    for (final paged in [false, true]) {
      test(
        'copied committed head precedes ${paged ? 'paged' : 'legacy'} CREATE publication',
        () async {
          final port = CreationPort();
          // Attach the owner to the same actual destination port.
          final actual = PublicationHook(port);
          final owner = ExperimentalWalletCreation(
            port: port,
            pagedStorage: paged,
            beforeEnrollmentPublication: actual,
          );
          try {
            await owner.create();
            expect(actual.record, port.memory.record);
            expect(actual.head, port.memory.data!.head);
            expect(
              port.events,
              containsAllInOrder([
                'store-close',
                'hint',
                'hint-close',
                'publish',
              ]),
            );
            actual.record![0] ^= 1;
            actual.head![0] ^= 1;
            expect(actual.record, isNot(port.memory.record));
            expect(actual.head, isNot(port.memory.data!.head));
          } finally {
            await owner.cancel();
            port.memory.dispose();
          }
        },
      );
    }
    test(
      'uncertain hint stops enrollment and preserves committed destination',
      () async {
        final port = CreationPort();
        final actual = PublicationHook(port)..fail = true;
        final owner = ExperimentalWalletCreation(
          port: port,
          pagedStorage: true,
          beforeEnrollmentPublication: actual,
        );
        try {
          await expectLater(
            owner.create(),
            throwsA(isA<ExperimentalWalletCreationFailure>()),
          );
          expect(port.events, isNot(contains('publish')));
          expect(port.memory.record, isNull);
          expect(port.memory.data!.head, isNotNull);
          expect(owner.publicationMayHaveCommitted, isFalse);
        } finally {
          await owner.cancel();
          port.memory.dispose();
        }
      },
    );
    test(
      'cancellation retains Root until exact metadata owner joins',
      () async {
        final port = CreationPort();
        final actual = PublicationHook(port)
          ..gate = Completer<void>()
          ..failClose = true;
        final owner = ExperimentalWalletCreation(
          port: port,
          beforeEnrollmentPublication: actual,
        );
        final operation = owner.create();
        final failed = expectLater(
          operation,
          throwsA(isA<ExperimentalWalletCreationFailure>()),
        );
        await actual.entered.future;
        await expectLater(owner.cancel(), throwsA(anything));
        expect(port.events, isNot(contains('cancel')));
        expect(port.events, isNot(contains('close')));
        actual.failClose = false;
        await owner.cancel();
        await failed;
        expect(port.events, contains('cancel'));
        expect(port.events, isNot(contains('publish')));
        port.memory.dispose();
      },
    );
  });

  group('restore publication hook', () {
    for (final failHint in [false, true]) {
      for (final paged in [false, true]) {
        test(
          '${paged ? 'paged' : 'legacy'} verified restore ${failHint ? 'retains uncertain hint target' : 'stages before publication'}',
          () async {
            final sodium = await SodiumSumoInit.init();
            final port = CreationPort();
            final actual = PublicationHook(port)..fail = failHint;
            late SecureKey recovery;
            late Uint8List vault, envelopeId, sourceHead;
            Uint8List? snapshot;
            late List<Uint8List> archive;
            if (!paged) {
              // Enrollment restore requires an authenticated retained-history
              // bundle. The older catalog_archive_fixture intentionally emits v1
              // without retained ancestry and must continue to be refused here.
              final root = sodium.secureRandom(32), store = PagedMemoryStore();
              recovery = sodium.secureRandom(32);
              vault = pagedId(20);
              snapshot = pagedId(21);
              envelopeId = pagedId(500);
              final keys = ExperimentalWalletCatalogSession.open(
                sodium: sodium,
                rootKey: root,
                vaultId: vault,
              );
              try {
                final sealed = keys.seal(
                  historyGenesis: true,
                  snapshotId: snapshot,
                  catalogId: pagedId(22),
                  documents: [],
                );
                await store.installObject(
                  pagedId(22),
                  Stream.value(sealed.catalog),
                );
                await store.commitHead(null, sealed.head);
                sourceHead = Uint8List.fromList(sealed.head);
                final envelope = ExperimentalRecoveryEnvelope.wrap(
                  sodium: sodium,
                  recoveryKey: recovery,
                  rootKey: root,
                  vaultId: vault,
                  envelopeId: envelopeId,
                );
                archive = await writeExperimentalRetainedArchive(
                  sodium: sodium,
                  rootKey: root,
                  vaultId: vault,
                  store: store,
                  reviewedHead: sourceHead,
                  recoveryKey: recovery,
                  envelopeId: envelopeId,
                  recoveryEnvelope: envelope,
                  registerKeyRevocation: (_) {},
                ).toList();
                expect(store.head, sourceHead);
              } finally {
                keys.close();
                root.dispose();
                await store.close();
              }
            } else {
              final fixture = PagedFixture(sodium), store = PagedMemoryStore();
              final keys = fixture.session();
              recovery = sodium.secureRandom(32);
              vault = pagedId(1);
              envelopeId = pagedId(500);
              try {
                final envelope = ExperimentalRecoveryEnvelope.wrap(
                  sodium: sodium,
                  recoveryKey: recovery,
                  rootKey: fixture.root,
                  vaultId: vault,
                  envelopeId: envelopeId,
                );
                await store.installObject(envelopeId, Stream.value(envelope));
                final registry = ExperimentalRecoveryRegistry(
                  vaultId: vault,
                  registrations: [
                    ExperimentalRecoveryRegistration.create(
                      sodium: sodium,
                      vaultId: vault,
                      envelopeId: envelopeId,
                      recoveryEnvelope: envelope,
                      createdAtUtc: DateTime.utc(2026),
                    ),
                  ],
                );
                final candidate = keys.buildSnapshot(
                  documents: await fixture.documents(2),
                  createdAtUtc: DateTime.utc(2026),
                  nextObjectId: fixture.nextId,
                  recovery: registry,
                );
                await fixture.installPayloads(store);
                await fixture.install(store, candidate);
                final verified = await keys.verifyTraversal(
                  head: candidate.head,
                  publishedHead: null,
                  source: store,
                  checkCurrent: () {},
                );
                await keys.publishTraversal(
                  verified,
                  store: store,
                  expectedHead: null,
                  checkCurrent: () {},
                );
                sourceHead = Uint8List.fromList(store.head!);
                archive = await writeExperimentalPagedBackup(
                  sodium: sodium,
                  rootKey: fixture.root,
                  recoveryKey: recovery,
                  vaultId: vault,
                  envelopeId: envelopeId,
                  recoveryEnvelope: envelope,
                  reviewedHead: sourceHead,
                  source: store,
                  checkActive: () {},
                ).toList();
                expect(store.head, sourceHead);
              } finally {
                keys.close();
                fixture.close();
                await store.close();
              }
            }
            final archiveBefore = [
              for (final part in archive) Uint8List.fromList(part),
            ];
            try {
              final restore = restoreExperimentalDeviceEnrollment(
                sodium: sodium,
                port: port,
                recoveryKey: recovery,
                expectedVaultId: vault,
                expectedSnapshotId: snapshot,
                expectedEnvelopeId: envelopeId,
                archiveVersion: paged ? 2 : 1,
                archive: Stream.fromIterable(archive),
                beforeEnrollmentPublication: actual,
                registerKeyRevocation: (_) {},
              );
              if (failHint) {
                await expectLater(restore, throwsA(anything));
                expect(port.memory.record, isNull);
                expect(port.events, isNot(contains('publish')));
              } else {
                await restore;
                expect(actual.record, port.memory.record);
                expect(
                  port.events,
                  containsAllInOrder(['hint', 'hint-close', 'publish']),
                );
              }
              expect(actual.entered.isCompleted, isTrue);
              expect(
                port.events.where((event) => event == 'hint'),
                hasLength(1),
              );
              expect(actual.head, sourceHead);
              expect(port.memory.data!.head, sourceHead);
              expect(archive, archiveBefore);
            } finally {
              recovery.dispose();
              port.memory.dispose();
            }
          },
        );
      }
    }
  });

  group('authenticated pending hint constraints', () {
    late MemoryPort memory;
    late PreferencePort port;
    ExperimentalEnrolledWalletSession? session;
    Uint8List? journal, pending;
    late SodiumSumo sodium;
    var writes = 0, clears = 0;
    bool loseClear = false, failReadAfterClear = false;
    setUp(() async {
      sodium = await SodiumSumoInit.init();
      memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      await seedPagedEnrollment(memory, 2);
      port = PreferencePort(memory);
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: memory.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      journal = null;
      pending = null;
      writes = 0;
      clears = 0;
      loseClear = false;
      failReadAfterClear = false;
    });
    tearDown(() async {
      await session?.close();
      memory.dispose();
    });
    Future<void> freshPagedFixture(
      int count, {
      int historySnapshots = 1,
    }) async {
      await session?.close();
      session = null;
      memory.dispose();
      // Each generated snapshot fixture starts IDs at the same immutable
      // namespace. Allocate a separate private store instead of overwriting it.
      memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      await seedPagedEnrollment(
        memory,
        count,
        historySnapshots: historySnapshots,
      );
      port = PreferencePort(memory);
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: memory.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
    }

    ExperimentalPendingWalletSelection hint({
      String? wrong,
      bool create = false,
    }) => ExperimentalPendingWalletSelection(
      kind: create
          ? ExperimentalPendingWalletSelectionKind.create
          : ExperimentalPendingWalletSelectionKind.restore,
      operationId: pagedId(90),
      locator: wrong == 'locator' ? pagedId(50) : pagedId(2),
      storeId: wrong == 'store' ? pagedId(51) : memory.storeId!,
      enrollmentSha256: wrong == 'record'
          ? digest(pagedId(52))
          : digest(memory.record),
      verifiedHeadSha256: wrong == 'head'
          ? digest(pagedId(53))
          : digest(memory.data!.head),
      observedSelectionSha256: wrong == 'previous'
          ? digest(pagedId(54))
          : digest(journal),
    );
    ExperimentalEnrolledPreferencePorts ports() =>
        ExperimentalEnrolledPreferencePorts(
          readSelection: () async => journal,
          publishSelection: (before, next) async {
            expect(before, journal);
            writes++;
            journal = Uint8List.fromList(next);
          },
          readPendingHint: () async {
            if (failReadAfterClear && clears > 0)
              throw StateError('Generated readback lost');
            return pending;
          },
          clearPendingHint: (expected) async {
            expect(expected, pending);
            clears++;
            pending = null;
            if (loseClear) throw StateError('Generated lost clear ACK');
          },
          closeMetadataCallbacks: () async {},
        );
    for (final wrong in ['locator', 'store', 'record', 'head', 'previous']) {
      test('wrong $wrong refuses before any selection CAS', () async {
        final constraint = hint(wrong: wrong);
        pending = constraint.encode();
        await expectLater(
          session!.publishPreferredWallet(
            kind: ExperimentalWalletSelectionKind.restore,
            ports: ports(),
            pendingHint: constraint,
          ),
          throwsA(anything),
        );
        expect(writes, 0);
        expect(clears, 0);
        expect(pending, constraint.encode());
      });
    }
    test('actual changed hint refuses before CAS', () async {
      final constraint = hint();
      pending = hint(wrong: 'store').encode();
      await expectLater(
        session!.publishPreferredWallet(
          kind: ExperimentalWalletSelectionKind.restore,
          ports: ports(),
          pendingHint: constraint,
        ),
        throwsA(anything),
      );
      expect(writes, 0);
      expect(clears, 0);
    });
    test('head changed after review refuses without clearing intent', () async {
      final constraint = hint();
      pending = constraint.encode();
      await session!.importDocument(
        plaintext: Stream.value(Uint8List.fromList([2, 3])),
        sourceDisplayName: 'generated.pdf',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      await expectLater(
        session!.publishPreferredWallet(
          kind: ExperimentalWalletSelectionKind.restore,
          ports: ports(),
          pendingHint: constraint,
        ),
        throwsA(anything),
      );
      expect(writes, 0);
      expect(clears, 0);
      expect(pending, constraint.encode());
    });
    test(
      'known publication and actual absent readback reconcile lost clear ACK',
      () async {
        final constraint = hint();
        pending = constraint.encode();
        loseClear = true;
        final result = await session!.publishPreferredWallet(
          kind: ExperimentalWalletSelectionKind.restore,
          ports: ports(),
          pendingHint: constraint,
        );
        expect(result.selection, journal);
        expect(writes, 1);
        expect(clears, 1);
        expect(pending, isNull);
      },
    );
    test('unknown clear retains exact preference for read-only reconcile without republication', () async {
      final constraint = hint();
      pending = constraint.encode();
      loseClear = true;
      failReadAfterClear = true;
      await expectLater(
        session!.publishPreferredWallet(
          kind: ExperimentalWalletSelectionKind.restore,
          ports: ports(),
          pendingHint: constraint,
        ),
        throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()),
      );
      expect(writes, 1);
      expect(clears, 1);
      expect(pending, isNull);
      failReadAfterClear = false;
      final result = await session!.reconcilePreferredWallet();
      expect(result.selection, journal);
      expect(writes, 1);
      expect(clears, 1);
    });
    Uint8List unrelatedSelection() {
      final root = sodium.secureRandom(32);
      try {
        return ExperimentalWalletSelection.seal(
          sodium: sodium,
          rootKey: root,
          checkActive: () {},
          record: ExperimentalWalletSelectionRecord(
            operationId: pagedId(70),
            predecessorSha256: Uint8List(32),
            target: ExperimentalWalletSelectionTarget(
              locator: pagedId(71),
              vaultId: pagedId(72),
              storeId: pagedId(73),
              enrollmentSha256: digest(pagedId(74)),
            ),
            kind: ExperimentalWalletSelectionKind.restore,
            createdAtUtc: DateTime.utc(2026),
          ),
        );
      } finally {
        root.dispose();
      }
    }

    for (final prior in [false, true]) {
      test(
        'CREATE intent empty genesis ${prior ? 'explicit replacement' : 'initial publication'}',
        () async {
          await freshPagedFixture(0);
          journal = prior ? unrelatedSelection() : null;
          final before = journal == null ? null : Uint8List.fromList(journal!);
          final constraint = hint(create: true);
          pending = constraint.encode();
          final result = await session!.publishPreferredWallet(
            kind: prior
                ? ExperimentalWalletSelectionKind.restore
                : ExperimentalWalletSelectionKind.create,
            ports: ports(),
            pendingHint: constraint,
          );
          expect(result.selection, journal);
          expect(writes, 1);
          expect(clears, 1);
          final root = sodium.secureCopy(memory.root!);
          try {
            final proof = ExperimentalWalletSelection.open(
              sodium: sodium,
              rootKey: root,
              encoded: journal!,
              expectedTarget: ExperimentalWalletSelectionTarget(
                locator: pagedId(2),
                vaultId: pagedId(1),
                storeId: memory.storeId!,
                enrollmentSha256: digest(memory.record),
              ),
              checkActive: () {},
            ).record;
            expect(
              proof.kind,
              prior
                  ? ExperimentalWalletSelectionKind.restore
                  : ExperimentalWalletSelectionKind.create,
            );
            expect(
              proof.predecessorSha256,
              before == null ? Uint8List(32) : digest(before),
            );
            expect(proof.guards, isEmpty);
          } finally {
            root.dispose();
          }
        },
      );
    }
    for (final populated in [false, true]) {
      test(
        'CREATE hint rejects ${populated ? 'populated' : 'non-genesis'} RESTORE replacement',
        () async {
          if (!populated) {
            await freshPagedFixture(0, historySnapshots: 2);
          }
          journal = unrelatedSelection();
          final constraint = hint(create: true);
          pending = constraint.encode();
          await expectLater(
            session!.publishPreferredWallet(
              kind: ExperimentalWalletSelectionKind.restore,
              ports: ports(),
              pendingHint: constraint,
            ),
            throwsStateError,
          );
          expect(writes, 0);
          expect(clears, 0);
        },
      );
    }
    test(
      'raw same-target journal without authenticated normal guard cannot clear',
      () async {
        final constraint = hint();
        pending = constraint.encode();
        final result = await session!.publishPreferredWallet(
          kind: ExperimentalWalletSelectionKind.restore,
          ports: ports(),
        );
        await expectLater(
          session!.verifySelectedPendingHint(
            hint: constraint,
            actualSelection: result.selection,
          ),
          throwsStateError,
        );
        expect(clears, 0);
      },
    );
    for (final scenario in [
      'confirm',
      'cancel',
      'changes-again',
      'forged-target',
      'no-confirmation',
    ]) {
      test(
        'fresh conflict review $scenario preserves exact CAS predecessor',
        () async {
          final constraint = hint(
            wrong: scenario == 'forged-target' ? 'record' : null,
          );
          pending = constraint.encode();
          journal =
              unrelatedSelection(); // Differs from the hint's recorded absence.
          await session!.close();
          session = null;
          var confirmations = 0;
          final controller = ExperimentalWalletController(
            locator: memory.enrollmentId!,
            createPort: () => port,
            preferencePublication: ExperimentalWalletPreferencePublication(
              kind: ExperimentalWalletSelectionKind.restore,
              pendingHint: constraint,
              createPorts: ports,
              onPublished: (known) => expect(known, journal),
              confirmUseWallet: scenario == 'no-confirmation'
                  ? null
                  : (listing, changed) async {
                      confirmations++;
                      expect(changed, isTrue);
                      expect(listing.documents, hasLength(2));
                      if (scenario == 'changes-again')
                        journal = unrelatedSelection();
                      return scenario != 'cancel';
                    },
              cancelConfirmation: scenario == 'no-confirmation'
                  ? null
                  : () async {},
            ),
          );
          try {
            if (scenario == 'confirm') {
              await controller.unlock();
              expect(controller.phase, ExperimentalWalletPhase.ready);
              expect(writes, 1);
              expect(clears, 1);
              expect(pending, isNull);
            } else {
              await expectLater(controller.unlock(), throwsA(anything));
              expect(writes, 0);
              expect(clears, 0);
              expect(pending, constraint.encode());
            }
            expect(confirmations, scenario == 'no-confirmation' ? 0 : 1);
          } finally {
            await controller.dispose();
          }
        },
      );
    }
    test('already selected target authenticates normal MAC and clears without another RESTORE', () async {
      await session!.publishPreferredWallet(
        kind: ExperimentalWalletSelectionKind.restore,
        ports: ports(),
      );
      await session!.close();
      session = null;
      final constraint = hint();
      pending = constraint.encode();
      final controller = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => port,
        createSelectionGuard: () => ExperimentalEnrolledSelectionGuard(
          selection: journal!,
          readGuard: (_) async => throw StateError('No guards expected'),
          closeMetadataCallbacks: () async {},
        ),
        preferencePublication: ExperimentalWalletPreferencePublication(
          kind: ExperimentalWalletSelectionKind.restore,
          pendingHint: constraint,
          alreadySelected: true,
          createPorts: ports,
          onPublished: (known) => expect(known, journal),
        ),
      );
      try {
        await controller.unlock();
        expect(controller.phase, ExperimentalWalletPhase.ready);
        expect(writes, 1);
        expect(clears, 1);
        expect(pending, isNull);
      } finally {
        await controller.dispose();
      }
    });
    test('lock cancels exact pending confirmation and joins unlock without publication', () async {
      await session!.close();
      session = null;
      final constraint = hint();
      pending = constraint.encode();
      final entered = Completer<void>(), confirmation = Completer<bool>();
      final controller = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => port,
        preferencePublication: ExperimentalWalletPreferencePublication(
          kind: ExperimentalWalletSelectionKind.restore,
          pendingHint: constraint,
          createPorts: ports,
          onPublished: (_) => fail('Revoked confirmation published'),
          confirmUseWallet: (_, previousChanged) {
            entered.complete();
            return confirmation.future;
          },
          cancelConfirmation: () async {
            if (!confirmation.isCompleted) confirmation.complete(false);
          },
        ),
      );
      final rejected = expectLater(controller.unlock(), throwsA(anything));
      try {
        await entered.future;
        await controller.lock();
        await rejected;
        expect(controller.phase, ExperimentalWalletPhase.locked);
        expect(writes, 0);
        expect(clears, 0);
        expect(pending, constraint.encode());
      } finally {
        await controller.dispose();
      }
    });
    test(
      'confirmation sees authenticated name/count and cancel prevents CAS',
      () async {
        await session!.close();
        session = null;
        final constraint = hint();
        pending = constraint.encode();
        final controller = ExperimentalWalletController(
          locator: memory.enrollmentId!,
          createPort: () => port,
          preferencePublication: ExperimentalWalletPreferencePublication(
            kind: ExperimentalWalletSelectionKind.restore,
            pendingHint: constraint,
            createPorts: ports,
            onPublished: (_) => fail('Cancelled confirmation published'),
            confirmUseWallet: (listing, previousChanged) async {
              expect(
                listing.household!.profile.officialName,
                'Generated Owner',
              );
              expect(listing.documents, hasLength(2));
              return false;
            },
            cancelConfirmation: () async {},
          ),
        );
        try {
          await expectLater(controller.unlock(), throwsStateError);
          expect(controller.phase, isNot(ExperimentalWalletPhase.ready));
          expect(writes, 0);
          expect(clears, 0);
          expect(pending, constraint.encode());
        } finally {
          await controller.dispose();
        }
      },
    );
  });
}
