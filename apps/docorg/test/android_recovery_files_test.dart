import 'dart:async';

import 'package:docorg/dev/experimental_android_recovery_files.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  late MethodChannel channel;
  late List<String> calls;
  late Uint8List saved;
  String? token;
  var current = true,
      selected = true,
      malformed = false,
      failInterrupt = false,
      failClose = false,
      failSave = false;
  ExperimentalRecoveryFileScope? scope;
  Completer<void>? choosing, saving, reading;
  late Completer<void> chooseEntered, saveEntered, readEntered;
  var readLength = 159;
  setUp(() {
    channel = MethodChannel('docsafe.test.recovery.file.${sequence++}');
    calls = [];
    saved = Uint8List(0);
    token = null;
    current = true;
    selected = true;
    malformed = false;
    failInterrupt = false;
    failClose = false;
    failSave = false;
    choosing = null;
    saving = null;
    reading = null;
    readLength = 159;
    chooseEntered = Completer<void>();
    saveEntered = Completer<void>();
    readEntered = Completer<void>();
    scope = (
      enrollment: '11111111111111111111111111111111',
      store: Uint8List(16)..[15] = 2,
    );
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      final args = call.arguments as Map;
      switch (call.method) {
        case 'chooseKitSource':
        case 'chooseKitDestination':
          expect(args.keys, ['destination']); // No secret/root before chooser.
          token = args['destination'] as String;
          if (!chooseEntered.isCompleted) chooseEntered.complete();
          await choosing?.future;
          return {
            'destination': malformed ? 'wrong' : token,
            'selected': selected,
          };
        case 'saveKit':
          expect(args.keys.toSet(), {
            'destination',
            'enrollment',
            'store',
            'bytes',
          });
          expect(args['enrollment'], scope!.enrollment);
          saved = Uint8List.fromList(args['bytes'] as Uint8List);
          saveEntered.complete();
          await saving?.future;
          if (failSave) throw PlatformException(code: 'unknown_write');
          return null;
        case 'readKit':
        case 'readKitBack':
          if (call.method == 'readKit') {
            expect(args['enrollment'], scope!.enrollment);
            expect(args['store'], scope!.store);
          }
          readEntered.complete();
          await reading?.future;
          return Uint8List.fromList(List.generate(readLength, (i) => i % 256));
        case 'interrupt':
          if (failInterrupt) throw PlatformException(code: 'cleanup_required');
          return null;
        case 'close':
          if (failClose) throw PlatformException(code: 'cleanup_required');
          return null;
        default:
          throw StateError('Unexpected method');
      }
    });
  });
  tearDown(() async {
    failInterrupt = false;
    failClose = false;
    await ExperimentalAndroidRecoveryFile.cancelSelection(channel: channel);
    for (final held in [choosing, saving, reading]) {
      if (held != null && !held.isCompleted) held.complete();
    }
    await Future<void>.delayed(Duration.zero);
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<ExperimentalAndroidRecoveryFile?> choose() =>
      ExperimentalAndroidRecoveryFile.choose(
        isCurrent: () => current,
        scope: () => scope,
        channel: channel,
      );
  Future<void> revoked() async {
    final finished = Completer<void>();
    await messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall('revoked', token),
      ),
      (_) => finished.complete(),
    );
    await finished.future;
  }

  test('choose without scope; bind fresh scope only after chooser, save and independent readback', () async {
    final authenticated = scope;
    scope = null;
    final owner = (await choose())!;
    scope = authenticated;
    final input = Uint8List.fromList(List.generate(159, (i) => i));
    final saving = owner.save(input);
    input.fillRange(0, input.length, 0);
    await saving;
    expect(saved, List.generate(159, (i) => i));
    final read = await owner.readback();
    expect(read, List.generate(159, (i) => i));
    read.fillRange(0, read.length, 0); // Trusted core owns a mutable copy.
    await owner.close();
    await owner.close();
    expect(owner.isClosed, isTrue);
    expect(calls, [
      'chooseKitDestination',
      'saveKit',
      'readKitBack',
      'interrupt',
      'close',
    ]);
  });
  test(
    'cancelled picker returns null, joins release and admits replacement',
    () async {
      selected = false;
      expect(await choose(), isNull);
      expect(calls, ['chooseKitDestination', 'interrupt', 'close']);
      selected = true;
      expect(await choose(), isNotNull);
    },
  );
  test(
    'malformed selection joins exact reserved capability before replacement',
    () async {
      malformed = true;
      await expectLater(choose(), throwsFormatException);
      expect(calls, ['chooseKitDestination', 'interrupt', 'close']);
      malformed = false;
      expect(await choose(), isNotNull);
    },
  );
  test('cancel joins native acknowledgement without waiting for lost chooser reply', () async {
    choosing = Completer<void>();
    final attempt = choose();
    final rejected = expectLater(attempt, throwsStateError);
    await chooseEntered.future;
    await ExperimentalAndroidRecoveryFile.cancelSelection(channel: channel);
    await rejected;
    expect(calls, ['chooseKitDestination', 'interrupt', 'close']);
    choosing!.complete(); // Late reply cannot revive or select a new owner.
    await Future<void>.delayed(Duration.zero);
    choosing = null;
    chooseEntered = Completer<void>();
    expect(await choose(), isNotNull);
  });
  test(
    'failed close retains admission, explicit retry does not write again',
    () async {
      final owner = (await choose())!;
      failClose = true;
      await expectLater(owner.close(), throwsA(isA<PlatformException>()));
      await expectLater(choose(), throwsStateError);
      expect(owner.isClosed, isFalse);
      failClose = false;
      await owner.close();
      expect(calls.where((c) => c == 'interrupt').length, 1);
      expect(calls.where((c) => c == 'close').length, 2);
      chooseEntered = Completer<void>();
      expect(await choose(), isNotNull);
    },
  );
  test(
    'failed interrupt retains owner until successful joined retry',
    () async {
      final owner = (await choose())!;
      failInterrupt = true;
      await expectLater(owner.close(), throwsA(isA<PlatformException>()));
      await expectLater(choose(), throwsStateError);
      expect(calls, isNot(contains('close')));
      failInterrupt = false;
      await owner.close();
      expect(owner.isClosed, isTrue);
    },
  );
  test(
    'malformed selection plus failed cleanup exposes retained owner for retry',
    () async {
      malformed = true;
      failClose = true;
      ExperimentalAndroidRecoveryFile? retained;
      try {
        await choose();
        fail('Expected cleanup error');
      } on ExperimentalRecoveryFileCleanupRequired catch (error) {
        retained = error.owner;
      }
      expect(retained, isNotNull);
      await expectLater(choose(), throwsStateError);
      failClose = false;
      await retained.close();
    },
  );
  test(
    'save bounds, absent authentication and uncertain write never retry',
    () async {
      final owner = (await choose())!;
      expect(() => owner.save(Uint8List(160)), throwsStateError);
      final authenticated = scope;
      scope = null;
      expect(() => owner.save(Uint8List(159)), throwsStateError);
      scope = authenticated;
      failSave = true;
      await expectLater(
        owner.save(Uint8List(159)),
        throwsA(isA<PlatformException>()),
      );
      expect(() => owner.save(Uint8List(159)), throwsStateError);
      await expectLater(owner.readback(), throwsStateError);
      expect(calls.where((c) => c == 'saveKit').length, 1);
    },
  );
  test('changed native store refuses readback before native IO', () async {
    final owner = (await choose())!;
    await owner.save(Uint8List(159));
    scope!.store[15] = 3;
    await expectLater(owner.readback(), throwsStateError);
    expect(calls, isNot(contains('readKitBack')));
  });
  test(
    'native revocation rejects held save; joined interrupt settles lost reply',
    () async {
      final owner = (await choose())!;
      saving = Completer<void>();
      final attempt = owner.save(Uint8List(159)..[0] = 7);
      final failed = expectLater(attempt, throwsStateError);
      await saveEntered.future;
      await revoked();
      await owner.close();
      await failed;
      saving!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(() => owner.save(Uint8List(159)), throwsStateError);
    },
  );
  test(
    'held readback cannot escape after joined cancellation or late reply',
    () async {
      final owner = (await choose())!;
      await owner.save(Uint8List(159));
      reading = Completer<void>();
      final attempt = owner.readback();
      final failed = expectLater(attempt, throwsStateError);
      await readEntered.future;
      await owner.close();
      await failed;
      reading!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(owner.isClosed, isTrue);
    },
  );
  for (final length in [0, 158, 160]) {
    test('readback length $length refused without re-read', () async {
      final owner = (await choose())!;
      await owner.save(Uint8List(159));
      readLength = length;
      await expectLater(owner.readback(), throwsFormatException);
      await expectLater(owner.readback(), throwsStateError);
      expect(calls.where((c) => c == 'readKitBack').length, 1);
    });
  }
  test(
    'missing plugin has no native owner, storage fallback or stuck admission',
    () async {
      messenger.setMockMethodCallHandler(channel, null);
      await expectLater(choose(), throwsA(isA<MissingPluginException>()));
      await ExperimentalAndroidRecoveryFile.cancelSelection(channel: channel);
      expect(calls, isEmpty);
    },
  );
  for (final cancel in [false, true]) {
    test(
      'read-only codec reply is copied and never mutated; cancelled=$cancel',
      () async {
        const codec = StandardMethodCodec();
        final release = Completer<void>(), entered = Completer<void>();
        ByteData? borrowed;
        messenger.setMockMessageHandler(channel.name, (data) async {
          final call = codec.decodeMethodCall(data!);
          Object? value;
          if (call.method == 'chooseKitDestination') {
            value = {
              'destination': (call.arguments as Map)['destination'],
              'selected': true,
            };
          } else if (call.method == 'readKitBack') {
            entered.complete();
            if (cancel) await release.future;
            value = Uint8List(159)..[0] = 9;
          }
          final bytes = codec.encodeSuccessEnvelope(value);
          final frame = ByteData.sublistView(
            Uint8List.sublistView(bytes).asUnmodifiableView(),
          );
          if (value is Uint8List) borrowed = frame;
          return frame;
        });
        final owner = (await choose())!;
        await owner.save(Uint8List(159));
        final reading = owner.readback();
        if (cancel) {
          final rejected = expectLater(reading, throwsStateError);
          await entered.future;
          await owner.close();
          await rejected;
          release.complete();
          await Future<void>.delayed(Duration.zero);
        } else {
          final bytes = await reading;
          expect(bytes[0], 9);
          bytes.fillRange(0, bytes.length, 0);
          await owner.close();
        }
        expect((codec.decodeEnvelope(borrowed!) as Uint8List)[0], 9);
      },
    );
  }
  Future<ExperimentalAndroidRecoveryFile?> chooseSource() =>
      ExperimentalAndroidRecoveryFile.chooseSource(
        isCurrent: () => current,
        scope: () => scope,
        channel: channel,
      );
  test(
    'read-only selected source binds after chooser and has no write capability',
    () async {
      final binding = scope;
      scope = null;
      final source = (await chooseSource())!;
      scope = binding;
      final bytes = await source.read();
      expect(bytes.length, 159);
      expect(() => source.save(Uint8List(159)), throwsStateError);
      await expectLater(source.readback(), throwsStateError);
      await expectLater(source.read(), throwsStateError);
      bytes.fillRange(0, bytes.length, 0);
      await source.close();
      expect(calls, ['chooseKitSource', 'readKit', 'interrupt', 'close']);
    },
  );
  test('read-only source and destination share exclusive admission', () async {
    final source = (await chooseSource())!;
    await expectLater(choose(), throwsStateError);
    await source.close();
    chooseEntered = Completer<void>();
    final target = (await choose())!;
    await expectLater(target.read(), throwsStateError);
    expect(calls, isNot(contains('readKit')));
  });
  test('source requires current fresh binding before native read', () async {
    final source = (await chooseSource())!;
    scope = null;
    await expectLater(source.read(), throwsStateError);
    expect(calls, ['chooseKitSource']);
  });
  test(
    'source read lost reply settles only after joined native cancellation',
    () async {
      final source = (await chooseSource())!;
      reading = Completer<void>();
      final read = source.read(),
          failed = expectLater(source.read(), throwsStateError);
      final revoked = expectLater(read, throwsStateError);
      await failed;
      await readEntered.future;
      await source.close();
      await revoked;
      reading!.complete();
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((c) => c == 'readKit').length, 1);
    },
  );
  test(
    'cancelled source chooser joins without reading or authenticating',
    () async {
      selected = false;
      scope = null;
      expect(await chooseSource(), isNull);
      expect(calls, ['chooseKitSource', 'interrupt', 'close']);
    },
  );
}
