import 'dart:async';

import 'package:docorg/dev/android_original_download_services.dart';
import 'package:docorg/dev/experimental_android_original_target.dart';
import 'package:docorg/dev/original_download_services.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_original_file_hint.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  var sequence = 0;
  const enrollment = '11111111111111111111111111111111';
  late MethodChannel channel;
  late ExperimentalOriginalDownloadServices services;
  late List<ExperimentalAndroidOriginalTarget> owners;
  late List<MethodCall> calls;
  ExperimentalOriginalDownloadScope? binding;
  Completer<bool>? selection;
  late Completer<void> entered;
  var failClose = false, foregrounds = 0;

  setUp(() {
    channel = MethodChannel('docsafe.test.download.services.${sequence++}');
    owners = [];
    calls = [];
    binding = (enrollment: enrollment, store: Uint8List(16)..[0] = 7);
    selection = null;
    entered = Completer<void>();
    failClose = false;
    foregrounds = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'select') {
        expect(owners, isNotEmpty, reason: 'owner precedes native allocation');
        if (!entered.isCompleted) entered.complete();
        return selection == null ? true : await selection!.future;
      }
      if (call.method == 'close' && failClose) {
        throw PlatformException(code: 'cleanup_pending');
      }
      return true;
    });
    services = ExperimentalAndroidOriginalDownloadServices.create(
      scope: () => binding,
      waitForForeground: () async => foregrounds++,
      channel: channel,
    );
  });
  tearDown(() async {
    failClose = false;
    if (selection != null && !selection!.isCompleted) {
      selection!.complete(false);
    }
    for (final owner in owners) {
      await owner.close();
    }
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<ExperimentalAndroidOriginalTarget?> choose() async =>
      await services.chooseTarget(
        ExperimentalOriginalFileHint.fromMetadata(null),
        (value) => owners.add(value as ExperimentalAndroidOriginalTarget),
      ) as ExperimentalAndroidOriginalTarget?;

  test(
    'admission stays closed and missing binding allocates nothing',
    () async {
      expect(
        ExperimentalAndroidOriginalDownloadServices.realDownloadAdmitted,
        false,
      );
      binding = null;
      await expectLater(choose(), throwsStateError);
      expect(owners, isEmpty);
      expect(calls, isEmpty);
    },
  );

  test(
    'fresh custody for the same binding authorizes the exact store',
    () async {
      final target = (await choose())!;
      binding = (enrollment: enrollment, store: Uint8List(16)..[0] = 7);
      await services.waitForForeground();
      await target.authorize();
      final args =
          calls.singleWhere((c) => c.method == 'authorize').arguments as Map;
      expect(args['enrollment'], enrollment);
      expect(args['store'], binding!.store);
      expect(foregrounds, 1);
    },
  );

  test('mutated store cannot change the frozen binding', () async {
    final target = (await choose())!;
    binding!.store[0] = 8;
    await expectLater(target.authorize(), throwsStateError);
    expect(calls.where((c) => c.method == 'authorize'), isEmpty);
    await target.close();
    expect(target.isReleased, true);
  });

  test(
    'changed enrollment or missing scope rejects later operations',
    () async {
      final target = (await choose())!;
      binding = (
        enrollment: '22222222222222222222222222222222',
        store: Uint8List(16)..[0] = 7,
      );
      await expectLater(target.authorize(), throwsStateError);
      binding = null;
      await expectLater(target.authorize(), throwsStateError);
      expect(calls.where((c) => c.method == 'authorize'), isEmpty);
    },
  );

  test(
    'pending selection cancellation retains and joins the exact owner',
    () async {
      selection = Completer<bool>();
      final pending = choose();
      final failed = expectLater(pending, throwsStateError);
      await entered.future;
      await expectLater(choose(), throwsStateError);
      await services.cancelSelection();
      await failed;
      expect(owners.single.isReleased, false);
      await expectLater(choose(), throwsStateError);
      await owners.single.close();
      selection!.complete(true); // late native reply cannot replace the owner
      await Future<void>.delayed(Duration.zero);
      expect(owners.length, 1);
      expect(owners.single.isReleased, true);
    },
  );

  test(
    'failed close blocks replacement until the exact cleanup succeeds',
    () async {
      final target = (await choose())!;
      failClose = true;
      await expectLater(target.close(), throwsA(isA<PlatformException>()));
      await expectLater(choose(), throwsStateError);
      expect(owners.length, 1);
      failClose = false;
      await target.close();
      final next = (await choose())!;
      expect(identical(next, target), false);
      expect(owners.length, 2);
    },
  );

  test('registration failure releases only the unallocated owner', () async {
    await expectLater(
      services.chooseTarget(ExperimentalOriginalFileHint.fromMetadata(null), (
        v,
      ) {
        owners.add(v as ExperimentalAndroidOriginalTarget);
        throw StateError('registration refused');
      }),
      throwsStateError,
    );
    expect(owners.single.isReleased, true);
    expect(calls, isEmpty);
    expect(await choose(), isNotNull);
  });

  test(
    'idle and completed cancellation cannot interrupt a new owner',
    () async {
      await services.cancelSelection();
      expect(calls, isEmpty);
      final target = (await choose())!;
      await target.close();
      final count = calls.length;
      await services.cancelSelection();
      expect(calls.length, count);
      final next = (await choose())!;
      await next.authorize();
    },
  );
}
