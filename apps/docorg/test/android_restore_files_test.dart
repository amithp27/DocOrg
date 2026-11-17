import 'dart:async';

import 'package:docorg/dev/experimental_android_restore_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_archive_export.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  late MethodChannel channel;
  late List<ExperimentalAndroidRestoreFiles> pairs;
  late List<String> calls;
  late Map<String, String> roles;
  late Uint8List keyBytes, archiveBytes;
  String? keyToken, archiveToken;
  var current = true,
      selected = true,
      malformed = false,
      failInterrupt = false,
      failClose = false,
      missingClose = false,
      failBind = false,
      failChoose = false;
  Object? badLength;
  Uint8List? badKey, badFrame;
  int offset = 0;
  Completer<void>? chooseWait, bindWait, keyWait, archiveWait;
  late Completer<void> choosing, binding, keyReading, archiveReading;
  Future<Object?> native(MethodCall call) async {
    calls.add(call.method);
    final args = call.arguments as Map;
    if (call.method == 'bindArchive') {
      expect(args.keys, ['archive']);
      expect(roles[args['archive']], 'archive');
      if (!binding.isCompleted) binding.complete();
      await bindWait?.future;
      if (failBind) throw PlatformException(code: 'scope_unavailable');
      return {'archive': malformed ? 'wrong' : args['archive']};
    }
    if (call.method == 'bindKey') {
      expect(args.keys, ['key']);
      expect(roles[args['key']], 'key');
      if (!binding.isCompleted) binding.complete();
      await bindWait?.future;
      if (failBind) throw PlatformException(code: 'scope_unavailable');
      return {'key': malformed ? 'wrong' : args['key']};
    }
    if (call.method == 'bindInputs') {
      expect(args.keys, unorderedEquals(['key', 'archive']));
      expect(roles[args['key']], 'key');
      expect(roles[args['archive']], 'archive');
      if (!binding.isCompleted) binding.complete();
      await bindWait?.future;
      if (failBind) throw PlatformException(code: 'scope_unavailable');
      return {
        'key': malformed ? 'wrong' : args['key'],
        'archive': args['archive'],
      };
    }
    expect(args.keys, ['capability']);
    final token = args['capability'] as String;
    expect(token, matches(RegExp(r'^[0-9a-f]{32}$')));
    switch (call.method) {
      case 'chooseKey':
      case 'chooseArchive':
        final role = call.method == 'chooseKey' ? 'key' : 'archive';
        roles[token] = role;
        if (role == 'key') {
          keyToken = token;
        } else {
          archiveToken = token;
        }
        if (!choosing.isCompleted) choosing.complete();
        await chooseWait?.future;
        if (failChoose) throw PlatformException(code: 'selection_failed');
        return {
          'capability': malformed ? 'wrong' : token,
          'selected': selected,
        };
      case 'readKey':
        expect(roles[token], 'key');
        if (!keyReading.isCompleted) keyReading.complete();
        await keyWait?.future;
        return badKey ?? keyBytes;
      case 'openArchive':
        expect(roles[token], 'archive');
        return badLength ?? archiveBytes.length;
      case 'readArchive':
        if (!archiveReading.isCompleted) archiveReading.complete();
        await archiveWait?.future;
        if (badFrame != null) return badFrame;
        if (offset == archiveBytes.length) return null;
        final end = (offset + 65536).clamp(0, archiveBytes.length),
            bytes = Uint8List.fromList(archiveBytes.sublist(offset, end));
        offset = end;
        return bytes;
      case 'interrupt':
        if (missingClose) throw MissingPluginException();
        if (failInterrupt) throw PlatformException(code: 'cleanup_required');
        return null;
      case 'close':
        if (missingClose) throw MissingPluginException();
        if (failClose) throw PlatformException(code: 'cleanup_required');
        roles.remove(token);
        return null;
      default:
        throw PlatformException(code: 'unexpected');
    }
  }

  setUp(() {
    channel = MethodChannel('docsafe.test.restore.${sequence++}');
    pairs = [];
    calls = [];
    roles = {};
    keyBytes = Uint8List(159)..fillRange(0, 159, 9);
    archiveBytes = Uint8List(70003)..fillRange(0, 70003, 7);
    keyToken = null;
    archiveToken = null;
    current = true;
    selected = true;
    malformed = false;
    failInterrupt = false;
    failClose = false;
    missingClose = false;
    failBind = false;
    failChoose = false;
    badLength = null;
    badKey = null;
    badFrame = null;
    offset = 0;
    chooseWait = null;
    bindWait = null;
    keyWait = null;
    archiveWait = null;
    choosing = Completer<void>();
    binding = Completer<void>();
    keyReading = Completer<void>();
    archiveReading = Completer<void>();
    messenger.setMockMethodCallHandler(channel, native);
  });
  tearDown(() async {
    failClose = false;
    failInterrupt = false;
    missingClose = false;
    messenger.setMockMethodCallHandler(channel, native);
    for (final pair in pairs) {
      await pair.close();
    }
    for (final held in [chooseWait, bindWait, keyWait, archiveWait]) {
      if (held?.isCompleted == false) held!.complete();
    }
    await Future<void>.delayed(Duration.zero);
    messenger.setMockMethodCallHandler(channel, null);
  });
  ExperimentalAndroidRestoreFiles make({
    bool keyOnly = false,
    bool archiveOnly = false,
  }) {
    final pair = ExperimentalAndroidRestoreFiles(
      keyOnly: keyOnly,
      archiveOnly: archiveOnly,
      channel: channel,
      isCurrent: () => current,
    );
    pairs.add(pair);
    return pair;
  }

  Future<
    (
      ExperimentalAndroidRestoreFiles,
      ExperimentalAndroidRestoreKey,
      ExperimentalAndroidRestoreArchive,
    )
  >
  prepare() async {
    final pair = make(),
        key = (await pair.chooseKey())!,
        archive = (await pair.chooseArchive())!;
    return (pair, key, archive);
  }

  Future<void> revoke(String token) async {
    final done = Completer<void>();
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('revoked', token),
      ),
      (_) => done.complete(),
    );
    await done.future;
  }

  test('password archive mode selects and binds one file without any key capability', () async {
    final pair = make(archiveOnly: true);
    await expectLater(pair.chooseKey(), throwsStateError);
    final archive = (await pair.chooseArchive())!;
    final chunks = await archive.read().toList();
    expect(chunks.expand((c) => c).toList(), archiveBytes);
    expect(calls.where((c) => c == 'chooseArchive'), hasLength(1));
    expect(calls.where((c) => c == 'bindArchive'), hasLength(1));
    expect(calls, isNot(contains('chooseKey')));
    expect(calls, isNot(contains('bindInputs')));
    expect(keyToken, isNull);
  });

  test(
    'password archive mode refuses a foreign bind reply before reading',
    () async {
      final pair = make(archiveOnly: true);
      final archive = (await pair.chooseArchive())!;
      malformed = true;
      await expectLater(archive.read().toList(), throwsFormatException);
      expect(calls, isNot(contains('openArchive')));
    },
  );

  test('password archive mode rejects an over-budget file before allocating its bytes', () async {
    final pair = make(archiveOnly: true);
    final archive = (await pair.chooseArchive())!;
    badLength =
        ExperimentalArchiveExport.maxBytes +
        ExperimentalPasswordBackupHeader.maxEncodedBytes +
        1;
    await expectLater(archive.read().toList(), throwsFormatException);
    expect(calls, isNot(contains('readArchive')));
  });

  test('key-only and password archive-only modes cannot be mixed', () {
    expect(
      () => ExperimentalAndroidRestoreFiles(
        keyOnly: true,
        archiveOnly: true,
        channel: channel,
        isCurrent: () => true,
      ),
      throwsArgumentError,
    );
    expect(calls, isEmpty);
  });

  test('pair selects before binding and returns owned key plus bounded exact archive', () async {
    final (pair, key, archive) = await prepare();
    expect(calls, ['chooseKey', 'chooseArchive']);
    expect(keyToken, isNot(archiveToken));
    final copied = await key.read();
    expect(copied, keyBytes);
    expect(identical(copied, keyBytes), isFalse);
    expect(calls.where((c) => c == 'bindInputs'), hasLength(1));
    await key.close();
    expect(copied, everyElement(0));
    expect(keyBytes, everyElement(9));
    final chunks = await archive.read().toList();
    expect(chunks.map((c) => c.length), [65536, 4467]);
    expect(chunks.expand((c) => c).toList(), archiveBytes);
    expect(calls.where((c) => c == 'bindInputs'), hasLength(1));
    await pair.close();
    expect(roles, isEmpty);
  });
  test(
    'one active pair per messenger and channel until all roles close',
    () async {
      final (pair, key, archive) = await prepare();
      final other = make();
      await expectLater(other.chooseKey(), throwsStateError);
      await key.close();
      await expectLater(other.chooseKey(), throwsStateError);
      await archive.close();
      expect(await other.chooseKey(), isNotNull);
      await pair.close();
    },
  );
  test('same key and archive selections are each single use', () async {
    final (pair, key, archive) = await prepare();
    await expectLater(pair.chooseKey(), throwsStateError);
    await expectLater(pair.chooseArchive(), throwsStateError);
    await key.read();
    expect(key.read, throwsStateError);
    await archive.read().drain<void>();
    expect(archive.read, throwsStateError);
  });
  test(
    'archive choice requires a selected live key and performs no fallback',
    () async {
      final pair = make();
      await expectLater(pair.chooseArchive(), throwsStateError);
      expect(calls, isEmpty);
      selected = false;
      expect(await pair.chooseKey(), isNull);
      await expectLater(pair.chooseArchive(), throwsStateError);
    },
  );
  test(
    'cancelled key chooser releases exact owner before replacement',
    () async {
      selected = false;
      final pair = make();
      expect(await pair.chooseKey(), isNull);
      expect(roles, isEmpty);
      selected = true;
      expect(await make().chooseKey(), isNotNull);
    },
  );
  test(
    'malformed or failed selection joins native cleanup without secret IO',
    () async {
      malformed = true;
      await expectLater(make().chooseKey(), throwsFormatException);
      expect(roles, isEmpty);
      malformed = false;
      failChoose = true;
      await expectLater(make().chooseKey(), throwsA(isA<PlatformException>()));
      expect(roles, isEmpty);
      expect(calls, isNot(contains('readKey')));
    },
  );
  test(
    'initial missing handler is unallocated without a fallback or stuck broker',
    () async {
      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(
        make().chooseKey(),
        throwsA(isA<MissingPluginException>()),
      );
      messenger.setMockMethodCallHandler(channel, native);
      expect(await make().chooseKey(), isNotNull);
    },
  );
  test(
    'missing cleanup handler after a cancelled selection retains owner',
    () async {
      selected = false;
      missingClose = true;
      await expectLater(
        make().chooseKey(),
        throwsA(isA<ExperimentalAndroidRestoreCleanupRequired>()),
      );
      await expectLater(make().chooseKey(), throwsStateError);
      missingClose = false;
      await pairs.first.close();
      selected = true;
      expect(await make().chooseKey(), isNotNull);
    },
  );
  test('failed close retains pair admission until exact retry', () async {
    final (pair, _, _) = await prepare();
    failClose = true;
    await expectLater(pair.close(), throwsA(isA<PlatformException>()));
    await expectLater(make().chooseKey(), throwsStateError);
    failClose = false;
    await pair.close();
    expect(await make().chooseKey(), isNotNull);
  });
  test('close wipes returned key synchronously before native cleanup acknowledgment', () async {
    final (pair, key, _) = await prepare();
    final copy = await key.read();
    failInterrupt = true;
    final closing = pair.close();
    expect(copy, everyElement(0));
    await expectLater(closing, throwsA(isA<PlatformException>()));
    failInterrupt = false;
    await pair.close();
    expect(roles, isEmpty);
  });
  test('scope revocation wipes an owned successful key reply', () async {
    final (_, key, _) = await prepare();
    final copy = await key.read();
    await revoke(keyToken!);
    expect(copy, everyElement(0));
    expect(key.read, throwsStateError);
    expect(keyBytes, everyElement(9));
  });
  test('wrong-role revocation cannot close or wipe the current key', () async {
    final (_, key, _) = await prepare();
    final copy = await key.read();
    await revoke('ffffffffffffffffffffffffffffffff');
    expect(copy, everyElement(9));
  });
  test('held chooser joins native interrupt without waiting for lost selection reply', () async {
    chooseWait = Completer<void>();
    final pair = make(), pending = pair.chooseKey();
    final rejected = expectLater(pending, throwsStateError);
    await choosing.future;
    await pair.cancelKeySelection();
    await rejected;
    expect(roles, isEmpty);
    chooseWait!.complete();
    await Future<void>.delayed(Duration.zero);
    chooseWait = null;
    expect(await make().chooseKey(), isNotNull);
  });
  test('held binding joins cancellation; late binding cannot revive replacement pair', () async {
    final (pair, key, _) = await prepare();
    bindWait = Completer<void>();
    final pending = key.read();
    final rejected = expectLater(pending, throwsStateError);
    await binding.future;
    await pair.close();
    await rejected;
    expect(roles, isEmpty);
    expect(await make().chooseKey(), isNotNull);
    bindWait!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(calls, isNot(contains('readKey')));
  });
  test(
    'held key reply joins cancellation before individual reply returns',
    () async {
      final (pair, key, _) = await prepare();
      keyWait = Completer<void>();
      final pending = key.read();
      final rejected = expectLater(pending, throwsStateError);
      await keyReading.future;
      await pair.close();
      await rejected;
      expect(roles, isEmpty);
      expect(keyBytes, everyElement(9));
      keyWait!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(keyBytes, everyElement(9));
    },
  );
  test('binding failure is never retried by key or archive', () async {
    final (_, key, archive) = await prepare();
    failBind = true;
    await expectLater(key.read(), throwsA(isA<PlatformException>()));
    await expectLater(
      archive.read().drain<void>(),
      throwsA(isA<PlatformException>()),
    );
    expect(calls.where((c) => c == 'bindInputs'), hasLength(1));
    expect(calls, isNot(contains('readKey')));
  });
  test(
    'malformed binding is not retried or treated as authentication',
    () async {
      final (_, key, archive) = await prepare();
      malformed = true;
      await expectLater(key.read(), throwsFormatException);
      await expectLater(archive.read().drain<void>(), throwsFormatException);
      expect(calls.where((call) => call == 'bindInputs'), hasLength(1));
      expect(calls, isNot(contains('readKey')));
    },
  );
  test('failed interrupt keeps held read and replacement admission owned until retry', () async {
    final (pair, key, _) = await prepare();
    keyWait = Completer<void>();
    final reading = key.read(), failed = expectLater(reading, throwsStateError);
    await keyReading.future;
    failInterrupt = true;
    await expectLater(pair.close(), throwsA(isA<PlatformException>()));
    await expectLater(make().chooseKey(), throwsStateError);
    failInterrupt = false;
    await pair.close();
    await failed;
    keyWait!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(keyBytes, everyElement(9));
    expect(calls.where((c) => c == 'readKey'), hasLength(1));
  });
  for (final size in [0, 158, 160, 65537]) {
    test(
      'invalid key frame length $size rejects before giving caller any bytes',
      () async {
        final (_, key, _) = await prepare();
        badKey = Uint8List(size);
        await expectLater(key.read(), throwsFormatException);
        expect(keyBytes, everyElement(9));
      },
    );
  }
  for (final length in <Object>[
    58,
    59.0,
    '59',
    ExperimentalArchiveExport.maxBytes + 1,
  ]) {
    test(
      'invalid archive declared length $length rejects without body reads',
      () async {
        final (_, _, archive) = await prepare();
        badLength = length;
        await expectLater(archive.read().drain<void>(), throwsFormatException);
        expect(calls, isNot(contains('readArchive')));
      },
    );
  }
  test(
    'empty oversized truncated and trailing archive frames cannot complete',
    () async {
      for (final mode in ['empty', 'oversized', 'truncated', 'trailing']) {
        final (pair, _, archive) = await prepare();
        offset = 0;
        badFrame = mode == 'empty'
            ? Uint8List(0)
            : mode == 'oversized'
            ? Uint8List(65537)
            : null;
        badLength = mode == 'truncated'
            ? archiveBytes.length + 1
            : mode == 'trailing'
            ? archiveBytes.length - 1
            : null;
        await expectLater(archive.read().drain<void>(), throwsFormatException);
        await pair.close();
      }
    },
  );
  test(
    'held archive read cannot yield a late frame after cancellation',
    () async {
      final (pair, _, archive) = await prepare();
      archiveWait = Completer<void>();
      final pending = archive.read().toList(),
          rejected = expectLater(archive.read, throwsStateError);
      await rejected;
      final failed = expectLater(pending, throwsStateError);
      await archiveReading.future;
      await pair.close();
      await failed;
      archiveWait!.complete();
      await Future<void>.delayed(Duration.zero);
    },
  );
  test('early archive consumer cancellation interrupts source but retains pair until close', () async {
    final (pair, _, archive) = await prepare();
    await archive.read().take(1).drain<void>();
    expect(calls, contains('interrupt'));
    await expectLater(make().chooseKey(), throwsStateError);
    await pair.close();
    expect(await make().chooseKey(), isNotNull);
  });
  test('stale action refuses new selection before allocating any native capability', () async {
    current = false;
    await expectLater(make().chooseKey(), throwsStateError);
    expect(calls, isEmpty);
  });
  for (final cancel in [false, true]) {
    test(
      'readonly codec key frame is copied and late rejection is safe; cancel=$cancel',
      () async {
        const codec = StandardMethodCodec();
        final entered = Completer<void>(), release = Completer<void>();
        ByteData? borrowed;
        messenger.setMockMessageHandler(channel.name, (data) async {
          final call = codec.decodeMethodCall(data!),
              args = call.arguments as Map;
          Object? reply;
          if (call.method == 'chooseKey' || call.method == 'chooseArchive') {
            reply = {'capability': args['capability'], 'selected': true};
          } else if (call.method == 'bindInputs') {
            reply = {'key': args['key'], 'archive': args['archive']};
          } else if (call.method == 'readKey') {
            entered.complete();
            if (cancel) await release.future;
            reply = keyBytes;
          }
          final frame = codec.encodeSuccessEnvelope(reply),
              readonly = ByteData.sublistView(
                Uint8List.sublistView(frame).asUnmodifiableView(),
              );
          if (reply is Uint8List) borrowed = readonly;
          return readonly;
        });
        final (pair, key, _) = await prepare();
        final pending = key.read();
        await entered.future;
        if (cancel) {
          final failed = expectLater(pending, throwsStateError);
          await pair.close();
          await failed;
          release.complete();
          await Future<void>.delayed(Duration.zero);
        } else {
          final copy = await pending;
          expect(copy, keyBytes);
          await pair.close();
          expect(copy, everyElement(0));
        }
        expect(codec.decodeEnvelope(borrowed!), keyBytes);
        expect(keyBytes, everyElement(9));
      },
    );
  }
  test(
    'key-only binding reads a selected key without archive or old root',
    () async {
      final pair = make(keyOnly: true), key = (await pair.chooseKey())!;
      final bytes = await key.read();
      expect(bytes, keyBytes);
      expect(calls, contains('bindKey'));
      expect(calls, isNot(contains('bindInputs')));
      expect(calls, isNot(contains('chooseArchive')));
      await pair.close();
      expect(bytes, everyElement(0));
    },
  );
  test('key-only owner refuses archive selection but keeps its selected key usable', () async {
    final pair = make(keyOnly: true), key = (await pair.chooseKey())!;
    await expectLater(pair.chooseArchive(), throwsStateError);
    expect(await key.read(), keyBytes);
  });
  test(
    'key-only binding validates exact reply before reading secret',
    () async {
      final pair = make(keyOnly: true), key = (await pair.chooseKey())!;
      malformed = true;
      await expectLater(key.read(), throwsFormatException);
      expect(calls, isNot(contains('readKey')));
      await pair.close();
    },
  );
  test(
    'lost key-only bind cannot delay joined cancellation or expose late key',
    () async {
      final pair = make(keyOnly: true), key = (await pair.chooseKey())!;
      bindWait = Completer<void>();
      final pending = key.read(),
          rejected = expectLater(pending, throwsStateError);
      await binding.future;
      await pair.close();
      await rejected;
      bindWait!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(calls, isNot(contains('readKey')));
    },
  );
}
