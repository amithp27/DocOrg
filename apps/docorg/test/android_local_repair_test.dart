import 'dart:async';

import 'package:docorg/dev/experimental_android_local_repair.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  late MethodChannel channel;
  late List<ExperimentalAndroidLocalRepairSource> owners;
  late List<MethodCall> calls;
  late Uint8List record, head, payload;
  var current = true,
      failOpen = false,
      failInterrupt = false,
      failClose = false,
      missingOpen = false,
      missingCleanup = false;
  Object? badFrame, badHead;
  Map<String, dynamic> Function(Map<String, dynamic>)? alter;
  Completer<void>? openWait, readWait;
  late Completer<void> opening, reading;
  var offset = 0;
  String? token, object;
  Uint8List id(int n) => Uint8List(16)..[15] = n;
  String hex(int n) => n.toRadixString(16).padLeft(32, '0');
  Future<Object?> native(MethodCall call) async {
    calls.add(call);
    final args = call.arguments as Map;
    expect(args['capability'], matches(RegExp(r'^[0-9a-f]{32}$')));
    switch (call.method) {
      case 'open':
        expect(args.keys, unorderedEquals(['capability', 'enrollment']));
        token = args['capability'] as String;
        if (!opening.isCompleted) opening.complete();
        await openWait?.future;
        if (missingOpen) throw MissingPluginException();
        if (failOpen) throw PlatformException(code: 'partial_open');
        final value = <String, dynamic>{
          'capability': token,
          'record': record,
          'vault': id(1),
          'enrollment': id(2),
          'key': id(3),
          'store': id(4),
          'head': head,
        };
        return alter?.call(value) ?? value;
      case 'head':
        return badHead ?? head;
      case 'openObject':
        expect(args.keys, unorderedEquals(['capability', 'id']));
        object = args['id'] as String;
        offset = 0;
        return null;
      case 'read':
        if (!reading.isCompleted) reading.complete();
        await readWait?.future;
        if (badFrame != null) return badFrame;
        if (offset == payload.length) return null;
        final end = (offset + 65536).clamp(0, payload.length),
            part = Uint8List.sublistView(payload, offset, end);
        offset = end;
        return part.asUnmodifiableView();
      case 'closeObject':
        return null;
      case 'interrupt':
        if (missingCleanup) throw MissingPluginException();
        if (failInterrupt) throw PlatformException(code: 'cleanup_required');
        return null;
      case 'close':
        if (missingCleanup) throw MissingPluginException();
        if (failClose) throw PlatformException(code: 'cleanup_required');
        return null;
      default:
        throw PlatformException(code: 'unexpected');
    }
  }

  ExperimentalAndroidLocalRepairSource make() {
    final owner = ExperimentalAndroidLocalRepairSource(
      channel: channel,
      isCurrent: () => current,
    );
    owners.add(owner);
    return owner;
  }

  Future<void> notify(String value) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('revoked', value),
      ),
      (_) => done.complete(),
    );
    await done.future;
  }

  setUp(() {
    channel = MethodChannel('docsafe.test.local_repair.${sequence++}');
    owners = [];
    calls = [];
    record = Uint8List(223);
    head = Uint8List(129)..[0] = 7;
    payload = Uint8List.fromList(List.generate(65539, (n) => n % 251));
    current = true;
    failOpen = failInterrupt = failClose = missingOpen = missingCleanup = false;
    badFrame = badHead = null;
    alter = null;
    openWait = readWait = null;
    token = object = null;
    offset = 0;
    opening = Completer<void>();
    reading = Completer<void>();
    messenger.setMockMethodCallHandler(channel, native);
  });
  tearDown(() async {
    failInterrupt = failClose = missingCleanup = false;
    for (final owner in owners) {
      owner.onRevoked = null;
      await owner.close();
    }
    messenger.setMockMethodCallHandler(channel, null);
  });
  test(
    'readonly selection head and bounded immutable codec frames preserve bytes',
    () async {
      final owner = make();
      await owner.open(hex(2));
      expect(owner.selection, isNotNull);
      final copied = (await owner.readHead())!;
      copied[0] ^= 1;
      expect((await owner.readHead())![0], 7);
      final parts = await owner.readObject(id(8)).toList();
      expect(parts.map((p) => p.length), [65536, 3]);
      expect(parts.expand((p) => p).toList(), payload);
      expect(object, hex(8));
      expect(calls.last.method, 'closeObject');
      await owner.close();
      expect(owner.isClosed, isTrue);
      expect(payload[1], 1);
      expect(() => owner.selection, throwsStateError);
    },
  );
  test('one reserved owner per channel until exact close', () async {
    final first = make();
    expect(make, throwsStateError);
    await first.open(hex(2));
    await first.close();
    final next = make();
    await next.open(hex(2));
    expect(next.isClosed, isFalse);
  });
  test(
    'partial native open failure joins interrupt and close before release',
    () async {
      failOpen = true;
      final owner = make();
      await expectLater(owner.open(hex(2)), throwsA(isA<PlatformException>()));
      expect(owner.isClosed, isTrue);
      expect(calls.map((c) => c.method), ['open', 'interrupt', 'close']);
      failOpen = false;
      await make().open(hex(2));
    },
  );
  test(
    'failed partial-open cleanup exposes exact owner and blocks replacement',
    () async {
      failOpen = failClose = true;
      final owner = make();
      await expectLater(
        owner.open(hex(2)),
        throwsA(
          isA<ExperimentalAndroidLocalRepairCleanupRequired>().having(
            (e) => e.owner,
            'owner',
            same(owner),
          ),
        ),
      );
      expect(owner.isClosed, isFalse);
      expect(make, throwsStateError);
      failOpen = failClose = false;
      await owner.close();
      await make().open(hex(2));
    },
  );
  test('only initial missing handler proves no allocation', () async {
    missingOpen = true;
    final owner = make();
    await expectLater(
      owner.open(hex(2)),
      throwsA(isA<MissingPluginException>()),
    );
    expect(owner.isClosed, isTrue);
    expect(calls.map((c) => c.method), ['open']);
    missingOpen = false;
    await make().open(hex(2));
  });
  test(
    'missing cleanup after successful open retains admission for retry',
    () async {
      final owner = make();
      await owner.open(hex(2));
      missingCleanup = true;
      await expectLater(owner.close(), throwsA(isA<MissingPluginException>()));
      expect(make, throwsStateError);
      missingCleanup = false;
      await owner.close();
      await make().open(hex(2));
    },
  );
  test('lost open reply cannot block acknowledged native cleanup', () async {
    openWait = Completer<void>();
    final owner = make(), future = owner.open(hex(2));
    final rejected = expectLater(future, throwsStateError);
    await opening.future;
    await owner.close();
    await rejected;
    expect(owner.isClosed, isTrue);
    openWait!.complete();
    await Future<void>.delayed(Duration.zero);
  });
  test(
    'lost read reply settles after interrupt and late codec bytes stay hidden',
    () async {
      final owner = make();
      await owner.open(hex(2));
      readWait = Completer<void>();
      var emitted = 0;
      final future = owner.readObject(id(8)).map((p) {
            emitted++;
            return p;
          }).toList(),
          rejected = expectLater(future, throwsStateError);
      await reading.future;
      await owner.close();
      await rejected;
      readWait!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(emitted, 0);
      expect(owner.isClosed, isTrue);
      expect(payload[1], 1);
    },
  );
  test(
    'failed interrupt never settles lost read or admits replacement',
    () async {
      final owner = make();
      await owner.open(hex(2));
      readWait = Completer<void>();
      final future = owner.readObject(id(8)).toList(),
          rejected = expectLater(future, throwsStateError);
      await reading.future;
      failInterrupt = true;
      await expectLater(owner.close(), throwsA(isA<PlatformException>()));
      expect(make, throwsStateError);
      failInterrupt = false;
      await owner.close();
      await rejected;
      readWait!.complete();
    },
  );
  test(
    'malformed selection fields refuse and release only after cleanup',
    () async {
      final changes = <void Function(Map<String, dynamic>)>[
        (v) => v['capability'] = 'wrong',
        (v) => v.remove('head'),
        (v) => v['record'] = Uint8List(222),
        (v) => v['head'] = Uint8List(130),
        (v) => v['vault'] = Uint8List(16),
        (v) => v['store'] = 'path',
        (v) => v['enrollment'] = id(99),
        (v) => v['key'] = Uint8List(15),
      ];
      for (final change in changes) {
        alter = (v) {
          change(v);
          return v;
        };
        final owner = make();
        await expectLater(owner.open(hex(2)), throwsFormatException);
        expect(owner.isClosed, isTrue);
      }
    },
  );
  test(
    'malformed head reply revokes source before another operation',
    () async {
      final owner = make();
      await owner.open(hex(2));
      badHead = Uint8List(128);
      var revoked = false;
      owner.onRevoked = () => revoked = true;
      await expectLater(owner.readHead(), throwsFormatException);
      expect(revoked, isTrue);
      await expectLater(owner.readHead(), throwsStateError);
    },
  );
  test('empty oversized and wrong-type object frames revoke without plaintext fallback', () async {
    for (final bad in [Uint8List(0), Uint8List(65537), 'invalid']) {
      final owner = make();
      await owner.open(hex(2));
      badFrame = bad;
      await expectLater(
        owner.readObject(id(8)).toList(),
        throwsFormatException,
      );
      await owner.close();
    }
  });
  test('early reader cancellation closes exact object before reuse', () async {
    final owner = make();
    await owner.open(hex(2));
    expect(await owner.readObject(id(8)).take(1).toList(), hasLength(1));
    expect(calls.last.method, 'closeObject');
    expect(await owner.readObject(id(8)).toList(), hasLength(2));
  });
  test('object identity freezes before lazy stream subscription', () async {
    final owner = make();
    await owner.open(hex(2));
    final original = id(8), value = owner.readObject(original);
    original[15] = 99;
    await value.drain<void>();
    expect(object, hex(8));
  });
  test(
    'foreign lifecycle event is ignored matching event revokes immediately',
    () async {
      final owner = make();
      await owner.open(hex(2));
      var revoked = false;
      owner.onRevoked = () => revoked = true;
      await notify(hex(99));
      expect(revoked, isFalse);
      await notify(token!);
      expect(revoked, isTrue);
      await expectLater(owner.readHead(), throwsStateError);
    },
  );
  test(
    'action freshness failure also revokes installed key callback',
    () async {
      final owner = make();
      await owner.open(hex(2));
      var revoked = false;
      owner.onRevoked = () => revoked = true;
      current = false;
      await expectLater(owner.readHead(), throwsStateError);
      expect(revoked, isTrue);
    },
  );
  test(
    'reentrant cancellation shares reserved close without recursive callbacks',
    () async {
      final owner = make();
      await owner.open(hex(2));
      Future<void>? reentry;
      owner.onRevoked = () => reentry = owner.close();
      final result = owner.close();
      expect(reentry, same(result));
      await result;
      expect(owner.isClosed, isTrue);
    },
  );
  test(
    'failed key revocation cannot discard callback or admit replacement',
    () async {
      final owner = make();
      await owner.open(hex(2));
      var failWipe = true;
      owner.onRevoked = () {
        if (failWipe) throw StateError('Generated opaque cleanup failure');
      };
      await expectLater(owner.close(), throwsStateError);
      expect(() => owner.onRevoked = null, throwsStateError);
      expect(make, throwsStateError);
      failWipe = false;
      await owner.close();
      await make().open(hex(2));
    },
  );
  test(
    'overlapping IO refuses and exact close joins prior pending reply',
    () async {
      final owner = make();
      await owner.open(hex(2));
      readWait = Completer<void>();
      final future = owner.readObject(id(8)).toList(),
          rejected = expectLater(future, throwsStateError);
      await reading.future;
      await expectLater(owner.readHead(), throwsStateError);
      await owner.close();
      await rejected;
      readWait!.complete();
    },
  );
  test(
    'close before any open needs no native call and prevents late allocation',
    () async {
      final owner = make();
      await owner.close();
      expect(calls, isEmpty);
      await expectLater(owner.open(hex(2)), throwsStateError);
    },
  );
}
