import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_original_file_hint.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_user_original_download.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'experimental_original_document_copy_test.dart' show Target;
import 'support/enrollment_memory_port.dart' show MemoryPort;

final class UserTarget implements ExperimentalUserOriginalTarget {
  UserTarget(this.wallet);
  final ExperimentalWalletController wallet;
  final data = Target();
  int authorizations = 0;
  bool closed = false, interrupted = false, failAuthorize = false;
  Completer<void>? entered, allow;
  @override
  Future<void> authorize() async {
    expect(wallet.phase, ExperimentalWalletPhase.ready);
    authorizations++;
    entered?.complete();
    await allow?.future;
    if (interrupted || failAuthorize)
      throw StateError('Generated target authorization failure');
  }

  @override
  Future<void> begin(int bytes) => data.begin(bytes);
  @override
  Future<void> append(Uint8List value) => data.append(value);
  @override
  Future<void> finishWrites() => data.finishWrites();
  @override
  Future<void> readback(Future<void> Function(Uint8List) consume) =>
      data.readback(consume);
  @override
  Future<void> interrupt() async {
    if (closed) return;
    interrupted = true;
    if (allow?.isCompleted == false) allow!.complete();
    await data.interrupt();
  }

  @override
  Future<void> close() async {
    if (closed) return;
    await data.close();
    closed = true;
  }
}

