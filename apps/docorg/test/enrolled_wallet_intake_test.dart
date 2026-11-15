import 'support/wallet_actions.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_trips.dart';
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
  void resume(WidgetTester tester) {
    if (tester.binding.lifecycleState == AppLifecycleState.paused) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    }
    if (tester.binding.lifecycleState == AppLifecycleState.hidden) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  void background(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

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
    bool openAdd = true,
    bool pilot = false,
  }) async {
    resume(tester);
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          controller: wallet,
          sourceIntakeAvailable: true,
          developerInputPilot: pilot,
          showDevelopmentNotice: !pilot,
          pickSource:
              pick ??
              (route) async {
                expect(wallet.phase, ExperimentalWalletPhase.ready);
                return source;
              },
          cancelSourceSelection: () async {},
          waitForSourceForeground: () async {},
        ),
      ),
    );
    if (!openAdd) return;
    await tapWalletAction(tester, 'Add document');
    await tester.pumpAndSettle();
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Capture'), findsOneWidget);
  }

  testWidgets(
    'input pilot keeps its notice visible and opens both intake routes',
    (tester) async {
      await show(tester, openAdd: false, pilot: true);
      expect(
        find.text('Developer test · fictional files only'),
        findsOneWidget,
      );
      expect(find.text('Development · Generated documents only'), findsNothing);
      await tapWalletAction(tester, 'Add document');
      await tester.pumpAndSettle();
      expect(find.text('Select'), findsOneWidget);
      expect(find.text('Capture'), findsOneWidget);
    },
  );
  testWidgets(
    'selected source is reviewed without redundant unlock and saved with typed metadata',
    (tester) async {
      final before = unlocks;
      await show(tester);
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      expect(unlocks, before);
      expect(source.reads, 0);
      expect(find.text(source.displayName), findsOneWidget);
      final type = find.descendant(
        of: find.byKey(const ValueKey('storedDocumentType')),
        matching: find.byType(TextField),
      );
      await tester.tap(type);
      expect(tester.testTextInput.isVisible, isFalse);
      await tester.tap(find.byTooltip('Search document types'));
      await tester.pumpAndSettle();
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

  for (final route in ExperimentalIntakeRoute.values) {
    testWidgets(
      'trip $route saves a new file once and links the reopened trip',
      (tester) async {
        await show(tester, openAdd: false);
        await tester.pumpAndSettle();
        await tapWalletAction(tester, 'Create trip');
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('tripName')),
          'Source holiday',
        );
        await tester.scrollUntilVisible(
          find.byTooltip('Add documents to trip').hitTestable(),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Add documents to trip'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byTooltip(
            route == ExperimentalIntakeRoute.select
                ? 'Select a new trip file'
                : 'Capture a new trip photo',
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('generatedFriendlyName')),
          'Fictional trip image',
        );
        await tester.tap(find.byTooltip('Save document'));
        await tester.pumpAndSettle();
        expect(source.reads, 1);
        expect(source.closed, isTrue);
        expect(wallet.reviewedListing!.documents.length, 1);
        final trip = wallet.reviewedListing!.trips!.trips.single;
        expect(trip.name, 'Source holiday');
        expect(trip.documentIds.length, 1);
        await tester.scrollUntilVisible(
          find.text('Fictional trip image'),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('Fictional trip image'), findsOneWidget);
        expect(find.byTooltip('Add documents to trip'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'cancelling a new trip source keeps the named trip without reading bytes',
    (tester) async {
      await show(tester, openAdd: false, pick: (_) async => null);
      await tester.pumpAndSettle();
      await tapWalletAction(tester, 'Create trip');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Cancelled source holiday',
      );
      await tester.scrollUntilVisible(
        find.byTooltip('Add documents to trip').hitTestable(),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add documents to trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select a new trip file'));
      await tester.pumpAndSettle();
      expect(
        wallet.reviewedListing!.trips!.trips.single.name,
        'Cancelled source holiday',
      );
      expect(wallet.reviewedListing!.trips!.trips.single.documentIds, isEmpty);
      expect(wallet.reviewedListing!.documents, isEmpty);
      expect(source.reads, 0);
      expect(find.byTooltip('Add documents to trip'), findsOneWidget);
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
    'Re-upload confirms replacement and returns home with the same document',
    (tester) async {
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'Fictional original',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final before = wallet.documents.single;
      await show(tester, openAdd: false);
      await tester.tap(find.text(before.name));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Replace document file'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      expect(find.text('Replace file?'), findsOneWidget);
      expect(source.reads, 0);
      expect(find.byKey(const ValueKey('generatedFriendlyName')), findsNothing);
      await tester.tap(find.widgetWithText(TextButton, 'Replace'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Add to wallet'), findsOneWidget);
      expect(wallet.documents.single.documentId, before.documentId);
      expect(
        wallet.documents.single.payloadIds.single,
        isNot(before.payloadIds.single),
      );
      expect(wallet.documents.single.createdAtUtc, before.createdAtUtc);
      expect(source.closed, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  for (final mutation in ['replace', 'rename', 'delete']) {
    testWidgets('trip reopens from current metadata after child $mutation', (
      tester,
    ) async {
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'Linked original',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final document = wallet.documents.single;
      final id = document.documentId
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      await wallet.putTrip(
        trip: ExperimentalPrivateTrip(
          id: '1234567890abcdef1234567890abcdef',
          name: 'Linked holiday',
          createdAtUtc: DateTime.utc(2026),
          updatedAtUtc: DateTime.utc(2026),
          travelerIds: {'self'},
          documentIds: {id},
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await show(tester, openAdd: false);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Linked holiday'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(document.name).hitTestable(),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(document.name));
      await tester.pumpAndSettle();
      if (mutation == 'replace') {
        await tester.tap(find.byTooltip('Replace document file'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Select file'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Replace'));
      } else if (mutation == 'rename') {
        await tester.tap(find.byTooltip('Edit document name'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('editDocumentName')),
          'Linked renamed',
        );
        await tester.tap(find.byTooltip('Save document changes'));
      } else {
        await tester.tap(find.byTooltip('Delete document'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      }
      await tester.pumpAndSettle();
      expect(
        find.text('Wallet changed or locked. Reopen this trip.'),
        findsNothing,
      );
      expect(find.byTooltip('Add documents to trip'), findsOneWidget);
      expect(find.text('Linked holiday'), findsOneWidget);
      if (mutation == 'delete') {
        expect(wallet.documents, isEmpty);
        expect(
          wallet.reviewedListing!.trips!.trips.single.documentIds,
          isEmpty,
        );
      } else {
        expect(wallet.documents.single.documentId, document.documentId);
        expect(wallet.reviewedListing!.trips!.trips.single.documentIds, {id});
        await tester.scrollUntilVisible(
          find.text(wallet.documents.single.name),
          160,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(wallet.documents.single.name), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'brief app switch keeps replacement review and preserves the previous file',
    (tester) async {
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'Fictional original',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final before = wallet.documents.single,
          head = wallet.reviewedListing!.head;
      await show(tester, openAdd: false);
      await tester.tap(find.text(before.name));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Replace document file'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      expect(find.text('Replace file?'), findsOneWidget);
      expect(tester.binding.lifecycleState, AppLifecycleState.resumed);
      background(tester);
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(find.text('Replace file?'), findsOneWidget);
      expect(source.closed, isFalse);
      expect(source.reads, 0);
      resume(tester);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      expect(source.closed, isTrue);
      expect(wallet.reviewedListing!.head, head);
      expect(
        wallet.documents.single.payloadIds.single,
        before.payloadIds.single,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'capture cancellation keeps the idle wallet without consuming a source',
    (tester) async {
      final before = unlocks;
      await show(
        tester,
        pick: (route) async {
          expect(route, ExperimentalIntakeRoute.capture);
          expect(wallet.phase, ExperimentalWalletPhase.ready);
          return null;
        },
      );
      await tester.tap(find.byTooltip('Capture photo'));
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(unlocks, before);
      expect(source.reads, 0);
      expect(find.byTooltip('Save document'), findsNothing);
    },
  );

  testWidgets(
    'document draft survives a brief app switch and saves after return',
    (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Select file'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Fictional private draft',
      );
      background(tester);
      await tester.pumpAndSettle();
      expect(source.closed, isFalse);
      expect(source.reads, 0);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(find.text('Fictional private draft'), findsOneWidget);
      resume(tester);
      await tester.tap(find.byTooltip('Save document'));
      await tester.pumpAndSettle();
      expect(source.closed, isTrue);
      expect(wallet.documents.single.name, 'Fictional private draft');
      expect(tester.takeException(), isNull);
    },
  );
}
