import 'support/wallet_actions.dart';
import '../../../packages/vault_crypto/test/support/paged_enrollment_fixture.dart';

import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';
import '../../../packages/vault_crypto/test/support/future_catalog_fixture.dart';
import '../../../packages/vault_crypto/test/experimental_opening_cleanup_test.dart'
    show FaultPort;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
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
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> show(
    WidgetTester tester, {
    bool Function()? authenticationOwnsFocus,
  }) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          workflowLocking: true,
          key: ObjectKey(wallet),
          controller: wallet,
          authenticationOwnsFocus: authenticationOwnsFocus,
        ),
      ),
    );
    await tester.tap(find.byTooltip('Unlock wallet'));
    await tester.pumpAndSettle();
    expect(wallet.phase, ExperimentalWalletPhase.ready);
  }

  Future<void> add() => wallet.importDocument(
    plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
    sourceDisplayName: 'Generated record',
    friendlyName: 'Generated family record',
    kind: ExperimentalDocumentKind.custom,
    personIds: {'self'},
    knownPeople: {'self'},
  );
  testWidgets('home scroll progressively loads every paged document', (
    tester,
  ) async {
    await seedPagedEnrollment(memory, 129);
    await show(tester);
    expect(wallet.documents.length, 50);
    for (var page = 0; page < 25 && wallet.hasMoreDocuments; page++) {
      await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
      await tester.pumpAndSettle();
    }
    expect(wallet.documents.length, 129);
    expect(wallet.hasMoreDocuments, isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'home index follows translated type labels without changing user data',
    (tester) async {
      await wallet.unlock();
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'generated.bin',
        friendlyName: 'Unchanged policy',
        kind: ExperimentalDocumentKind.insurance,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final head = Uint8List.fromList(wallet.reviewedListing!.head);
      final files = {
        for (final entry in memory.data!.files.entries)
          entry.key: Uint8List.fromList(entry.value),
      };
      var unwraps = 0;
      memory.onUnwrap = () => unwraps++;
      final locale = ValueNotifier(const Locale('hi'));
      addTearDown(locale.dispose);
      final home = ExperimentalEnrolledWalletPage(
        requireSavedProfile: false,
        controller: wallet,
      );
      await tester.pumpWidget(
        ValueListenableBuilder<Locale>(
          valueListenable: locale,
          builder: (_, value, _) => MaterialApp(
            locale: value,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: home,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('storedDocumentSearch'));
      await tester.enterText(search, 'बीमा');
      await tester.pumpAndSettle();
      expect(find.text('Unchanged policy'), findsOneWidget);
      locale.value = const Locale('ml');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, 'बीमा');
      await tester.enterText(search, 'ഇൻഷുറൻസ്');
      await tester.pumpAndSettle();
      expect(find.text('Unchanged policy'), findsOneWidget);
      await tester.enterText(search, 'insurance');
      await tester.pumpAndSettle();
      expect(find.text('Unchanged policy'), findsOneWidget);
      expect(wallet.reviewedListing!.head, head);
      expect(memory.data!.files, files);
      expect(unwraps, 0);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'failed opening release stays blocked until Retry and never resets encrypted data',
    (tester) async {
      await wallet.dispose();
      final failed = FaultPort(memory)
        ..failRead = true
        ..failClose = true;
      var factories = 0;
      wallet = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () {
          factories++;
          return factories == 1 ? failed : FaultPort(memory);
        },
      );
      final head = Uint8List.fromList(memory.data!.head!),
          files = Map.of(memory.data!.files);
      try {
        await tester.pumpWidget(
          DocSafeApp(
            home: ExperimentalEnrolledWalletPage(
              requireSavedProfile: false,
              controller: wallet,
              workflowLocking: true,
            ),
          ),
        );
        await tester.tap(find.byTooltip('Unlock wallet'));
        await tester.pumpAndSettle();
        expect(wallet.phase, ExperimentalWalletPhase.blocked);
        expect(find.byTooltip('Retry wallet release'), findsOneWidget);
        expect(factories, 1);
        failed.failClose = false;
        await tester.tap(find.byTooltip('Retry wallet release'));
        await tester.pumpAndSettle();
        expect(wallet.phase, ExperimentalWalletPhase.locked);
        await tester.tap(find.byTooltip('Unlock wallet'));
        await tester.pumpAndSettle();
        expect(wallet.phase, ExperimentalWalletPhase.ready);
        expect(factories, 2);
        expect(memory.data!.head, head);
        expect(memory.data!.files, files);
        expect(memory.wraps, 1);
      } finally {
        failed.failClose = false;
      }
    },
  );
  testWidgets(
    'future catalog stays locked with compatible-version guidance and unchanged bytes',
    (tester) async {
      await FutureCatalogFixture.installOnMemory(memory);
      final head = Uint8List.fromList(memory.data!.head!),
          files = Map.of(memory.data!.files);
      await tester.pumpWidget(
        DocSafeApp(
          home: ExperimentalEnrolledWalletPage(
            requireSavedProfile: false,
            controller: wallet,
            workflowLocking: true,
          ),
        ),
      );
      await tester.tap(find.byTooltip('Unlock wallet'));
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(wallet.problem, ExperimentalWalletProblem.unsupportedFormat);
      expect(
        find.text(
          'This wallet needs a compatible version of DocSafe. Your files have been kept.',
        ),
        findsOneWidget,
      );
      expect(wallet.documents, isEmpty);
      expect(memory.data!.head, head);
      expect(memory.data!.files, files);
      expect(memory.wraps, 1);
    },
  );
  testWidgets(
    'locked parent allows actual restore-auth inactive grace but hidden still locks',
    (tester) async {
      await show(tester, authenticationOwnsFocus: () => true);
      await wallet.lock();
      await tester.pumpAndSettle();
      var changes = 0;
      final changed = wallet.onChanged;
      wallet.onChanged = () {
        changes++;
        changed?.call();
      };
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(changes, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(changes, greaterThan(0));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    },
  );
  testWidgets('old detail scope cannot redisplay metadata after a new unlock', (
    tester,
  ) async {
    await show(tester);
    await add();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generated family record'));
    await tester.pumpAndSettle();
    await wallet.lock();
    await tester.pumpAndSettle();
    await wallet.unlock();
    await tester.pumpAndSettle();
    expect(find.text('Generated family record'), findsNothing);
    expect(find.text('Reopen this document'), findsOneWidget);
    expect(find.byTooltip('Delete document'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('old naming form stays cancelled across lock and a new unlock', (
    tester,
  ) async {
    await show(tester);
    await tapWalletAction(tester, 'Add generated document');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('generatedFriendlyName')),
      'Generated obsolete draft',
    );
    await wallet.lock();
    await tester.pumpAndSettle();
    await wallet.unlock();
    await tester.pumpAndSettle();
    expect(find.text('Generated obsolete draft'), findsNothing);
    expect(find.byTooltip('Save generated document'), findsNothing);
    expect(find.text('Draft cancelled'), findsOneWidget);
  });
  testWidgets(
    'persisted wallet supports optional naming search detail and confirmed deletion',
    (tester) async {
      await show(tester);
      expect(find.text('No documents yet'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byTooltip('Add to wallet'),
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await tapWalletAction(tester, 'Add generated document');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Generated holiday',
      );
      await tester.tap(find.byTooltip('Save generated document'));
      await tester.pumpAndSettle();
      expect(find.text('Generated holiday'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'missing',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching results'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'holiday',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Generated holiday'));
      await tester.pumpAndSettle();
      expect(find.text('1 encrypted file'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(find.text('Share'), findsOneWidget);
      await tester.tap(find.byTooltip('Delete document'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(wallet.documents.length, 1);
      await tester.tap(find.byTooltip('Delete document'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(wallet.documents, isEmpty);
      expect(find.text('Generated holiday'), findsNothing);
    },
  );
  testWidgets('manual lock and unlock reloads the saved document summary', (
    tester,
  ) async {
    await show(tester);
    await add();
    await tester.pumpAndSettle();
    await wallet.lock();
    await tester.pumpAndSettle();
    expect(find.text('Generated family record'), findsNothing);
    await tester.tap(find.byTooltip('Unlock wallet'));
    await tester.pumpAndSettle();
    expect(find.text('Generated family record'), findsOneWidget);
    expect(memory.wraps, 1);
  });
  testWidgets('idle detail survives a brief switch but grace expiry locks', (
    tester,
  ) async {
    await show(tester);
    await add();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Generated family record'));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(seconds: 30));
    expect(wallet.phase, ExperimentalWalletPhase.ready);
    expect(find.text('Generated family record'), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(wallet.phase, ExperimentalWalletPhase.ready);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(const Duration(minutes: 2));
    await tester.pumpAndSettle();
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(wallet.documents, isEmpty);
    expect(find.text('Generated family record'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  });
  testWidgets(
    'late work cannot consume input while the idle wallet is backgrounded',
    (tester) async {
      await show(tester);
      var consumed = false;
      Stream<Uint8List> source() async* {
        consumed = true;
        yield Uint8List.fromList([7]);
      }

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await expectLater(
        wallet.importDocument(
          plaintext: source(),
          sourceDisplayName: 'fictional.bin',
          kind: ExperimentalDocumentKind.custom,
          personIds: {'self'},
          knownPeople: {'self'},
        ),
        throwsStateError,
      );
      expect(consumed, isFalse);
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    },
  );
  testWidgets('manual lock invalidates an older background timeout', (
    tester,
  ) async {
    await show(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await wallet.lock();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await wallet.unlock();
    await tester.pump(const Duration(minutes: 2));
    expect(wallet.phase, ExperimentalWalletPhase.ready);
  });
  testWidgets('clear lock action stays near the bottom of a locked phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          controller: wallet,
          workflowLocking: true,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.byTooltip('Unlock wallet')).dy,
      greaterThan(700),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'lock clears an unfinished friendly name and cannot save a late form',
    (tester) async {
      await show(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('Add to wallet'),
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await tapWalletAction(tester, 'Add generated document');
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('generatedFriendlyName'));
      await tester.enterText(field, 'Generated private title');
      final input = tester.widget<TextField>(field).controller!;
      final closing = wallet.lock();
      expect(input.text, isEmpty);
      await closing;
      await tester.pumpAndSettle();
      expect(find.text('Generated private title'), findsNothing);
      expect(find.byTooltip('Save generated document'), findsNothing);
    },
  );
  testWidgets(
    'large text fits the generated wallet and naming sheet on a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: ExperimentalEnrolledWalletPage(
              requireSavedProfile: false,
              workflowLocking: true,
              key: ObjectKey(wallet),
              controller: wallet,
            ),
          ),
        ),
      );
      await tester.scrollUntilVisible(
        find.byTooltip('Unlock wallet'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Unlock wallet'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.byTooltip('Add to wallet'),
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await tapWalletAction(tester, 'Add generated document');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
