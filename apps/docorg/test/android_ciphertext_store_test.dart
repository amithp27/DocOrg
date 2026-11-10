import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

const _channel = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
const _token = '00000000000000000000000000000001';
const _fixture = '00000000000000000000000000000002';
Uint8List _id() => Uint8List(16)..[15] = 3;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
    _channel.setMethodCallHandler(null);
  });
  test(
    'commit transport failure is uncertain rather than assumed uncommitted',
    () async {
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'commit') {
          throw PlatformException(code: 'commit_uncertain');
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      await expectLater(
        store.commitHead(null, Uint8List(1)),
        throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
      );
      await store.close();
    },
  );
  test(
    'channel writes bounded snapshots serially and aborts failed streams',
    () async {
      final writes = <Uint8List>[], calls = <String>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call.method);
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'write') {
          writes.add(
            Uint8List.fromList((call.arguments as Map)['bytes'] as Uint8List),
          );
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      await store.installObject(
        _id(),
        Stream.value(Uint8List(65553)..fillRange(0, 65553, 7)),
      );
      expect(writes.map((x) => x.length), [65536, 17]);
      expect(writes.every((x) => x.every((b) => b == 7)), isTrue);
      expect(calls.where((x) => x == 'finishWrite').length, 1);
      await expectLater(
        store.installObject(_id(), Stream.error(StateError('Source failed'))),
        throwsStateError,
      );
      expect(calls.last, 'abortWrite');
      await store.close();
    },
  );
  test(
    'read cancellation closes the owned reader without draining all bytes',
    () async {
      var reads = 0, closes = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'read') {
          reads++;
          return Uint8List(65536);
        }
        if (call.method == 'closeRead') closes++;
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      await store.readObject(_id()).take(1).drain<void>();
      expect(reads, 1);
      expect(closes, 1);
      await store.close();
    },
  );
  test('cancel bypasses a pending write and late success cannot finish publication', () async {
    final started = Completer<void>(), release = Completer<void>();
    var aborted = 0, commits = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': _fixture, 'token': _token};
      }
      if (call.method == 'write') {
        started.complete();
        await release.future;
      }
      if (call.method == 'abortWrite') aborted++;
      if (call.method == 'commit') commits++;
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open();
    final writing = store.installObject(_id(), Stream.value(Uint8List(5)));
    final rejected = expectLater(writing, throwsStateError);
    await started.future;
    await store.cancel();
    release.complete();
    await rejected;
    expect(aborted, 1);
    await expectLater(store.commitHead(null, Uint8List(1)), throwsStateError);
    expect(commits, 0);
    await store.close();
  });
  test('failed cancellation or close can be retried while local access stays revoked', () async {
    var cancels = 0, closes = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': _fixture, 'token': _token};
      }
      if (call.method == 'cancel' && ++cancels == 1) {
        throw PlatformException(code: 'busy');
      }
      if (call.method == 'close' && ++closes == 1) {
        throw PlatformException(code: 'storage_failure');
      }
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open();
    await expectLater(store.close(), throwsA(isA<PlatformException>()));
    await expectLater(store.readHead(), throwsStateError);
    await expectLater(store.close(), throwsA(isA<PlatformException>()));
    await store.close();
    expect(cancels, 2);
    expect(closes, 2);
  });
  test('foreign lifecycle events cannot revoke a new session and matching events do', () async {
    messenger.setMockMethodCallHandler(
      _channel,
      (call) async => call.method == 'create'
          ? {'fixture': _fixture, 'token': _token}
          : null,
    );
    final store = await ExperimentalAndroidCiphertextStore.open();
    var revoked = 0;
    store.onRevoked = () => revoked++;
    Future<void> event(String token) async {
      await messenger.handlePlatformMessage(
        _channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('revoked', token),
        ),
        (_) {},
      );
    }

    await event('00000000000000000000000000000099');
    expect(await store.readHead(), isNull);
    expect(revoked, 0);
    await event(_token);
    expect(revoked, 1);
    await expectLater(store.readHead(), throwsStateError);
    await store.close();
  });
}
