import 'dart:async';

import 'package:docorg/dev/experimental_android_archive_destination.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  late MethodChannel channel;
  ExperimentalAndroidArchiveDestination? owner;
  late List<String> calls;
  late List<Uint8List> parts;
  String? token;
  Uint8List? receivedStore;
  var current = true,
      failRelease = false,
      failCloseRead = false,
      malformed = false,
      failPublish = false,
      emptyRead = false;
  Completer<void>? createWait, appendWait;
  late Completer<void> createEntered, appendEntered;
  var offset = 0;
  Uint8List bytes() => Uint8List.fromList(parts.expand((b) => b).toList());
  setUp(() {
    channel = MethodChannel('docsafe.test.archive.${sequence++}');
    owner = null;
    calls = [];
    parts = [];
    token = null;
    receivedStore = null;
    current = true;
    failRelease = false;
    failCloseRead = false;
    malformed = false;
    failPublish = false;
    emptyRead = false;
    createWait = null;
    appendWait = null;
    offset = 0;
    createEntered = Completer<void>();
    appendEntered = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map;
      switch (call.method) {
        case 'create':
          receivedStore = Uint8List.fromList(args['store'] as Uint8List);
          token = args['destination'] as String;
          createEntered.complete();
          await createWait?.future;
          return {
            'destination': token,
            'archive': malformed
                ? 'invalid'
                : 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
          };
        case 'append':
          final chunk = Uint8List.fromList(args['bytes'] as Uint8List);
          if (!appendEntered.isCompleted) appendEntered.complete();
          parts.add(chunk);
          await appendWait?.future;
          return null;
        case 'openRead':
          offset = 0;
          return null;
        case 'read':
          if (emptyRead) return Uint8List(0);
          final data = bytes();
          if (offset == data.length) return null;
          final end = (offset + 2).clamp(0, data.length);
          final result = Uint8List.fromList(data.sublist(offset, end));
          offset = end;
          return result;
        case 'closeRead':
          if (failCloseRead) throw PlatformException(code: 'close_failed');
          return null;
        case 'publish':
          if (failPublish) throw PlatformException(code: 'publication_unknown');
          return null;
        case 'release':
          if (failRelease) throw PlatformException(code: 'release_failed');
          return null;
        default:
          return null;
      }
    });
  });
  tearDown(() async {
    current = false;
    failRelease = false;
    failCloseRead = false;
    if (createWait?.isCompleted == false) createWait!.complete();
    if (appendWait?.isCompleted == false) appendWait!.complete();
    final port = owner;
    if (port != null && !port.isReleased) {
      await port.interrupt();
      if (!port.publicationAttempted) await port.abort();
      await port.release();
    }
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<ExperimentalAndroidArchiveDestination> create({Uint8List? store}) =>
      ExperimentalAndroidArchiveDestination.create(
        enrollment: '11111111111111111111111111111111',
        storeId: store ?? (Uint8List(16)..[15] = 2),
        isCurrent: () => current,
        registerOwner: (value) => owner = value,
        channel: channel,
      );
  Future<void> prepared() async {
    final port = await create();
    await port.append(Uint8List.fromList([7, 8, 9]));
    await port.finishWrites();
    expect((await port.openRead().toList()).expand((b) => b).toList(), [
      7,
      8,
      9,
    ]);
  }

  Future<void> revoked() async {
    final completed = Completer<void>();
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('revoked', token),
      ),
      (_) => completed.complete(),
    );
    await completed.future;
  }

  test('opaque source/store identity is frozen and write/readback/publication/release serialize', () async {
    final store = Uint8List(16)..[15] = 2;
    final creating = create(store: store);
    store[15] = 9;
    final port = await creating;
    expect(receivedStore![15], 2);
    expect(port.archiveId, 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa');
    final part = Uint8List.fromList([7, 8, 9]);
    final appended = port.append(part);
    part[0] = 0;
    await appended;
    await port.finishWrites();
    expect((await port.openRead().toList()).expand((b) => b).toList(), [
      7,
      8,
      9,
    ]);
    await port.publish();
    await port.release();
    expect(port.isReleased, isTrue);
    expect(calls, [
      'create',
      'append',
      'seal',
      'openRead',
      'read',
      'read',
      'read',
      'closeRead',
      'publish',
      'release',
    ]);
    expect(calls, isNot(contains('abort')));
  });
  test('late create after cancellation is joined and cleaned before replacement admission', () async {
    createWait = Completer<void>();
    final creating = create();
    final failed = expectLater(creating, throwsStateError);
    await createEntered.future;
    final cancelling = owner!.interrupt();
    expect(calls, contains('interrupt'));
    await expectLater(create(), throwsStateError);
    createWait!.complete();
    await failed;
    await cancelling;
    expect(owner!.isReleased, isTrue);
    expect(
      calls,
      containsAllInOrder(['create', 'interrupt', 'abort', 'release']),
    );
    createEntered = Completer<void>();
    createWait = null;
    await create();
  });
  test('failed late-create cleanup retains exact owner until retry', () async {
    createWait = Completer<void>();
    final creating = create();
    final failed = expectLater(
      creating,
      throwsA(isA<ExperimentalNativeArchiveCleanupRequired>()),
    );
    await createEntered.future;
    current = false;
    failRelease = true;
    createWait!.complete();
    await failed;
    expect(owner!.isReleased, isFalse);
    current = true;
    await expectLater(create(), throwsStateError);
    failRelease = false;
    await owner!.release();
    expect(owner!.isReleased, isTrue);
  });
  test(
    'malformed reply still cleans the exact pre-registered capability',
    () async {
      malformed = true;
      await expectLater(create(), throwsFormatException);
      expect(owner!.isReleased, isTrue);
      expect(calls, containsAllInOrder(['interrupt', 'abort', 'release']));
    },
  );
  test(
    'missing native component has no fallback or invented cleanup ownership',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        throw MissingPluginException();
      });
      await expectLater(create(), throwsA(isA<MissingPluginException>()));
      expect(owner!.isReleased, isTrue);
      expect(calls, ['create']);
    },
  );
  test('pending write cancellation sends native interruption before awaiting its result', () async {
    final port = await create();
    appendWait = Completer<void>();
    final pending = port.append(Uint8List.fromList([1]));
    final failed = expectLater(pending, throwsStateError);
    await appendEntered.future;
    final cancelled = port.interrupt();
    expect(calls, contains('interrupt'));
    appendWait!.complete();
    await failed;
    await cancelled;
    await port.abort();
    await port.release();
    expect(port.isReleased, isTrue);
  });
  test(
    'native revocation before create reply cannot produce a usable destination',
    () async {
      createWait = Completer<void>();
      final creating = create();
      final failed = expectLater(creating, throwsStateError);
      await createEntered.future;
      await revoked();
      createWait!.complete();
      await failed;
      expect(owner!.isReleased, isTrue);
    },
  );
  test(
    'failed readback close retains ownership for interrupt/abort/release',
    () async {
      final port = await create();
      await port.append(Uint8List.fromList([1, 2, 3]));
      await port.finishWrites();
      failCloseRead = true;
      await expectLater(
        port.openRead().toList(),
        throwsA(isA<PlatformException>()),
      );
      expect(port.isReleased, isFalse);
      failCloseRead = false;
      await port.abort();
      await port.release();
      expect(calls, isNot(contains('publish')));
    },
  );
  test('empty readback event rejects before publication and still joins reader close', () async {
    final port = await create();
    await port.append(Uint8List.fromList([1]));
    await port.finishWrites();
    emptyRead = true;
    await expectLater(port.openRead().toList(), throwsFormatException);
    expect(calls.last, 'closeRead');
    await port.abort();
    await port.release();
    expect(calls, isNot(contains('publish')));
  });
  test(
    'lost publish acknowledgement never permits abort or an automatic retry',
    () async {
      await prepared();
      final port = owner!;
      failPublish = true;
      await expectLater(port.publish(), throwsA(isA<PlatformException>()));
      expect(port.publicationAttempted, isTrue);
      await expectLater(port.abort(), throwsStateError);
      await port.release();
      expect(calls.where((x) => x == 'publish').length, 1);
      expect(calls, isNot(contains('abort')));
    },
  );
  test('stale queued publication retains candidate and releases without deleting it', () async {
    await prepared();
    final port = owner!;
    final publishing = port.publish();
    final failed = expectLater(publishing, throwsStateError);
    current = false;
    await failed;
    await port.interrupt();
    await port.release();
    expect(port.publicationAttempted, isTrue);
    expect(calls, isNot(contains('publish')));
    expect(calls, isNot(contains('abort')));
  });
  test(
    'reentrant reservation cancellation does not start native creation',
    () async {
      Future<void>? cancelled;
      await expectLater(
        ExperimentalAndroidArchiveDestination.create(
          enrollment: '11111111111111111111111111111111',
          storeId: Uint8List(16)..[15] = 2,
          isCurrent: () => current,
          registerOwner: (value) {
            owner = value;
            cancelled = value.interrupt();
          },
          channel: channel,
        ),
        throwsStateError,
      );
      await cancelled;
      expect(calls, isEmpty);
      expect(owner!.isReleased, isTrue);
    },
  );
  test(
    'invalid enrollment and zero store IDs allocate no native owner',
    () async {
      for (final enrollment in [
        '00000000000000000000000000000000',
        '11111111111111111111111111111111\n',
        'short',
      ]) {
        await expectLater(
          ExperimentalAndroidArchiveDestination.create(
            enrollment: enrollment,
            storeId: Uint8List(16)..[15] = 2,
            isCurrent: () => true,
            registerOwner: (value) => owner = value,
            channel: channel,
          ),
          throwsArgumentError,
        );
      }
      await expectLater(
        ExperimentalAndroidArchiveDestination.create(
          enrollment: '11111111111111111111111111111111',
          storeId: Uint8List(16),
          isCurrent: () => true,
          registerOwner: (value) => owner = value,
          channel: channel,
        ),
        throwsArgumentError,
      );
      expect(owner, isNull);
      expect(calls, isEmpty);
    },
  );
  test('a queued append cannot cross a completed seal boundary', () async {
    final port = await create();
    await port.append(Uint8List.fromList([1]));
    final sealing = port.finishWrites();
    final pending = port.append(Uint8List.fromList([2]));
    final failed = expectLater(pending, throwsStateError);
    await sealing;
    await failed;
    expect(calls.where((x) => x == 'append').length, 1);
    expect(bytes(), [1]);
    await port.abort();
    await port.release();
  });
  test('joined interrupt acknowledgement cancels a held create reply without waiting for it', () async {
    createWait = Completer<void>();
    final creating = create();
    final failed = expectLater(creating, throwsStateError);
    await createEntered.future;
    await owner!.interrupt();
    await failed;
    expect(createWait!.isCompleted, isFalse);
    expect(owner!.isReleased, isTrue);
    createWait!.complete();
    await Future<void>.delayed(Duration.zero);
  });
  test('joined interrupt acknowledgement cancels a held write reply before it is delivered', () async {
    final port = await create();
    appendWait = Completer<void>();
    final writing = port.append(Uint8List.fromList([1]));
    final failed = expectLater(writing, throwsStateError);
    await appendEntered.future;
    await port.interrupt();
    await failed;
    expect(appendWait!.isCompleted, isFalse);
    await port.abort();
    await port.release();
    appendWait!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(port.isReleased, isTrue);
  });
}
