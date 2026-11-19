import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';

const channel = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
const fixture = '00000000000000000000000000000002';
String token(int n) => n.toRadixString(16).padLeft(32, '0');
Uint8List head() => Uint8List(129)..[4] = 2;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
  });
  test('exact opening lease admits actual native head with token and rejects foreign opening', () async {
    var opens = 0, heads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': fixture, 'token': token(++opens)};
      }
      if (call.method == 'head') {
        heads++;
        expect((call.arguments as Map)['token'], token(opens));
        return head();
      }
      return null;
    });
    final first = await ExperimentalAndroidCiphertextStore.open(),
        lease = first.appendLease;
    expect(identical(lease, first.appendLease), isTrue);
    await first.requireAppendLease(lease, head());
    expect(heads, 1);
    final second = await ExperimentalAndroidCiphertextStore.open();
    await expectLater(
      second.requireAppendLease(lease, head()),
      throwsStateError,
    );
    expect(identical(lease, second.appendLease), isFalse);
    await first.close();
    await second.close();
  });
  test(
    'native stale token failure invalidates local lease synchronously',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': fixture, 'token': token(1)};
        }
        if (call.method == 'head') {
          throw PlatformException(code: 'session_revoked');
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open(),
          lease = store.appendLease;
      await expectLater(
        store.requireAppendLease(lease, head()),
        throwsA(isA<PlatformException>()),
      );
      expect(lease.checkCurrent, throwsStateError);
      await store.close();
    },
  );
  test('changed head invalidates exact lease and frozen caller head is not borrowed', () async {
    final entered = Completer<void>(), release = Completer<void>();
    final expected = head();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': fixture, 'token': token(1)};
      }
      if (call.method == 'head') {
        entered.complete();
        await release.future;
        return head();
      }
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open(),
        lease = store.appendLease;
    final pending = store.requireAppendLease(lease, expected);
    await entered.future;
    expected[0] = 99;
    release.complete();
    await pending;
    await store.close();
    expect(lease.checkCurrent, throwsStateError);
  });
  test('mismatched actual head refuses admission and revokes lease', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': fixture, 'token': token(1)};
      }
      if (call.method == 'head') return head()..[0] = 7;
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open(),
        lease = store.appendLease;
    await expectLater(
      store.requireAppendLease(lease, head()),
      throwsStateError,
    );
    expect(lease.checkCurrent, throwsStateError);
    await store.close();
  });
  test('cancel revokes before native acknowledgement and failed close retains owner', () async {
    final entered = Completer<void>(), release = Completer<void>();
    var closes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': fixture, 'token': token(1)};
      }
      if (call.method == 'cancel') {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      }
      if (call.method == 'close' && ++closes == 1) {
        throw PlatformException(code: 'close_retry');
      }
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open(),
        lease = store.appendLease;
    final cancelled = store.cancel();
    expect(lease.checkCurrent, throwsStateError);
    await entered.future;
    release.complete();
    await cancelled;
    await expectLater(store.close(), throwsA(isA<PlatformException>()));
    expect(lease.checkCurrent, throwsStateError);
    await store.close();
    expect(closes, 2);
  });
  test(
    'revocation arriving during head RPC rejects its late valid bytes',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': fixture, 'token': token(1)};
        }
        if (call.method == 'head') {
          entered.complete();
          await release.future;
          return head();
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open(),
          lease = store.appendLease;
      final pending = store.requireAppendLease(lease, head());
      final assertion = expectLater(pending, throwsStateError);
      await entered.future;
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('revoked', token(1)),
        ),
        (_) {},
      );
      expect(lease.checkCurrent, throwsStateError);
      release.complete();
      await assertion;
      await store.close();
    },
  );
  test('pair source generation transition invalidates prior lease after target finish', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': fixture, 'token': token(1)};
      }
      if (call.method == 'openMigrationPair') {
        return {'fixture': token(4), 'token': token(3), 'pair': token(5)};
      }
      return null;
    });
    final source = await ExperimentalAndroidCiphertextStore.open(),
        lease = source.appendLease;
    final target = await source.openMigrationTarget();
    expect(lease.checkCurrent, throwsStateError);
    await target.close();
    expect(lease.checkCurrent, throwsStateError);
    expect(identical(lease, source.appendLease), isFalse);
    await source.close();
  });
}
