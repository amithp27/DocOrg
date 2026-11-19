import 'dart:typed_data';
import 'package:docorg/enrolled_wallet_main.dart' as enrolled;
import 'package:docorg/main.dart' show DocSafeApp;
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';

const pilot = bool.fromEnvironment('DOCSAFE_PAGED_STORAGE_PILOT');
const roots = MethodChannel(ExperimentalAndroidRootCustody.channelName);
const stores = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
Uint8List id(int value) => Uint8List(16)..[15] = value;
String locator(int value) => value.toRadixString(16).padLeft(32, '0');
Uint8List hint() => ExperimentalPendingWalletSelection(
  kind: ExperimentalPendingWalletSelectionKind.restore, operationId: id(1),
  locator: id(2), storeId: id(4), enrollmentSha256: Uint8List(32)..[31] = 5,
  verifiedHeadSha256: Uint8List(32)..[31] = 6,
  observedSelectionSha256: ExperimentalPendingWalletSelection.observedSelectionDigest(null),
).encode();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <String>[];
  Uint8List? pending;
  var entries = <String>[];
  var lostClear = false;
  setUp(() {
    pending = hint(); entries = [locator(2), locator(3)]; calls.clear(); lostClear = false;
    messenger.setMockMethodCallHandler(roots, (call) async {
      calls.add(call.method);
      switch (call.method) {
        case 'readWalletSelection': return null;
        case 'readPendingWalletSelection': return pending;
        case 'retryWalletSelectionCleanup': return null;
        case 'listEnrollments': return entries;
        case 'clearPendingWalletSelection':
          expect((call.arguments as Map)['expected'], pending);
          pending = null;
          if (lostClear) throw PlatformException(code: 'pending_selection_uncertain');
          return null;
        default: fail('Cold hint must not authenticate, allocate, publish or globally cancel: ${call.method}');
      }
    });
    messenger.setMockMethodCallHandler(stores, (call) async {
      calls.add('store.${call.method}'); expect(call.method, 'options'); return <String, Object?>{};
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(roots, null); messenger.setMockMethodCallHandler(stores, null);
  });
  Future<void> launch(WidgetTester tester) async {
    await tester.pumpWidget(const DocSafeApp(home: enrolled.ExperimentalExistingWalletEntry()));
    await tester.pumpAndSettle();
  }
  testWidgets('cold hint prevents old-wallet fallback and requires explicit review', (tester) async {
    await launch(tester);
    expect(find.text('Review wallet'), findsOneWidget);
    expect(find.text('Keep current wallet'), findsOneWidget);
    expect(find.byTooltip('Unlock wallet'), findsNothing);
    await tester.tap(find.text('Review wallet')); await tester.pumpAndSettle();
    expect(find.byTooltip('Unlock wallet'), findsOneWidget);
    expect(calls.where((m) => ['wrap', 'unwrap', 'publishWalletSelection'].contains(m)), isEmpty);
    await tester.pumpWidget(const MaterialApp(home: Text('Finished'))); await tester.pumpAndSettle();
  }, skip: !pilot);
  testWidgets('missing target retains hint and offers recovery guidance', (tester) async {
    entries = [locator(3)]; await launch(tester);
    await tester.tap(find.text('Review wallet')); await tester.pumpAndSettle();
    expect(find.textContaining('has not finished publishing'), findsOneWidget);
    expect(pending, hint()); expect(find.byTooltip('Unlock wallet'), findsNothing);
    expect(calls, isNot(contains('clearPendingWalletSelection')));
  }, skip: !pilot);
  testWidgets('unknown future hint refuses fallback and preserves all bytes', (tester) async {
    pending = hint()..[4] = 2; final before = Uint8List.fromList(pending!);
    await launch(tester);
    expect(find.byTooltip('Unlock wallet'), findsNothing);
    expect(pending, before);
    expect(calls, isNot(contains('clearPendingWalletSelection')));
  }, skip: !pilot);
  testWidgets('keep current reconciles lost clear ACK and retains saved-wallet route', (tester) async {
    lostClear = true; await launch(tester);
    await tester.tap(find.text('Keep current wallet')); await tester.pumpAndSettle();
    expect(pending, isNull);
    expect(calls.where((m) => m == 'clearPendingWalletSelection'), hasLength(1));
    expect(find.text('Review a saved wallet or keep the current choice'), findsOneWidget);
    expect(find.text('Wallet 1'), findsOneWidget); expect(find.text('Wallet 2'), findsOneWidget);
    expect(calls.where((m) => ['wrap', 'unwrap', 'publishWalletSelection', 'cancel', 'cleanup'].contains(m)), isEmpty);
  }, skip: !pilot);
}
