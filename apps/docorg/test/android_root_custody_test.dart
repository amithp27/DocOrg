import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_root_custody.dart';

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
