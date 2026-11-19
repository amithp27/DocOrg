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
    '10000 native inventory rows stream in128-row pages with exact cleanup',
    () async {
      var offset = 0, closes = 0, pages = 0;
      Map<String, Object> page() {
        pages++;
        final end = (offset + 128).clamp(0, 10000);
        final rows = [
          for (var i = offset; i < end; i++)
            {'id': (i + 1).toRadixString(16).padLeft(32, '0'), 'length': i % 4},
        ];
        offset = end;
        return {'rows': rows, 'done': offset == 10000};
      }

      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'enumerateNamespace' ||
            call.method == 'nextEnumeration') {
          return page();
        }
        if (call.method == 'closeEnumeration') closes++;
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      final rows = await store.enumerateObjects().toList();
      expect(rows, hasLength(10000));
      expect(pages, 79);
      expect(closes, 1);
      expect(
        rows.map((e) => e.id.toList().toString()).toSet(),
        hasLength(10000),
      );
      expect(rows.first.length, 0);
      expect(rows.last.length, 3);
      await store.close();
    },
  );
  test(
    'failed inventory close blocks ordinary IO until full native close joins',
    () async {
      var releases = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'enumerateNamespace') {
          return {'rows': [], 'done': true};
        }
        if (call.method == 'closeEnumeration') {
          releases++;
          throw PlatformException(code: 'generated_close_pending');
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      await expectLater(
        store.enumerateObjects().drain<void>(),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(store.readHead(), throwsStateError);
      await expectLater(
        store.installObject(_id(), const Stream.empty()),
        throwsStateError,
      );
      expect(releases, 1);
      await store.close();
    },
  );
  test(
    'duplicate across pages and empty continuation refuse incomplete inventory',
    () async {
      for (final empty in [false, true]) {
        var closes = 0;
        final row = {'id': '00000000000000000000000000000003', 'length': 0};
        messenger.setMockMethodCallHandler(_channel, (call) async {
          if (call.method == 'create') {
            return {'fixture': _fixture, 'token': _token};
          }
          if (call.method == 'enumerateNamespace') {
            return {
              'rows': [row],
              'done': false,
            };
          }
          if (call.method == 'nextEnumeration') {
            return {
              'rows': empty ? [] : [row],
              'done': !empty,
            };
          }
          if (call.method == 'closeEnumeration') closes++;
          return null;
        });
        final store = await ExperimentalAndroidCiphertextStore.open();
        await expectLater(
          store.enumerateObjects().drain<void>(),
          throwsFormatException,
        );
        expect(closes, 1);
        await store.close();
      }
    },
  );
  test(
    'preservation source pins exact head and retains scope through enumeration',
    () async {
      final calls = <String>[];
      final head = Uint8List(129)..[0] = 7;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call.method);
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        expect((call.arguments as Map)['token'], _token);
        if (call.method == 'pinPreservationSource') {
          expect((call.arguments as Map)['expected'], head);
        }
        if (call.method == 'enumeratePreservation') {
          return [
            {'id': '00000000000000000000000000000003', 'length': 0},
          ];
        }
        if (call.method == 'head') return head;
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      final source = await store.openPreservationSource(head);
      expect(identical(source.storageScope, store.storageScope), isTrue);
      expect((await source.enumerateObjects().toList()).single.length, 0);
      await source.readObject(_id()).drain<void>();
      await expectLater(
        store.installObject(_id(), const Stream.empty()),
        throwsStateError,
      );
      expect(
        calls,
        containsAllInOrder([
          'pinPreservationSource',
          'enumeratePreservation',
          'openPreservationSourceRead',
          'read',
          'closeRead',
        ]),
      );
      await source.close();
      await source.close();
      await expectLater(source.readHead(), throwsStateError);
      await store.installObject(_id(), Stream.value(Uint8List(1)));
      await store.close();
    },
  );
  test(
    'fresh target owns zero-byte copy/readback until retryable finish',
    () async {
      final calls = <String>[];
      var finishes = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call.method);
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'enumerateNamespace') return [];
        if (call.method == 'finishPreservation' && ++finishes == 1) {
          throw PlatformException(code: 'uncertain_close');
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      expect(await store.enumerateObjects().toList(), isEmpty);
      final target = await store.beginPreservation();
      expect(identical(target.storageScope, store.storageScope), isTrue);
      await target.installObject(_id(), const Stream.empty());
      await target.readObject(_id()).drain<void>();
      await expectLater(store.commitHead(null, Uint8List(1)), throwsStateError);
      await expectLater(
        store.finishPreservation(),
        throwsA(isA<PlatformException>()),
      );
      await expectLater(
        store.installObject(_id(), const Stream.empty()),
        throwsStateError,
      );
      await store.finishPreservation();
      await store.finishPreservation();
      await expectLater(
        target.installObject(_id(), const Stream.empty()),
        throwsStateError,
      );
      await store.installObject(_id(), Stream.value(Uint8List(1)));
      await store.commitHead(null, Uint8List(1));
      expect(calls.where((c) => c == 'write').length, 1);
      expect(
        calls,
        containsAllInOrder([
          'beginPreservation',
          'beginPreservationWrite',
          'finishWrite',
          'openPreservationTargetRead',
          'read',
          'closeRead',
          'finishPreservation',
          'finishPreservation',
          'beginWrite',
          'write',
          'finishWrite',
          'commit',
        ]),
      );
      await store.close();
    },
  );
  for (final rows in [
    List.generate(
      4097,
      (_) => {'id': '00000000000000000000000000000003', 'length': 1},
    ),
    [
      {'id': '../escape', 'length': 1},
    ],
    [
      {'id': '00000000000000000000000000000003', 'length': 1},
      {'id': '00000000000000000000000000000003', 'length': 0},
    ],
    [
      {'id': '00000000000000000000000000000003', 'length': 262228107},
    ],
  ]) {
    test(
      'enumeration refuses malformed/over-budget native inventory ${rows.length}',
      () async {
        messenger.setMockMethodCallHandler(_channel, (call) async {
          if (call.method == 'create') {
            return {'fixture': _fixture, 'token': _token};
          }
          if (call.method == 'enumerateNamespace') return rows;
          return null;
        });
        final store = await ExperimentalAndroidCiphertextStore.open();
        await expectLater(
          store.enumerateObjects().drain<void>(),
          throwsA(anyOf(isA<FormatException>(), isA<ArgumentError>())),
        );
        await store.close();
      },
    );
  }
  for (final method in ['pinPreservationSource', 'beginPreservation']) {
    test(
      'revoked late $method reply retains cleanup and rejects capability',
      () async {
        final entered = Completer<void>(), release = Completer<void>();
        var closes = 0;
        messenger.setMockMethodCallHandler(_channel, (call) async {
          if (call.method == 'create') {
            return {'fixture': _fixture, 'token': _token};
          }
          if (call.method == method) {
            entered.complete();
            await release.future;
          }
          if (call.method == 'close' && ++closes == 1) {
            throw PlatformException(code: 'close_retry');
          }
          return null;
        });
        final store = await ExperimentalAndroidCiphertextStore.open();
        final opening = method == 'beginPreservation'
            ? store.beginPreservation()
            : store.openPreservationSource(Uint8List(129));
        final rejected = expectLater(opening, throwsStateError);
        await entered.future;
        await store.cancel();
        release.complete();
        await rejected;
        await expectLater(store.readHead(), throwsStateError);
        await expectLater(store.close(), throwsA(isA<PlatformException>()));
        await store.close();
        expect(closes, 2);
      },
    );
  }
  test('object selection freezes before deferred stream listening', () async {
    String? selected;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': _fixture, 'token': _token};
      }
      if (call.method == 'openRead') {
        selected = (call.arguments as Map)['id'] as String;
      }
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open();
    final id = _id();
    final exact = store.readObject(id);
    id[15] = 99;
    await exact.drain<void>();
    expect(selected, '00000000000000000000000000000003');
    await store.close();
  });
  test(
    'uncertain native reader open still joins exact token cleanup',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        calls.add(call.method);
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'openRead') {
          throw PlatformException(code: 'lost_open_reply');
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      await expectLater(
        store.readObject(_id()).drain<void>(),
        throwsA(isA<PlatformException>()),
      );
      expect(calls, ['create', 'openRead', 'closeRead']);
      expect(await store.readHead(), isNull);
      await store.close();
    },
  );
  for (final failedOpen in [false, true]) {
    test(
      'failed reader close blocks all replacement work after open failure=$failedOpen',
      () async {
        var closes = 0, opens = 0, heads = 0, writes = 0, commits = 0;
        messenger.setMockMethodCallHandler(_channel, (call) async {
          if (call.method == 'create') {
            return {'fixture': _fixture, 'token': _token};
          }
          if (call.method == 'openRead') {
            opens++;
            if (failedOpen) throw PlatformException(code: 'lost_open_reply');
          }
          if (call.method == 'closeRead') {
            closes++;
            throw PlatformException(code: 'uncertain_close');
          }
          if (call.method == 'head') heads++;
          if (call.method == 'beginWrite') writes++;
          if (call.method == 'commit') commits++;
          return null;
        });
        final store = await ExperimentalAndroidCiphertextStore.open();
        await expectLater(
          store.readObject(_id()).drain<void>(),
          throwsA(isA<PlatformException>()),
        );
        await expectLater(store.readHead(), throwsStateError);
        await expectLater(
          store.readObject(_id()).drain<void>(),
          throwsStateError,
        );
        var consumed = false;
        Stream<Uint8List> source() async* {
          consumed = true;
          yield Uint8List(1);
        }

        await expectLater(
          store.installObject(_id(), source()),
          throwsStateError,
        );
        await expectLater(
          store.commitHead(null, Uint8List(1)),
          throwsStateError,
        );
        expect(
          (opens, closes, heads, writes, commits, consumed),
          (1, 1, 0, 0, 0, false),
        );
        await store.close();
        await expectLater(store.readHead(), throwsStateError);
      },
    );
  }
  test(
    'cancelled late reader open closes even when the success reply is stale',
    () async {
      final entered = Completer<void>(), allow = Completer<void>();
      var closes = 0, reads = 0;
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'openRead') {
          entered.complete();
          await allow.future;
        }
        if (call.method == 'closeRead') closes++;
        if (call.method == 'read') reads++;
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      final rejected = expectLater(
        store.readObject(_id()).drain<void>(),
        throwsStateError,
      );
      await entered.future;
      await store.cancel();
      allow.complete();
      await rejected;
      expect((closes, reads), (1, 0));
      await store.close();
    },
  );
  test('enrolled store opening binds exact store ID and never falls back to scratch creation', () async {
    final storeId = Uint8List(16)..[15] = 3;
    final expected = storeId
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    var wrong = false;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call.method);
      expect(call.method, 'openEnrolledStore');
      final args = call.arguments as Map;
      expect(args['enrollment'], _fixture);
      expect(args['store'], storeId);
      expect(args['create'], isFalse);
      return {'fixture': wrong ? _fixture : expected, 'token': _token};
    });
    final opened = await ExperimentalAndroidCiphertextStore.openEnrolled(
      enrollment: _fixture,
      storeId: storeId,
      create: false,
    );
    expect(opened.fixtureId, expected);
    wrong = true;
    await expectLater(
      ExperimentalAndroidCiphertextStore.openEnrolled(
        enrollment: _fixture,
        storeId: storeId,
        create: false,
      ),
      throwsFormatException,
    );
    expect(calls, ['openEnrolledStore', 'openEnrolledStore']);
    messenger.setMockMethodCallHandler(_channel, (_) async => null);
    await opened.close();
  });
  test('native stale-session probe bypasses local guard but requires an explicit native rejection', () async {
    var result = 'session_revoked';
    var attempts = 0;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'create') {
        return {'fixture': _fixture, 'token': _token};
      }
      if (call.method == 'commit') {
        attempts++;
        if (result != 'accepted') throw PlatformException(code: result);
      }
      return null;
    });
    final store = await ExperimentalAndroidCiphertextStore.open();
    await store.cancel();
    expect(
      await store.nativeRejectsStaleCommitForProbe(Uint8List(1), Uint8List(1)),
      isTrue,
    );
    result = 'accepted';
    expect(
      await store.nativeRejectsStaleCommitForProbe(Uint8List(1), Uint8List(1)),
      isFalse,
    );
    result = 'storage_failure';
    await expectLater(
      store.nativeRejectsStaleCommitForProbe(Uint8List(1), Uint8List(1)),
      throwsA(isA<PlatformException>()),
    );
    expect(attempts, 3);
    await store.close();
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
    'ciphertext framing parts pack into full messages without changing bytes',
    () async {
      final output = <Uint8List>[];
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'create') {
          return {'fixture': _fixture, 'token': _token};
        }
        if (call.method == 'write') {
          output.add(
            Uint8List.fromList((call.arguments as Map)['bytes'] as Uint8List),
          );
        }
        return null;
      });
      final store = await ExperimentalAndroidCiphertextStore.open();
      final input = [
        for (final length in [5, 4, 24, 4, 65553, 4, 65553, 4])
          Uint8List(length)..fillRange(0, length, length % 251),
      ];
      await store.installObject(_id(), Stream.fromIterable(input));
      expect(output.map((x) => x.length), [65536, 65536, 79]);
      expect(output.expand((x) => x), input.expand((x) => x));
      output.clear();
      await store.installObject(_id(), Stream.value(Uint8List(65536 + 93)));
      expect(output.map((x) => x.length), [65536, 93]);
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
