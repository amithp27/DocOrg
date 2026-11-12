import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/ui_review_adapters.dart';
import 'package:docorg/dev/ui_review_host.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final port = UiReviewRootPort(
      confirmUnlock: () async => true,
      cancelUnlock: () async {},
    );
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    port.destroy();
  });
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      if (finder.evaluate().isNotEmpty) return;
    }
    expect(finder, findsWidgets);
  }

  Future<void> show(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      const DocSafeApp(
        reviewNotice: 'UI REVIEW · Fictional data · File/account actions are simulated · Resets on refresh',
        home: UiReviewHost(),
      ),
    );
    await waitFor(tester, find.byType(ExperimentalEnrolledWalletPage));
    await tester.pumpAndSettle();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump();
  }

  Future<void> findPassport(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Sample passport'),
      160,
      scrollable: find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'review boots shared wallet with fictional documents family and a trip',
    (tester) async {
      await show(tester);
      final wallet = tester
          .widget<ExperimentalEnrolledWalletPage>(
            find.byType(ExperimentalEnrolledWalletPage),
          )
          .controller;
      expect(wallet.documents.length, 3);
      expect(
        wallet.reviewedListing!.household!.members.single.name,
        'Anaya Example',
      );
      expect(
        wallet.reviewedListing!.trips!.trips.single.name,
        'Sample Kerala trip',
      );
      expect(
        wallet.documents.map((doc) => doc.name),
        contains('Sample passport'),
      );
      await findPassport(tester);
      expect(find.text('Sample passport'), findsOneWidget);
      expect(find.textContaining('UI REVIEW'), findsOneWidget);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'review account options explicitly simulate login and open shared profile',
    (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('User'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byTooltip('Open sign-in options'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Open sign-in options'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Continue with Google'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No Google or Apple account'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Use preview account'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byTooltip('Add family member'),
        160,
        scrollable: find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      expect(find.byTooltip('Add family member'), findsOneWidget);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'review viewer uses shared page and bounded sample renderer after simulated unlock',
    (tester) async {
      await show(tester);
      await findPassport(tester);
      await tester.tap(find.text('Sample passport'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('View document'));
      await tester.pump();
      expect(find.text('Preview unlock'), findsNothing);
      await waitFor(tester, find.byType(RawImage));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Private document preview'), findsOneWidget);
      await tester.pump(const Duration(seconds: 35));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(find.bySemanticsLabel('Private document preview'), findsOneWidget);
      expect(find.byTooltip('Unlock wallet'), findsNothing);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'review Download completes the shared consent destination and fresh unlock journey',
    (tester) async {
      await show(tester);
      await findPassport(tester);
      await tester.tap(find.text('Sample passport'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Download original document'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Download'));
      await tester.pumpAndSettle();
      expect(find.text('Preview destination'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Use preview folder'));
      await tester.pumpAndSettle();
      expect(find.text('Preview unlock'), findsNothing);
      expect(find.text('Downloaded'), findsOneWidget);
      expect(find.byTooltip('Unlock wallet'), findsNothing);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'document title/actions center and Edit persists a friendly-name change',
    (tester) async {
      await show(tester);
      await findPassport(tester);
      await tester.tap(find.text('Sample passport'));
      await tester.pumpAndSettle();
      final title = tester.widget<Text>(find.text('Sample passport'));
      expect(title.textAlign, TextAlign.center);
      await tester.tap(find.byTooltip('Edit document name'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('editDocumentName')),
        'My fictional passport',
      );
      await tester.tap(find.byTooltip('Save document changes'));
      await tester.pumpAndSettle();
      expect(find.text('My fictional passport'), findsOneWidget);
      expect(find.text('Sample passport'), findsNothing);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'family filter combines name search, shows selection and handles no matches',
    (tester) async {
      await show(tester);
      expect(find.byTooltip('Filter by family member'), findsNothing);
      await tester.tap(find.byTooltip('Search members'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anaya Example'));
      await tester.pumpAndSettle();
      final controller = tester
          .widget<ExperimentalEnrolledWalletPage>(
            find.byType(ExperimentalEnrolledWalletPage),
          )
          .controller;
      expect(controller.documents.length, 2);
      expect(find.text('Sample Kerala trip'), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'insurance',
      );
      await tester.pumpAndSettle();
      expect(controller.documents.single.name, 'Family insurance');
      await tester.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'no such document',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matching results'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Reset filters'));
      await tester.pumpAndSettle();
      expect(controller.documents.length, 3);
      expect(find.byTooltip('Reset filters'), findsNothing);
      await close(tester);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'universal search finds trips and family while document actions form centered square cards',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await show(tester);
      final search = find.byKey(const ValueKey('storedDocumentSearch'));
      await tester.enterText(search, 'kerala');
      await tester.pumpAndSettle();
      expect(find.text('Sample Kerala trip'), findsOneWidget);
      await tester.enterText(search, 'Anaya');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Sample Kerala trip'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Sample Kerala trip'), findsOneWidget);
      await tester.ensureVisible(search);
      await tester.pumpAndSettle();
      await tester.enterText(search, 'Family insurance');
      await tester.pumpAndSettle();
      expect(find.text('Sample Kerala trip'), findsNothing);
      await tester.tap(find.text('Family insurance', findRichText: false).last);
      await tester.pumpAndSettle();
      final actions = find.descendant(
        of: find.byKey(const ValueKey('documentActions')),
        matching: find.byType(DocSafeIconAction),
      );
      expect(actions, findsNWidgets(6));
      for (final width in [320.0, 390.0, 411.0, 1280.0]) {
        tester.view.physicalSize = Size(width, 900);
        await tester.pumpAndSettle();
        final slots = [
          for (final element in actions.evaluate())
            tester.getRect(find.byWidget(element.widget)),
        ];
        final grid = tester.getRect(
          find.byKey(const ValueKey('documentActions')),
        );
        expect(grid.center.dx, closeTo(width / 2, .1));
        for (var i = 0; i < slots.length; i++) {
          expect(slots[i].width, greaterThanOrEqualTo(48));
          expect(slots[i].height, closeTo(slots[i].width, .1));
          expect(slots[i].top, closeTo(slots[i < 3 ? 0 : 3].top, .1));
        }
        expect(slots[3].top, greaterThan(slots[0].bottom));
        expect(slots[2].right, closeTo(grid.right, .1));
        expect(slots[3].left, closeTo(grid.left, .1));
      }
      tester.view.physicalSize = const Size(320, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await close(tester);
    },
  );
  testWidgets(
    'trip actions align with heading and dates fit narrow large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await show(tester);
      await tester.scrollUntilVisible(
        find.text('Sample Kerala trip'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sample Kerala trip'));
      await tester.pumpAndSettle();
      final heading = tester.getRect(find.byKey(const ValueKey('tripHeading')));
      final edit = tester.getRect(find.byTooltip('Edit trip'));
      final delete = tester.getRect(find.byTooltip('Delete trip'));
      expect(edit.left, greaterThan(heading.right));
      expect(delete.left, greaterThan(edit.left));
      expect(edit.center.dy, closeTo(heading.center.dy, 1));
      expect(delete.center.dy, closeTo(heading.center.dy, 1));
      await tester.scrollUntilVisible(
        find.byTooltip('Add documents to trip'),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final addY = tester.getCenter(find.byTooltip('Add documents to trip')).dy;
      for (final tooltip in [
        'Filter by family member',
        'Filter document type',
        'Sort documents',
      ]) {
        expect(tester.getCenter(find.byTooltip(tooltip)).dy, closeTo(addY, 2));
      }

      await tester.scrollUntilVisible(
        find.textContaining(RegExp(r'^Created ')),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining(RegExp(r'^Created ')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Updated ')), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message?.startsWith('Created 2026-') ?? false),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await close(tester);
    },
  );
}
