import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_password_backup_input.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_restore_archive_input.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_user_restore.dart';

import 'support/enrollment_memory_port.dart';
import 'experimental_archive_export_test.dart' show Destination;
import 'experimental_recovery_check_test.dart' show KitSource;
import 'experimental_restore_archive_input_test.dart' show Source;

final class FreshPort implements ExperimentalEnrollmentRootPort {
  final memory = MemoryPort();
  bool reserved = false, failClose = false, failCancel = false;
  bool hideReservation = false;
  ExperimentalSyntheticCiphertextStore Function(
    ExperimentalSyntheticCiphertextStore,
  )?
  decorateStore;
  Completer<void>? wrapEntered;
  Completer<Uint8List>? wrapReply;
  Uint8List? received;
  void Function()? onCancel;
  @override
  String? get enrollmentId =>
      reserved && !hideReservation ? memory.enrollmentId : null;
  @override
  Uint8List? get storeId =>
      reserved && !hideReservation ? memory.storeId : null;
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) async {
    reserved = true;
    received = root;
    wrapEntered?.complete();
    if (wrapReply != null) return wrapReply!.future;
    return memory.wrap(root, vault);
  }

  @override
  Future<Uint8List> unwrap(Uint8List bytes, Uint8List vault) =>
      memory.unwrap(bytes, vault);
  @override
  Future<Uint8List> loadEnrollment(String locator) =>
      memory.loadEnrollment(locator);
  @override
  Future<void> publishEnrollment(Uint8List bytes) =>
      memory.publishEnrollment(bytes);
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async {
    final store = await memory.openStore(create: create);
    return decorateStore?.call(store) ?? store;
  }

  @override
  Future<void> cancel() async {
    onCancel?.call();
    if (wrapReply?.isCompleted == false)
      wrapReply!.completeError(
        StateError('Generated cancelled authentication'),
      );
    if (failCancel) throw StateError('Generated cancel failure');
    await memory.cancel();
  }

  @override
  Future<void> close() async {
    if (failClose) throw StateError('Generated close failure');
    await memory.close();
  }
}

