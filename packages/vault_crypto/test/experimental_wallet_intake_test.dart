import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_media.dart';
import 'package:vault_core/experimental_original_file_hint.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'support/enrollment_memory_port.dart';

final class Source implements ExperimentalIntakeMediaSource {
  @override
  ExperimentalDocumentMedia? declaredMedia;
  @override
  String displayName = 'Generated selected image';
  @override
  int? sizeHint = 11;
  Uint8List bytes = Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    7,
    8,
    9,
  ]);
  int reads = 0, closes = 0;
  bool closed = false, failClose = false;
  Completer<void>? readStarted, readMayEnd;
  @override
  Stream<Uint8List> read() async* {
    if (closed || reads != 0) throw StateError('Source not reusable');
    reads++;
    readStarted?.complete();
    yield Uint8List.fromList(bytes);
    if (readMayEnd != null) await readMayEnd!.future;
    if (closed) throw StateError('Late source revoked');
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Controlled cleanup failure');
    closed = true;
    if (readMayEnd?.isCompleted == false) readMayEnd!.complete();
  }
}

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late ExperimentalWalletIntake intake;
  late Source source;
  late Future<ExperimentalIntakeSource?> Function(ExperimentalIntakeRoute) pick;
  late ExperimentalIntakeReview review;
  late ExperimentalReplacementReview confirm;
  late Future<void> Function() foreground;
  var cancelCalls = 0;
  ExperimentalDocumentIntakeMetadata metadata() =>
      ExperimentalDocumentIntakeMetadata(
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        friendlyName: 'Generated reviewed file',
      );
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
    source = Source();
    cancelCalls = 0;
    pick = (_) async => source;
    foreground = () async {};
    review = (_, __, ___, ____) async => metadata();
    confirm = (_, __, ___, ____) async => true;
    intake = ExperimentalWalletIntake(
      wallet: wallet,
      pick: (route) => pick(route),
      review: (name, action, head, people) =>
          review(name, action, head, people),
      confirmReplacement: (document, name, action, head) =>
          confirm(document, name, action, head),
      waitForForeground: () => foreground(),
      cancelSelection: () async {
        cancelCalls++;
      },
    );
  });
  tearDown(() async {
    source.failClose = false;
    await intake.dispose();
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> seed() => wallet.importDocument(
    plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
    sourceDisplayName: 'Generated original',
    kind: ExperimentalDocumentKind.insurance,
    personIds: {'self'},
    knownPeople: {'self'},
  );
  Future<ExperimentalIntakeOutcome> replace() => intake.replaceAsset(
    ExperimentalIntakeRoute.select,
    documentId: wallet.documents.single.documentId,
    payloadId: wallet.documents.single.payloadIds.single,
    reviewedHead: wallet.reviewedListing!.head,
    action: wallet.beginAction(),
  );
  test('replacement renews authentication and confirms without editing stable metadata', () async {
    await seed();
    final before = wallet.documents.single;
    review = (_, __, ___, ____) async =>
        throw StateError('Replacement must not edit metadata');
    confirm = (document, name, action, head) async {
      expect(document, before.name);
      expect(name, source.displayName);
      expect(source.reads, 0);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      wallet.requireAction(action);
      return true;
    };
    expect(await replace(), ExperimentalIntakeOutcome.saved);
    final after = wallet.documents.single;
    expect(after.documentId, before.documentId);
    expect(after.payloadIds.single, isNot(before.payloadIds.single));
    expect(after.name, before.name);
    expect(after.kind, before.kind);
    expect(after.createdAtUtc, before.createdAtUtc);
    expect(source.closed, isTrue);
  });
  test(
    'matching source hint persists encrypted facts and useful original suffix',
    () async {
      source.displayName = 'परिवार photo.png';
      source.declaredMedia = ExperimentalDocumentMedia.png;
      expect(
        await intake.start(ExperimentalIntakeRoute.select),
        ExperimentalIntakeOutcome.saved,
      );
      await wallet.lock();
      await wallet.unlock();
      final doc = wallet.documents.single;
      final facts = doc.metadataFor(doc.payloadIds.single)!;
      expect(doc.name, 'Generated reviewed file');
      expect(facts.sourceName, source.displayName);
      expect(facts.declaredMediaType, 'image/png');
      expect(
        ExperimentalOriginalFileHint.fromMetadata(facts).displayName,
        'परिवार photo.png',
      );
      expect(source.reads, 1);
      expect(source.closed, isTrue);
    },
  );
  test('conflicting declared type refuses import before publication', () async {
    final before = wallet.reviewedListing!.head;
    source.declaredMedia = ExperimentalDocumentMedia.pdf;
    await expectLater(
      intake.start(ExperimentalIntakeRoute.select),
      throwsA(isA<ExperimentalDocumentMediaRejected>()),
    );
    await wallet.unlock();
    expect(wallet.reviewedListing!.head, before);
    expect(wallet.documents, isEmpty);
    expect(source.closed, isTrue);
    expect(intake.isBusy, isFalse);
  });
  test(
    'hint is frozen before review rather than reread after user interaction',
    () async {
      source.declaredMedia = ExperimentalDocumentMedia.png;
      review = (_, __, ___, ____) async {
        source.declaredMedia = ExperimentalDocumentMedia.pdf;
        return metadata();
      };
      expect(
        await intake.start(ExperimentalIntakeRoute.capture),
        ExperimentalIntakeOutcome.saved,
      );
      final doc = wallet.documents.single;
      expect(
        doc.metadataFor(doc.payloadIds.single)!.declaredMediaType,
        'image/png',
      );
    },
  );
  test('replacement type conflict preserves original identity bytes and source facts', () async {
    await seed();
    final before = wallet.documents.single, head = wallet.reviewedListing!.head;
    source.declaredMedia = ExperimentalDocumentMedia.jpeg;
    await expectLater(
      replace(),
      throwsA(isA<ExperimentalDocumentMediaRejected>()),
    );
    await wallet.unlock();
    final after = wallet.documents.single;
    expect(wallet.reviewedListing!.head, head);
    expect(after.documentId, before.documentId);
    expect(after.payloadIds.single, before.payloadIds.single);
    expect(after.metadataFor(after.payloadIds.single), isNull);
    expect(source.closed, isTrue);
  });
  test('declining replacement closes selected input without reading or changing the head', () async {
    await seed();
    final head = wallet.reviewedListing!.head;
    confirm = (_, __, ___, ____) async => false;
    expect(await replace(), ExperimentalIntakeOutcome.cancelled);
    expect(source.reads, 0);
    expect(source.closed, isTrue);
    expect(wallet.reviewedListing!.head, head);
  });
  test('head changed during external selection refuses replacement before input or confirmation', () async {
    await seed();
    var confirmations = 0;
    confirm = (_, __, ___, ____) async {
      confirmations++;
      return true;
    };
    pick = (_) async {
      await wallet.unlock();
      await wallet.updateHousehold(
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            preferredName: 'Generated concurrent change',
          ),
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.lock();
      return source;
    };
    await expectLater(replace(), throwsStateError);
    expect(source.reads, 0);
    expect(confirmations, 0);
    expect(source.closed, isTrue);
    expect(
      wallet.reviewedListing!.household!.profile.preferredName,
      'Generated concurrent change',
    );
  });
  test(
    'a head change during replacement confirmation refuses before reading',
    () async {
      await seed();
      final before = wallet.documents.single;
      confirm = (_, __, action, head) async {
        await wallet.updateHousehold(
          household: ExperimentalPrivateHousehold(
            profile: ExperimentalPrivateProfile(
              preferredName: 'Generated newer metadata',
            ),
          ),
          reviewedHead: head,
          action: action,
        );
        return true;
      };
      await expectLater(replace(), throwsStateError);
      expect(source.reads, 0);
      expect(source.closed, isTrue);
      await wallet.unlock();
      expect(
        wallet.documents.single.payloadIds.single,
        before.payloadIds.single,
      );
      expect(
        wallet.reviewedListing!.household!.profile.preferredName,
        'Generated newer metadata',
      );
    },
  );
  test(
    'late replacement confirmation cannot publish after cancellation',
    () async {
      await seed();
      final head = wallet.reviewedListing!.head;
      final entered = Completer<void>(), answer = Completer<bool>();
      confirm = (_, __, ___, ____) async {
        entered.complete();
        return answer.future;
      };
      final task = replace();
      await entered.future;
      await intake.cancel();
      answer.complete(true);
      expect(await task, ExperimentalIntakeOutcome.cancelled);
      expect(source.reads, 0);
      expect(source.closed, isTrue);
      await wallet.unlock();
      expect(wallet.reviewedListing!.head, head);
    },
  );
  test(
    'unsupported replacement input preserves the original current file',
    () async {
      await seed();
      final before = wallet.documents.single,
          head = wallet.reviewedListing!.head;
      source.bytes = Uint8List.fromList('<html>unsupported</html>'.codeUnits);
      source.sizeHint = source.bytes.length;
      await expectLater(replace(), throwsFormatException);
      expect(source.closed, isTrue);
      await wallet.unlock();
      expect(wallet.reviewedListing!.head, head);
      expect(
        wallet.documents.single.payloadIds.single,
        before.payloadIds.single,
      );
    },
  );
  test('failed replacement input cleanup blocks retry without losing the committed result', () async {
    await seed();
    final before = wallet.documents.single;
    source.failClose = true;
    await expectLater(
      replace(),
      throwsA(isA<ExperimentalIntakeCleanupRequired>()),
    );
    expect(intake.isBusy, isTrue);
    source.failClose = false;
    await intake.cancel();
    await wallet.unlock();
    expect(wallet.documents.single.documentId, before.documentId);
    expect(
      wallet.documents.single.payloadIds.single,
      isNot(before.payloadIds.single),
    );
    expect(wallet.documents.length, 1);
  });
  for (final route in ExperimentalIntakeRoute.values) {
    test(
      '${route.name} rejects an unsupported renamed source and preserves committed bytes',
      () async {
        final head = Uint8List.fromList(memory.data!.head!);
        final originals = {
          for (final entry in memory.data!.files.entries)
            entry.key: Uint8List.fromList(entry.value),
        };
        source.displayName = 'Generated renamed.pdf';
        source.bytes = Uint8List.fromList('<html>unsupported</html>'.codeUnits);
        source.sizeHint = source.bytes.length;
        await expectLater(intake.start(route), throwsFormatException);
        expect(source.reads, 1);
        expect(source.closed, isTrue);
        expect(memory.data!.head, head);
        for (final entry in originals.entries) {
          expect(memory.data!.files[entry.key], entry.value);
        }
        await wallet.unlock();
        expect(wallet.documents, isEmpty);
      },
    );
  }
  test('locks before external selection and reads only after fresh unlock and metadata review', () async {
    var reviewed = false;
    pick = (route) async {
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(source.reads, 0);
      return source;
    };
    review = (name, action, head, people) async {
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(source.reads, 0);
      expect(people, {'self': 'Myself'});
      reviewed = true;
      return metadata();
    };
    expect(
      await intake.start(ExperimentalIntakeRoute.select),
      ExperimentalIntakeOutcome.saved,
    );
    expect(reviewed, isTrue);
    expect(source.reads, 1);
    expect(source.closed, isTrue);
    expect(intake.isBusy, isFalse);
    expect(wallet.documents.single.name, 'Generated reviewed file');
  });
  test('cancelled late picker result stays owned until closed; no replacement or read', () async {
    final started = Completer<void>(),
        answer = Completer<ExperimentalIntakeSource?>();
    pick = (_) async {
      started.complete();
      return answer.future;
    };
    final task = intake.start(ExperimentalIntakeRoute.select);
    await started.future;
    final cancel = intake.cancel();
    expect(intake.isBusy, isTrue);
    expect(
      () => intake.start(ExperimentalIntakeRoute.capture),
      throwsStateError,
    );
    answer.complete(source);
    await cancel;
    expect(await task, ExperimentalIntakeOutcome.cancelled);
    expect(source.closed, isTrue);
    expect(source.reads, 0);
    expect(cancelCalls, 1);
    expect(intake.isBusy, isFalse);
  });
  test(
    'cancel before foreground readiness never triggers a late unlock or review',
    () async {
      final started = Completer<void>(), resumed = Completer<void>();
      var reviews = 0;
      foreground = () async {
        started.complete();
        await resumed.future;
      };
      review = (_, __, ___, ____) async {
        reviews++;
        return metadata();
      };
      final opens = memory.storeOpens.length,
          task = intake.start(ExperimentalIntakeRoute.capture);
      await started.future;
      await intake.cancel();
      expect(await task, ExperimentalIntakeOutcome.cancelled);
      resumed.complete();
      await Future<void>.delayed(Duration.zero);
      expect(memory.storeOpens.length, opens);
      expect(reviews, 0);
      expect(source.reads, 0);
      expect(source.closed, isTrue);
    },
  );
  test('cancelled metadata dialog cannot import its late result', () async {
    final entered = Completer<void>(),
        answer = Completer<ExperimentalDocumentIntakeMetadata?>();
    review = (_, __, ___, ____) async {
      entered.complete();
      return answer.future;
    };
    final task = intake.start(ExperimentalIntakeRoute.select);
    await entered.future;
    await intake.cancel();
    answer.complete(metadata());
    expect(await task, ExperimentalIntakeOutcome.cancelled);
    await Future<void>.delayed(Duration.zero);
    expect(source.reads, 0);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(intake.isBusy, isFalse);
    expect(source.closed, isTrue);
  });
  test('changed review head prevents source reading even if the review callback returns', () async {
    review = (_, __, head, ____) async {
      await wallet.updateHousehold(
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            preferredName: 'Generated changed owner',
          ),
        ),
        reviewedHead: head,
        action: wallet.beginAction(),
      );
      return metadata();
    };
    await expectLater(
      intake.start(ExperimentalIntakeRoute.select),
      throwsStateError,
    );
    expect(source.reads, 0);
    expect(source.closed, isTrue);
    expect(wallet.documents, isEmpty);
    await wallet.lock();
    await wallet.unlock();
    expect(
      wallet.reviewedListing!.household!.profile.preferredName,
      'Generated changed owner',
    );
  });
  test(
    'source display metadata is frozen before asynchronous review',
    () async {
      final before = source.displayName;
      review = (name, _, __, ___) async {
        expect(name, before);
        source.displayName = 'Different late source name';
        return ExperimentalDocumentIntakeMetadata(
          kind: ExperimentalDocumentKind.custom,
          personIds: {'self'},
        );
      };
      expect(
        await intake.start(ExperimentalIntakeRoute.select),
        ExperimentalIntakeOutcome.saved,
      );
      expect(wallet.documents.single.name, before);
    },
  );
  test(
    'failed source cleanup retains admission until explicit successful retry',
    () async {
      source.failClose = true;
      await expectLater(
        intake.start(ExperimentalIntakeRoute.capture),
        throwsA(isA<ExperimentalIntakeCleanupRequired>()),
      );
      expect(intake.isBusy, isTrue);
      expect(
        () => intake.start(ExperimentalIntakeRoute.select),
        throwsStateError,
      );
      source.failClose = false;
      await intake.cancel();
      expect(source.closed, isTrue);
      expect(intake.isBusy, isFalse);
    },
  );
  test('revocation during input joins cancellation and requires publication reconciliation', () async {
    source.readStarted = Completer<void>();
    source.readMayEnd = Completer<void>();
    final task = intake.start(ExperimentalIntakeRoute.select);
    final rejected = expectLater(
      task,
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    await source.readStarted!.future;
    await intake.cancel();
    await rejected;
    expect(source.closed, isTrue);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(intake.isBusy, isFalse);
    await wallet.unlock();
    expect(wallet.documents, isEmpty);
  });
  test('invalid source metadata and foreign owner choices consume no document bytes', () async {
    source.sizeHint = 0;
    await expectLater(
      intake.start(ExperimentalIntakeRoute.select),
      throwsFormatException,
    );
    expect(source.reads, 0);
    expect(source.closed, isTrue);
    source = Source();
    review = (_, __, ___, ____) async => ExperimentalDocumentIntakeMetadata(
      kind: ExperimentalDocumentKind.custom,
      personIds: {'unknown'},
    );
    await expectLater(
      intake.start(ExperimentalIntakeRoute.select),
      throwsStateError,
    );
    expect(source.reads, 0);
    expect(source.closed, isTrue);
  });
}
