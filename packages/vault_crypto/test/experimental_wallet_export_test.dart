import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_archive_acquisition.dart';
import 'package:vault_crypto/experimental_archive_export.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_archive_export_test.dart' show Destination;
import 'experimental_retained_backup_test.dart' show Store, id;
import 'support/enrollment_memory_port.dart';

final class OwnedDestination implements ExperimentalArchiveDestination {
  final file = Destination();
  Completer<void>? allowCreation, interrupted;
  int cancellations = 0;
  @override
  Future<void> append(Uint8List bytes) => file.append(bytes);
  @override
  Future<void> finishWrites() => file.finishWrites();
  @override
  Stream<Uint8List> openRead() => file.openRead();
  @override
  Future<void> publish() => file.publish();
  @override
  Future<void> abort() => file.abort();
  @override
  Future<void> release() => file.release();
  @override
  Future<void> interrupt() async {
    cancellations++;
    if (interrupted?.isCompleted == false) interrupted!.complete();
    if (allowCreation?.isCompleted == false) allowCreation!.complete();
    if (file.allowPublication?.isCompleted == false) {
      file.allowPublication!.complete();
    }
    await file.interrupt();
  }
}

void main() {
  late SodiumSumo sodium;
  late MemoryPort port;
  late SecureKey recovery;
  late Uint8List envelope;
  late OwnedDestination destination;
  ExperimentalEnrolledWalletSession? session;
  ExperimentalWalletController? controller;
  var creations = 0;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    recovery = sodium.secureRandom(32);
    final root = sodium.secureCopy(port.root!);
    try {
      envelope = ExperimentalRecoveryEnvelope.wrap(
        sodium: sodium,
        recoveryKey: recovery,
        rootKey: root,
        vaultId: ExperimentalDeviceEnrollment.inspect(port.record!).vaultId,
        envelopeId: id(101),
      );
    } finally {
      root.dispose();
    }
    destination = OwnedDestination();
    creations = 0;
    session = null;
    controller = null;
  });
  tearDown(() async {
    destination.file.fail = null;
    await controller?.dispose();
    await session?.close();
    recovery.dispose();
    port.dispose();
  });
  Future<ExperimentalArchiveDestination> create({
    required bool Function() isCurrent,
    required void Function(ExperimentalArchiveDestination) registerOwner,
  }) async {
    creations++;
    registerOwner(destination);
    expect(isCurrent(), isTrue);
    if (destination.allowCreation != null) {
      await destination.allowCreation!.future;
    }
    return destination;
  }

  Future<ExperimentalEnrolledWalletSession> open() async =>
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
  Future<ExperimentalExportReceipt> export(
    Uint8List head, {
    ExperimentalArchiveDestinationFactory? factory,
    void Function(ExperimentalExportPhase)? changed,
  }) => session!.exportRetainedArchive(
    reviewedHead: head,
    recoveryKey: recovery,
    envelopeId: id(101),
    recoveryEnvelope: envelope,
    createDestination: factory ?? create,
    onChanged: changed,
  );

  test(
    'session export restores retained data after source keys are gone',
    () async {
      final wallet = await open();
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([11, 12, 13])),
        sourceDisplayName: 'Fictional.txt',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final listing = await wallet.documents(), originalHead = listing.head;
      final receipt = await export(listing.head);
      expect(receipt.bytes, destination.file.bytes.length);
      expect(destination.file.publications, 1);
      expect(wallet.isBusy, isFalse);
      expect((await wallet.documents()).head, originalHead);
      final vault = ExperimentalDeviceEnrollment.inspect(port.record!).vaultId;
      final root = sodium.secureCopy(port.root!);
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: vault,
      );
      final snapshot = keys.openHead(originalHead).snapshotId;
      keys.close();
      root.dispose();
      await wallet.close();
      port.dispose();
      port.data!.files.clear();
      port.data!.head = null;
      final restored = Store()..restoring = true;
      Stream<Uint8List> input() async* {
        yield destination.file.bytes;
        restored.complete = true;
      }

      await restoreExperimentalCatalogArchive(
        sodium: sodium,
        recoveryKey: recovery,
        expectedVaultId: vault,
        expectedSnapshotId: snapshot,
        expectedEnvelopeId: id(101),
        archive: input(),
        createIsolated: () async => restored,
        cleanupIncomplete: (_) async => restored.cleaned = true,
        checkActive: () {},
        requireRetainedHistory: true,
      );
      expect(restored.head, originalHead);
      expect(restored.files.length, greaterThan(1));
    },
  );

  test(
    'stale review rejects before allocating an archive destination',
    () async {
      final wallet = await open();
      final old = (await wallet.documents()).head;
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([3])),
        sourceDisplayName: 'Fictional.txt',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      await expectLater(export(old), throwsStateError);
      expect(creations, 0);
      expect(wallet.isClosed, isFalse);
      expect((await wallet.documents()).documents, hasLength(1));
    },
  );

  test(
    'kit handle and review buffers are frozen before awaiting creation',
    () async {
      final wallet = await open();
      final head = (await wallet.documents()).head;
      final original = Uint8List.fromList(head);
      final pending = export(head);
      // The session owns a distinct secure copy and exact context immediately.
      recovery.dispose();
      head.fillRange(0, head.length, 0);
      envelope.fillRange(0, envelope.length, 0);
      final receipt = await pending;
      expect(receipt.bytes, greaterThan(0));
      expect((await wallet.documents()).head, original);
    },
  );

  test('lock joins a pending creation through its registered owner', () async {
    final wallet = await open();
    final head = (await wallet.documents()).head;
    final registered = Completer<void>();
    destination.allowCreation = Completer<void>();
    final pending = export(
      head,
      factory: ({required isCurrent, required registerOwner}) async {
        registerOwner(destination);
        registered.complete();
        await destination.allowCreation!.future;
        return destination;
      },
    );
    final rejected = expectLater(
      pending,
      throwsA(isA<ExperimentalExportFailure>()),
    );
    await registered.future;
    final close = wallet.close();
    expect(wallet.isClosed, isTrue);
    await close;
    await rejected;
    expect(destination.cancellations, 1);
    expect(destination.file.aborted, isTrue);
    expect(destination.file.released, isTrue);
    expect(destination.file.publications, 0);
  });

  test('failed acquisition keeps registered owner for exact cleanup', () async {
    final wallet = await open();
    final original = Uint8List.fromList(port.data!.head!);
    await expectLater(
      export(
        (await wallet.documents()).head,
        factory: ({required isCurrent, required registerOwner}) async {
          registerOwner(destination);
          throw StateError('Generated create reply failure');
        },
      ),
      throwsA(isA<ExperimentalExportFailure>()),
    );
    expect(destination.file.aborted, isTrue);
    expect(destination.file.released, isTrue);
    expect(wallet.isClosed, isTrue);
    expect(port.data!.head, original);
  });

  test(
    'corrupt readback cannot publish or alter the original wallet',
    () async {
      final wallet = await open();
      final original = Uint8List.fromList(port.data!.head!);
      destination.file.corrupt = 'change';
      await expectLater(
        export((await wallet.documents()).head),
        throwsA(isA<ExperimentalExportFailure>()),
      );
      expect(destination.file.publications, 0);
      expect(destination.file.aborted, isTrue);
      expect(port.data!.head, original);
      expect(wallet.isClosed, isTrue);
      expect(destination.cancellations, 1);
    },
  );

  test(
    'failed destination close holds source ownership until explicit retry',
    () async {
      final wallet = await open();
      destination.file.fail = 'release';
      await expectLater(
        export((await wallet.documents()).head),
        throwsA(isA<ExperimentalExportFailure>()),
      );
      expect(wallet.isBusy, isTrue);
      expect(wallet.isClosed, isTrue);
      final portCloses = port.closes;
      await expectLater(wallet.close(), throwsA(anything));
      expect(
        port.closes,
        portCloses,
        reason: 'Do not release source under failed destination',
      );
      expect(destination.file.publications, 1);
      expect(destination.file.aborted, isFalse);
      destination.file.fail = null;
      await wallet.close();
      expect(destination.file.released, isTrue);
      expect(port.closes, greaterThan(portCloses));
      expect(destination.file.publications, 1);
    },
  );

  test(
    'lock after publication attempt retains outcome without retry or abort',
    () async {
      final wallet = await open();
      destination.file.publicationStarted = Completer<void>();
      destination.file.allowPublication = Completer<void>();
      final pending = export((await wallet.documents()).head);
      final rejected = expectLater(
        pending,
        throwsA(
          isA<ExperimentalExportFailure>().having(
            (f) => f.publicationAttempted,
            'uncertain publication',
            isTrue,
          ),
        ),
      );
      await destination.file.publicationStarted!.future;
      await wallet.close();
      await rejected;
      expect(destination.file.publications, 1);
      expect(destination.file.aborted, isFalse);
      expect(destination.file.released, isTrue);
    },
  );

  test(
    'controller rejects an old action before using the kit or destination',
    () async {
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      final action = ui.beginAction(), head = ui.reviewedListing!.head;
      await ui.lock();
      await ui.unlock();
      expect(
        () => ui.exportRetainedArchive(
          requireRegisteredEnvelope:
              false, // Standalone synthetic transport cases.
          reviewedHead: head,
          action: action,
          recoveryKey: recovery,
          envelopeId: id(101),
          recoveryEnvelope: envelope,
          createDestination: create,
        ),
        throwsStateError,
      );
      expect(creations, 0);
      expect(ui.phase, ExperimentalWalletPhase.ready);
    },
  );

  test(
    'controller export blocks edits then refreshes the same wallet',
    () async {
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      final action = ui.beginAction(), head = ui.reviewedListing!.head;
      final pending = ui.exportRetainedArchive(
        requireRegisteredEnvelope:
            false, // Standalone synthetic transport cases.
        reviewedHead: head,
        action: action,
        recoveryKey: recovery,
        envelopeId: id(101),
        recoveryEnvelope: envelope,
        createDestination: create,
      );
      expect(ui.phase, ExperimentalWalletPhase.working);
      expect(() => ui.beginAction(), throwsStateError);
      await pending;
      expect(ui.phase, ExperimentalWalletPhase.ready);
      expect(ui.reviewedListing!.head, head);
    },
  );

  test(
    'reentrant cancellation from a phase observer interrupts once',
    () async {
      final wallet = await open();
      Future<void>? closing;
      await expectLater(
        export(
          (await wallet.documents()).head,
          changed: (phase) {
            if (phase == ExperimentalExportPhase.verifying)
              closing = wallet.close();
          },
        ),
        throwsA(isA<ExperimentalExportFailure>()),
      );
      await closing;
      expect(destination.cancellations, 1);
      expect(destination.file.publications, 0);
    },
  );

  test('lock at completed receipt preserves publication outcome for reconciliation', () async {
    final wallet = await open();
    Future<void>? closing;
    await expectLater(
      export(
        (await wallet.documents()).head,
        changed: (phase) {
          if (phase == ExperimentalExportPhase.complete)
            closing = wallet.close();
        },
      ),
      throwsA(
        isA<ExperimentalExportFailure>().having(
          (f) => f.publicationAttempted,
          'publication attempted',
          isTrue,
        ),
      ),
    );
    await closing;
    expect(destination.file.publications, 1);
    expect(destination.file.aborted, isFalse);
  });

  test(
    'controller lock at receipt does not erase publication reconciliation',
    () async {
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      Future<void>? closing;
      final pending = ui.exportRetainedArchive(
        requireRegisteredEnvelope:
            false, // Standalone synthetic transport cases.
        reviewedHead: ui.reviewedListing!.head,
        action: ui.beginAction(),
        recoveryKey: recovery,
        envelopeId: id(101),
        recoveryEnvelope: envelope,
        createDestination: create,
        onChanged: (phase) {
          if (phase == ExperimentalExportPhase.complete) closing = ui.lock();
        },
      );
      await expectLater(
        pending,
        throwsA(
          isA<ExperimentalExportFailure>().having(
            (f) => f.publicationAttempted,
            'publication attempted',
            isTrue,
          ),
        ),
      );
      await closing;
      expect(ui.phase, ExperimentalWalletPhase.locked);
      expect(ui.reviewedListing, isNull);
      expect(destination.file.publications, 1);
    },
  );

  test(
    'lock during post-export UI refresh retains completed publication',
    () async {
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      Future<void>? closing;
      ui.onChanged = () {
        if (ui.phase == ExperimentalWalletPhase.ready) closing = ui.lock();
      };
      await expectLater(
        ui.exportRetainedArchive(
          requireRegisteredEnvelope:
              false, // Standalone synthetic transport cases.
          reviewedHead: ui.reviewedListing!.head,
          action: ui.beginAction(),
          recoveryKey: recovery,
          envelopeId: id(101),
          recoveryEnvelope: envelope,
          createDestination: create,
        ),
        throwsA(
          isA<ExperimentalExportFailure>().having(
            (f) => f.publicationAttempted,
            'publication attempted',
            isTrue,
          ),
        ),
      );
      await closing;
      expect(ui.phase, ExperimentalWalletPhase.locked);
      expect(ui.documents, isEmpty);
      expect(destination.file.publications, 1);
      expect(destination.file.aborted, isFalse);
    },
  );

  test('controller default refuses an unregistered kit before destination allocation', () async {
    final ui = controller = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    await ui.unlock();
    final original = ui.reviewedListing!.head;
    await expectLater(
      ui.exportRetainedArchive(
        reviewedHead: original,
        action: ui.beginAction(),
        recoveryKey: recovery,
        envelopeId: id(101),
        recoveryEnvelope: envelope,
        createDestination: create,
      ),
      throwsStateError,
    );
    expect(creations, 0);
    expect(port.data!.head, original);
    await ui.lock();
  });
}
