import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:docorg/dev/experimental_android_persistent_index.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_persistent_index.dart';

const _enrollment = '00000000000000000000000000000001';
Uint8List _store() => Uint8List(16)..[15] = 2;
Uint8List _key([int length = 32]) => Uint8List(length)..fillRange(0, length, 7);
Uint8List _cookie() => Uint8List.fromList([1, 2, 3]);

// Keeps references to the adapter's OWN buffers for ownership assertions. Real
// Flutter codecs make additional copies; their erasure is deliberately unclaimed.
final class _Channel extends MethodChannel {
  _Channel(this.respond, {this.claim}) : super('docsafe.test.index');
  final FutureOr<Object?> Function(Map<dynamic, dynamic>)? claim;
  static int _nextHandle = 0;
  final FutureOr<Object?> Function(String, Map<dynamic, dynamic>) respond;
  final calls = <(String, Map<dynamic, dynamic>)>[];
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    final args = Map<dynamic, dynamic>.from(arguments as Map);
    calls.add((method, args));
    if (method == 'claimHandle') {
      return (await (claim == null
          ? '1234567890abcdef${(++_nextHandle).toRadixString(16).padLeft(16, '0')}'
          : claim!(args))) as T?;
    }
    return (await respond(method, args)) as T?;
  }

  @override
  void setMethodCallHandler(Future<dynamic> Function(MethodCall)? handler) {
    throw StateError('Index adapter must never replace a channel handler');
  }
}

ExperimentalAndroidPersistentIndex _port(MethodChannel channel) =>
    ExperimentalAndroidPersistentIndex(
      enrollment: _enrollment,
      storeId: _store(),
      channel: channel,
    );

Object? _normal(String method, Map<dynamic, dynamic> args) =>
    method == 'command' ? {'status': 0, 'bytes': null} : null;

ExperimentalIndexEntity _entity() => ExperimentalIndexEntity(
  kind: ExperimentalIndexEntityKind.document,
  id: 'generated',
  createdUs: 42,
  payload: Uint8List.fromList([7]),
  fields: const ['Generated name'],
);

