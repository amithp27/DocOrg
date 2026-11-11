import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

class _Source implements ExperimentalIntakeSource {
  @override
  String get displayName => 'Fictional selected image';
  @override
  int get sizeHint => bytes.length;
  // Header fixture, not a complete decoded image.
  Uint8List bytes = Uint8List.fromList([
    137,
    80,
    78,
    71,
    13,
    10,
    26,
    10,
    7,
    8,
    9,
  ]);
  int reads = 0;
  bool closed = false;
  @override
  Stream<Uint8List> read() async* {
    if (closed) throw StateError('Closed source');
    reads++;
    yield Uint8List.fromList(bytes);
  }

  @override
  Future<void> close() async => closed = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late _Source source;
  var unlocks = 0;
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
    unlocks = 0;
    memory.onUnwrap = () => unlocks++;
    source = _Source();
    await wallet.unlock();
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> show(
    WidgetTester tester, {
    Future<ExperimentalIntakeSource?> Function(ExperimentalIntakeRoute)? pick,
  }) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          controller: wallet,
          sourceIntakeAvailable: true,
          pickSource:
              pick ??
              (route) async {
                expect(wallet.phase, ExperimentalWalletPhase.locked);
                return source;
              },
          cancelSourceSelection: () async {},
          waitForSourceForeground: () async {},
        ),
      ),
    );
    await tester.tap(find.byTooltip('Add document'));
    await tester.pumpAndSettle();
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Capture'), findsOneWidget);
  }

  testWidgets(
    'selected source is reviewed after fresh unlock and saved with typed metadata',
    (tester) async {
      final before = unlocks;
      await show(tester);
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      expect(unlocks, before + 1);
      expect(source.reads, 0);
      expect(find.text(source.displayName), findsOneWidget);
      final type = find.descendant(
        of: find.byKey(const ValueKey('storedDocumentType')),
        matching: find.byType(TextField),
      );
      await tester.tap(type);
      await tester.enterText(type, 'Passport');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Passport'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Fictional passport',
      );
      await tester.tap(find.byTooltip('Save document'));
      await tester.pumpAndSettle();
      expect(source.closed, isTrue);
      expect(source.reads, 1);
      expect(wallet.documents.single.kind, ExperimentalDocumentKind.passport);
      expect(wallet.documents.single.name, 'Fictional passport');
      await wallet.lock();
      await wallet.unlock();
      expect(wallet.documents.single.name, 'Fictional passport');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'unsupported renamed file shows actionable guidance and preserves the wallet',
    (tester) async {
      final head = Uint8List.fromList(memory.data!.head!);
      source.bytes = Uint8List.fromList('<html>unsupported</html>'.codeUnits);
      await show(tester);
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save document'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Use a PDF, JPEG or PNG with a complete file header. Unlock and try another file.',
        ),
        findsOneWidget,
      );
      expect(source.closed, isTrue);
      expect(memory.data!.head, head);
      await wallet.unlock();
      expect(wallet.documents, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'capture cancellation leaves wallet locked without consuming a source',
    (tester) async {
      final before = unlocks;
      await show(
        tester,
        pick: (route) async {
          expect(route, ExperimentalIntakeRoute.capture);
          expect(wallet.phase, ExperimentalWalletPhase.locked);
          return null;
        },
      );
      await tester.tap(find.byTooltip('Capture photo'));
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(unlocks, before);
      expect(source.reads, 0);
      expect(find.byTooltip('Save document'), findsNothing);
    },
  );

  testWidgets(
    'background during metadata review closes input and removes the stale form',
    (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Fictional private draft',
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(source.closed, isTrue);
      expect(source.reads, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(find.text('Fictional private draft'), findsNothing);
      expect(find.byTooltip('Save document'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await wallet.unlock();
      await tester.pumpAndSettle();
      expect(wallet.documents, isEmpty);
      expect(find.byTooltip('Save document'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
