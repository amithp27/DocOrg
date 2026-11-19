import 'dart:async';

import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const locator = '00000000000000000000000000000002';
Uint8List id(int n) => Uint8List(16)..[15] = n;

final class Channel extends MethodChannel {
  Channel() : super('docsafe.test.retained-state');
  FutureOr<Object?> Function(String, Map<dynamic, dynamic>)? reply;
  final calls = <String>[];
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    calls.add(method);
    final args = arguments == null
        ? <dynamic, dynamic>{}
        : Map<dynamic, dynamic>.from(arguments as Map);
    if (reply != null) return (await reply!(method, args)) as T?;
    return defaults(method) as T?;
  }

  Object? defaults(String method) => switch (method) {
    'wrap' => {
      'envelope': Uint8List(100),
      'backing': 'TEE',
      'enrollment': locator,
      'store': id(4),
    },
    'readRetainedWalletState' => {
      'record': Uint8List(223),
      'head': Uint8List(129),
    },
    'reconcileEnrollmentPublication' => true,
    _ => null,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Channel channel;
  late ExperimentalAndroidUntrustedWalletStateClient reader;
  late ExperimentalAndroidRootCustody root;
  final releases = <void Function()>[];
  Completer<Object?> held() {
    final gate = Completer<Object?>();
    releases.add(() {
      if (!gate.isCompleted) gate.complete(null);
    });
    return gate;
  }

  setUp(() {
    releases.clear();
    channel = Channel();
    reader = ExperimentalAndroidUntrustedWalletStateClient(channel: channel);
    root = ExperimentalAndroidRootCustody(
      channel: channel,
      createEnrollment: true,
    );
  });
  tearDown(() async {
    for (final release in releases) {
      release();
    }
    channel.reply = null;
    await reader.close();
    await root.close();
  });
  Future<void> fresh() async {
    final key = Uint8List(32)..[0] = 7;
    await root.wrap(key, id(3));
    key.fillRange(0, key.length, 0);
  }

  test(
    'metadata bounds reject before IO and response DTO always copies',
    () async {
      for (final bad in ['', '0' * 32, 'A' * 32]) {
        await expectLater(
          reader.readRetainedWalletState(enrollment: bad, storeId: id(4)),
          throwsArgumentError,
        );
      }
      for (final bad in [Uint8List(0), Uint8List(16), Uint8List(17)]) {
        await expectLater(
          reader.readRetainedWalletState(enrollment: locator, storeId: bad),
          throwsArgumentError,
        );
      }
      expect(channel.calls, isEmpty);
      final record = Uint8List(223).asUnmodifiableView(),
          head = Uint8List(129).asUnmodifiableView();
      channel.reply = (m, args) => m == 'readRetainedWalletState'
          ? {'record': record, 'head': head}
          : channel.defaults(m);
      final state = await reader.readRetainedWalletState(
        enrollment: locator,
        storeId: id(4),
      );
      state.record[0] = 99;
      state.head[0] = 99;
      expect(state.record[0], 0);
      expect(state.head[0], 0);
      expect(record[0], 0);
      expect(head[0], 0);
    },
  );
  test('missing malformed and unsupported metadata never become partial/null state', () async {
    for (final value in [
      null,
      {'record': Uint8List(223)},
      {'record': Uint8List(222), 'head': Uint8List(129)},
      {'record': Uint8List(223), 'head': Uint8List(130)},
    ]) {
      channel.reply = (m, args) =>
          m == 'readRetainedWalletState' ? value : channel.defaults(m);
      await expectLater(
        reader.readRetainedWalletState(enrollment: locator, storeId: id(4)),
        throwsFormatException,
      );
      await reader.retryWalletSelectionCleanup();
    }
    channel.reply = (m, args) {
      if (m == 'readRetainedWalletState') {
        throw PlatformException(code: 'retained_state_unavailable');
      }
      return channel.defaults(m);
    };
    await expectLater(
      reader.readRetainedWalletState(enrollment: locator, storeId: id(4)),
      throwsA(isA<PlatformException>()),
    );
  });
  testWidgets(
    'timed metadata body requires native cleanup and late old errors cannot release a new read',
    (tester) async {
      final old = held(), next = held();
      var cleanup = 0;
      channel.reply = (m, args) {
        if (m == 'readRetainedWalletState') return old.future;
        if (m == 'retryWalletSelectionCleanup' && ++cleanup == 1) {
          throw PlatformException(code: 'selection_cleanup_pending');
        }
        return channel.defaults(m);
      };
      final reading = expectLater(
        reader.readRetainedWalletState(enrollment: locator, storeId: id(4)),
        throwsA(isA<TimeoutException>()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await reading;
      await expectLater(
        reader.readRetainedWalletState(enrollment: locator, storeId: id(4)),
        throwsStateError,
      );
      await expectLater(
        reader.retryWalletSelectionCleanup(),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(
        reader.readRetainedWalletState(enrollment: locator, storeId: id(4)),
        throwsStateError,
      );
      await tester.runAsync(reader.retryWalletSelectionCleanup);
      channel.reply = (m, args) =>
          m == 'readRetainedWalletState' ? next.future : channel.defaults(m);
      final fresh = reader.readRetainedWalletState(
        enrollment: locator,
        storeId: id(4),
      );
      old.completeError(PlatformException(code: 'late_old_read'));
      await tester.pump();
      await expectLater(
        reader.readRetainedWalletState(enrollment: locator, storeId: id(4)),
        throwsStateError,
      );
      next.complete({'record': Uint8List(223), 'head': Uint8List(129)});
      expect((await fresh).record.length, 223);
      await tester.runAsync(reader.close);
      expect(channel.calls.where((m) => m == 'cancel'), isEmpty);
    },
  );
  testWidgets(
    'metadata cleanup lost ACK can retry without touching root authentication',
    (tester) async {
      final gate = held();
      channel.reply = (m, args) => m == 'retryWalletSelectionCleanup'
          ? gate.future
          : channel.defaults(m);
      final expired = expectLater(
        reader.close(),
        throwsA(isA<TimeoutException>()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await expired;
      channel.reply = null;
      await tester.runAsync(reader.close);
      gate.completeError(PlatformException(code: 'late_close_reply'));
      await tester.pump();
      expect(channel.calls.where((m) => m == 'cancel'), isEmpty);
    },
  );
  testWidgets(
    'lost enrollment publication reply permits separate readback and exact reconciliation only',
    (tester) async {
      await fresh();
      final gate = held();
      final expected = Uint8List(223)..[0] = 7;
      Uint8List? transfer;
      channel.reply = (m, args) {
        if (m == 'publishEnrollment') {
          transfer = args['record'] as Uint8List;
          return gate.future;
        }
        if (m == 'reconcileEnrollmentPublication') {
          expect(args['expected'], expected);
          return true;
        }
        return channel.defaults(m);
      };
      final publishing = expectLater(
        root.publishEnrollment(expected),
        throwsA(isA<TimeoutException>()),
      );
      await tester.pump();
      expect(
        (await reader.readRetainedWalletState(
          enrollment: locator,
          storeId: id(4),
        )).record.length,
        223,
      );
      await tester.pump(const Duration(seconds: 6));
      await publishing;
      expect(transfer, everyElement(0));
      expect(expected[0], 7);
      await expectLater(root.publishEnrollment(expected), throwsStateError);
      await expectLater(
        root.reconcileEnrollmentPublication(Uint8List(223)),
        throwsStateError,
      );
      expect(await root.reconcileEnrollmentPublication(expected), isTrue);
      gate.completeError(PlatformException(code: 'late_reply'));
      await tester.pump();
      expect(channel.calls.where((m) => m == 'wrap').length, 1);
      expect(channel.calls.where((m) => m == 'publishEnrollment').length, 1);
    },
  );
  test('missing enrollment head returns false without retry/write; cancellation removes live authority', () async {
    await fresh();
    final expected = Uint8List(223)..[0] = 9;
    channel.reply = (m, args) {
      if (m == 'publishEnrollment') {
        throw PlatformException(code: 'enrollment_uncertain');
      }
      if (m == 'reconcileEnrollmentPublication') return false;
      return channel.defaults(m);
    };
    await expectLater(
      root.publishEnrollment(expected),
      throwsA(isA<PlatformException>()),
    );
    expect(await root.reconcileEnrollmentPublication(expected), isFalse);
    await expectLater(root.publishEnrollment(expected), throwsStateError);
    await root.cancel();
    final before = channel.calls.length;
    await expectLater(
      root.reconcileEnrollmentPublication(expected),
      throwsStateError,
    );
    expect(channel.calls.length, before);
  });
  testWidgets(
    'reconciliation lost ACK is bounded and only exact explicit retry is admitted',
    (tester) async {
      await fresh();
      final expected = Uint8List(223)..[0] = 9;
      final gate = held();
      channel.reply = (m, args) {
        if (m == 'publishEnrollment') {
          throw PlatformException(code: 'enrollment_uncertain');
        }
        if (m == 'reconcileEnrollmentPublication') return gate.future;
        return channel.defaults(m);
      };
      await expectLater(
        root.publishEnrollment(expected),
        throwsA(isA<PlatformException>()),
      );
      final attempt = expectLater(
        root.reconcileEnrollmentPublication(expected),
        throwsA(isA<TimeoutException>()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await attempt;
      channel.reply = null;
      expect(await root.reconcileEnrollmentPublication(expected), isTrue);
      gate.complete(false);
      await tester.pump(); // Old reply cannot undo the newer acknowledgement.
      expect(channel.calls.where((m) => m == 'publishEnrollment').length, 1);
    },
  );
}
