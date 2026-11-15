import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_archive_acquisition.dart';
import 'package:vault_crypto/experimental_archive_handoff.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_user_backup.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';
import 'experimental_archive_export_test.dart' show Destination;
import 'experimental_archive_handoff_test.dart'
    show ArchiveTarget, ArchiveSource;
import 'experimental_recovery_check_test.dart' show KitSource;
import 'experimental_retained_backup_test.dart' show Store, hex;

final class UserTarget implements ExperimentalUserBackupTarget {
  final file = ArchiveTarget();
  bool authorized = false, failAuthorization = false;
  Future<void> Function()? beforeAuthorize;
  @override
  Future<void> authorize() async {
    await beforeAuthorize?.call();
    if (failAuthorization) throw StateError('Generated presence failure');
    authorized = true;
  }

  @override
  Future<void> append(Uint8List bytes) {
    expect(authorized, isTrue);
    return file.append(bytes);
  }

  @override
  Future<void> finishWrites() => file.finishWrites();
  @override
  Stream<Uint8List> readback() => file.readback();
  @override
  Future<void> interrupt() => file.interrupt();
  @override
  Future<void> close() => file.close();
}

final class Published implements ExperimentalPublishedArchiveSource {
  Published(this.source);
  final ArchiveSource source;
  Completer<void>? releaseCreate;
  @override
  Stream<Uint8List> read() => source.read();
  @override
  Future<void> interrupt() async {
    if (releaseCreate?.isCompleted == false) releaseCreate!.complete();
    await source.interrupt();
  }

  @override
  Future<void> close() => source.close();
}

