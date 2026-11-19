import 'dart:async';

import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _locator = '00000000000000000000000000000002';
Uint8List _id(int n) => Uint8List(16)..[15] = n;
// Generated syntax fixture only. Native/Dart transport tests do not authenticate
// its placeholder MAC or claim it is a verified enrollment/adoption decision.
Uint8List _record({int operation = 1}) => Uint8List(1716)
  ..setRange(0, 8, [68, 83, 87, 83, 1, 1, 1, 0])
  ..[8] = 1
  ..setRange(20, 36, _id(operation))
  ..setRange(68, 84, _id(2))
  ..setRange(84, 100, _id(3))
  ..setRange(100, 116, _id(4))
  ..[147] = 5
  ..[1715] = 7;

final class _Channel extends MethodChannel {
  _Channel() : super('docsafe.test.selection-root');
  FutureOr<Object?> Function(String, Map<dynamic, dynamic>)? respond;
  final calls = <(String, Map<dynamic, dynamic>)>[];
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    final args = arguments == null
        ? <dynamic, dynamic>{}
        : Map<dynamic, dynamic>.from(arguments as Map);
    calls.add((method, args));
    if (respond != null) return (await respond!(method, args)) as T?;
    return defaults(method, args) as T?;
  }

  Object? defaults(String method, Map<dynamic, dynamic> args) {
    if (method == 'loadEnrollment') {
      return {'record': Uint8List(223), 'store': _id(4), 'backing': 'TEE'};
    }
    if (method == 'unwrap') return Uint8List(32)..[0] = 7;
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Channel channel;
  late ExperimentalAndroidRootCustody port;
  final releaseHeldReplies = <void Function()>[];
  Completer<T> held<T>() {
    final gate = Completer<T>();
    releaseHeldReplies.add(() {
      if (!gate.isCompleted) gate.complete();
    });
    return gate;
  }

  setUp(() {
    releaseHeldReplies.clear();
    channel = _Channel();
    port = ExperimentalAndroidRootCustody(channel: channel);
  });
  tearDown(() async {
    for (final release in releaseHeldReplies) {
      release();
    }
    channel.respond = null;
    await port.close();
  });
  Future<void> authenticate() async {
    await port.loadEnrollment(_locator);
    final root = await port.unwrap(Uint8List(100), _id(3));
    root.fillRange(0, root.length, 0);
  }

  test('bounds and unavailable/unwrapped/wrong target binding reject before publication IO', () async {
    for (final n in [0, 1715, 1717]) {
      await expectLater(
        port.publishWalletSelection(expected: null, next: Uint8List(n)),
        throwsArgumentError,
      );
      await expectLater(
        port.publishWalletSelection(expected: Uint8List(n), next: _record()),
        throwsArgumentError,
      );
    }
    await expectLater(
      port.publishWalletSelection(expected: null, next: _record()),
      throwsStateError,
    );
    expect(channel.calls, isEmpty);
    await port.loadEnrollment(_locator);
    await expectLater(
      port.publishWalletSelection(expected: null, next: _record()),
      throwsStateError,
    );
    await authenticate();
    final before = channel.calls.length;
    for (final offset in [68, 84, 100]) {
      final wrong = _record()..[offset + 15] = 99;
      await expectLater(
        port.publishWalletSelection(expected: null, next: wrong),
        throwsStateError,
      );
    }
    expect(channel.calls.length, before);
  });

  test('read accepts only missing/null or bounded bytes and copies readonly framework replies', () async {
    final borrowed = _record().asUnmodifiableView();
    final snapshot = Uint8List.fromList(borrowed);
    channel.respond = (method, args) => method == 'readWalletSelection'
        ? borrowed
        : channel.defaults(method, args);
    final read = await port.readWalletSelection();
    expect(read, snapshot);
    read![0] = 99;
    expect(borrowed, snapshot);
    channel.respond = (method, args) =>
        method == 'readWalletSelection' ? null : channel.defaults(method, args);
    expect(await port.readWalletSelection(), isNull);
    expect(
      channel.calls
          .where((c) => c.$1 == 'readWalletSelection')
          .every((c) => c.$2.isEmpty),
      isTrue,
    );
  });

  test(
    'malformed or future read is an error and never an empty-wallet fallback',
    () async {
      for (final response in [
        true,
        <String, Object?>{},
        Uint8List(1715),
        Uint8List(1717),
      ]) {
        channel.respond = (method, args) => method == 'readWalletSelection'
            ? response
            : channel.defaults(method, args);
        await expectLater(port.readWalletSelection(), throwsFormatException);
        await port.cancel();
      }
      channel.respond = (method, args) {
        if (method == 'readWalletSelection') {
          throw PlatformException(code: 'selection_format_unsupported');
        }
        return channel.defaults(method, args);
      };
      await expectLater(port.readWalletSelection(), throwsFormatException);
    },
  );

  test('successful publication sends frozen exact nullable expected and next, wiping only owned transfers', () async {
    await authenticate();
    final gate = held<void>(), entered = Completer<void>();
    Uint8List? ownedExpected, ownedNext;
    channel.respond = (method, args) async {
      if (method == 'publishWalletSelection') {
        ownedExpected = args['expected'] as Uint8List?;
        ownedNext = args['next'] as Uint8List;
        entered.complete();
        await gate.future;
      }
      return channel.defaults(method, args);
    };
    final expected = _record(), next = _record(operation: 9);
    final beforeExpected = Uint8List.fromList(expected),
        beforeNext = Uint8List.fromList(next);
    final publishing = port.publishWalletSelection(
      expected: expected,
      next: next,
    );
    await entered.future;
    expected[0] = 99;
    next[0] = 98;
    expect(ownedExpected, beforeExpected);
    expect(ownedNext, beforeNext);
    gate.complete();
    await publishing;
    expect(ownedExpected, everyElement(0));
    expect(ownedNext, everyElement(0));
    expect(expected[0], 99);
    expect(next[0], 98); // Caller bytes are not owned transfers.
  });

  test(
    'lost publication reply fences retries until exact old/proposed readback',
    () async {
      await authenticate();
      final next = _record();
      channel.respond = (method, args) {
        if (method == 'publishWalletSelection') {
          throw PlatformException(code: 'selection_uncertain');
        }
        return channel.defaults(method, args);
      };
      ExperimentalWalletSelectionPublicationUncertain? uncertain;
      try {
        await port.publishWalletSelection(expected: null, next: next);
      } on ExperimentalWalletSelectionPublicationUncertain catch (error) {
        uncertain = error;
      }
      expect(uncertain, isNotNull);
      final retained = uncertain!;
      expect(retained.next, next);
      expect(retained.expected, isNull);
      final before = channel.calls.length;
      await expectLater(
        port.publishWalletSelection(expected: null, next: next),
        throwsStateError,
      );
      expect(channel.calls.length, before);
      await port.retryWalletSelectionCleanup();
      final unrelated = _record(operation: 8);
      channel.respond = (method, args) => method == 'readWalletSelection'
          ? unrelated
          : channel.defaults(method, args);
      expect(await port.readWalletSelection(), unrelated);
      await expectLater(
        port.publishWalletSelection(expected: unrelated, next: next),
        throwsStateError,
      );
      channel.respond = (method, args) => method == 'readWalletSelection'
          ? next
          : channel.defaults(method, args);
      expect(await port.readWalletSelection(), next);
      await port.publishWalletSelection(
        expected: next,
        next: _record(operation: 3),
      );
    },
  );

  test('null readback reconciles exact genesis prior; no reservation is automatically retried', () async {
    await authenticate();
    channel.respond = (method, args) {
      if (method == 'publishWalletSelection') {
        throw PlatformException(code: 'lost_reply');
      }
      return channel.defaults(method, args);
    };
    await expectLater(
      port.publishWalletSelection(expected: null, next: _record()),
      throwsA(isA<ExperimentalWalletSelectionPublicationUncertain>()),
    );
    channel.respond = null;
    await port.retryWalletSelectionCleanup();
    expect(await port.readWalletSelection(), isNull);
    await port.publishWalletSelection(
      expected: null,
      next: _record(operation: 2),
    );
    expect(channel.calls.where((c) => c.$1 == 'wrap'), isEmpty);
  });

  test('nonnull publication acknowledgement is uncertain and does not claim success', () async {
    await authenticate();
    channel.respond = (method, args) => method == 'publishWalletSelection'
        ? true
        : channel.defaults(method, args);
    await expectLater(
      port.publishWalletSelection(expected: null, next: _record()),
      throwsA(isA<ExperimentalWalletSelectionPublicationUncertain>()),
    );
  });

  test('cancel sends native signal first, wipes owned copies and joins late publication reply', () async {
    await authenticate();
    final gate = held<void>(), entered = Completer<void>();
    Uint8List? owned;
    channel.respond = (method, args) async {
      if (method == 'publishWalletSelection') {
        owned = args['next'] as Uint8List;
        entered.complete();
        await gate.future;
      }
      return channel.defaults(method, args);
    };
    final intended = _record();
    ExperimentalWalletSelectionPublicationUncertain? uncertain;
    final publishing = port
        .publishWalletSelection(expected: null, next: intended)
        .catchError((Object error) {
          uncertain = error as ExperimentalWalletSelectionPublicationUncertain;
        });
    await entered.future;
    var joined = false;
    final cancel = port.cancel()..then((_) => joined = true);
    expect(owned, everyElement(0));
    await Future<void>.delayed(Duration.zero);
    expect(channel.calls.last.$1, 'cancel');
    expect(joined, isFalse);
    gate.complete();
    await publishing;
    await cancel;
    expect(
      uncertain!.next,
      intended,
      reason: 'Reconciliation intent survives transfer wiping',
    );
    expect(joined, isTrue);
  });

  test('close waits both native cancellation and stale read-codec reply before cleanup', () async {
    final gate = held<Uint8List?>(), entered = Completer<void>();
    channel.respond = (method, args) async {
      if (method == 'readWalletSelection') {
        entered.complete();
        return gate.future;
      }
      return channel.defaults(method, args);
    };
    final reading = expectLater(port.readWalletSelection(), throwsStateError);
    await entered.future;
    var closed = false;
    final closing = port.close()..then((_) => closed = true);
    expect(identical(closing, port.close()), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(channel.calls.map((c) => c.$1), ['readWalletSelection', 'cancel']);
    expect(closed, isFalse);
    gate.complete(_record().asUnmodifiableView());
    await reading;
    await closing;
    expect(channel.calls.map((c) => c.$1), [
      'readWalletSelection',
      'cancel',
      'cleanup',
    ]);
  });

  test('failed retained native close is retryable and never admits replacement work', () async {
    var cancels = 0;
    channel.respond = (method, args) {
      if (method == 'readWalletSelection') {
        throw PlatformException(code: 'selection_cleanup_pending');
      }
      if (method == 'cancel' && ++cancels == 1) {
        throw PlatformException(code: 'cleanup_failed');
      }
      return channel.defaults(method, args);
    };
    await expectLater(
      port.readWalletSelection(),
      throwsA(isA<PlatformException>()),
    );
    await expectLater(port.close(), throwsA(isA<PlatformException>()));
    final before = channel.calls.length;
    await expectLater(port.loadEnrollment(_locator), throwsStateError);
    expect(channel.calls.length, before);
    await port.close();
    expect(cancels, 2);
  });

  test('cleanup-only retry preserves active authentication and coalesces exact RPC', () async {
    await port.loadEnrollment(_locator);
    final auth = held<Uint8List?>(), cleanup = held<void>();
    final entered = Completer<void>();
    channel.respond = (method, args) async {
      if (method == 'unwrap') {
        entered.complete();
        return auth.future;
      }
      if (method == 'retryWalletSelectionCleanup') await cleanup.future;
      return channel.defaults(method, args);
    };
    final unlocking = port.unwrap(Uint8List(100), _id(3));
    await entered.future;
    final retry = port.retryWalletSelectionCleanup();
    expect(identical(retry, port.retryWalletSelectionCleanup()), isTrue);
    expect(
      channel.calls.where((c) => c.$1 == 'cancel' || c.$1 == 'cleanup'),
      isEmpty,
    );
    cleanup.complete();
    await retry;
    auth.complete(Uint8List(32)..[0] = 8);
    final root = await unlocking;
    expect(root[0], 8);
    root.fillRange(0, root.length, 0);
    await port.publishWalletSelection(expected: null, next: _record());
  });

  test('cleanup-only failure retains retry after close without general cancellation', () async {
    await port.close();
    channel.calls.clear();
    var attempts = 0;
    channel.respond = (method, args) {
      if (method == 'retryWalletSelectionCleanup' && ++attempts == 1) {
        throw PlatformException(code: 'selection_cleanup_pending');
      }
      return channel.defaults(method, args);
    };
    await expectLater(
      port.retryWalletSelectionCleanup(),
      throwsA(isA<PlatformException>()),
    );
    await port.retryWalletSelectionCleanup();
    expect(channel.calls.map((c) => c.$1), [
      'retryWalletSelectionCleanup',
      'retryWalletSelectionCleanup',
    ]);
    await expectLater(port.loadEnrollment(_locator), throwsStateError);
  });

  test('cleanup-only acknowledgement joins an already pending selection codec reply', () async {
    final gate = held<Uint8List?>(), entered = Completer<void>();
    channel.respond = (method, args) async {
      if (method == 'readWalletSelection') {
        entered.complete();
        return gate.future;
      }
      return channel.defaults(method, args);
    };
    final reading = port.readWalletSelection();
    await entered.future;
    var joined = false;
    final retry = port.retryWalletSelectionCleanup()
      ..then((_) => joined = true);
    await Future<void>.delayed(Duration.zero);
    expect(joined, isFalse);
    expect(channel.calls.map((c) => c.$1), [
      'readWalletSelection',
      'retryWalletSelectionCleanup',
    ]);
    gate.complete(null);
    await reading;
    await retry;
    expect(joined, isTrue);
  });

  for (final publish in [false, true]) {
    for (final failedAck in [false, true]) {
      testWidgets(
        'lost ${publish ? 'publication' : 'read'} body settles but retains native fence '
        'through ${failedAck ? 'failed' : 'successful'} cleanup ACK',
        (tester) async {
          if (publish) await authenticate();
          final old = held<Object?>(), nextRead = held<Uint8List?>();
          final proposed = _record();
          Uint8List? transfer;
          channel.respond = (method, args) {
            if (method ==
                (publish ? 'publishWalletSelection' : 'readWalletSelection')) {
              transfer = args['next'] as Uint8List?;
              return old.future;
            }
            return channel.defaults(method, args);
          };
          Object? operationFailure;
          final operation =
              (publish
                      ? port.publishWalletSelection(
                          expected: null,
                          next: proposed,
                        )
                      : port.readWalletSelection())
                  .then<void>(
                    (_) {},
                    onError: (Object error) {
                      operationFailure = error;
                    },
                  );
          await tester.pump();
          await tester.pump(const Duration(seconds: 6));
          await operation;
          if (publish) {
            expect(
              operationFailure,
              isA<ExperimentalWalletSelectionPublicationUncertain>(),
            );
            final uncertain =
                operationFailure
                    as ExperimentalWalletSelectionPublicationUncertain;
            expect(uncertain.cause, isA<TimeoutException>());
            expect(uncertain.next, proposed);
            expect(uncertain.expected, isNull);
            expect(transfer, everyElement(0));
          } else {
            expect(operationFailure, isA<TimeoutException>());
          }
          final before = channel.calls.length;
          await expectLater(port.readWalletSelection(), throwsStateError);
          await expectLater(port.loadEnrollment(_locator), throwsStateError);
          expect(channel.calls.length, before);
          var cleanupCalls = 0;
          channel.respond = (method, args) {
            if (method == 'retryWalletSelectionCleanup' &&
                ++cleanupCalls == 1 &&
                failedAck) {
              throw PlatformException(code: 'selection_cleanup_pending');
            }
            if (method == 'readWalletSelection') return nextRead.future;
            return channel.defaults(method, args);
          };
          if (failedAck) {
            await expectLater(
              port.retryWalletSelectionCleanup(),
              throwsA(isA<PlatformException>()),
            );
            await expectLater(port.readWalletSelection(), throwsStateError);
          }
          await tester.runAsync(port.retryWalletSelectionCleanup);
          final reading = port.readWalletSelection();
          // Late old RPC completion must neither resume its finished body nor
          // clear the NEW read's busy/settlement ownership.
          old.completeError(PlatformException(code: 'late_old_rpc'));
          await tester.pump();
          await expectLater(port.readWalletSelection(), throwsStateError);
          await expectLater(port.loadEnrollment(_locator), throwsStateError);
          nextRead.complete(proposed.asUnmodifiableView());
          expect(await reading, proposed);
          if (publish) {
            channel.respond = null;
            await port.publishWalletSelection(
              expected: proposed,
              next: _record(operation: 9),
            );
          }
        },
      );
    }
    testWidgets(
      'cancel joins timed ${publish ? 'publication' : 'read'} body plus native ACK',
      (tester) async {
        if (publish) await authenticate();
        final old = held<Object?>();
        channel.respond = (method, args) =>
            method ==
                (publish ? 'publishWalletSelection' : 'readWalletSelection')
            ? old.future
            : channel.defaults(method, args);
        final operation = expectLater(
          publish
              ? port.publishWalletSelection(expected: null, next: _record())
              : port.readWalletSelection(),
          publish
              ? throwsA(isA<ExperimentalWalletSelectionPublicationUncertain>())
              : throwsA(isA<TimeoutException>()),
        );
        var joined = false;
        final cancel = port.cancel()..then((_) => joined = true);
        await tester.pump();
        expect(joined, isFalse);
        await tester.pump(const Duration(seconds: 6));
        await operation;
        await cancel;
        expect(joined, isTrue);
        channel.respond = null;
        expect(await port.readWalletSelection(), isNull);
        old.completeError(PlatformException(code: 'late_revoked_rpc'));
        await tester.pump();
      },
    );
  }

  for (final lostMethod in [
    'retryWalletSelectionCleanup',
    'cancel',
    'cleanup',
  ]) {
    testWidgets(
      'lost $lostMethod ACK times out, permits retry and observes late failure',
      (tester) async {
        final gate = held<Object?>();
        channel.respond = (method, args) =>
            method == lostMethod ? gate.future : channel.defaults(method, args);
        final attempt = lostMethod == 'retryWalletSelectionCleanup'
            ? port.retryWalletSelectionCleanup()
            : lostMethod == 'cancel'
            ? port.cancel()
            : port.close();
        final expired = expectLater(attempt, throwsA(isA<TimeoutException>()));
        await tester.pump();
        await tester.pump(const Duration(seconds: 6));
        await expired;
        channel.respond = null;
        if (lostMethod == 'retryWalletSelectionCleanup') {
          await port.retryWalletSelectionCleanup();
        } else if (lostMethod == 'cancel') {
          await port.cancel();
        } else {
          // Keep the cached successful close future in the real async zone;
          // global teardown runs outside testWidgets' fake clock.
          await tester.runAsync(port.close);
        }
        gate.completeError(PlatformException(code: 'late_cleanup_failure'));
        await tester
            .pump(); // Timeout installed an error handler on the old ACK.
      },
    );
  }

  test('a pending read rejects concurrent root/selection operations without queueing', () async {
    final gate = held<Uint8List?>(), entered = Completer<void>();
    channel.respond = (method, args) async {
      if (method == 'readWalletSelection') {
        entered.complete();
        return gate.future;
      }
      return channel.defaults(method, args);
    };
    final read = port.readWalletSelection();
    await entered.future;
    await expectLater(port.readWalletSelection(), throwsStateError);
    await expectLater(port.loadEnrollment(_locator), throwsStateError);
    expect(channel.calls.length, 1);
    gate.complete(null);
    expect(await read, isNull);
  });
}
