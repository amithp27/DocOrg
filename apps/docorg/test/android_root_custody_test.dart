import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';

final class _ReadOnlyReplyChannel extends MethodChannel {
  _ReadOnlyReplyChannel() : super('docsafe.test.read_only');
  final calls = <String>[];
  final reply = (Uint8List(32)..[0] = 7).asUnmodifiableView();
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    calls.add(method);
    return method == 'unwrap' ? reply as T : null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel(ExperimentalAndroidRootCustody.channelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Uint8List vault() => Uint8List(16)..[0] = 1;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('root close joins an in-flight cancellation and concurrent closes share release', () async {
    final held = Completer<void>(),
        entered = Completer<void>(),
        calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'cancel') {
        entered.complete();
        await held.future;
      }
      return null;
    });
    final adapter = ExperimentalAndroidRootCustody();
    final cancelling = adapter.cancel();
    await entered.future;
    final first = adapter.close(), second = adapter.close();
    expect(identical(first, second), isTrue);
    expect(calls, ['cancel']);
    held.complete();
    await cancelling;
    await first;
    await second;
    expect(calls, ['cancel', 'cleanup']);
    await adapter.close();
    expect(calls, ['cancel', 'cleanup']);
  });
  test('failed root release is retryable while all further key operations stay closed', () async {
    final calls = <String>[];
    var fail = true;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'cleanup' && fail) {
        throw PlatformException(code: 'cleanup_failed');
      }
      return null;
    });
    final adapter = ExperimentalAndroidRootCustody();
    await expectLater(adapter.close(), throwsA(isA<PlatformException>()));
    await expectLater(
      adapter.unwrap(Uint8List(100), vault()),
      throwsStateError,
    );
    fail = false;
    await adapter.close();
    expect(calls, ['cancel', 'cleanup', 'cancel', 'cleanup']);
  });
  test('fresh enrollment publishes only under its reserved locator', () async {
    const locator = '00000000000000000000000000000002';
    final store = Uint8List(16)..[15] = 4;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map;
      if (call.method == 'wrap') {
        expect(args['enroll'], isTrue);
        return {
          'envelope': Uint8List(100),
          'backing': 'TEE',
          'enrollment': locator,
          'store': store,
        };
      }
      expect(args['enrollment'], locator);
      expect((args['record'] as Uint8List).length, 223);
      return null;
    });
    final adapter = ExperimentalAndroidRootCustody(createEnrollment: true);
    await adapter.wrap(Uint8List(32), vault());
    expect(adapter.enrollmentId, locator);
    expect(adapter.storeId, store);
    adapter.storeId![0] = 9;
    expect(adapter.storeId![0], 0);
    await adapter.publishEnrollment(Uint8List(223));
    expect(calls, ['wrap', 'publishEnrollment']);
  });
  test(
    'loaded enrollment is read-only and missing key never triggers generation',
    () async {
      const locator = '00000000000000000000000000000002';
      final calls = <String>[];
      var missing = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (missing) {
          throw PlatformException(code: 'enrollment_recovery_required');
        }
        return {
          'record': Uint8List(223),
          'store': Uint8List(16)..[15] = 4,
          'backing': 'TEE',
        };
      });
      final adapter = ExperimentalAndroidRootCustody();
      expect((await adapter.loadEnrollment(locator)).length, 223);
      await expectLater(
        adapter.publishEnrollment(Uint8List(223)),
        throwsStateError,
      );
      missing = true;
      await expectLater(
        adapter.loadEnrollment(locator),
        throwsA(isA<PlatformException>()),
      );
      expect(calls, ['loadEnrollment', 'loadEnrollment']);
    },
  );
  test(
    'read-only platform reply is copied; owned bytes and cleanup remain usable',
    () async {
      final native = _ReadOnlyReplyChannel();
      final adapter = ExperimentalAndroidRootCustody(channel: native);
      final recovered = await adapter.unwrap(Uint8List(100), vault());
      expect(recovered.first, 7);
      recovered.fillRange(0, recovered.length, 0);
      await adapter.close();
      expect(native.calls, ['unwrap', 'cancel', 'cleanup']);
      expect(
        native.reply.first,
        7,
      ); // Framework-owned buffer cannot be erased here.
    },
  );
  test('native unsupported discovery/load is typed and never binds or creates keys', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'loadEnrollment' || call.method == 'listEnrollments') {
        throw PlatformException(code: 'storage_format_unsupported');
      }
      if (call.method == 'cancel' || call.method == 'cleanup') return null;
      fail('No creation or key operation expected');
    });
    final adapter = ExperimentalAndroidRootCustody();
    await expectLater(
      ExperimentalAndroidRootCustody.listEnrollments(),
      throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
    );
    await expectLater(
      adapter.loadEnrollment('00000000000000000000000000000002'),
      throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
    );
    expect(adapter.enrollmentId, isNull);
    expect(adapter.storeId, isNull);
    expect(() => adapter.openStore(create: true), throwsStateError);
    expect(calls, ['listEnrollments', 'loadEnrollment']);
    await adapter.close();
  });
  test('unsupported replacement load clears the prior store binding without falling back', () async {
    var loads = 0;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'loadEnrollment') {
        if (++loads > 1) {
          throw PlatformException(code: 'storage_format_unsupported');
        }
        return {
          'record': Uint8List(223),
          'store': Uint8List(16)..[15] = 4,
          'backing': 'TEE',
        };
      }
      if (call.method == 'cancel' || call.method == 'cleanup') return null;
      fail('No key creation or fallback expected');
    });
    final adapter = ExperimentalAndroidRootCustody();
    await adapter.loadEnrollment('00000000000000000000000000000002');
    expect(adapter.enrollmentId, isNotNull);
    await expectLater(
      adapter.loadEnrollment('00000000000000000000000000000003'),
      throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
    );
    expect(adapter.enrollmentId, isNull);
    expect(adapter.storeId, isNull);
    expect(adapter.backing, isNull);
    expect(() => adapter.openStore(create: false), throwsStateError);
    expect(calls, ['loadEnrollment', 'loadEnrollment']);
    await adapter.close();
  });
  test('late unsupported native reply after cancellation cannot classify or bind the new generation', () async {
    final started = Completer<void>(), reply = Completer<Map<String, Object>>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'loadEnrollment') {
        started.complete();
        return reply.future;
      }
      if (call.method == 'cancel' || call.method == 'cleanup') return null;
      fail('No creation or key operation expected');
    });
    final adapter = ExperimentalAndroidRootCustody();
    final pending = adapter.loadEnrollment('00000000000000000000000000000002');
    final rejected = expectLater(pending, throwsStateError);
    await started.future;
    await adapter.cancel();
    reply.completeError(PlatformException(code: 'storage_format_unsupported'));
    await rejected;
    expect(adapter.enrollmentId, isNull);
    expect(adapter.storeId, isNull);
    await adapter.close();
  });
  test('authenticated root is withheld until foreground and cancellation still revokes it', () async {
    for (final cancel in [false, true]) {
      final foreground = Completer<void>(), waiting = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'unwrap') return Uint8List(32)..[0] = 7;
        return null;
      });
      final adapter = ExperimentalAndroidRootCustody(
        waitForForeground: () {
          waiting.complete();
          return foreground.future;
        },
      );
      var completed = false;
      final pending = adapter.unwrap(Uint8List(100), vault());
      final checked = cancel
          ? expectLater(pending, throwsStateError)
          : pending.then((bytes) {
              expect(bytes.first, 7);
              completed = true;
            });
      await waiting.future;
      expect(completed, isFalse);
      expect(adapter.awaitingAuthentication, isTrue);
      if (cancel) await adapter.cancel();
      foreground.complete();
      await checked;
      expect(completed, !cancel);
      expect(adapter.awaitingAuthentication, isFalse);
      await adapter.close();
    }
  });
  test('bounded wrapping and recovery transfer only expected bytes', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map;
      expect(args['vault'], vault());
      if (call.method == 'wrap') {
        expect((args['root'] as Uint8List).length, 32);
        return {'envelope': Uint8List(100), 'backing': 'TEE'};
      }
      expect((args['envelope'] as Uint8List).length, 100);
      return Uint8List(32)..[0] = 7;
    });
    final adapter = ExperimentalAndroidRootCustody();
    final root = Uint8List(32)..[0] = 7;
    final envelope = await adapter.wrap(root, vault());
    expect(root.first, 7);
    expect(adapter.backing, 'TEE');
    expect(await adapter.unwrap(envelope, vault()), root);
  });
  test(
    'reject invalid lengths and unaccepted backing without silent fallback',
    () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        calls++;
        return {'envelope': Uint8List(100), 'backing': 'software'};
      });
      final adapter = ExperimentalAndroidRootCustody();
      await expectLater(
        adapter.wrap(Uint8List(31), vault()),
        throwsArgumentError,
      );
      await expectLater(
        adapter.unwrap(Uint8List(99), vault()),
        throwsArgumentError,
      );
      expect(calls, 0);
      await expectLater(
        adapter.wrap(Uint8List(32), vault()),
        throwsFormatException,
      );
      expect(calls, 1);
    },
  );
  test(
    'pending unlock rejects concurrent work and cannot survive cancellation',
    () async {
      final started = Completer<void>(), reply = Completer<Uint8List>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'unwrap') {
          started.complete();
          return reply.future;
        }
        return null;
      });
      final adapter = ExperimentalAndroidRootCustody();
      final pending = adapter.unwrap(Uint8List(100), vault());
      final rejected = expectLater(pending, throwsStateError);
      await started.future;
      await expectLater(adapter.wrap(Uint8List(32), vault()), throwsStateError);
      await adapter.cancel();
      reply.complete(Uint8List(32));
      await rejected;
    },
  );
  test(
    'failed cleanup stays closed and permits explicit cleanup retry',
    () async {
      var cleanup = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'cleanup' && ++cleanup == 1) {
          throw PlatformException(code: 'cleanup_failed');
        }
        return null;
      });
      final adapter = ExperimentalAndroidRootCustody();
      await expectLater(adapter.close(), throwsA(isA<PlatformException>()));
      await expectLater(
        adapter.unwrap(Uint8List(100), vault()),
        throwsStateError,
      );
      await adapter.close();
      expect(cleanup, 2);
    },
  );
}
