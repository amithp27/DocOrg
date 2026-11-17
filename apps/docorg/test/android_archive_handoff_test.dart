import 'dart:async';

import 'package:docorg/dev/experimental_android_archive_handoff.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  late MethodChannel channel;
  late Map<String, String> kinds;
  late Map<String, int> offsets;
  late List<String> calls;
  late List<Uint8List> parts;
  ExperimentalAndroidPublishedArchiveSource? source;
  ExperimentalAndroidArchiveTarget? target;
  String? sourceToken;
  Uint8List? receivedStore;
  var current = true,
      selected = true,
      malformed = false,
      failClose = false,
      failInterrupt = false,
      failAppend = false,
      failReadClose = false,
      failBind = false;
  int? badChunkLength;
  Completer<void>? chooseWait, createWait, writeWait, readWait;
  late Completer<void> choosing, creating, writing, reading;
  final store = Uint8List(16)..[15] = 2;
  const enrollment = '11111111111111111111111111111111',
      archive = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
  setUp(() {
    channel = MethodChannel('docsafe.test.handoff.${sequence++}');
    kinds = {};
    offsets = {};
    calls = [];
    parts = [];
    source = null;
    target = null;
    sourceToken = null;
    receivedStore = null;
    current = true;
    selected = true;
    malformed = false;
    failClose = false;
    failInterrupt = false;
    failAppend = false;
    failReadClose = false;
    failBind = false;
    badChunkLength = null;
    chooseWait = null;
    createWait = null;
    writeWait = null;
    readWait = null;
    choosing = Completer<void>();
    creating = Completer<void>();
    writing = Completer<void>();
    reading = Completer<void>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map, token = args['capability'] as String;
      switch (call.method) {
        case 'chooseTarget':
          expect(args.keys, ['capability']);
          kinds[token] = 'target';
          if (!choosing.isCompleted) choosing.complete();
          await chooseWait?.future;
          return {
            'capability': malformed ? 'wrong' : token,
            'selected': selected,
          };
        case 'createSource':
          sourceToken = token;
          kinds[token] = 'source';
          offsets[token] = 0;
          receivedStore = Uint8List.fromList(args['store'] as Uint8List);
          expect(args['archive'], archive);
          if (!creating.isCompleted) creating.complete();
          await createWait?.future;
          return {'capability': malformed ? 'wrong' : token};
        case 'describeTarget':
          expect(args.keys, ['capability']);
          expect(kinds[token], 'target');
          return {
            'provider': 'Downloads',
            'identifier': malformed ? false : 'opaque:42',
            'name': 'Language {count}.dsafe',
          };
        case 'bindTarget':
          receivedStore = Uint8List.fromList(args['store'] as Uint8List);
          if (failBind) throw PlatformException(code: 'presence_expired');
          return null;
        case 'append':
          parts.add(Uint8List.fromList(args['bytes'] as Uint8List));
          if (!writing.isCompleted) writing.complete();
          await writeWait?.future;
          if (failAppend) throw PlatformException(code: 'unknown_write');
          return null;
        case 'openRead':
          offsets[token] = 0;
          return null;
        case 'read':
          if (!reading.isCompleted) reading.complete();
          await readWait?.future;
          if (badChunkLength != null) return Uint8List(badChunkLength!);
          final bytes = kinds[token] == 'source'
              ? Uint8List.fromList([7, 8, 9])
              : Uint8List.fromList(parts.expand((b) => b).toList());
          final offset = offsets[token] ?? 0;
          if (offset == bytes.length) return null;
          final end = (offset + 2).clamp(0, bytes.length);
          offsets[token] = end;
          return Uint8List.fromList(bytes.sublist(offset, end));
        case 'closeRead':
          if (failReadClose) {
            throw PlatformException(code: 'reader_close_failed');
          }
          return null;
        case 'interrupt':
          if (failInterrupt) throw PlatformException(code: 'cleanup_required');
          return null;
        case 'close':
          if (failClose) throw PlatformException(code: 'cleanup_required');
          return null;
        default:
          return null;
      }
    });
  });
  tearDown(() async {
    failClose = false;
    failInterrupt = false;
    failReadClose = false;
    await ExperimentalAndroidArchiveTarget.cancelSelection(channel: channel);
    await source?.close();
    for (final wait in [chooseWait, createWait, writeWait, readWait]) {
      if (wait != null && !wait.isCompleted) wait.complete();
    }
    await Future<void>.delayed(Duration.zero);
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<ExperimentalAndroidArchiveTarget?> choose({
    bool passwordFile = false,
  }) async => target = await ExperimentalAndroidArchiveTarget.choose(
    isCurrent: () => current,
    channel: channel,
    passwordFile: passwordFile,
  );
  Future<ExperimentalAndroidPublishedArchiveSource> create({
    int length = 3,
    Uint8List? selectedStore,
  }) => ExperimentalAndroidPublishedArchiveSource.create(
    enrollment: enrollment,
    storeId: selectedStore ?? store,
    archiveId: archive,
    length: length,
    isCurrent: () => current,
    registerOwner: (owner) => source = owner,
    channel: channel,
  );
  Future<void> prepare() async {
    final target = (await choose())!;
    await target.authorize(enrollment: enrollment, storeId: store);
    await target.append(Uint8List.fromList([7, 8, 9]));
    await target.finishWrites();
  }

  Future<void> revoke(String token) async {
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

  Future<void> thisChoosing() => choosing.future;
  Future<void> thisCreating() => creating.future;

  test(
    'password backup location is display-only and queried after exact binding',
    () async {
      final file = (await choose(passwordFile: true))!;
      expect(file.destinationInfo, isNull);
      await file.authorize(enrollment: enrollment, storeId: store);
      expect(file.destinationInfo!.provider, 'Downloads');
      expect(file.destinationInfo!.identifier, 'opaque:42');
      expect(file.destinationInfo!.name, 'Language {count}.dsafe');
      expect(calls, ['chooseTarget', 'bindTarget', 'describeTarget']);
      expect(parts, isEmpty);
    },
  );

  test(
    'malformed native location metadata is refused before any file write',
    () async {
      final file = (await choose(passwordFile: true))!;
      malformed = true;
      await expectLater(
        file.authorize(enrollment: enrollment, storeId: store),
        throwsFormatException,
      );
      expect(file.destinationInfo, isNull);
      expect(parts, isEmpty);
      expect(calls, isNot(contains('beginWrite')));
    },
  );

  test(
    'source and target coexist, exact EOF/readback and joined closes',
    () async {
      final target = (await choose())!;
      final source = await create();
      await target.authorize(enrollment: enrollment, storeId: store);
      await for (final bytes in source.read()) {
        await target.append(bytes);
      }
      await target.finishWrites();
      expect((await target.readback().toList()).expand((b) => b).toList(), [
        7,
        8,
        9,
      ]);
      await target.close();
      await source.close();
      expect(target.isClosed, isTrue);
      expect(source.isClosed, isTrue);
      expect(calls.where((c) => c == 'beginWrite').length, 1);
      expect(calls, isNot(contains('publish')));
      expect(calls, isNot(contains('abort')));
    },
  );
  test('source identity/store are frozen before native allocation', () async {
    final bytes = Uint8List(16)..[15] = 2;
    final creating = create(selectedStore: bytes);
    bytes[15] = 99;
    final source = await creating;
    expect(receivedStore![15], 2);
    expect(source.isClosed, isFalse);
  });
  test('one owner per role blocks replacement until exact close', () async {
    final source = await create();
    await expectLater(create(), throwsStateError);
    final target = (await choose())!;
    await expectLater(choose(), throwsStateError);
    await source.close();
    expect(await create(), isNotNull);
    await target.close();
    expect(await choose(), isNotNull);
  });
  test('picker cancellation joins without authentication or writes', () async {
    selected = false;
    expect(await choose(), isNull);
    expect(calls, ['chooseTarget', 'interrupt', 'close']);
  });
  test(
    'malformed target/source replies retain exact cleanup capability',
    () async {
      malformed = true;
      await expectLater(choose(), throwsFormatException);
      await expectLater(create(), throwsFormatException);
      expect(calls.where((c) => c == 'close').length, 2);
    },
  );
  test(
    'cancelled picker failed close exposes retained owner for cleanup',
    () async {
      selected = false;
      failClose = true;
      await expectLater(
        choose(),
        throwsA(isA<ExperimentalAndroidHandoffCleanupRequired>()),
      );
      await expectLater(choose(), throwsStateError);
      failClose = false;
      await ExperimentalAndroidArchiveTarget.cancelSelection(channel: channel);
    },
  );
  test(
    'failed source creation cleanup retains broker and registered owner',
    () async {
      malformed = true;
      failClose = true;
      await expectLater(
        create(),
        throwsA(isA<ExperimentalAndroidHandoffCleanupRequired>()),
      );
      expect(source, isNotNull);
      await expectLater(create(), throwsStateError);
      failClose = false;
      await source!.close();
    },
  );
  test(
    'held target selection settles after joined cancel even with lost reply',
    () async {
      chooseWait = Completer<void>();
      final choosing = choose();
      final failed = expectLater(choosing, throwsStateError);
      await thisChoosing();
      await ExperimentalAndroidArchiveTarget.cancelSelection(channel: channel);
      await failed;
      chooseWait!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(calls, ['chooseTarget', 'interrupt', 'close']);
    },
  );
  test('held source creation is owned before native callback and cancellation joins', () async {
    createWait = Completer<void>();
    final creating = create();
    final failed = expectLater(creating, throwsStateError);
    await thisCreating();
    await source!.close();
    await failed;
    createWait!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(source!.isClosed, isTrue);
  });
  test(
    'fresh binding once before writes; failed binding cannot retry',
    () async {
      final target = (await choose())!;
      expect(() => target.append(Uint8List(1)), throwsStateError);
      failBind = true;
      await expectLater(
        target.authorize(enrollment: enrollment, storeId: store),
        throwsA(isA<PlatformException>()),
      );
      expect(
        () => target.authorize(enrollment: enrollment, storeId: store),
        throwsStateError,
      );
      expect(calls, isNot(contains('beginWrite')));
    },
  );
  test(
    'append copies input, bounds concurrency and never retries unknown write',
    () async {
      final target = (await choose())!;
      await target.authorize(enrollment: enrollment, storeId: store);
      final input = Uint8List.fromList([7, 8, 9]);
      writeWait = Completer<void>();
      final pending = target.append(input);
      input[0] = 0;
      await writing.future;
      expect(parts.single, [7, 8, 9]);
      expect(() => target.append(Uint8List(1)), throwsStateError);
      failAppend = true;
      final failed = expectLater(pending, throwsA(isA<PlatformException>()));
      writeWait!.complete();
      await failed;
      expect(() => target.append(Uint8List(1)), throwsStateError);
      expect(calls.where((c) => c == 'append').length, 1);
    },
  );
  for (final length in [0, 65537]) {
    test('append length $length rejected before IO', () async {
      final target = (await choose())!;
      await target.authorize(enrollment: enrollment, storeId: store);
      expect(() => target.append(Uint8List(length)), throwsStateError);
      expect(calls, isNot(contains('beginWrite')));
    });
  }
  for (final length in [2, 4]) {
    test(
      'source EOF/overrun expected length $length refuses and joins interrupt',
      () async {
        final source = await create(length: length);
        await expectLater(source.read().toList(), throwsFormatException);
        expect(calls, contains('interrupt'));
      },
    );
  }
  for (final length in [0, 65537]) {
    test('invalid native source chunk $length refuses without retry', () async {
      final source = await create();
      badChunkLength = length;
      await expectLater(source.read().toList(), throwsFormatException);
      await expectLater(source.read().toList(), throwsStateError);
    });
  }
  test('revoked held source read joins lost reply and cannot yield late ciphertext', () async {
    final source = await create();
    readWait = Completer<void>();
    final bytes = source.read().toList();
    final failed = expectLater(bytes, throwsStateError);
    await reading.future;
    await revoke(sourceToken!);
    await source.close();
    await failed;
    readWait!.complete();
    await Future<void>.delayed(Duration.zero);
  });
  test('failed target reader close retains owner until joined close', () async {
    await prepare();
    failReadClose = true;
    await expectLater(
      target!.readback().toList(),
      throwsA(isA<PlatformException>()),
    );
    await expectLater(choose(), throwsStateError);
    failReadClose = false;
    await target!.close();
  });
  test('failed native interrupt/close retains admission and explicit retry performs no writes', () async {
    final target = (await choose())!;
    failInterrupt = true;
    await expectLater(target.close(), throwsA(isA<PlatformException>()));
    await expectLater(choose(), throwsStateError);
    failInterrupt = false;
    failClose = true;
    await expectLater(target.close(), throwsA(isA<PlatformException>()));
    expect(target.isClosed, isFalse);
    failClose = false;
    await target.close();
    expect(target.isClosed, isTrue);
    expect(calls, isNot(contains('append')));
  });
  test(
    'missing plugin has no fallback or stuck source/target admission',
    () async {
      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(create(), throwsA(isA<MissingPluginException>()));
      await expectLater(choose(), throwsA(isA<MissingPluginException>()));
      expect(calls, isEmpty);
    },
  );
  for (final targetMode in [false, true]) {
    for (final cancelled in [false, true]) {
      test(
        'read-only ciphertext reply is copied; target=$targetMode cancelled=$cancelled',
        () async {
          const codec = StandardMethodCodec();
          final arrived = Completer<void>(), release = Completer<void>();
          ByteData? borrowed;
          var count = 0;
          messenger.setMockMessageHandler(channel.name, (data) async {
            final call = codec.decodeMethodCall(data!);
            final args = call.arguments as Map;
            Object? reply;
            if (call.method == 'chooseTarget') {
              reply = {'capability': args['capability'], 'selected': true};
            } else if (call.method == 'createSource') {
              reply = {'capability': args['capability']};
            } else if (call.method == 'read' && count++ == 0) {
              arrived.complete();
              if (cancelled) await release.future;
              reply = Uint8List.fromList([7, 8, 9]);
            }
            final frame = codec.encodeSuccessEnvelope(reply);
            final output = ByteData.sublistView(
              Uint8List.sublistView(frame).asUnmodifiableView(),
            );
            if (reply is Uint8List) borrowed = output;
            return output;
          });
          late Stream<Uint8List> bytes;
          late ExperimentalAndroidHandoffOwner owner;
          if (targetMode) {
            final file = (await choose())!;
            owner = file;
            await file.authorize(enrollment: enrollment, storeId: store);
            await file.append(Uint8List.fromList([7, 8, 9]));
            await file.finishWrites();
            bytes = file.readback();
          } else {
            final file = await create();
            owner = file;
            bytes = file.read();
          }
          final reading = bytes.toList();
          if (cancelled) {
            final rejected = expectLater(reading, throwsStateError);
            await arrived.future;
            await owner.close();
            await rejected;
            release.complete();
            await Future<void>.delayed(Duration.zero);
          } else {
            final chunks = await reading;
            expect(chunks.single, [7, 8, 9]);
            chunks.single[0] = 0;
            await owner.close();
          }
          expect(codec.decodeEnvelope(borrowed!), [7, 8, 9]);
        },
      );
    }
  }
}
