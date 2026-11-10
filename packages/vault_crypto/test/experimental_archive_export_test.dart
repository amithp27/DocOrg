import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_archive_export.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_retained_backup.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'experimental_retained_backup_test.dart' show Store, id, hex;

final class Destination implements ExperimentalArchiveDestination {
  final chunks = <Uint8List>[];
  final priorGood = Uint8List.fromList([1, 2, 3]);
  String? fail, corrupt;
  bool sealed = false, published = false, aborted = false, released = false;
  int interrupts = 0, publications = 0;
  Completer<void>? appended, publicationStarted, allowPublication;
  Stream<Uint8List> Function()? readback;
  Uint8List get bytes => Uint8List.fromList(chunks.expand((b) => b).toList());
  void check(String stage) {
    if (fail == stage) throw StateError('Generated $stage failure');
  }

  @override
  Future<void> append(Uint8List part) async {
    check('append');
    expect(sealed, isFalse);
    chunks.add(Uint8List.fromList(part));
    if (appended?.isCompleted == false) appended!.complete();
  }

  @override
  Future<void> finishWrites() async {
    check('seal');
    sealed = true;
  }

  @override
  Stream<Uint8List> openRead() async* {
    expect(sealed, isTrue);
    if (readback != null) {
      yield* readback!();
      return;
    }
    var data = bytes;
    if (corrupt == 'change') data[0] ^= 1;
    if (corrupt == 'truncate')
      data = Uint8List.fromList(data.sublist(0, data.length - 1));
    if (corrupt == 'trailing') data = Uint8List.fromList([...data, 0]);
    for (var i = 0; i < data.length; i += 32768) {
      yield Uint8List.fromList(
        data.sublist(i, (i + 32768).clamp(0, data.length)),
      );
    }
  }

  @override
  Future<void> publish() async {
    publications++;
    publicationStarted?.complete();
    if (allowPublication != null) await allowPublication!.future;
    published = true;
    check('publish');
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    check('interrupt');
  }

  @override
  Future<void> abort() async {
    expect(publications, 0, reason: 'Never erase an uncertain publication');
    check('abort');
    aborted = true;
  }

