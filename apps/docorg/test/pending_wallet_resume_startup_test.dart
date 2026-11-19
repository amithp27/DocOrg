
import 'package:docorg/enrolled_wallet_main.dart' as enrolled;
import 'package:docorg/main.dart' show DocSafeApp;
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

const pilot = bool.fromEnvironment('DOCSAFE_PAGED_STORAGE_PILOT');
const roots = MethodChannel(ExperimentalAndroidRootCustody.channelName);
const stores = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
Uint8List id(int value) => Uint8List(16)..[15] = value;
String locator(int value) => value.toRadixString(16).padLeft(32, '0');
Uint8List hint() => ExperimentalPendingWalletSelection(
  kind: ExperimentalPendingWalletSelectionKind.restore,
  operationId: id(1),
  locator: id(2),
  storeId: id(4),
  enrollmentSha256: Uint8List(32)..[31] = 5,
  verifiedHeadSha256: Uint8List(32)..[31] = 6,
  observedSelectionSha256:
      ExperimentalPendingWalletSelection.observedSelectionDigest(null),
).encode();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  Uint8List? pending;
  var entries = <String>[];
  var lostClear = false;
  Uint8List? selection, enrollment;
  final loaded = <String>[];
  var cancelAuthentication = false;
  var wrongEnrollment = false;
  setUp(() {
    pending = hint();
    entries = [locator(2), locator(3)];
    calls.clear();
    lostClear = false;
    selection = null;
    enrollment = null;
    loaded.clear();
    cancelAuthentication = false;
    wrongEnrollment = false;
    messenger.setMockMethodCallHandler(roots, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'readWalletSelection':
          return selection;
        case 'readPendingWalletSelection':
          return pending;
        case 'retryWalletSelectionCleanup':
          return null;
        case 'loadEnrollment':
          loaded.add((call.arguments as Map)['enrollment'] as String);
          if (wrongEnrollment) {
            return {'record': Uint8List(223), 'store': id(4), 'backing': 'TEE'};
          }
          if (enrollment != null) {
            return {'record': enrollment, 'store': id(4), 'backing': 'TEE'};
          }
          fail('Unexpected enrollment request');
        case 'unwrap':
          if (cancelAuthentication) {
            throw PlatformException(code: 'auth_cancelled');
          }
          fail('Unexpected authentication');
        case 'cancel':
        case 'cleanup':
          return null;
        case 'listEnrollments':
          return entries;
        case 'clearPendingWalletSelection':
          expect((call.arguments as Map)['expected'], pending);
          pending = null;
          if (lostClear) {
            throw PlatformException(code: 'pending_selection_uncertain');
          }
          return null;
        default:
          fail(
            'Cold hint must not authenticate, allocate, publish or globally cancel: ${call.method}',
          );
      }
    });
    messenger.setMockMethodCallHandler(stores, (call) async {
      calls.add('store.${call.method}');
      expect(call.method, 'options');
      return <String, Object?>{};
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(roots, null);
    messenger.setMockMethodCallHandler(stores, null);
  });
  Future<void> launch(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'cold hint prevents old-wallet fallback and requires explicit review',
    (tester) async {
      await launch(tester);
      expect(find.text('Review wallet'), findsOneWidget);
      expect(find.text('Keep current wallet'), findsOneWidget);
      expect(find.byTooltip('Unlock wallet'), findsNothing);
      await tester.tap(find.text('Review wallet'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unlock wallet'), findsOneWidget);
      expect(
        calls.where(
          (m) => ['wrap', 'unwrap', 'publishWalletSelection'].contains(m),
        ),
        isEmpty,
      );
      await tester.pumpWidget(const MaterialApp(home: Text('Finished')));
      await tester.pumpAndSettle();
    },
    skip: !pilot,
  );
  testWidgets('missing target retains hint and offers recovery guidance', (
    tester,
  ) async {
    entries = [locator(3)];
    await launch(tester);
    await tester.tap(find.text('Review wallet'));
    await tester.pumpAndSettle();
    expect(find.textContaining('has not finished publishing'), findsOneWidget);
    expect(pending, hint());
    expect(find.byTooltip('Unlock wallet'), findsNothing);
    expect(calls, isNot(contains('clearPendingWalletSelection')));
  }, skip: !pilot);
  testWidgets('unknown future hint refuses fallback and preserves all bytes', (
    tester,
  ) async {
    pending = hint()..[4] = 2;
    final before = Uint8List.fromList(pending!);
    await launch(tester);
    expect(find.byTooltip('Unlock wallet'), findsNothing);
    expect(pending, before);
    expect(calls, isNot(contains('clearPendingWalletSelection')));
  }, skip: !pilot);
  testWidgets(
    'keep current reconciles lost clear ACK and retains saved-wallet route',
    (tester) async {
      lostClear = true;
      await launch(tester);
      await tester.tap(find.text('Keep current wallet'));
      await tester.pumpAndSettle();
      expect(pending, isNull);
      expect(
        calls.where((m) => m == 'clearPendingWalletSelection'),
        hasLength(1),
      );
      expect(
        find.text('Review a saved wallet or keep the current choice'),
        findsOneWidget,
      );
      expect(find.text('Wallet 1'), findsOneWidget);
      expect(find.text('Wallet 2'), findsOneWidget);
      expect(
        calls.where(
          (m) => [
            'wrap',
            'unwrap',
            'publishWalletSelection',
            'cancel',
            'cleanup',
          ].contains(m),
        ),
        isEmpty,
      );
    },
    skip: !pilot,
  );
  testWidgets(
    'single-wallet review returns through system Back without clearing hint',
    (tester) async {
      entries = [locator(2)];
      await launch(tester);
      await tester.tap(find.text('Review wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Back to wallet choices'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Keep current wallet'), findsOneWidget);
      expect(find.text('Review wallet'), findsOneWidget);
      expect(pending, hint());
      expect(calls, isNot(contains('clearPendingWalletSelection')));
      expect(calls, isNot(contains('publishWalletSelection')));
    },
    skip: !pilot,
  );
  testWidgets(
    'cancelled authentication can return, keep current, and request old wallet without publication',
    (tester) async {
      final memory = MemoryPort();
      await tester.runAsync(
        () => prepareSyntheticDeviceEnrollment(
          port: memory,
          registerKeyRevocation: (_) {},
        ),
      );
      enrollment = Uint8List.fromList(memory.record!);
      cancelAuthentication = true;
      // Structurally valid untrusted old-choice bytes. Successful old-wallet MAC
      // authentication is covered by the real Session tests, not this cancellation probe.
      selection = Uint8List(1716)
        ..setRange(0, 8, [68, 83, 87, 83, 1, 1, 1, 0])
        ..[8] = 1
        ..setRange(20, 36, id(9))
        ..setRange(68, 84, id(3))
        ..setRange(84, 100, id(1))
        ..setRange(100, 116, id(4))
        ..[147] = 5
        ..[1715] = 7;
      await launch(tester);
      await tester.tap(find.text('Review wallet'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Unlock wallet'));
      await tester.pumpAndSettle();
      expect(calls, contains('unwrap'));
      expect(pending, hint());
      await tester.tap(find.text('Back to wallet choices'));
      await tester.pumpAndSettle();
      expect(find.text('Keep current wallet'), findsOneWidget);
      await tester.tap(find.text('Keep current wallet'));
      await tester.pumpAndSettle();
      expect(pending, isNull);
      await tester.tap(find.text('Wallet 2'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Unlock wallet'), findsOneWidget);
      // Ordinary old-wallet route; its native metadata request is exact and
      // cannot carry a replacement preference publication configuration.
      wrongEnrollment = true;
      await tester.tap(find.byTooltip('Unlock wallet'));
      await tester.pumpAndSettle();
      expect(loaded, [locator(2), locator(3)]);
      expect(calls.where((m) => m == 'publishWalletSelection'), isEmpty);
      await tester.pumpWidget(const MaterialApp(home: Text('Finished')));
      await tester.pumpAndSettle();
      memory.dispose();
    },
    skip: !pilot,
  );
  testWidgets(
    'failed target metadata constraints leave Back and Keep current recoverable',
    (tester) async {
      wrongEnrollment = true;
      await launch(tester);
      await tester.tap(find.text('Review wallet'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Unlock wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Back to wallet choices'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Keep current wallet'), findsOneWidget);
      expect(pending, hint());
      expect(calls, isNot(contains('clearPendingWalletSelection')));
      expect(calls, isNot(contains('publishWalletSelection')));
    },
    skip: !pilot,
  );
}
