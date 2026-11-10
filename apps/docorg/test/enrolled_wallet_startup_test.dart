import 'dart:async';

import 'package:docorg/enrolled_wallet_main.dart' as enrolled;
import 'package:docorg/main.dart' show DocSafeApp;
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const first = '00000000000000000000000000000001',
    second = '00000000000000000000000000000002';
const roots = MethodChannel(ExperimentalAndroidRootCustody.channelName);
const store = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  Object? entries;
  Map<String, Object?> options = {};
  Completer<Object?>? held;
  setUp(() {
    calls.clear();
    entries = <String>[];
    options = {};
    held = null;
    messenger.setMockMethodCallHandler(roots, (call) async {
      calls.add('root.${call.method}');
      expect(
        call.method,
        'listEnrollments',
        reason: 'Discovery must not generate or authenticate keys',
      );
      return held == null ? entries : held!.future;
    });
    messenger.setMockMethodCallHandler(store, (call) async {
      calls.add('store.${call.method}');
      expect(call.method, 'options');
      return options;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(roots, null);
    messenger.setMockMethodCallHandler(store, null);
  });
  testWidgets('missing wallet is preserved and never silently created', (
    tester,
  ) async {
    await tester.pumpWidget(
      const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No generated test wallet yet'), findsOneWidget);
    expect(calls, ['root.listEnrollments', 'store.options']);
  });
  testWidgets(
    'existing wallet opens locked without automatically requesting authentication',
    (tester) async {
      entries = <String>[first];
      await tester.pumpWidget(
        const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unlock wallet'), findsOneWidget);
      expect(calls, ['root.listEnrollments', 'store.options']);
    },
  );
  testWidgets(
    'missing explicit locator refuses fallback to another existing wallet',
    (tester) async {
      entries = <String>[first];
      options = {'enrollment': second};
      await tester.pumpWidget(
        const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Existing wallet could not be loaded. Nothing was reset.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Unlock wallet'), findsNothing);
      expect(calls, ['root.listEnrollments', 'store.options']);
    },
  );
  testWidgets('multiple wallets require exact selection before unlock', (
    tester,
  ) async {
    entries = <String>[first, second];
    await tester.pumpWidget(
      const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Choose the exact test wallet'), findsOneWidget);
    expect(find.byTooltip('Unlock wallet'), findsNothing);
    await tester.tap(find.byTooltip('Open test wallet $second'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Unlock wallet'), findsOneWidget);
    expect(calls, ['root.listEnrollments', 'store.options']);
  });
  testWidgets(
    'late discovery cannot touch the next route or request more channels',
    (tester) async {
      held = Completer<Object?>();
      await tester.pumpWidget(
        const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()),
      );
      await tester.pump();
      expect(calls, ['root.listEnrollments']);
      await tester.pumpWidget(const MaterialApp(home: Text('Another screen')));
      held!.complete(<String>[first]);
      await tester.pumpAndSettle();
      expect(find.text('Another screen'), findsOneWidget);
      expect(calls, ['root.listEnrollments']);
    },
  );
}