  @override
  Future<void> release() async {
    check('release');
    released = true;
  }
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root, recovery;
  late Store source;
  late Destination destination;
  late Uint8List envelope;
  var sourceReleased = false, sourceCancels = 0;
  void Function()? revoke;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    root = sodium.secureRandom(32);
    recovery = sodium.secureRandom(32);
    source = Store();
    destination = Destination();
    sourceReleased = false;
    sourceCancels = 0;
    revoke = null;
    final keys = ExperimentalWalletCatalogSession.open(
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
    source.files[hex(id(3))] = initial.catalog;
    source.head = initial.head;
    await importExperimentalDocument(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: source,
      plaintext: Stream.value(Uint8List(60000)..fillRange(0, 60000, 7)),
      sourceDisplayName: 'Fictional original',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
      registerKeyRevocation: (_) {},
    );
    envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: root,
      vaultId: id(1),
      envelopeId: id(10),
    );
  });
  tearDown(() {
    root.dispose();
    recovery.dispose();
  });
  Stream<Uint8List> archive() => writeExperimentalRetainedArchive(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: source,
    reviewedHead: source.head!,
    recoveryKey: recovery,
    envelopeId: id(10),
    recoveryEnvelope: envelope,
    registerKeyRevocation: (callback) => revoke = callback,
  );
  ExperimentalArchiveExport job({
    Stream<Uint8List> Function()? input,
    void Function()? changed,
    Future<void> Function()? cancel,
  }) => ExperimentalArchiveExport(
    sodium: sodium,
    destination: destination,
    openArchive: input ?? archive,
    cancelSource:
        cancel ??
        () async {
          sourceCancels++;
          revoke?.call();
        },
    releaseSource: () async {
      expect(destination.released, isTrue);
      sourceReleased = true;
    },
    onChanged: changed,
  );
  Matcher failure({bool attempted = false, bool cleanup = false}) =>
      isA<ExperimentalExportFailure>()
          .having(
            (e) => e.publicationAttempted,
            'publicationAttempted',
            attempted,
          )
          .having((e) => e.cleanupRequired, 'cleanupRequired', cleanup);

  test('retained archive seals and reads back before receipt; exported bytes restore', () async {
    final export = job();
    final receipt = await export.start();
    expect(export.phase, ExperimentalExportPhase.complete);
    expect(destination.published, isTrue);
    expect(destination.aborted, isFalse);
    expect(sourceReleased, isTrue);
    expect(sourceCancels, 0);
    expect(receipt.bytes, destination.bytes.length);
    expect(
      receipt.digest,
      sodium.crypto.genericHash.call(message: destination.bytes, outLen: 32),
    );
    receipt.digest[0] ^= 1;
    expect(
      receipt.digest,
      sodium.crypto.genericHash.call(message: destination.bytes, outLen: 32),
    );
    final restored = Store()..restoring = true;
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    final snapshot = keys.openHead(source.head!).snapshotId;
    keys.close();
    Stream<Uint8List> input() async* {
      yield* Stream.fromIterable(destination.chunks);
      restored.complete = true;
    }

    await restoreExperimentalCatalogArchive(
      sodium: sodium,
      recoveryKey: recovery,
      expectedVaultId: id(1),
      expectedSnapshotId: snapshot,
      expectedEnvelopeId: id(10),
      archive: input(),
      createIsolated: () async => restored,
      requireRetainedHistory: true,
      cleanupIncomplete: (_) async {
        restored.files.clear();
      },
      checkActive: () {},
    );
    final listing = await readExperimentalWalletDocuments(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
      store: restored,
      registerKeyRevocation: (_) {},
    );
    expect(listing.documents.single.name, 'Fictional original');
    expect(destination.priorGood, [1, 2, 3]);
  });

  test('changed, truncated or extended readback never publishes or replaces prior backup', () async {
    for (final corruption in ['change', 'truncate', 'trailing']) {
      destination = Destination()..corrupt = corruption;
      sourceReleased = false;
      final export = job();
      await expectLater(export.start(), throwsA(failure()));
      expect(export.phase, ExperimentalExportPhase.failed);
      expect(destination.publications, 0);
      expect(destination.aborted, isTrue);
      expect(sourceReleased, isTrue);
      expect(destination.priorGood, [1, 2, 3]);
    }
  });

  test('source error after terminal bytes and seal/write errors cannot become complete', () async {
    Stream<Uint8List> lateError() async* {
      yield* archive();
      throw StateError('No successful EOF');
    }

    for (final stage in ['lateSource', 'append', 'seal']) {
      destination = Destination()..fail = stage;
      sourceReleased = false;
      final export = job(input: stage == 'lateSource' ? lateError : null);
      await expectLater(export.start(), throwsA(failure()));
      expect(destination.publications, 0);
      expect(destination.aborted, isTrue);
      expect(sourceReleased, isTrue);
    }
  });

  test(
    'lost publication acknowledgement preserves destination for reconciliation',
    () async {
      destination.fail = 'publish';
      final export = job();
      await expectLater(export.start(), throwsA(failure(attempted: true)));
      expect(export.phase, ExperimentalExportPhase.reconciliationRequired);
      expect(destination.published, isTrue);
      expect(destination.aborted, isFalse);
      expect(sourceReleased, isTrue);
      expect(() => export.start(), throwsStateError);
      expect(destination.publications, 1);
    },
  );

  test('cancellation joins a stalled upstream reader and its cleanup before releasing source pins', () async {
    final cancelEntered = Completer<void>(), allowCancel = Completer<void>();
    final input = StreamController<Uint8List>(
      onCancel: () async {
        cancelEntered.complete();
        await allowCancel.future;
      },
    );
    destination.appended = Completer<void>();
    final export = job(
      input: () => input.stream,
      cancel: () async {
        sourceCancels++;
      },
    );
    final result = export.start();
    final failed = expectLater(result, throwsA(failure()));
    input.add(Uint8List.fromList([7, 8, 9]));
    await destination.appended!.future;
    var done = false;
    final cancelled = export.cancel().then((_) => done = true);
    await cancelEntered.future;
    expect(done, isFalse);
    expect(sourceReleased, isFalse);
    expect(destination.released, isFalse);
    allowCancel.complete();
    await cancelled;
    await failed;
    await input.close();
    expect(export.phase, ExperimentalExportPhase.cancelled);
    expect(sourceReleased, isTrue);
    expect(destination.publications, 0);
  });

  test('cancel during publication joins late acknowledgement without abort or success', () async {
    destination.publicationStarted = Completer<void>();
    destination.allowPublication = Completer<void>();
    final export = job();
    final result = export.start();
    final failed = expectLater(result, throwsA(failure(attempted: true)));
    await destination.publicationStarted!.future;
    var done = false;
    final cancelled = export.cancel().then((_) => done = true);
    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);
    expect(sourceReleased, isFalse);
    destination.allowPublication!.complete();
    await failed;
    await cancelled;
    expect(export.phase, ExperimentalExportPhase.reconciliationRequired);
    expect(destination.published, isTrue);
    expect(destination.aborted, isFalse);
    expect(destination.publications, 1);
  });

  test('failed abort or release retains source pins and exact owner until cleanup retry', () async {
    for (final stage in ['abort', 'release']) {
      destination = Destination()..fail = stage;
      sourceReleased = false;
      final export = job(
        input: () => Stream.error(StateError('Generated source error')),
      );
      await expectLater(export.start(), throwsA(failure(cleanup: true)));
      expect(export.phase, ExperimentalExportPhase.cleanupRequired);
      expect(sourceReleased, isFalse);
      destination.fail = null;
      await export.retryCleanup();
      expect(sourceReleased, isTrue);
      expect(destination.aborted, isTrue);
      expect(export.phase, ExperimentalExportPhase.failed);
    }
  });

  test(
    'failed interruption retains pins until interruption retry succeeds',
    () async {
      destination.fail = 'interrupt';
      final export = job(
        input: () => Stream.error(StateError('Generated source error')),
      );
      await expectLater(export.start(), throwsA(failure(cleanup: true)));
      expect(sourceReleased, isFalse);
      expect(destination.released, isFalse);
      expect(destination.aborted, isFalse);
      destination.fail = null;
      await export.retryCleanup();
      expect(sourceReleased, isTrue);
      expect(destination.aborted, isTrue);
    },
  );

  test(
    'observer cancellation before producer creation cannot start writing',
    () async {
      late ExperimentalArchiveExport export;
      var opened = false;
      Future<void>? cancelled;
      export = job(
        input: () {
          opened = true;
          return archive();
        },
        changed: () {
          if (export.phase == ExperimentalExportPhase.writing)
            cancelled = export.cancel();
        },
      );
      await expectLater(export.start(), throwsA(failure()));
      await cancelled;
      expect(opened, isFalse);
      expect(destination.chunks, isEmpty);
      expect(destination.aborted, isTrue);
      expect(export.phase, ExperimentalExportPhase.cancelled);
    },
  );

  test('release failure after publication is retryable without republishing or abort', () async {
    destination.fail = 'release';
    final export = job();
    await expectLater(
      export.start(),
      throwsA(failure(attempted: true, cleanup: true)),
    );
    expect(destination.published, isTrue);
    expect(sourceReleased, isFalse);
    expect(destination.aborted, isFalse);
    destination.fail = null;
    await export.retryCleanup();
    expect(sourceReleased, isTrue);
    expect(destination.publications, 1);
    expect(export.phase, ExperimentalExportPhase.reconciliationRequired);
  });

  test(
    'cancellation during release with failed interrupt retains source pins',
    () async {
      late ExperimentalArchiveExport export;
      Future<void>? cancel;
      export = job(
        changed: () {
          if (export.phase == ExperimentalExportPhase.releasing &&
              cancel == null) {
            destination.fail = 'interrupt';
            cancel = export.cancel();
            unawaited(cancel!.catchError((Object _) {}));
          }
        },
      );
      await expectLater(
        export.start(),
        throwsA(failure(attempted: true, cleanup: true)),
      );
      await expectLater(
        cancel!,
        throwsA(failure(attempted: true, cleanup: true)),
      );
      expect(sourceReleased, isFalse);
      expect(destination.released, isFalse);
      destination.fail = null;
      await export.retryCleanup();
      expect(sourceReleased, isTrue);
      expect(destination.publications, 1);
    },
  );

  test('repeated cancellation before start joins one cleanup owner', () async {
    final allowed = Completer<void>();
    var opened = false, cancels = 0;
    final export = job(
      input: () {
        opened = true;
        return archive();
      },
      cancel: () async {
        cancels++;
        await allowed.future;
      },
    );
    final first = export.cancel(), second = export.cancel();
    expect(identical(first, second), isTrue);
    expect(sourceReleased, isFalse);
    expect(opened, isFalse);
    expect(cancels, 1);
    allowed.complete();
    await first;
    await second;
    expect(destination.aborted, isTrue);
    expect(sourceReleased, isTrue);
    expect(export.phase, ExperimentalExportPhase.cancelled);
    expect(() => export.start(), throwsStateError);
  });

  test('empty or oversized input chunks fail without publication', () async {
    for (final bytes in [Uint8List(0), Uint8List(65537)]) {
      destination = Destination();
      sourceReleased = false;
      final export = job(input: () => Stream.value(bytes));
      await expectLater(export.start(), throwsA(failure()));
      expect(destination.publications, 0);
      expect(destination.aborted, isTrue);
      expect(sourceReleased, isTrue);
    }
  });
}
