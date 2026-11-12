import 'dart:async';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/experimental_android_private_view.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('docsafe.experimental.private_view');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  var page = 0, reads = 0, closes = 0, renders = 0;
  Completer<Object?>? delayed;
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
    await wallet.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      sourceDisplayName: 'generated.bin',
      friendlyName: 'Fictional private record',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    page = 0;
    reads = 0;
    closes = 0;
    renders = 0;
    delayed = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {
          'view': 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee',
          'remainingMillis': 30000,
        };
      }
      if (call.method == 'render') {
        renders++;
        page = (call.arguments as Map)['page'] as int;
        reads = 0;
        if (delayed != null) return delayed!.future;
        return {'width': 1, 'height': 1, 'pages': 2, 'page': page};
      }
      if (call.method == 'readFrame') {
        return reads++ == 0
            ? Uint8List.fromList([page == 0 ? 241 : 1, 203, 127, 255])
            : null;
      }
      if (call.method == 'close') closes++;
      return null;
    });
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          workflowLocking: true,
          controller: wallet,
          privateViewFactory: () => ExperimentalAndroidPrivateView(
            enrollment: memory.enrollmentId!,
            storeId: memory.storeId!,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Fictional private record'));
    await tester.pumpAndSettle();
  }

  Future<void> finishFrame(WidgetTester tester) async {
    for (var attempt = 0; attempt < 15; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(RawImage).evaluate().isNotEmpty) {
        await tester.pumpAndSettle();
        return;
      }
    }
  }

  testWidgets(
    'View renews unlock, renders owned raw pixels and changes PDF pages',
    (tester) async {
      await show(tester);
      final before = memory.closes;
      await tester.tap(find.byTooltip('View document'));
      await finishFrame(tester);
      expect(memory.closes, greaterThan(before));
      expect(find.byType(RawImage), findsOneWidget);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(find.text('1 / 2'), findsOneWidget);
      await tester.tap(find.byTooltip('Next page'));
      await finishFrame(tester);
      expect(find.text('2 / 2'), findsOneWidget);
      expect(renders, 2);
      await tester.tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(find.text('Reopen this document'), findsNothing);
      expect(find.text('Fictional private record'), findsOneWidget);
      expect(closes, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('lock conceals pixels and revokes private staging', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.byTooltip('View document'));
    await finishFrame(tester);
    expect(find.byType(RawImage), findsOneWidget);
    await wallet.lock();
    await tester.pumpAndSettle();
    expect(find.byType(RawImage), findsNothing);
    expect(find.text('Fictional private record'), findsNothing);
    expect(find.text('View closed. Return to your wallet.'), findsOneWidget);
    expect(closes, 1);
  });
  testWidgets(
    'late render metadata after lock never requests or paints pixels',
    (tester) async {
      delayed = Completer<Object?>();
      await show(tester);
      await tester.tap(find.byTooltip('View document'));
      for (var i = 0; i < 15 && renders == 0; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(renders, 1);
      await wallet.lock();
      await tester.pump();
      delayed!.complete({'width': 1, 'height': 1, 'pages': 1, 'page': 0});
      await tester.pumpAndSettle();
      expect(reads, 0);
      expect(find.byType(RawImage), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