void main() {
  late SodiumSumo sodium;
  late MemoryPort original;
  late FreshPort fresh;
  late KitSource key;
  late Source archive;
  late Uint8List saved, wire, head;
  ExperimentalUserRestore? operation;
  var locked = false, current = true, creates = 0, archiveChoices = 0;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    original = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: original,
      registerKeyRevocation: (_) {},
    );
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: original,
      locator: original.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    await session.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      sourceDisplayName: 'Generated.bin',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    final candidate = await session.createRecoveryKitCandidate(
      reviewedHead: (await session.documents()).head,
    );
    saved = candidate.encodeForSave();
    candidate.checkSavedCopy(saved);
    await session.registerRecoveryKitCandidate(candidate);
    final listing = await session.documents(),
        entry = listing.recovery!.entries.single;
    head = Uint8List.fromList(listing.head);
    final material = ExperimentalRecoveryKitCodec.decode(
          sodium: sodium,
          encoded: saved,
        ),
        secret = material.takeSecret(),
        destination = Destination();
    material.dispose();
    try {
      await session.exportRetainedArchive(
        reviewedHead: head,
        recoveryKey: secret,
        envelopeId: entry.envelopeId,
        recoveryEnvelope: entry.recoveryEnvelope,
        requireRegisteredEnvelope: true,
        createDestination:
            ({required isCurrent, required registerOwner}) async {
              registerOwner(destination);
              return destination;
            },
      );
      wire = destination.bytes;
    } finally {
      secret.dispose();
      await session.close();
    }
    fresh = FreshPort();
    key = KitSource(Uint8List.fromList(saved));
    archive = Source(() => Stream.value(Uint8List.fromList(wire)));
    operation = null;
    locked = false;
    current = true;
    creates = 0;
    archiveChoices = 0;
  });
  tearDown(() async {
    key.failClose = false;
    key.failInterrupt = false;
    archive.failClose = false;
    archive.failInterrupt = false;
    fresh.failClose = false;
    fresh.failCancel = false;
    await operation?.dispose();
    original.dispose();
    fresh.memory.dispose();
    saved.fillRange(0, saved.length, 0);
    key.file.fillRange(0, key.file.length, 0);
  });
  ExperimentalUserRestore create({
    bool archiveFirst = false,
    bool lockAfterSelection = false,
    Future<void> Function()? lockExisting,
    Future<ExperimentalKitSource?> Function()? chooseKey,
    Future<ExperimentalRestoreArchiveSource?> Function()? chooseArchive,
    Future<void> Function()? cancelKey,
    Future<void> Function()? cancelArchive,
    Future<void> Function()? foreground,
    void Function()? changed,
  }) => operation = ExperimentalUserRestore(
    archiveFirst: archiveFirst,
    lockAfterSelection: lockAfterSelection,
    lockExistingWallet:
        lockExisting ??
        () async {
          locked = true;
        },
    chooseKey:
        chooseKey ??
        () async {
          expect(locked, !lockAfterSelection);
          expect(key.reads, 0);
          return key;
        },
    chooseArchive:
        chooseArchive ??
        () async {
          archiveChoices++;
          expect(locked, !lockAfterSelection);
          expect(key.reads, 0);
          return archive;
        },
    cancelKeySelection: cancelKey ?? () async {},
    cancelArchiveSelection: cancelArchive ?? () async {},
    waitForForeground: foreground ?? () async {},
    isCurrent: () => current,
    onChanged: changed,
    createFreshPort: () {
      creates++;
      expect(locked, isTrue);
      expect(key.closed, isTrue);
      expect(key.reply, everyElement(0));
      return fresh;
    },
  );
  Matcher failure({bool cleanup = false, bool? destination}) =>
      isA<ExperimentalUserRestoreFailure>()
          .having((e) => e.cleanupRequired, 'cleanup', cleanup)
          .having(
            (e) => e.newEnrollmentMayExist,
            'new destination',
            destination ?? anything,
          );

  test('one password file selects archive once, then restores through the verified engine', () async {
    final password = ExperimentalPasswordBackupHeader.passwordBytes(
      'synthetic backup password',
    );
    final protected = await ExperimentalPasswordBackupHeader(sodium).seal(
      kit: saved,
      password: password,
      hint: 'A fictional place',
      checkActive: () {},
    );
    final before = {
      for (final e in original.data!.files.entries)
        e.key: Uint8List.fromList(e.value),
    };
    archive = Source(
      () => Stream.fromIterable([protected, Uint8List.fromList(wire)]),
    );
    final input = ExperimentalPasswordBackupInput(
      source: archive,
      sodium: sodium,
      checkActive: () {
        if (!current) throw StateError('revoked');
      },
    );
    final order = <String>[];
    try {
      final result = await create(
        archiveFirst: true,
        chooseArchive: () async {
          order.add('archive');
          return input;
        },
        chooseKey: () async {
          order.add('password');
          expect((await input.inspect()).text, 'A fictional place');
          key = KitSource(await input.unlock(password));
          return key;
        },
      ).start();
      expect(result, isNotNull);
      expect(creates, 1);
      expect(order, ['archive', 'password']);
      expect(fresh.memory.data!.head, head);
      for (final e in before.entries) {
        expect(original.data!.files[e.key], e.value);
      }
    } finally {
      password.fillRange(0, password.length, 0);
    }
  }, testOn: 'vm');

  test('browser password derivation refuses before any restore destination is allocated', () async {
    // The browser UI preview has no admitted KDF worker/persistent vault.
    // Primitive format compatibility is tested separately; never fall back to
    // blocking the UI thread or creating a destination without authentication.
    final password = ExperimentalPasswordBackupHeader.passwordBytes(
      'synthetic backup password',
    );
    try {
      await expectLater(
        ExperimentalPasswordBackupHeader(sodium).seal(
          kit: saved,
          password: password,
          hint: 'A fictional place',
          checkActive: () {},
        ),
        throwsUnsupportedError,
      );
      expect(creates, 0);
      expect(fresh.reserved, isFalse);
    } finally {
      password.fillRange(0, password.length, 0);
    }
  }, testOn: 'browser');

  test('archive-first password cancellation closes the selected input without allocating', () async {
    final result = await create(
      archiveFirst: true,
      chooseKey: () async => null,
    ).start();
    expect(result, isNull);
    expect(archiveChoices, 1);
    expect(creates, 0);
    expect(archive.closes, 1);
    expect(original.data!.head, head);
  });

  test('deferred lock leaves wallet usable on archive cancellation', () async {
    expect(
      await create(
        archiveFirst: true,
        lockAfterSelection: true,
        chooseArchive: () async => null,
      ).start(),
      isNull,
    );
    expect(locked, isFalse);
    expect(creates, 0);
    expect(original.data!.head, head);
  });

  test('deferred lock leaves wallet usable on password cancellation', () async {
    expect(
      await create(
        archiveFirst: true,
        lockAfterSelection: true,
        chooseKey: () async => null,
      ).start(),
      isNull,
    );
    expect(locked, isFalse);
    expect(archive.closes, 1);
    expect(creates, 0);
    expect(original.data!.head, head);
  });

  test(
    'deferred lock rejects invalid recovery bytes before touching wallet',
    () async {
      key.file[0] ^= 1;
      await expectLater(
        create(archiveFirst: true, lockAfterSelection: true).start(),
        throwsA(failure(destination: false)),
      );
      expect(locked, isFalse);
      expect(creates, 0);
      expect(original.data!.head, head);
    },
  );

  test(
    'deferred lock still closes old custody before fresh enrollment',
    () async {
      expect(
        await create(archiveFirst: true, lockAfterSelection: true).start(),
        isNotNull,
      );
      expect(locked, isTrue);
      expect(creates, 1);
      expect(fresh.memory.data!.head, head);
      expect(original.data!.head, head);
    },
  );

  test(
    'legacy external choices can defer lock while still joining old custody',
    () async {
      expect(await create(lockAfterSelection: true).start(), isNotNull);
      expect(locked, isTrue);
      expect(creates, 1);
      expect(fresh.memory.data!.head, head);
    },
  );

  test(
    'failed old custody release prevents any fresh destination allocation',
    () async {
      await expectLater(
        create(
          archiveFirst: true,
          lockAfterSelection: true,
          lockExisting: () async =>
              throw StateError('Generated old custody release failure'),
        ).start(),
        throwsA(failure(destination: false)),
      );
      expect(creates, 0);
      expect(fresh.reserved, isFalse);
      expect(key.closed, isTrue);
      expect(archive.closes, 1);
      expect(original.data!.head, head);
    },
  );

  test('cancel during held old custody release joins it and never allocates a new wallet', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final job = create(
      archiveFirst: true,
      lockAfterSelection: true,
      lockExisting: () async {
        entered.complete();
        await release.future;
        locked = true;
      },
    );
    final pending = job.start();
    await entered.future;
    var cancelled = false;
    final closing = job.cancel().then((_) {
      cancelled = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(cancelled, isFalse);
    expect(creates, 0);
    release.complete();
    await closing;
    expect(await pending, isNull);
    expect(creates, 0);
    expect(fresh.reserved, isFalse);
    expect(archive.closes, 1);
    expect(original.data!.head, head);
  });

  for (final withUpdate in [false, true]) {
    test(
      'saved kit and single-pass archive restore ${withUpdate ? 'V7 Updated' : 'legacy'} without original root',
      () async {
        DateTime? updated, created;
        if (withUpdate) {
          final session = await ExperimentalEnrolledWalletSession.unlock(
            port: original,
            locator: original.enrollmentId!,
            registerKeyRevocation: (_) {},
          );
          try {
            final before = await session.documents();
            final doc = before.documents.single;
            await session.renameDocument(
              documentId: doc.documentId,
              reviewedHead: before.head,
              name: 'Updated generated document',
            );
            final listing = await session.documents();
            updated = listing.documents.single.updatedAtUtc;
            created = doc.createdAtUtc;
            expect(updated, isNotNull);
            head = Uint8List.fromList(listing.head);
            final entry = listing.recovery!.entries.single;
            final kit = ExperimentalRecoveryKitCodec.decode(
              sodium: sodium,
              encoded: saved,
            );
            final secret = kit.takeSecret(), destination = Destination();
            kit.dispose();
            try {
              await session.exportRetainedArchive(
                reviewedHead: head,
                recoveryKey: secret,
                envelopeId: entry.envelopeId,
                recoveryEnvelope: entry.recoveryEnvelope,
                requireRegisteredEnvelope: true,
                createDestination:
                    ({required isCurrent, required registerOwner}) async {
                      registerOwner(destination);
                      return destination;
                    },
              );
              wire = destination.bytes;
            } finally {
              secret.dispose();
            }
          } finally {
            await session.close();
          }
          await archive.close();
          archive = Source(() => Stream.value(Uint8List.fromList(wire)));
        }
        original.root!.fillRange(0, 32, 0);
        original.root = null;
        original.record = null;
        original.data!.files.clear();
        original.data = null;
        final job = create();
        final locator = await job.start();
        expect(locator, fresh.memory.enrollmentId);
        expect(job.phase, ExperimentalUserRestorePhase.complete);
        expect(fresh.memory.data!.head, head);
        expect(fresh.received, everyElement(0));
        expect(archive.opens, 1);
        expect(archive.closes, 1);
        expect(key.file, saved);
        expect(job.isBusy, isFalse);
        expect(fresh.memory.wraps, 1);
        final reopened = MemoryPort()
          ..root = Uint8List.fromList(fresh.memory.root!)
          ..record = Uint8List.fromList(fresh.memory.record!)
          ..data = fresh.memory.data;
        try {
          final session = await ExperimentalEnrolledWalletSession.unlock(
            port: reopened,
            locator: locator!,
            registerKeyRevocation: (_) {},
          );
          try {
            final restored = (await session.documents()).documents.single;
            expect(
              restored.name,
              withUpdate ? 'Updated generated document' : 'Generated.bin',
            );
            expect(restored.updatedAtUtc, updated);
            if (withUpdate) expect(restored.createdAtUtc, created);
          } finally {
            await session.close();
          }
        } finally {
          reopened.dispose();
        }
      },
    );
  }
  test(
    'key picker cancellation never chooses archive or reads a key',
    () async {
      final job = create(chooseKey: () async => null);
      expect(await job.start(), isNull);
      expect(archiveChoices, 0);
      expect(creates, 0);
      expect(key.reads, 0);
      expect(original.data!.head, head);
    },
  );
  test('archive picker cancellation closes selected unread key and preserves originals', () async {
    final job = create(chooseArchive: () async => null);
    expect(await job.start(), isNull);
    expect(key.closed, isTrue);
    expect(key.reads, 0);
    expect(creates, 0);
    expect(original.data!.head, head);
    expect(key.file, saved);
  });
  test(
    'both picker returns wait for foreground before the next step',
    () async {
      final first = Completer<void>(),
          second = Completer<void>(),
          enteredFirst = Completer<void>(),
          enteredSecond = Completer<void>();
      var calls = 0;
      final job = create(
        foreground: () {
          calls++;
          if (calls == 1) {
            enteredFirst.complete();
            return first.future;
          }
          enteredSecond.complete();
          return second.future;
        },
      );
      final pending = job.start();
      await enteredFirst.future;
      expect(archiveChoices, 0);
      expect(key.reads, 0);
      first.complete();
      await enteredSecond.future;
      expect(archiveChoices, 1);
      expect(key.reads, 0);
      expect(creates, 0);
      second.complete();
      expect(await pending, isNotNull);
      expect(calls, 2);
    },
  );
  test('malformed key is secret-safe and refuses before archive read or allocation', () async {
    key.file[0] ^= 1;
    final job = create();
    await expectLater(job.start(), throwsA(failure(destination: false)));
    expect(key.reply, everyElement(0));
    expect(archive.opens, 0);
    expect(creates, 0);
    expect(original.data!.head, head);
    expect(job.phase, ExperimentalUserRestorePhase.failed);
  });
  test(
    'mismatched public vault refuses before destination construction',
    () async {
      wire[20] ^= 1;
      final job = create();
      await expectLater(job.start(), throwsA(failure(destination: false)));
      expect(creates, 0);
      expect(fresh.memory.wraps, 0);
      expect(archive.closes, 1);
    },
  );
  test('changed snapshot hint never authorizes root wrapping', () async {
    wire[36] ^= 1;
    final job = create();
    await expectLater(job.start(), throwsA(failure(destination: false)));
    expect(creates, 1);
    expect(fresh.memory.wraps, 0);
    expect(fresh.memory.data, isNull);
  });
  test('truncated complete archive retains partial new destination without publication', () async {
    wire = Uint8List.fromList(wire.sublist(0, wire.length - 1));
    final job = create();
    await expectLater(job.start(), throwsA(failure(destination: true)));
    expect(job.phase, ExperimentalUserRestorePhase.reconciliationRequired);
    expect(fresh.memory.record, isNull);
    expect(fresh.memory.data!.head, isNull);
    expect(original.data!.head, head);
    expect(archive.closes, 1);
  });
  test(
    'failed key close blocks archive inspection and new root allocation',
    () async {
      key.failClose = true;
      final job = create();
      await expectLater(
        job.start(),
        throwsA(failure(cleanup: true, destination: false)),
      );
      expect(job.isBusy, isTrue);
      expect(creates, 0);
      expect(archive.opens, 0);
      expect(key.reply, everyElement(0));
      key.failClose = false;
      await job.cancel();
      expect(job.isBusy, isFalse);
      expect(archive.closes, 1);
    },
  );
  test('failed source close after publication retains cleanup and never restores twice', () async {
    archive.failClose = true;
    final job = create();
    await expectLater(
      job.start(),
      throwsA(failure(cleanup: true, destination: true)),
    );
    expect(job.isBusy, isTrue);
    expect(fresh.memory.record, isNotNull);
    expect(fresh.memory.wraps, 1);
    archive.failClose = false;
    await job.cancel();
    expect(job.isBusy, isFalse);
    expect(job.phase, ExperimentalUserRestorePhase.reconciliationRequired);
    expect(fresh.memory.wraps, 1);
    expect(creates, 1);
    expect(original.data!.head, head);
  });
  test('uncertain enrollment publication preserves committed store for reconciliation', () async {
    fresh.memory.failPublish = true;
    final job = create();
    await expectLater(job.start(), throwsA(failure(destination: true)));
    expect(fresh.memory.data!.head, head);
    expect(fresh.memory.record, isNull);
    expect(job.recoveredEnrollmentId, fresh.memory.enrollmentId);
    expect(original.data!.head, head);
  });
  test('failed native port close retains exact cleanup owner', () async {
    fresh.failClose = true;
    final job = create();
    await expectLater(
      job.start(),
      throwsA(failure(cleanup: true, destination: true)),
    );
    expect(job.isBusy, isTrue);
    fresh.failClose = false;
    await job.cancel();
    expect(job.isBusy, isFalse);
    expect(fresh.memory.wraps, 1);
    expect(creates, 1);
  });
  test(
    'cancelling held key read clears buffers and creates no new destination',
    () async {
      key.entered = Completer<void>();
      key.allow = Completer<void>();
      final job = create();
      final pending = job.start();
      await key.entered!.future;
      await job.cancel();
      expect(await pending, isNull);
      expect(key.reply, everyElement(0));
      expect(creates, 0);
      expect(archive.opens, 0);
    },
  );
  test(
    'cancelling held authentication clears pending root transfer immediately',
    () async {
      fresh.wrapEntered = Completer<void>();
      fresh.wrapReply = Completer<Uint8List>();
      final job = create();
      final pending = job.start();
      final rejected = expectLater(
        pending,
        throwsA(failure(destination: true)),
      );
      await fresh.wrapEntered!.future;
      expect(fresh.received, hasLength(32));
      final stopped = job.cancel();
      expect(fresh.received, everyElement(0));
      await stopped;
      await rejected;
      expect(fresh.memory.record, isNull);
      expect(fresh.memory.storeOpens, isEmpty);
      expect(original.data!.head, head);
    },
  );
  test(
    'late archive picker result is still owned and closed after cancellation',
    () async {
      final entered = Completer<void>(),
          selected = Completer<ExperimentalRestoreArchiveSource?>();
      final job = create(
        chooseArchive: () {
          entered.complete();
          return selected.future;
        },
        cancelArchive: () async {
          if (!selected.isCompleted) selected.complete(archive);
        },
      );
      final pending = job.start();
      await entered.future;
      await job.cancel();
      expect(await pending, isNull);
      expect(key.reads, 0);
      expect(archive.closes, 1);
      expect(creates, 0);
    },
  );
  test('failed authentication before locator reply retains possible native reservation', () async {
    fresh.hideReservation = true;
    fresh.wrapEntered = Completer<void>();
    fresh.wrapReply = Completer<Uint8List>();
    final job = create(), pending = job.start();
    final rejected = expectLater(pending, throwsA(failure(destination: true)));
    await fresh.wrapEntered!.future;
    await job.cancel();
    await rejected;
    expect(job.recoveredEnrollmentId, isNull);
    expect(job.phase, ExperimentalUserRestorePhase.reconciliationRequired);
    expect(fresh.memory.record, isNull);
    expect(original.data!.head, head);
  });
  test('root revocation can reenter cancellation without recursion or a second owner', () async {
    fresh.wrapEntered = Completer<void>();
    fresh.wrapReply = Completer<Uint8List>();
    final job = create();
    final pending = job.start();
    final rejected = expectLater(pending, throwsA(failure(destination: true)));
    await fresh.wrapEntered!.future;
    Future<void>? nested;
    fresh.onCancel = () {
      nested = job.cancel();
    };
    final stopped = job.cancel();
    expect(identical(stopped, nested), isTrue);
    await stopped;
    await rejected;
    expect(fresh.received, everyElement(0));
    expect(creates, 1);
    expect(job.isBusy, isFalse);
  });
  test('late complete observer cancellation preserves recovered destination without success', () async {
    late ExperimentalUserRestore job;
    Future<void>? stopped;
    job = create(
      changed: () {
        if (job.phase == ExperimentalUserRestorePhase.complete)
          stopped = job.cancel();
      },
    );
    await expectLater(job.start(), throwsA(failure(destination: true)));
    await stopped;
    expect(job.phase, ExperimentalUserRestorePhase.reconciliationRequired);
    expect(fresh.memory.data!.head, head);
    expect(fresh.memory.record, isNotNull);
    expect(creates, 1);
  });
  test(
    'observer failure cannot defeat cleanup or turn valid restore into failure',
    () async {
      final job = create(
        changed: () => throw StateError('Generated observer error'),
      );
      expect(await job.start(), isNotNull);
      expect(archive.closes, 1);
      expect(key.reply, everyElement(0));
    },
  );
  test(
    'correct-checksum wrong secret fails before native root wrapping',
    () async {
      final material = ExperimentalRecoveryKitCodec.decode(
            sodium: sodium,
            encoded: saved,
          ),
          wrong = sodium.secureRandom(32);
      try {
        final encoded = ExperimentalRecoveryKitCodec.encode(
          sodium: sodium,
          vaultId: material.vaultId,
          envelopeId: material.envelopeId,
          recoveryKey: wrong,
        );
        key.file.setAll(0, encoded);
        encoded.fillRange(0, encoded.length, 0);
      } finally {
        material.dispose();
        wrong.dispose();
      }
      final job = create();
      await expectLater(job.start(), throwsA(failure(destination: false)));
      expect(fresh.memory.wraps, 0);
      expect(fresh.memory.record, isNull);
      expect(key.reply, everyElement(0));
      expect(original.data!.head, head);
    },
  );
  test(
    'corrupt final payload cannot publish an otherwise complete archive',
    () async {
      wire[wire.length - 23] ^= 1;
      final job = create();
      await expectLater(job.start(), throwsA(failure(destination: true)));
      expect(fresh.memory.data!.head, isNull);
      expect(fresh.memory.record, isNull);
      expect(original.data!.head, head);
    },
  );
  test(
    'existing enrollment returned by bad factory is refused without overwrite',
    () async {
      fresh.reserved = true;
      fresh.memory.record = Uint8List(223)..fillRange(0, 223, 7);
      final before = Uint8List.fromList(fresh.memory.record!), job = create();
      await expectLater(job.start(), throwsA(failure(destination: true)));
      expect(fresh.memory.wraps, 0);
      expect(fresh.memory.record, before);
      expect(original.data!.head, head);
    },
  );
  test('foreground cancellation finishes without waiting for a never-returning resume', () async {
    final entered = Completer<void>(), resume = Completer<void>();
    final job = create(
      foreground: () {
        entered.complete();
        return resume.future;
      },
    );
    final pending = job.start();
    await entered.future;
    await job.cancel();
    expect(await pending, isNull);
    expect(archiveChoices, 0);
    expect(key.reads, 0);
    expect(creates, 0);
    expect(key.closed, isTrue);
    resume.complete();
  });
  test(
    'stale lifecycle scope refuses before reading selected archive',
    () async {
      late ExperimentalUserRestore job;
      job = create(
        changed: () {
          if (job.phase == ExperimentalUserRestorePhase.readingArchive)
            current = false;
        },
      );
      await expectLater(job.start(), throwsA(failure(destination: false)));
      expect(archive.opens, 0);
      expect(creates, 0);
      expect(key.reply, everyElement(0));
    },
  );
}