final class EqualTarget implements ExperimentalUserOriginalTarget {
  EqualTarget(this.delegate);
  final UserTarget delegate;
  @override
  bool operator ==(Object other) => other is EqualTarget;
  @override
  int get hashCode => 0;
  @override
  Future<void> authorize() => delegate.authorize();
  @override
  Future<void> begin(int bytes) => delegate.begin(bytes);
  @override
  Future<void> append(Uint8List bytes) => delegate.append(bytes);
  @override
  Future<void> finishWrites() => delegate.finishWrites();
  @override
  Future<void> readback(Future<void> Function(Uint8List) consume) =>
      delegate.readback(consume);
  @override
  Future<void> interrupt() => delegate.interrupt();
  @override
  Future<void> close() => delegate.close();
}

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late UserTarget target;
  late ExperimentalUserOriginalDownload flow;
  late Uint8List reviewedDocument, reviewedPayload, reviewedHead;
  ExperimentalOriginalFileHint? pickedHint;
  UserTarget? otherTarget;
  void Function()? observer;
  var registerChosen = true, failConfirmationCancel = false;
  var ports = 0, picks = 0, confirmationsCancelled = 0, selectionsCancelled = 0;
  var confirm = true,
      selectNull = false,
      failSelectionCancel = false,
      autoReleaseSelection = true;
  Completer<bool>? confirmation;
  Completer<void>? pickEntered, allowPick, cancelEntered, foreground;
  void Function()? afterRegister;
  setUp(() async {
    memory = MemoryPort();
    ports = 0;
    picks = 0;
    pickedHint = null;
    confirmationsCancelled = 0;
    selectionsCancelled = 0;
    confirm = true;
    selectNull = false;
    failSelectionCancel = false;
    autoReleaseSelection = true;
    confirmation = null;
    pickEntered = null;
    allowPick = null;
    cancelEntered = null;
    foreground = null;
    afterRegister = null;
    otherTarget = null;
    observer = null;
    registerChosen = true;
    failConfirmationCancel = false;
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () {
        ports++;
        return memory;
      },
    );
    await wallet.unlock();
    await wallet.importDocument(
      plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
      sourceDisplayName: 'Fictional original.bin',
      fileMetadata: ExperimentalDocumentFileMetadata(
        sourceName: '/private/Fictional policy.pdf',
        declaredMediaType: 'application/pdf',
        importedAtUtc: DateTime.utc(2026),
      ),
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    target = UserTarget(wallet);
    final doc = wallet.documents.single;
    reviewedDocument = doc.documentId;
    reviewedPayload = doc.payloadIds.single;
    reviewedHead = wallet.reviewedListing!.head;
    flow = ExperimentalUserOriginalDownload(
      wallet: wallet,
      reviewedAction: wallet.beginAction(),
      documentId: reviewedDocument,
      payloadId: reviewedPayload,
      reviewedHead: reviewedHead,
      confirmOriginal: () async =>
          confirmation == null ? confirm : await confirmation!.future,
      cancelConfirmation: () async {
        confirmationsCancelled++;
        if (failConfirmationCancel)
          throw StateError('Generated confirmation cleanup failure');
        if (confirmation?.isCompleted == false) confirmation!.complete(false);
      },
      chooseTarget: (hint, register) async {
        pickedHint = hint;
        expect(wallet.phase, ExperimentalWalletPhase.locked);
        picks++;
        if (registerChosen) register(target);
        afterRegister?.call();
        pickEntered?.complete();
        await allowPick?.future;
        return selectNull ? null : otherTarget ?? target;
      },
      cancelSelection: () async {
        selectionsCancelled++;
        cancelEntered?.complete();
        if (failSelectionCancel)
          throw StateError('Generated selection interruption failure');
        if (autoReleaseSelection && allowPick?.isCompleted == false)
          allowPick!.complete();
      },
      waitForForeground: () async {
        await foreground?.future;
      },
      onChanged: () => observer?.call(),
    );
  });
  tearDown(() async {
    target.data.failClose = false;
    target.data.failInterrupt = false;
    failSelectionCancel = false;
    if (allowPick?.isCompleted == false) allowPick!.complete();
    await flow.cancel();
    await wallet.dispose();
    memory.dispose();
  });
  Matcher failure({bool? written, bool? verified, bool? cleanup}) =>
      isA<ExperimentalOriginalCopyFailure>()
          .having(
            (e) => e.writeAttempted,
            'external original',
            written ?? anything,
          )
          .having(
            (e) => e.readbackVerified,
            'matching readback',
            verified ?? anything,
          )
          .having(
            (e) => e.cleanupRequired,
            'retained cleanup',
            cleanup ?? anything,
          );

  test(
    'Download freezes reviewed IDs and head before confirmation and selection',
    () async {
      reviewedDocument.fillRange(0, reviewedDocument.length, 0);
      reviewedPayload.fillRange(0, reviewedPayload.length, 0);
      reviewedHead.fillRange(0, reviewedHead.length, 0);
      expect(await flow.start(), isTrue);
      expect(target.data.bytes, [1, 2, 3]);
      expect(pickedHint!.displayName, 'Fictional policy.pdf');
      expect(pickedHint!.mediaType, 'application/pdf');
    },
  );
  test(
    'wrong reviewed head or file refuses before confirmation and selection',
    () async {
      for (final wrongHead in [true, false]) {
        var confirmed = false;
        final rejected = ExperimentalUserOriginalDownload(
          wallet: wallet,
          reviewedAction: wallet.beginAction(),
          documentId: reviewedDocument,
          payloadId: wrongHead ? reviewedPayload : (Uint8List(16)..[0] = 253),
          reviewedHead: wrongHead
              ? Uint8List(reviewedHead.length)
              : reviewedHead,
          confirmOriginal: () async {
            confirmed = true;
            return true;
          },
          cancelConfirmation: () async {},
          chooseTarget: (hint, register) async {
            picks++;
            return null;
          },
          cancelSelection: () async {},
          waitForForeground: () async {},
        );
        expect(rejected.start, throwsStateError);
        expect(confirmed, isFalse);
        expect(picks, 0);
        expect(wallet.phase, ExperimentalWalletPhase.ready);
      }
    },
  );
  test(
    'distinct equal-valued targets cannot displace exact cleanup ownership',
    () async {
      final other = UserTarget(wallet), first = EqualTarget(target);
      final second = EqualTarget(other);
      expect(first, equals(second));
      expect(identical(first, second), isFalse);
      flow = ExperimentalUserOriginalDownload(
        wallet: wallet,
        reviewedAction: wallet.beginAction(),
        documentId: reviewedDocument,
        payloadId: reviewedPayload,
        reviewedHead: reviewedHead,
        confirmOriginal: () async => true,
        cancelConfirmation: () async {},
        chooseTarget: (hint, register) async {
          register(first);
          return second;
        },
        cancelSelection: () async {},
        waitForForeground: () async {},
      );
      await expectLater(
        flow.start(),
        throwsA(failure(written: false, cleanup: false)),
      );
      expect(target.closed, isTrue);
      expect(other.closed, isTrue);
      expect(target.data.opens, 0);
      expect(other.data.opens, 0);
    },
  );
  test('unregistered returned target is retained and closed before factory refusal', () async {
    registerChosen = false;
    await expectLater(
      flow.start(),
      throwsA(failure(written: false, cleanup: false)),
    );
    expect(target.closed, isTrue);
    expect(target.data.opens, 0);
    expect(ports, 1);
  });
  test(
    'different returned target cannot displace the registered cleanup owner',
    () async {
      otherTarget = UserTarget(wallet);
      await expectLater(
        flow.start(),
        throwsA(failure(written: false, cleanup: false)),
      );
      expect(target.closed, isTrue);
      expect(otherTarget!.closed, isTrue);
      expect(target.data.opens, 0);
      expect(otherTarget!.data.opens, 0);
    },
  );
  for (final phase in [
    ExperimentalUserOriginalPhase.closing,
    ExperimentalUserOriginalPhase.complete,
  ]) {
    test(
      'reentrant cancellation during $phase preserves decrypted-copy uncertainty',
      () async {
        Future<void>? cancelled;
        observer = () {
          if (flow.phase == phase) cancelled ??= flow.cancel();
        };
        await expectLater(
          flow.start(),
          throwsA(failure(written: true, verified: true, cleanup: false)),
        );
        await cancelled;
        expect(target.data.bytes, [1, 2, 3]);
        expect(flow.phase, ExperimentalUserOriginalPhase.cancelled);
        expect(flow.isBusy, isFalse);
      },
    );
  }
  test(
    'failed pending confirmation cleanup stays owned through retry',
    () async {
      confirmation = Completer<bool>();
      failConfirmationCancel = true;
      final result = flow.start();
      final rejected = expectLater(result, throwsA(failure(cleanup: true)));
      await Future<void>.delayed(Duration.zero);
      await expectLater(flow.cancel(), throwsA(failure(cleanup: true)));
      await rejected;
      expect(flow.isBusy, isTrue);
      failConfirmationCancel = false;
      await flow.retryCleanup();
      expect(flow.isBusy, isFalse);
      expect(picks, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  test('Download confirms locks selects freshly unlocks authorizes verifies and relocks', () async {
    expect(await flow.start(), isTrue);
    expect(target.data.bytes, [1, 2, 3]);
    expect(ports, 2);
    expect(picks, 1);
    expect(target.authorizations, 1);
    expect(target.data.closes, 1);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(flow.phase, ExperimentalUserOriginalPhase.complete);
    expect(flow.isBusy, isFalse);
    expect(flow.readbackVerified, isTrue);
    expect(flow.start, throwsStateError);
    await wallet.unlock();
    expect(wallet.documents.single.name, 'Fictional original.bin');
  });
  test('declining decrypted-copy consent leaves wallet usable without chooser or new auth', () async {
    confirm = false;
    expect(await flow.start(), isFalse);
    expect(picks, 0);
    expect(ports, 1);
    expect(wallet.phase, ExperimentalWalletPhase.ready);
    expect(target.data.opens, 0);
  });
  test('cancelled chooser closes its registered owner without unlocking or writing', () async {
    selectNull = true;
    expect(await flow.start(), isFalse);
    expect(ports, 1);
    expect(target.closed, isTrue);
    expect(target.authorizations, 0);
    expect(target.data.opens, 0);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
  });
  test(
    'selection failure after owner registration retains and closes that target',
    () async {
      afterRegister = () => throw StateError('Generated chooser failure');
      await expectLater(
        flow.start(),
        throwsA(failure(written: false, cleanup: false)),
      );
      expect(target.closed, isTrue);
      expect(target.data.opens, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  test('fresh target authorization failure closes owner and relocks without output', () async {
    target.failAuthorize = true;
    await expectLater(
      flow.start(),
      throwsA(failure(written: false, cleanup: false)),
    );
    expect(ports, 2);
    expect(target.closed, isTrue);
    expect(target.data.opens, 0);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
  });
  test(
    'wrong fresh root refuses before target authorization or decrypted bytes',
    () async {
      afterRegister = () => memory.wrongRoot = true;
      await expectLater(
        flow.start(),
        throwsA(failure(written: false, cleanup: false)),
      );
      expect(target.authorizations, 0);
      expect(target.data.opens, 0);
      expect(target.closed, isTrue);
    },
  );
  test(
    'confirmation cancellation closes the pending dialog before returning',
    () async {
      confirmation = Completer<bool>();
      final result = flow.start();
      await Future<void>.delayed(Duration.zero);
      await flow.cancel();
      expect(await result, isFalse);
      expect(confirmationsCancelled, 1);
      expect(picks, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  test('cancel joins a registered target returned after chooser interruption acknowledgement', () async {
    pickEntered = Completer<void>();
    allowPick = Completer<void>();
    cancelEntered = Completer<void>();
    autoReleaseSelection = false;
    final result = flow.start();
    await pickEntered!.future;
    var finished = false;
    final cancelled = flow.cancel().then((_) => finished = true);
    await cancelEntered!.future;
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    allowPick!.complete();
    await cancelled;
    expect(await result, isFalse);
    expect(selectionsCancelled, 1);
    expect(target.closed, isTrue);
    expect(target.data.opens, 0);
    expect(ports, 1);
  });
  test('failed blocked chooser interruption returns retained retry without hanging', () async {
    pickEntered = Completer<void>();
    allowPick = Completer<void>();
    failSelectionCancel = true;
    final result = flow.start();
    await pickEntered!.future;
    await expectLater(
      flow.cancel().timeout(const Duration(seconds: 2)),
      throwsA(failure(cleanup: true)),
    );
    expect(flow.isBusy, isTrue);
    failSelectionCancel = false;
    await flow.retryCleanup();
    expect(await result, isFalse);
    expect(target.closed, isTrue);
    expect(flow.isBusy, isFalse);
  });
  test('cancel while waiting for foreground releases target without waiting for resume', () async {
    foreground = Completer<void>();
    final result = flow.start();
    while (flow.phase != ExperimentalUserOriginalPhase.waitingForForeground) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(flow.awaitingExternalSelection, isTrue);
    await flow.cancel().timeout(const Duration(seconds: 2));
    expect(await result, isFalse);
    expect(target.closed, isTrue);
    expect(ports, 1);
    foreground!.complete();
  });
  test(
    'cancel held authorization joins target and never starts an original write',
    () async {
      target.entered = Completer<void>();
      target.allow = Completer<void>();
      final result = flow.start();
      await target.entered!.future;
      await flow.cancel();
      expect(await result, isFalse);
      expect(target.closed, isTrue);
      expect(target.data.opens, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  test('cancel held original append reports partial decrypted output instead of silent cancellation', () async {
    target.data.hold = 'append';
    target.data.entered = Completer<void>();
    target.data.allow = Completer<void>();
    final result = flow.start(),
        rejected = expectLater(flow.start, throwsStateError);
    final failed = expectLater(
      result,
      throwsA(failure(written: true, cleanup: false)),
    );
    await target.data.entered!.future;
    await flow.cancel();
    await failed;
    await rejected;
    expect(flow.writeAttempted, isTrue);
    expect(target.data.parts, isNotEmpty);
    expect(target.closed, isTrue);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
  });
  test(
    'failed output close stays owned through explicit workflow retry',
    () async {
      target.data.failClose = true;
      await expectLater(
        flow.start(),
        throwsA(failure(written: true, verified: true, cleanup: true)),
      );
      expect(flow.isBusy, isTrue);
      target.data.failClose = false;
      await flow.retryCleanup();
      expect(flow.isBusy, isFalse);
      expect(target.closed, isTrue);
      expect(target.data.opens, 1);
      expect(ports, 2);
    },
  );
}
