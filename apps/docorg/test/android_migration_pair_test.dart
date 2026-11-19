import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:docorg/dev/experimental_android_root_custody.dart';

const channel = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
const sourceToken = '00000000000000000000000000000001';
const sourceFixture = '00000000000000000000000000000002';
const targetToken = '00000000000000000000000000000003';
const targetFixture = '00000000000000000000000000000004';
const pairToken = '00000000000000000000000000000005';
Uint8List objectId() => Uint8List(16)..[15] = 6;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  Future<void> event(String token) => messenger.handlePlatformMessage(
    channel.name,
    const StandardMethodCodec().encodeMethodCall(MethodCall('revoked', token)),
    (_) {},
  );
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    channel.setMethodCallHandler(null);
  });
  Map<String, String> opened() => {
    'fixture': sourceFixture,
    'token': sourceToken,
  };
  Map<String, String> paired() => {
    'fixture': targetFixture,
    'token': targetToken,
    'pair': pairToken,
  };

  test('source listener survives pair creation, target finish and stale target events', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'create') return opened();
      if (call.method == 'openMigrationPair') return paired();
      return null;
    });
    final source = await ExperimentalAndroidCiphertextStore.open();
    var revocations = 0;
    source.onRevoked = () => revocations++;
    final target = await source.openMigrationTarget();
    expect(identical(source.storageScope, target.storageScope), isFalse);
    await expectLater(source.openMigrationTarget(), throwsStateError);
    await expectLater(target.openMigrationTarget(), throwsStateError);
    await event('00000000000000000000000000000099');
    expect(await source.readHead(), isNull);
    await target.close();
    expect(calls.where((m) => m == 'cancel'), isEmpty);
    await event(targetToken);
    expect(revocations, 0);
    expect(await source.readHead(), isNull);
    await event(sourceToken);
    expect(revocations, 1);
    await expectLater(source.readHead(), throwsStateError);
    await source.close();
  });

  test(
    'dispatcher routes only exact owners and serializes member messages',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final tokens = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') return opened();
        if (call.method == 'openMigrationPair') return paired();
        if (call.method == 'head') {
          final args = call.arguments as Map;
          expect(args['pair'], pairToken);
          tokens.add(args['token'] as String);
          if (args['token'] == sourceToken) {
            entered.complete();
            await release.future;
          }
        }
        return null;
      });
      final source = await ExperimentalAndroidCiphertextStore.open();
      final target = await source.openMigrationTarget();
      var sourceRevoked = 0, targetRevoked = 0;
      source.onRevoked = () => sourceRevoked++;
      target.onRevoked = () => targetRevoked++;
      final first = source.readHead();
      await entered.future;
      final second = target.readHead();
      await Future<void>.delayed(Duration.zero);
      expect(tokens, [sourceToken]);
      release.complete();
      await Future.wait([first, second]);
      expect(tokens, [sourceToken, targetToken]);
      await event(targetToken);
      expect((sourceRevoked, targetRevoked), (0, 1));
      await target.close();
      await source.close();
    },
  );

  test('pinned source and zero-byte target preserve phase before ordinary candidate IO', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'create') return opened();
      if (call.method == 'openMigrationPair') return paired();
      final args = call.arguments as Map;
      if (call.method != 'cancel' && call.method != 'close') {
        expect(args['pair'], pairToken);
      }
      if (call.method == 'enumeratePreservation') {
        return [
          {'id': '00000000000000000000000000000006', 'length': 0},
        ];
      }
      return null;
    });
    final source = await ExperimentalAndroidCiphertextStore.open();
    final target = await source.openMigrationTarget();
    final pinned = await source.openPreservationSource(Uint8List(129));
    expect((await pinned.enumerateObjects().toList()).single.length, 0);
    final preserving = await target.beginPreservation();
    await preserving.installObject(objectId(), pinned.readObject(objectId()));
    await preserving.readObject(objectId()).drain<void>();
    await expectLater(source.commitHead(null, Uint8List(1)), throwsStateError);
    await expectLater(
      target.installObject(objectId(), Stream.value(Uint8List(1))),
      throwsStateError,
    );
    await target.finishPreservation();
    await target.installObject(objectId(), Stream.value(Uint8List(1)));
    await target.commitHead(null, Uint8List(1));
    expect(
      methods,
      containsAllInOrder([
        'pinPreservationSource',
        'enumeratePreservation',
        'beginPreservation',
        'beginPreservationWrite',
        'openPreservationSourceRead',
        'read',
        'closeRead',
        'finishWrite',
        'openPreservationTargetRead',
        'read',
        'closeRead',
        'finishPreservation',
        'beginWrite',
        'write',
        'finishWrite',
        'commit',
      ]),
    );
    await target.close();
    await pinned.close();
    await source.close();
  });

  test(
    'pair cancel revokes both immediately and close retries exact pair owner',
    () async {
      var attempts = 0;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'create') return opened();
        if (call.method == 'openMigrationPair') return paired();
        if (call.method == 'finishMigrationPair') {
          expect((call.arguments as Map)['token'], targetToken);
          expect((call.arguments as Map)['pair'], pairToken);
          if (++attempts == 1) throw PlatformException(code: 'release_failed');
        }
        return null;
      });
      final source = await ExperimentalAndroidCiphertextStore.open();
      final target = await source.openMigrationTarget();
      var revoked = 0;
      source.onRevoked = () => revoked++;
      target.onRevoked = () => revoked++;
      await target.cancel();
      expect(revoked, 2);
      await expectLater(source.readHead(), throwsStateError);
      await expectLater(target.readHead(), throwsStateError);
      await expectLater(target.close(), throwsA(isA<PlatformException>()));
      await target.close();
      expect(attempts, 2);
      await source.close();
    },
  );

  test(
    'late pair allocation reply after cancellation never exposes target',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'create') return opened();
        if (call.method == 'openMigrationPair') {
          entered.complete();
          await release.future;
          return paired();
        }
        return null;
      });
      final source = await ExperimentalAndroidCiphertextStore.open();
      final opening = expectLater(
        source.openMigrationTarget(),
        throwsStateError,
      );
      await entered.future;
      await source.cancel();
      release.complete();
      await opening;
      await source.close();
      expect(methods, ['create', 'openMigrationPair', 'cancel', 'close']);
    },
  );

  test('concurrent pair cancellation shares one native barrier', () async {
    final entered = Completer<void>(), release = Completer<void>();
    var cancels = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') return opened();
      if (call.method == 'openMigrationPair') return paired();
      if (call.method == 'cancel') {
        cancels++;
        entered.complete();
        await release.future;
      }
      return null;
    });
    final source = await ExperimentalAndroidCiphertextStore.open();
    final target = await source.openMigrationTarget();
    final first = source.cancel();
    await entered.future;
    final second = target.cancel();
    expect(identical(first, second), isTrue);
    expect(cancels, 1);
    release.complete();
    await Future.wait([first, second]);
    await target.close();
    // Already-revoked source close joins its own final native release.
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    await source.close();
  });

  test(
    'throwing callback cannot prevent other member revocation or barrier join',
    () async {
      var cancels = 0, targetNotifications = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') return opened();
        if (call.method == 'openMigrationPair') return paired();
        if (call.method == 'cancel') cancels++;
        return null;
      });
      final source = await ExperimentalAndroidCiphertextStore.open();
      final target = await source.openMigrationTarget();
      source.onRevoked = () => throw StateError('callback failed');
      target.onRevoked = () => targetNotifications++;
      await expectLater(source.cancel(), throwsStateError);
      expect((cancels, targetNotifications), (1, 1));
      await expectLater(target.readHead(), throwsStateError);
      await target.close();
      await source.close();
    },
  );

  test(
    'root custody migration uses only its existing fresh reservation',
    () async {
      const roots = MethodChannel(ExperimentalAndroidRootCustody.channelName);
      final targetId = Uint8List(16)..[15] = 4;
      messenger.setMockMethodCallHandler(roots, (call) async {
        if (call.method == 'wrap') {
          return {
            'envelope': Uint8List(100),
            'backing': 'TEE',
            'enrollment': targetFixture,
            'store': targetId,
          };
        }
        return null;
      });
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') return opened();
        if (call.method == 'openMigrationPair') {
          expect((call.arguments as Map)['enrollment'], targetFixture);
          expect((call.arguments as Map)['store'], targetId);
          return paired();
        }
        return null;
      });
      final source = await ExperimentalAndroidCiphertextStore.open();
      final root = ExperimentalAndroidRootCustody(createEnrollment: true);
      expect(() => root.openMigrationStore(source), throwsStateError);
      await root.wrap(Uint8List(32), Uint8List(16)..[0] = 1);
      final target = await root.openMigrationStore(source);
      await target.close();
      await source.close();
      await root.close();
      messenger.setMockMethodCallHandler(roots, null);
    },
  );
}
