import 'dart:async';

import 'package:docorg/dev/experimental_android_original_target.dart';
import 'package:flutter/services.dart';
import 'package:vault_core/experimental_original_file_hint.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  late MethodChannel channel;
  late List<String> calls;
  late List<Uint8List> written;
  ExperimentalAndroidOriginalTarget? owner;
  bool current = true,
      failClose = false,
      failInterrupt = false,
      failReadClose = false;
  Object? selected = true, authorize = true;
  Completer<void>? selectionWait, appendWait;
  late Completer<void> selectionEntered, appendEntered;
  var reads = 0;
  Object? readReply;
  setUp(() {
    channel = MethodChannel('docsafe.test.original.${sequence++}');
    calls = [];
    written = [];
    owner = null;
    current = true;
    failClose = false;
    failInterrupt = false;
    failReadClose = false;
    selected = true;
    authorize = true;
    selectionWait = null;
    appendWait = null;
    selectionEntered = Completer<void>();
    appendEntered = Completer<void>();
    reads = 0;
    readReply = Uint8List.fromList([1, 2, 3]);
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'select':
          expect(
            (call.arguments as Map)['displayName'],
            'DocSafe-document.bin',
          );
          expect(
            (call.arguments as Map)['mediaType'],
            'application/octet-stream',
          );
          expect(
            owner,
            isNotNull,
            reason: 'registered before native allocation',
          );
          if (!selectionEntered.isCompleted) selectionEntered.complete();
          await selectionWait?.future;
          return selected;
        case 'authorize':
          return authorize;
        case 'append':
          written.add(
            Uint8List.fromList((call.arguments as Map)['bytes'] as Uint8List),
          );
          if (!appendEntered.isCompleted) appendEntered.complete();
          await appendWait?.future;
          return true;
        case 'read':
          return reads++ == 0 ? readReply : null;
        case 'closeRead':
          if (failReadClose) throw PlatformException(code: 'close_pending');
          return true;
        case 'interrupt':
          if (failInterrupt) throw PlatformException(code: 'interrupt_pending');
          return true;
        case 'close':
          if (failClose) throw PlatformException(code: 'cleanup_pending');
          return true;
        default:
          return true;
      }
    });
  });
  tearDown(() async {
    failClose = false;
    failInterrupt = false;
    failReadClose = false;
    if (selectionWait != null && !selectionWait!.isCompleted) {
      selectionWait!.complete();
    }
    if (appendWait != null && !appendWait!.isCompleted) appendWait!.complete();
    await owner?.close();
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<ExperimentalAndroidOriginalTarget?> select() =>
      ExperimentalAndroidOriginalTarget.select(
        hint: ExperimentalOriginalFileHint.fromMetadata(null),
        enrollment: '11111111111111111111111111111111',
        storeId: Uint8List(16)..[0] = 1,
        isCurrent: () => current,
        registerOwner: (value) => owner = value,
        channel: channel,
      );
  Future<ExperimentalAndroidOriginalTarget> ready() async {
    final target = (await select())!;
    await target.authorize();
    await target.begin(3);
    return target;
  }

  test('exact original writes and independently read bytes with cleared owned buffers', () async {
    final target = await ready();
    final input = Uint8List.fromList([1, 2, 3]);
    await target.append(input);
    await target.finishWrites();
    Uint8List? borrowed;
    await target.readback((bytes) async {
      borrowed = bytes;
      expect(bytes, [1, 2, 3]);
    });
    expect(borrowed, [0, 0, 0]);
    expect(input, [1, 2, 3]);
    expect(written.single, [1, 2, 3]);
    await target.close();
    expect(target.isReleased, isTrue);
    expect(calls, [
      'select',
      'authorize',
      'begin',
      'append',
      'seal',
      'openRead',
      'read',
      'read',
      'closeRead',
      'interrupt',
      'close',
    ]);
  });
  test('selection cancellation retains owner until joined close', () async {
    selected = false;
    expect(await select(), isNull);
    await expectLater(select(), throwsStateError);
    await owner!.close();
    expect(owner!.isReleased, isTrue);
  });
  test(
    'malformed selection and authorization reject without writing',
    () async {
      selected = 'path-not-a-capability';
      await expectLater(select(), throwsFormatException);
      await owner!.close();
      selected = true;
      authorize = null;
      final target = (await select())!;
      await expectLater(target.authorize(), throwsFormatException);
      expect(calls, isNot(contains('begin')));
      await expectLater(target.begin(3), throwsStateError);
    },
  );
  test(
    'begin requires fresh authorization and refuses size boundary overflow',
    () async {
      final target = (await select())!;
      await expectLater(target.begin(0), throwsArgumentError);
      await expectLater(
        target.begin(ExperimentalAndroidOriginalTarget.maxBytes + 1),
        throwsArgumentError,
      );
      await expectLater(target.begin(3), throwsStateError);
      expect(calls, ['select']);
    },
  );
  test('incomplete writes cannot seal or read', () async {
    final target = await ready();
    await target.append(Uint8List.fromList([1]));
    await expectLater(target.finishWrites(), throwsStateError);
    await expectLater(target.readback((_) async {}), throwsStateError);
    expect(calls, isNot(contains('seal')));
  });
  test(
    'wrong readback type is rejected and reader close still joins',
    () async {
      final target = await ready();
      await target.append(Uint8List.fromList([1, 2, 3]));
      await target.finishWrites();
      readReply = 'not bytes';
      await expectLater(target.readback((_) async {}), throwsFormatException);
      expect(calls.last, 'closeRead');
      await expectLater(
        target.append(Uint8List.fromList([1])),
        throwsStateError,
      );
    },
  );
  test('short readback preserves cleanup', () async {
    final target = await ready();
    await target.append(Uint8List.fromList([1, 2, 3]));
    await target.finishWrites();
    readReply = Uint8List.fromList([1]);
    await expectLater(target.readback((_) async {}), throwsFormatException);
    expect(calls.last, 'closeRead');
  });
  test('failed close blocks replacement and exact cleanup can retry', () async {
    final target = (await select())!;
    failClose = true;
    await expectLater(target.close(), throwsA(isA<PlatformException>()));
    await expectLater(select(), throwsStateError);
    expect(target.isReleased, isFalse);
    failClose = false;
    await target.close();
    expect(target.isReleased, isTrue);
    final next = (await select())!;
    expect(next, same(owner));
  });
  test(
    'interruption joins blocked selection without its individual reply',
    () async {
      selectionWait = Completer<void>();
      final pending = select();
      final rejected = expectLater(pending, throwsStateError);
      await selectionEntered.future;
      await owner!.interrupt();
      await rejected;
      await owner!.close();
      expect(owner!.isReleased, isTrue);
      selectionWait!.complete();
    },
  );
  test(
    'failed interrupt retains blocked selection and supports explicit retry',
    () async {
      selectionWait = Completer<void>();
      final pending = select();
      final rejected = expectLater(pending, throwsStateError);
      await selectionEntered.future;
      failInterrupt = true;
      await expectLater(owner!.interrupt(), throwsA(isA<PlatformException>()));
      await expectLater(select(), throwsStateError);
      failInterrupt = false;
      await owner!.interrupt();
      await rejected;
      await owner!.close();
      selectionWait!.complete();
    },
  );
  test('held write is cancelled without repeating output', () async {
    final target = await ready();
    appendWait = Completer<void>();
    final writing = target.append(Uint8List.fromList([1, 2, 3]));
    final rejected = expectLater(writing, throwsStateError);
    await appendEntered.future;
    await target.interrupt();
    await rejected;
    await target.close();
    expect(calls.where((m) => m == 'append').length, 1);
    appendWait!.complete();
  });
  test(
    'close waits for held consumer and clears its buffer before release',
    () async {
      final target = await ready();
      await target.append(Uint8List.fromList([1, 2, 3]));
      await target.finishWrites();
      final entered = Completer<void>(), held = Completer<void>();
      Uint8List? borrowed;
      final reading = target.readback((bytes) async {
        borrowed = bytes;
        entered.complete();
        await held.future;
      });
      final rejected = expectLater(reading, throwsStateError);
      await entered.future;
      final closing = target.close();
      await Future<void>.delayed(Duration.zero);
      expect(target.isReleased, isFalse);
      held.complete();
      await rejected;
      await closing;
      expect(borrowed, [0, 0, 0]);
      expect(target.isReleased, isTrue);
    },
  );
  test('failed reader close revokes IO and retains native owner', () async {
    final target = await ready();
    await target.append(Uint8List.fromList([1, 2, 3]));
    await target.finishWrites();
    failReadClose = true;
    await expectLater(
      target.readback((_) async {}),
      throwsA(isA<PlatformException>()),
    );
    await expectLater(target.authorize(), throwsStateError);
    failClose = true;
    await expectLater(target.close(), throwsA(isA<PlatformException>()));
    expect(target.isReleased, isFalse);
  });
  test(
    'registration failure before native selection releases empty admission',
    () async {
      await expectLater(
        ExperimentalAndroidOriginalTarget.select(
          hint: ExperimentalOriginalFileHint.fromMetadata(null),
          enrollment: '11111111111111111111111111111111',
          storeId: Uint8List(16)..[0] = 1,
          isCurrent: () => true,
          registerOwner: (_) => throw StateError('registration failed'),
          channel: channel,
        ),
        throwsStateError,
      );
      expect(calls, isEmpty);
      expect(await select(), isNotNull);
    },
  );
  test(
    'stale scope before native selection releases empty admission',
    () async {
      current = false;
      await expectLater(select(), throwsStateError);
      expect(calls, isEmpty);
      expect(owner!.isReleased, isTrue);
      current = true;
      expect(await select(), isNotNull);
    },
  );
  test(
    'throwing consumer clears its owned bytes and joins read close',
    () async {
      final target = await ready();
      await target.append(Uint8List.fromList([1, 2, 3]));
      await target.finishWrites();
      Uint8List? borrowed;
      await expectLater(
        target.readback((bytes) async {
          borrowed = bytes;
          throw StateError('consumer failed');
        }),
        throwsStateError,
      );
      expect(borrowed, [0, 0, 0]);
      expect(calls.last, 'closeRead');
    },
  );
  test('empty or oversized readback is never delivered', () async {
    final target = await ready();
    await target.append(Uint8List.fromList([1, 2, 3]));
    await target.finishWrites();
    readReply = Uint8List(65537);
    var delivered = false;
    await expectLater(
      target.readback((_) async {
        delivered = true;
      }),
      throwsFormatException,
    );
    expect(delivered, isFalse);
    expect(calls.last, 'closeRead');
  });
  test(
    'maximum length is admitted numerically without allocating a file',
    () async {
      final target = (await select())!;
      await target.authorize();
      await target.begin(ExperimentalAndroidOriginalTarget.maxBytes);
      expect(calls.last, 'begin');
      expect(written, isEmpty);
    },
  );
}