void main() {
  late SodiumSumo sodium;
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late UserTarget target;
  late KitSource key;
  late Destination privateFile;
  Published? published;
  ExperimentalUserBackup? operation;
  late Uint8List saved, head, snapshot, vault;
  var keyChoosers = 0, privateCreates = 0, sourceCreates = 0, unlocks = 0;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  Future<void> prepare({bool empty = false}) async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: memory,
      locator: memory.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    if (!empty)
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
    head = Uint8List.fromList((await session.documents()).head);
    vault = ExperimentalDeviceEnrollment.inspect(memory.record!).vaultId;
    final root = sodium.secureCopy(memory.root!),
        keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: vault,
        );
    // Only this test double exposes generated root bytes; production sessions do not.
    snapshot = keys.openHead(head).snapshotId;
    keys.close();
    root.dispose();
    await session.close();
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
    memory.onUnwrap = () {
      unlocks++;
    };
    unlocks = 0;
    keyChoosers = 0;
    privateCreates = 0;
    sourceCreates = 0;
    target = UserTarget();
    key = KitSource(Uint8List.fromList(saved));
    privateFile = Destination();
    published = null;
    operation = null;
  }

  setUp(() => prepare());
  tearDown(() async {
    target.file.failClose = false;
    target.file.failInterrupt = false;
    key.failClose = false;
    key.failInterrupt = false;
    published?.source.failClose = false;
    published?.source.failInterrupt = false;
    privateFile.fail = null;
    await operation?.dispose();
    await wallet.dispose();
    saved.fillRange(0, saved.length, 0);
    key.file.fillRange(0, key.file.length, 0);
    memory.dispose();
  });
  ExperimentalUserBackup create({
    Future<ExperimentalUserBackupTarget?> Function()? chooseTarget,
    Future<ExperimentalKitSource?> Function()? chooseKey,
    Future<void> Function()? cancelTarget,
    Future<void> Function()? cancelKey,
    Future<void> Function()? foreground,
    ExperimentalArchiveDestinationFactory? destination,
    bool corruptSource = false,
    Completer<void>? sourceEntered,
    Completer<void>? sourceRelease,
    void Function()? changed,
  }) => operation = ExperimentalUserBackup(
    wallet: wallet,
    chooseTarget:
        chooseTarget ??
        () async {
          expect(wallet.phase, ExperimentalWalletPhase.locked);
          expect(wallet.reviewedListing, isNull);
          expect(key.reads, 0);
          return target;
        },
    chooseKey:
        chooseKey ??
        () async {
          keyChoosers++;
          expect(wallet.phase, ExperimentalWalletPhase.locked);
          expect(key.reads, 0);
          expect(target.authorized, isFalse);
          return key;
        },
    cancelTargetSelection: cancelTarget ?? () async {},
    cancelKeySelection: cancelKey ?? () async {},
    waitForForeground: foreground ?? () async {},
    onChanged: changed,
    createPrivateDestination:
        destination ??
        ({required isCurrent, required registerOwner}) async {
          privateCreates++;
          expect(target.authorized, isTrue);
          expect(key.closed, isTrue);
          expect(key.reply, everyElement(0));
          expect(isCurrent(), isTrue);
          registerOwner(privateFile);
          return privateFile;
        },
    createPublishedSource:
        ({required receipt, required isCurrent, required registerOwner}) async {
          sourceCreates++;
          expect(privateFile.published, isTrue);
          expect(privateFile.released, isTrue);
          expect(receipt.bytes, privateFile.bytes.length);
          expect(key.reply, everyElement(0));
          final bytes = privateFile.bytes;
          if (corruptSource) bytes[0] ^= 1;
          final owner = published = Published(ArchiveSource(bytes));
          owner.releaseCreate = sourceRelease;
          registerOwner(owner);
          sourceEntered?.complete();
          await sourceRelease?.future;
          return owner;
        },
  );
  Map<String, List<int>> originals() => {
    for (final entry in memory.data!.files.entries)
      entry.key: entry.value.toList(),
  };
  Matcher failure({
    bool cleanup = false,
    bool? written,
    bool? verified,
    bool? publication,
  }) => isA<ExperimentalUserBackupFailure>()
      .having((e) => e.cleanupRequired, 'cleanup', cleanup)
      .having(
        (e) => written == null || e.externalWriteAttempted == written,
        'external write',
        true,
      )
      .having(
        (e) => verified == null || e.externalReadbackVerified == verified,
        'external readback',
        true,
      )
      .having(
        (e) =>
            publication == null || e.privatePublicationUncertain == publication,
        'private publication',
        true,
      );

  test(
    'complete owned backup is usable after original source/root removal',
    () async {
      final before = originals(), job = create();
      expect(await job.start(), isTrue);
      expect(unlocks, 1);
      expect(keyChoosers, 1);
      expect(privateCreates, 1);
      expect(sourceCreates, 1);
      expect(job.phase, ExperimentalUserBackupPhase.complete);
      expect(job.verifiedBackupReceipt, isNotNull);
      expect(
        job.verifiedBackupReceipt!.archiveDigest,
        matches(RegExp(r'^[a-f0-9]{64}$')),
      );
      expect(job.isBusy, isFalse);
      expect(target.file.bytes, privateFile.bytes);
      expect(key.reply, everyElement(0));
      expect(key.file, saved);
      expect(memory.data!.head, head);
      expect(originals(), before);
      expect(published!.source.closed, isTrue);
      await wallet.lock();
      memory.dispose();
      memory.data!.files.clear();
      memory.data!.head = null;
      memory.record = null;
      final kit = ExperimentalRecoveryKitCodec.decode(
            sodium: sodium,
            encoded: key.file,
          ),
          identity = kit.envelopeId,
          secret = kit.takeSecret();
      kit.dispose();
      final restored = Store()..restoring = true;
      Stream<Uint8List> archive() async* {
        final bytes = target.file.bytes;
        for (var offset = 0; offset < bytes.length; offset += 65536)
          yield Uint8List.fromList(
            bytes.sublist(offset, (offset + 65536).clamp(0, bytes.length)),
          );
        restored.complete = true;
      }

      try {
        await restoreExperimentalCatalogArchive(
          sodium: sodium,
          recoveryKey: secret,
          expectedVaultId: vault,
          expectedSnapshotId: snapshot,
          expectedEnvelopeId: identity,
          archive: archive(),
          createIsolated: () async => restored,
          cleanupIncomplete: (_) async => restored.cleaned = true,
          checkActive: () {},
          requireRetainedHistory: true,
        );
        expect(restored.head, head);
        for (final entry in before.entries)
          expect(restored.files[entry.key], entry.value);
      } finally {
        secret.dispose();
      }
    },
  );
  test(
    'cancelled first/second chooser never reads key or starts encryption',
    () async {
      final first = create(chooseTarget: () async => null);
      expect(first.verifiedBackupReceipt, isNull);
      expect(await first.start(), isFalse);
      expect(first.verifiedBackupReceipt, isNull);
      expect(unlocks, 0);
      expect(keyChoosers, 0);
      final second = create(chooseKey: () async => null);
      expect(await second.start(), isFalse);
      expect(unlocks, 0);
      expect(privateCreates, 0);
      expect(target.file.closed, isTrue);
      expect(memory.data!.head, head);
    },
  );
  test(
    'bad key rejects before private destination or external writes',
    () async {
      key.file[25] ^= 1;
      final job = create();
      await expectLater(
        job.start(),
        throwsA(failure(written: false, publication: false)),
      );
      expect(privateCreates, 0);
      expect(target.file.appends, 0);
      expect(key.reply, everyElement(0));
      expect(memory.data!.head, head);
    },
  );
  test(
    'target binding failure performs no key read or private export',
    () async {
      target.failAuthorization = true;
      await expectLater(create().start(), throwsA(failure(written: false)));
      expect(key.reads, 0);
      expect(privateCreates, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  test(
    'failed key close retains cleanup and prevents private export',
    () async {
      key.failClose = true;
      final job = create();
      await expectLater(job.start(), throwsA(failure(cleanup: true)));
      expect(job.isBusy, isTrue);
      expect(privateCreates, 0);
      expect(key.reply, everyElement(0));
      key.failClose = false;
      await job.cancel();
      expect(job.isBusy, isFalse);
      expect(key.reads, 1);
    },
  );
  test(
    'private publication uncertainty never proceeds into external copy',
    () async {
      privateFile.fail = 'publish';
      final job = create();
      await expectLater(
        job.start(),
        throwsA(failure(publication: true, written: false)),
      );
      expect(job.phase, ExperimentalUserBackupPhase.reconciliationRequired);
      expect(job.verifiedBackupReceipt, isNull);
      expect(sourceCreates, 0);
      expect(target.file.appends, 0);
      expect(privateFile.aborted, isFalse);
      expect(privateFile.priorGood, [1, 2, 3]);
      expect(memory.data!.head, head);
    },
  );
  for (final badSource in [false, true]) {
    test(
      'ciphertext corruption retains private source and uncertain external file; source=$badSource',
      () async {
        if (!badSource) target.file.corrupt = 'changed';
        final job = create(corruptSource: badSource);
        await expectLater(
          job.start(),
          throwsA(failure(written: true, verified: false)),
        );
        expect(job.phase, ExperimentalUserBackupPhase.reconciliationRequired);
        expect(job.verifiedBackupReceipt, isNull);
        expect(privateFile.published, isTrue);
        expect(privateFile.priorGood, [1, 2, 3]);
        expect(target.file.previous, [7, 8, 9]);
        expect(memory.data!.head, head);
      },
    );
  }
  test(
    'late published-source acquisition is owned and joined on cancellation',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final job = create(sourceEntered: entered, sourceRelease: release);
      final running = job.start();
      await entered.future;
      await job.cancel();
      expect(await running, isFalse);
      expect(job.privateBackupPrepared, isTrue);
      expect(published!.source.closed, isTrue);
      expect(target.file.appends, 0);
      expect(memory.data!.head, head);
    },
  );
  test('cancelling held key read wipes and joins before returning', () async {
    key.entered = Completer<void>();
    key.allow = Completer<void>();
    final job = create(), running = job.start();
    await key.entered!.future;
    await job.cancel();
    expect(await running, isFalse);
    expect(key.reply, everyElement(0));
    expect(privateCreates, 0);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
  });
  test(
    'cancelling held external write retains partial-copy status without retry',
    () async {
      target.file.entered = Completer<void>();
      target.file.allow = Completer<void>();
      final job = create(), running = job.start();
      final failed = expectLater(
        running,
        throwsA(failure(written: true, verified: false)),
      );
      await target.file.entered!.future;
      await job.cancel();
      await failed;
      expect(target.file.appends, 1);
      expect(job.phase, ExperimentalUserBackupPhase.reconciliationRequired);
      expect(job.verifiedBackupReceipt, isNull);
      expect(memory.data!.head, head);
    },
  );
  test(
    'failed external close retains source until explicit cleanup retry',
    () async {
      target.file.failClose = true;
      final job = create();
      await expectLater(
        job.start(),
        throwsA(failure(cleanup: true, written: true, verified: true)),
      );
      expect(job.isBusy, isTrue);
      expect(published!.source.closes, 0);
      final appends = target.file.appends;
      target.file.failClose = false;
      await job.cancel();
      expect(job.isBusy, isFalse);
      expect(published!.source.closed, isTrue);
      expect(target.file.appends, appends);
      expect(job.phase, ExperimentalUserBackupPhase.reconciliationRequired);
      expect(job.verifiedBackupReceipt, isNull);
    },
  );
  test('observer cancellation at completion preserves already-verified file status', () async {
    final job = create(
      changed: () {
        if (operation?.phase == ExperimentalUserBackupPhase.complete)
          unawaited(operation!.cancel());
      },
    );
    await expectLater(
      job.start(),
      throwsA(failure(written: true, verified: true)),
    );
    await job.cancel();
    expect(job.phase, ExperimentalUserBackupPhase.reconciliationRequired);
    expect(job.verifiedBackupReceipt, isNull);
    expect(target.file.bytes, privateFile.bytes);
  });
  test('observer failure cannot prevent backup or cleanup', () async {
    expect(
      await create(changed: () => throw StateError('Generated observer'))
          .start(),
      isTrue,
    );
    expect(key.reply, everyElement(0));
    expect(target.file.closed, isTrue);
    expect(published!.source.closed, isTrue);
  });
  test(
    'late second chooser is joined and closed without reading key',
    () async {
      final entered = Completer<void>(),
          selected = Completer<ExperimentalKitSource?>();
      final job = create(
        chooseKey: () {
          entered.complete();
          return selected.future;
        },
        cancelKey: () async {
          if (!selected.isCompleted) selected.complete(key);
        },
      );
      final pending = job.start();
      await entered.future;
      await job.cancel();
      expect(await pending, isFalse);
      expect(key.reads, 0);
      expect(key.closed, isTrue);
      expect(target.file.closed, isTrue);
      expect(unlocks, 0);
    },
  );
  test(
    'cancellation during foreground wait never unlocks or reads key',
    () async {
      final entered = Completer<void>(), foreground = Completer<void>();
      final job = create(
            foreground: () {
              entered.complete();
              return foreground.future;
            },
          ),
          pending = job.start();
      await entered.future;
      await job.cancel();
      expect(await pending, isFalse);
      expect(key.reads, 0);
      expect(unlocks, 0);
      expect(target.file.closed, isTrue);
      foreground.complete();
    },
  );
  test('failed published-source close retains cleanup after verified external copy', () async {
    final job = create(
      changed: () {
        if (operation?.phase == ExperimentalUserBackupPhase.copying)
          published!.source.failClose = true;
      },
    );
    await expectLater(
      job.start(),
      throwsA(failure(cleanup: true, written: true, verified: true)),
    );
    expect(job.isBusy, isTrue);
    expect(target.file.closed, isTrue);
    final count = target.file.appends;
    published!.source.failClose = false;
    await job.cancel();
    expect(job.isBusy, isFalse);
    expect(published!.source.closed, isTrue);
    expect(target.file.appends, count);
  });
  test(
    'each picker return waits for foreground before the next picker or unlock',
    () async {
      final first = Completer<void>(), second = Completer<void>();
      final firstEntered = Completer<void>(), secondEntered = Completer<void>();
      var calls = 0;
      final job = create(
        foreground: () {
          calls++;
          if (calls == 1) {
            firstEntered.complete();
            return first.future;
          }
          secondEntered.complete();
          return second.future;
        },
      );
      final pending = job.start();
      await firstEntered.future;
      expect(keyChoosers, 0);
      expect(key.reads, 0);
      expect(unlocks, 0);
      first.complete();
      await secondEntered.future;
      expect(keyChoosers, 1);
      expect(key.reads, 0);
      expect(unlocks, 0);
      second.complete();
      expect(await pending, isTrue);
      expect(calls, 2);
    },
  );
  test('untracked legacy ancestry never becomes a complete backup or resets originals', () async {
    await wallet.lock();
    final root = sodium.secureCopy(memory.root!),
        keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: vault,
        );
    try {
      final old = keys.openHead(head),
          opened = keys.openCatalog(
            old,
            memory.data!.files[hex(old.catalogId)]!,
          );
      final legacyId = sodium.randombytes.buf(16),
          upgradedId = sodium.randombytes.buf(16);
      final legacy = keys.seal(
        snapshotId: sodium.randombytes.buf(16),
        catalogId: legacyId,
        documents: keys.documents(opened),
      );
      final upgraded = keys.seal(
        snapshotId: sodium.randombytes.buf(16),
        catalogId: upgradedId,
        documents: keys.documents(opened),
        recovery: keys.recovery(opened),
        previousHead: legacy.head,
      );
      memory.data!.files[hex(legacyId)] = legacy.catalog;
      memory.data!.files[hex(upgradedId)] = upgraded.catalog;
      memory.data!.head = upgraded.head;
      head = Uint8List.fromList(upgraded.head);
    } finally {
      keys.close();
      root.dispose();
    }
    await wallet.unlock();
    final before = originals();
    await expectLater(
      create().start(),
      throwsA(failure(publication: false, written: false)),
    );
    expect(memory.data!.head, head);
    expect(originals(), before);
    expect(privateFile.publications, 0);
    expect(sourceCreates, 0);
    expect(target.file.appends, 0);
    expect(privateFile.priorGood, [1, 2, 3]);
  });
  test('key-only empty wallet creates a verified complete backup', () async {
    await wallet.dispose();
    memory.dispose();
    saved.fillRange(0, saved.length, 0);
    key.file.fillRange(0, key.file.length, 0);
    await prepare(empty: true);
    final job = create();
    expect(await job.start().timeout(const Duration(seconds: 5)), isTrue);
    expect(target.file.bytes, privateFile.bytes);
    expect(sourceCreates, 1);
  });
}