Uint8List _reply({
  int status = 0,
  bool more = false,
  List<(String, int, List<int>)> rows = const [],
}) {
  final out = BytesBuilder()..add([68, 83, 73, 82, 1, 2, status, more ? 1 : 0]);
  void number(int value, int size) {
    final bytes = ByteData(size);
    if (size == 8) {
      bytes.setUint32(0, value, Endian.little);
      bytes.setUint32(4, 0, Endian.little);
    } else if (size == 4) {
      bytes.setUint32(0, value, Endian.little);
    } else {
      bytes.setUint16(0, value, Endian.little);
    }
    out.add(bytes.buffer.asUint8List());
  }

  number(rows.length, 4);
  for (final row in rows) {
    final id = utf8.encode(row.$1);
    number(id.length, 2);
    out.add(id);
    number(row.$2, 8);
    number(row.$3.length, 4);
    out.add(row.$3);
  }
  return out.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('constructor validates exact binding without channel IO', () async {
    final channel = _Channel(_normal), selected = _store();
    final port = ExperimentalAndroidPersistentIndex(
      enrollment: _enrollment,
      storeId: selected,
      channel: channel,
    );
    selected[15] = 99;
    expect(channel.calls, isEmpty);
    for (final locator in ['', '../path', 'A' * 32, '0' * 32]) {
      expect(
        () => ExperimentalAndroidPersistentIndex(
          enrollment: locator,
          storeId: _store(),
          channel: channel,
        ),
        throwsArgumentError,
      );
    }
    for (final id in [Uint8List(15), Uint8List(16)]) {
      expect(
        () => ExperimentalAndroidPersistentIndex(
          enrollment: _enrollment,
          storeId: id,
          channel: channel,
        ),
        throwsArgumentError,
      );
    }
    await port.open(_key());
    expect(channel.calls.first.$2['store'], _store());
    await port.close();
  });

  test(
    'derived input and registered transfer wipe on success and rejected opens',
    () async {
      final entered = Completer<void>(), gate = Completer<Object?>();
      Uint8List? owned;
      final channel = _Channel((method, args) {
        if (method == 'open') {
          owned = args['key'] as Uint8List;
          entered.complete();
          return gate.future;
        }
        return _normal(method, args);
      });
      final port = _port(channel), key = _key();
      final opening = port.open(key);
      expect(key, everyElement(0));
      await entered.future;
      expect(owned, everyElement(7));
      final replacement = _key();
      await expectLater(port.open(replacement), throwsStateError);
      expect(replacement, everyElement(0));
      expect(channel.calls.where((c) => c.$1 == 'open').length, 1);
      gate.complete(null);
      await opening;
      expect(owned, everyElement(0));
      final invalid = _key(31);
      await expectLater(port.open(invalid), throwsArgumentError);
      expect(invalid, everyElement(0));
      await port.close();
    },
  );

  test(
    'native open rejection wipes input and retains exact cleanup handle',
    () async {
      Uint8List? owned;
      final channel = _Channel((method, args) {
        if (method == 'open') {
          owned = args['key'] as Uint8List;
          throw PlatformException(code: 'index_unavailable');
        }
        return null;
      });
      final port = _port(channel), key = _key();
      await expectLater(port.open(key), throwsStateError);
      await port.close();
      expect(key, everyElement(0));
      expect(owned, everyElement(0));
      expect(channel.calls.map((c) => c.$1), ['claimHandle', 'open', 'close']);
      expect(channel.calls.firstWhere((c) => c.$1 == 'open').$2['handle'], channel.calls.last.$2['handle']);
    },
  );

  test('read-only caller transfer is rejected before native IO', () async {
    final channel = _Channel(_normal), port = _port(channel);
    final immutable = _key().asUnmodifiableView();
    await expectLater(port.open(immutable), throwsA(isA<UnsupportedError>()));
    expect(channel.calls, isEmpty);
    // No claim that an immutable caller/framework copy has been wiped.
    expect(immutable, everyElement(7));
    await port.close();
  });

  test(
    'rejected first open is one-shot even when native admission never started',
    () async {
      final channel = _Channel(_normal), port = _port(channel);
      final invalid = _key(31);
      await expectLater(port.open(invalid), throwsArgumentError);
      expect(invalid, everyElement(0));
      final key = _key();
      await expectLater(port.open(key), throwsStateError);
      expect(key, everyElement(0));
      expect(channel.calls, isEmpty);
      await port.close();
    },
  );

  test('open requires a null native acknowledgement and never accepts malformed success', () async {
    final channel = _Channel((method, args) => method == 'open' ? true : null);
    final port = _port(channel), key = _key();
    await expectLater(port.open(key), throwsFormatException);
    expect(key, everyElement(0));
    await port.close();
    expect(channel.calls.map((c) => c.$1), ['claimHandle', 'open', 'close']);
  });

  test('nonnull close reply retains exact owner for explicit retry', () async {
    var attempts = 0;
    final channel = _Channel((method, args) {
      if (method == 'close' && ++attempts == 1) return true;
      return _normal(method, args);
    });
    final port = _port(channel);
    await port.open(_key());
    await expectLater(port.close(), throwsFormatException);
    await port.close();
    expect(attempts, 2);
    expect(channel.calls.firstWhere((c) => c.$1 == 'open').$2['handle'], channel.calls.last.$2['handle']);
  });

  test(
    'one opaque handle binds all wire operations and new instances differ',
    () async {
      final snapshots = <Map<String, Object?>>[];
      final channel = _Channel((method, args) {
        if (method == 'command') {
          snapshots.add({
            'code': args['code'],
            'first': args['first'] == null
                ? null
                : Uint8List.fromList(args['first'] as Uint8List),
            'second': args['second'] == null
                ? null
                : Uint8List.fromList(args['second'] as Uint8List),
            'counts': args['counts'] == null
                ? null
                : List<int>.from(args['counts'] as Int64List),
            'countsTyped': args['counts'] is Int64List,
          });
          return {'status': 0, 'bytes': args['code'] == 9 ? _reply() : null};
        }
        return null;
      });
      final first = _port(channel);
      await first.open(_key());
      expect(
        await first.begin(_cookie(), previousCookie: Uint8List.fromList([4])),
        0,
      );
      expect(await first.put([_entity()]), 0);
      expect(await first.flush(), 0);
      expect(await first.finish(documents: 100, members: 2, trips: 3), 0);
      expect(await first.admit(_cookie()), 0);
      final query = ExperimentalIndexQuery();
      expect((await first.query(_cookie(), query)).rows, isEmpty);
      await first.close();
      final handle = channel.calls.firstWhere((c) => c.$1 == 'open').$2['handle'] as String;
      expect(handle, matches(RegExp(r'^[0-9a-f]{32}$')));
      expect(handle, isNot('0' * 32));
      expect(channel.calls.where((c) => c.$1 != 'claimHandle').every((c) => c.$2['handle'] == handle), isTrue);
      expect(snapshots.map((s) => s['code']), [3, 4, 6, 7, 8, 9]);
      expect(snapshots[0]['first'], _cookie());
      expect(snapshots[0]['second'], [4]);
      expect(snapshots[1]['first'], ExperimentalIndexCodec.batch([_entity()]));
      expect(snapshots[3]['counts'], [100, 2, 3]);
      expect(snapshots[3]['countsTyped'], isTrue);
      expect(snapshots[5]['second'], ExperimentalIndexCodec.query(query));
      for (final call in channel.calls.where((c) => c.$1 == 'command')) {
        for (final name in ['first', 'second', 'counts']) {
          if (call.$2[name] != null) {
            expect(call.$2[name] as List, everyElement(0));
          }
        }
      }
      final second = _port(channel);
      await second.open(_key());
      expect(channel.calls.last.$2['handle'], isNot(handle));
      await second.close();
    },
  );

  test(
    'invalid local budgets issue no native commands and leave owner usable',
    () async {
      final channel = _Channel(_normal), port = _port(channel);
      await port.open(_key());
      for (final bytes in [Uint8List(0), Uint8List(1025)]) {
        await expectLater(port.begin(bytes), throwsArgumentError);
        await expectLater(port.admit(bytes), throwsArgumentError);
        await expectLater(
          port.query(bytes, ExperimentalIndexQuery()),
          throwsArgumentError,
        );
      }
      await expectLater(
        port.begin(_cookie(), previousCookie: Uint8List(0)),
        throwsArgumentError,
      );
      await expectLater(
        port.put(List.generate(129, (_) => _entity())),
        throwsArgumentError,
      );
      final large = ExperimentalIndexEntity(
        kind: ExperimentalIndexEntityKind.document,
        id: 'large',
        createdUs: 1,
        payload: Uint8List(12288),
        fields: const [],
      );
      await expectLater(port.put(List.filled(128, large)), throwsArgumentError);
      for (final n in [-1, 1000001]) {
        await expectLater(
          port.finish(documents: n, members: 0, trips: 0),
          throwsArgumentError,
        );
        await expectLater(
          port.finish(documents: 0, members: n, trips: 0),
          throwsArgumentError,
        );
        await expectLater(
          port.finish(documents: 0, members: 0, trips: n),
          throwsArgumentError,
        );
      }
      expect(channel.calls.map((c) => c.$1), ['claimHandle', 'open']);
      expect(await port.flush(), 0);
      await port.close();
    },
  );

  test(
    'concurrent data operation is rejected without a queued native call',
    () async {
      final entered = Completer<void>(), gate = Completer<Object?>();
      final channel = _Channel((method, args) {
        if (method == 'command') {
          entered.complete();
          return gate.future;
        }
        return null;
      });
      final port = _port(channel);
      await port.open(_key());
      final first = port.flush();
      await entered.future;
      await expectLater(port.admit(_cookie()), throwsStateError);
      expect(channel.calls.where((c) => c.$1 == 'command').length, 1);
      gate.complete({'status': 0, 'bytes': null});
      expect(await first, 0);
      await port.close();
    },
  );

  test(
    'nonquery statuses are returned without accepting unexpected bytes',
    () async {
      var status = 0;
      final channel = _Channel(
        (method, args) =>
            method == 'command' ? {'status': status, 'bytes': null} : null,
      );
      final port = _port(channel);
      await port.open(_key());
      for (status = 0; status <= 7; status++) {
        expect(await port.flush(), status);
      }
      await port.close();
    },
  );

  for (final malformed in [
    null,
    <String, Object?>{},
    {'status': 0},
    {'status': -1, 'bytes': null},
    {'status': 8, 'bytes': null},
    {'status': true, 'bytes': null},
    {
      'status': 0,
      'bytes': <int>[1],
    },
    {'status': 0, 'bytes': Uint8List(0)},
    {'status': 0, 'bytes': null, 'extra': 1},
  ]) {
    test('malformed outer status/shape fails closed: $malformed', () async {
      final channel = _Channel(
        (method, args) => method == 'command' ? malformed : null,
      );
      final port = _port(channel);
      await port.open(_key());
      await expectLater(port.flush(), throwsFormatException);
      await expectLater(port.flush(), throwsStateError);
      await port.close();
    });
  }

  test(
    'query parses owned bounded copy while readonly codec bytes stay borrowed',
    () async {
      final borrowed = _reply(
        rows: [
          ('generated', 42, [7, 8]),
        ],
      ).asUnmodifiableView();
      final snapshot = Uint8List.fromList(borrowed);
      final channel = _Channel(
        (method, args) =>
            method == 'command' ? {'status': 0, 'bytes': borrowed} : null,
      );
      final port = _port(channel);
      await port.open(_key());
      final reply = await port.query(_cookie(), ExperimentalIndexQuery());
      expect(reply.status, 0);
      expect(reply.rows.single.id, 'generated');
      expect(reply.rows.single.payload, [7, 8]);
      expect(borrowed, snapshot);
      await port.close();
    },
  );

  test(
    'query preserves inner failure status only with no partial rows',
    () async {
      final channel = _Channel(
        (method, args) => method == 'command'
            ? {'status': 0, 'bytes': _reply(status: 5)}
            : null,
      );
      final port = _port(channel);
      await port.open(_key());
      final reply = await port.query(_cookie(), ExperimentalIndexQuery());
      expect(reply.status, 5);
      expect(reply.rows, isEmpty);
      expect(reply.more, isFalse);
      await port.close();
    },
  );

  for (final bytes in [
    null,
    Uint8List(11),
    Uint8List(524289),
    Uint8List.fromList([..._reply(), 1]),
    _reply(
      status: 5,
      rows: [
        ('partial', 42, [1]),
      ],
    ),
  ]) {
    test(
      'query rejects missing/over-budget/truncated/trailing/partial reply ${bytes?.length}',
      () async {
        final channel = _Channel(
          (method, args) =>
              method == 'command' ? {'status': 0, 'bytes': bytes} : null,
        );
        final port = _port(channel);
        await port.open(_key());
        await expectLater(
          port.query(_cookie(), ExperimentalIndexQuery()),
          throwsFormatException,
        );
        await port.close();
      },
    );
  }

  for (final status in [1, 2, 3, 4, 5, 6, 7]) {
    test(
      'query preserves outer native status$status without provisional rows',
      () async {
        final channel = _Channel(
          (method, args) =>
              method == 'command' ? {'status': status, 'bytes': null} : null,
        );
        final port = _port(channel);
        await port.open(_key());
        final reply = await port.query(_cookie(), ExperimentalIndexQuery());
        expect(reply.status, status);
        expect(reply.rows, isEmpty);
        expect(reply.more, false);
        await port.close();
      },
    );
  }
  test('outer failure with provisional bytes is refused', () async {
    final channel = _Channel(
      (method, args) => method == 'command'
          ? {
              'status': 4,
              'bytes': _reply(
                rows: [
                  ('partial', 42, [7]),
                ],
              ),
            }
          : null,
    );
    final port = _port(channel);
    await port.open(_key());
    await expectLater(
      port.query(_cookie(), ExperimentalIndexQuery()),
      throwsFormatException,
    );
    await port.close();
  });
  test(
    'revocation wipes registered key immediately and joins a late open reply',
    () async {
      final entered = Completer<void>(), gate = Completer<Object?>();
      Uint8List? owned;
      final channel = _Channel((method, args) {
        if (method == 'open') {
          owned = args['key'] as Uint8List;
          entered.complete();
          return gate.future;
        }
        return null;
      });
      final port = _port(channel);
      final opening = expectLater(port.open(_key()), throwsStateError);
      await entered.future;
      port.revoke();
      expect(owned, everyElement(0));
      var done = false;
      final closing = port.close()..then((_) => done = true);
      expect(identical(closing, port.close()), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(channel.calls.map((c) => c.$1), ['claimHandle', 'open', 'close']);
      expect(done, isFalse);
      gate.complete(null);
      await opening;
      await closing;
      expect(done, isTrue);
    },
  );

  test('close sends stop first, wipes command packets and waits for late codec bytes', () async {
    final entered = Completer<void>(), gate = Completer<Object?>();
    Uint8List? ownedCookie, ownedQuery;
    final channel = _Channel((method, args) {
      if (method == 'command') {
        ownedCookie = args['first'] as Uint8List;
        ownedQuery = args['second'] as Uint8List;
        entered.complete();
        return gate.future;
      }
      return null;
    });
    final port = _port(channel);
    await port.open(_key());
    final query = expectLater(
      port.query(_cookie(), ExperimentalIndexQuery()),
      throwsStateError,
    );
    await entered.future;
    var done = false;
    final close = port.close()..then((_) => done = true);
    expect(ownedCookie, everyElement(0));
    expect(ownedQuery, everyElement(0));
    await Future<void>.delayed(Duration.zero);
    expect(channel.calls.last.$1, 'close');
    expect(done, isFalse);
    gate.complete({
      'status': 0,
      'bytes': _reply(
        rows: [
          ('late', 42, [7]),
        ],
      ),
    });
    await query;
    await close;
    expect(done, isTrue);
  });

  test('failed close retains one-shot owner and exact retry handle', () async {
    var closes = 0;
    final channel = _Channel((method, args) {
      if (method == 'close' && ++closes == 1) {
        throw PlatformException(code: 'index_cleanup_pending');
      }
      return _normal(method, args);
    });
    final port = _port(channel);
    await port.open(_key());
    final handle = channel.calls.firstWhere((c) => c.$1 == 'open').$2['handle'];
    await expectLater(port.close(), throwsA(isA<PlatformException>()));
    final replacement = _key();
    await expectLater(port.open(replacement), throwsStateError);
    expect(replacement, everyElement(0));
    await expectLater(port.flush(), throwsStateError);
    await port.close();
    await port.close();
    expect(closes, 2);
    expect(channel.calls.where((c) => c.$1 != 'claimHandle').every((c) => c.$2['handle'] == handle), isTrue);
  });

  test('failed native close still waits for an outstanding data reply before retry', () async {
    final entered = Completer<void>(), gate = Completer<Object?>();
    var closes = 0;
    final channel = _Channel((method, args) {
      if (method == 'command') {
        entered.complete();
        return gate.future;
      }
      if (method == 'close' && ++closes == 1) {
        throw PlatformException(code: 'index_cleanup_pending');
      }
      return null;
    });
    final port = _port(channel);
    await port.open(_key());
    final operation = expectLater(port.flush(), throwsStateError);
    await entered.future;
    var settled = false;
    final closing = expectLater(port.close(), throwsA(isA<PlatformException>()))
      ..then((_) => settled = true);
    await Future<void>.delayed(Duration.zero);
    expect(settled, isFalse);
    gate.completeError(PlatformException(code: 'cancelled'));
    await operation;
    await closing;
    await port.close();
    expect(closes, 2);
  });

  for (final nativeFailure in [false, true]) {
    testWidgets(
      'lost old codec reply remains retryable after native close failure=$nativeFailure',
      (tester) async {
        final entered = Completer<void>(), gate = Completer<Object?>();
        var closes = 0;
        final channel = _Channel((method, args) {
          if (method == 'command') {
            entered.complete();
            return gate.future;
          }
          if (method == 'close' && ++closes == 1 && nativeFailure) {
            throw PlatformException(code: 'index_cleanup_pending');
          }
          return null;
        });
        final port = _port(channel);
        await port.open(_key());
        final operation = expectLater(port.flush(), throwsStateError);
        await entered.future;
        var reported = false;
        final first = expectLater(
          port.close(),
          throwsA(
            nativeFailure ? isA<PlatformException>() : isA<TimeoutException>(),
          ),
        )..then((_) => reported = true);
        await tester.pump();
        expect(reported, false);
        await tester.pump(const Duration(seconds: 7));
        await first;
        expect(reported, true);
        expect(closes, 1);
        await expectLater(port.flush(), throwsStateError);
        final retry = port.close();
        await tester.pump();
        expect(closes, 2);
        gate.completeError(PlatformException(code: 'late_old_reply'));
        await tester.pump();
        await operation;
        await retry;
        await port.close();
        expect(closes, 2);
        expect(
          channel.calls.where((call) => call.$1 != 'claimHandle').every(
            (call) => call.$2['handle'] == channel.calls.firstWhere((c) => c.$1 == 'open').$2['handle'],
          ),
          true,
        );
      },
    );
  }
  testWidgets(
    'lost native close acknowledgement reports timeout without losing retry',
    (tester) async {
      final oldClose = Completer<Object?>();
      var closes = 0;
      final channel = _Channel(
        (method, args) => method == 'close' && ++closes == 1
            ? oldClose.future
            : _normal(method, args),
      );
      final port = _port(channel);
      await port.open(_key());
      final first = expectLater(port.close(), throwsA(isA<TimeoutException>()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 7));
      await first;
      await port.close();
      expect(closes, 2);
      oldClose.complete(null);
      await tester.pump();
    },
  );
  test('old late callbacks cannot stop a different instance handle', () async {
    final firstOpen = Completer<Object?>(), entered = Completer<void>();
    var opens = 0;
    final channel = _Channel((method, args) {
      if (method == 'open' && ++opens == 1) {
        entered.complete();
        return firstOpen.future;
      }
      return _normal(method, args);
    });
    final old = _port(channel);
    final opening = expectLater(old.open(_key()), throwsStateError);
    await entered.future;
    final close = old.close();
    final fresh = _port(channel);
    await fresh.open(_key());
    final freshHandle = channel.calls.last.$2['handle'];
    firstOpen.complete(null);
    await opening;
    await close;
    expect(await fresh.flush(), 0);
    expect(
      channel.calls
          .where((c) => c.$1 == 'close')
          .every((c) => c.$2['handle'] != freshHandle),
      isTrue,
    );
    await fresh.close();
  });

  test(
    'close and revoke before open are local only and reject/wipe later key',
    () async {
      final channel = _Channel(_normal), port = _port(channel);
      port.revoke();
      await port.close();
      await port.close();
      final key = _key();
      await expectLater(port.open(key), throwsStateError);
      expect(key, everyElement(0));
      expect(channel.calls, isEmpty);
    },
  );

  test('claim is bound and key-free before the exact known-handle key transfer', () async {
    const issued = 'abcdef12345678900000000000000001';
    final channel = _Channel(_normal, claim: (args) {
      expect(args.keys.toSet(), {'enrollment', 'store'});
      expect(args['enrollment'], _enrollment);
      expect(args['store'], _store());
      return issued;
    });
    final port = _port(channel), key = _key();
    await port.open(key);
    expect(key, everyElement(0));
    expect(channel.calls.map((c) => c.$1), ['claimHandle', 'open']);
    expect(channel.calls.last.$2['handle'], issued);
    expect(channel.calls.last.$2['key'] as Uint8List, everyElement(0));
    await port.close();
  });

  for (final invalid in [null, true, '', '0' * 32, 'A' * 32, '1' * 31, '1' * 33]) {
    test('malformed native claim fails locally without open/close: $invalid', () async {
      final channel = _Channel(_normal, claim: (_) => invalid);
      final port = _port(channel), key = _key();
      await expectLater(port.open(key), throwsStateError);
      await port.close();
      expect(key, everyElement(0));
      expect(channel.calls.map((c) => c.$1), ['claimHandle']);
    });
  }

  test('unsupported old native claim protocol fails closed before key transfer', () async {
    final channel = _Channel(_normal, claim: (_) => throw MissingPluginException('old native'));
    final port = _port(channel), key = _key();
    await expectLater(port.open(key), throwsStateError);
    await port.close();
    expect(key, everyElement(0));
    expect(channel.calls.map((c) => c.$1), ['claimHandle']);
  });

  test('close during claim waits locally and a late handle can never send a key', () async {
    final entered = Completer<void>(), gate = Completer<Object?>();
    final channel = _Channel(_normal, claim: (_) {
      entered.complete();
      return gate.future;
    });
    final port = _port(channel), key = _key();
    final opening = expectLater(port.open(key), throwsStateError);
    expect(key, everyElement(0));
    await entered.future;
    port.revoke();
    var done = false;
    final closing = port.close()..then((_) => done = true);
    expect(identical(closing, port.close()), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(done, isFalse);
    expect(channel.calls.map((c) => c.$1), ['claimHandle']);
    gate.complete('1234567890abcdef0000000000000001');
    await opening;
    await closing;
    expect(done, isTrue);
    expect(channel.calls.map((c) => c.$1), ['claimHandle']);
  });

  testWidgets('lost claim times out locally and late reply cannot open after replacement', (tester) async {
    final lost = Completer<Object?>();
    var claims = 0;
    const freshHandle = '1234567890abcdef0000000000000002';
    final channel = _Channel(_normal, claim: (_) => ++claims == 1 ? lost.future : freshHandle);
    final old = _port(channel), key = _key();
    final opening = expectLater(old.open(key), throwsStateError);
    await tester.pump();
    await tester.pump(const Duration(seconds: 7));
    await opening;
    await old.close();
    expect(key, everyElement(0));
    expect(channel.calls.map((c) => c.$1), ['claimHandle']);
    final fresh = _port(channel);
    await fresh.open(_key());
    lost.complete('1234567890abcdef0000000000000001');
    await tester.pump();
    expect(channel.calls.where((c) => c.$1 == 'open').single.$2['handle'], freshHandle);
    expect(await fresh.flush(), 0);
    await fresh.close();
    expect(channel.calls.where((c) => c.$1 == 'close').single.$2['handle'], freshHandle);
  });

  test('replacement survives a cancelled old claim without any old native close', () async {
    final gate = Completer<Object?>(), entered = Completer<void>();
    var claims = 0;
    const freshHandle = '1234567890abcdef0000000000000002';
    final channel = _Channel(_normal, claim: (_) {
      if (++claims == 1) {
        entered.complete();
        return gate.future;
      }
      return freshHandle;
    });
    final old = _port(channel);
    final opening = expectLater(old.open(_key()), throwsStateError);
    await entered.future;
    final closing = old.close();
    final fresh = _port(channel);
    await fresh.open(_key());
    gate.complete('1234567890abcdef0000000000000001');
    await opening;
    await closing;
    expect(channel.calls.where((c) => c.$1 == 'close'), isEmpty);
    expect(channel.calls.where((c) => c.$1 == 'open').single.$2['handle'], freshHandle);
    expect(await fresh.flush(), 0);
    await fresh.close();
  });

  test('actual Flutter codec channel uses exact new namespace and no handler replacement', () async {
    const channel = MethodChannel(
      ExperimentalAndroidPersistentIndex.channelName,
    );
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'claimHandle') return '1234567890abcdef0000000000000001';
      return call.method == 'command' ? {'status': 0, 'bytes': null} : null;
    });
    try {
      final port = ExperimentalAndroidPersistentIndex(
        enrollment: _enrollment,
        storeId: _store(),
      );
      await port.open(_key());
      expect(await port.flush(), 0);
      await port.close();
      expect(channel.name, 'docsafe.experimental.index');
      expect(calls.map((c) => c.method), ['claimHandle', 'open', 'command', 'close']);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
}
