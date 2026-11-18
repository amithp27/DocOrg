import 'dart:async';

import 'package:docorg/widgets/trip_planning_section.dart';

import 'support/wallet_actions.dart';

import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/trip_document_picker.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_reminder_values.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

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
    await wallet.unlock();
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Fictional traveler'),
        ],
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    for (final kind in [
      ExperimentalDocumentKind.passport,
      ExperimentalDocumentKind.stays,
    ]) {
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'generated.bin',
        friendlyName: kind == ExperimentalDocumentKind.passport
            ? 'Fictional Passport'
            : 'Fictional Stay',
        kind: kind,
        personIds: {'self'},
        knownPeople: {'self'},
      );
    }
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      DocSafeApp(home: ExperimentalEnrolledWalletPage(controller: wallet)),
    );
    await tester.pumpAndSettle();
    await tapWalletAction(tester, 'Create trip');
    await tester.pumpAndSettle();
  }

  testWidgets(
    'calendar has one Done action and hides the trip Save without reflow',
    (tester) async {
      await show(tester);
      final footer = find.byKey(const ValueKey('trip-form-save-visibility'));
      final before = tester.getRect(footer);
      expect(tester.widget<Visibility>(footer).visible, isTrue);
      await tester.ensureVisible(find.byKey(const ValueKey('trip-start-date')));
      await tester.tap(find.byKey(const ValueKey('trip-start-date')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextButton, 'Done'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Save'), findsNothing);
      expect(tester.widget<Visibility>(footer).visible, isFalse);
      expect(tester.getRect(footer), before);
      expect(find.byTooltip('Save trip').hitTestable(), findsNothing);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(tester.widget<Visibility>(footer).visible, isTrue);
      expect(tester.getRect(footer), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reminder autosave keeps search enabled and query stable while commit is held',
    (tester) async {
      final trip = ExperimentalPrivateTrip(
        id: 'eeeeeeeeeeeeeeeeeeeeeeeeeeeeee01',
        name: 'Stable trip',
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
        travelerIds: {'self'},
        documentIds: {},
        schedule: ExperimentalTripSchedule(start: ReminderDay(2027, 1, 4)),
      );
      await wallet.putTrip(
        trip: trip,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await tester.pumpWidget(
        DocSafeApp(home: ExperimentalEnrolledWalletPage(controller: wallet)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stable trip'));
      await tester.pumpAndSettle();
      final entered = Completer<void>(), release = Completer<void>();
      memory.data!.beforeCommit = () async {
        if (!entered.isCompleted) entered.complete();
        await release.future;
      };
      try {
        await tester.ensureVisible(
          find.byKey(const ValueKey('trip-reminder-timing')),
        );
        await tester.tap(find.byKey(const ValueKey('trip-reminder-timing')));
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(PopupMenuItem<int>, 'One day before'),
        );
        for (var i = 0; i < 200 && !entered.isCompleted; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 2)),
          );
          await tester.pump();
        }
        expect(entered.isCompleted, isTrue);
        await tester.pump();
        final search = find.byKey(const ValueKey('tripDocumentSearch'));
        expect(tester.widget<TextField>(search).enabled, isTrue);
        expect(
          tester
              .widget<DocSafeTripPlanning>(find.byType(DocSafeTripPlanning))
              .enabled,
          isTrue,
        );
        await tester.enterText(search, 'Unmatched query');
        await tester.pump();
        expect(
          tester.widget<TextField>(search).controller!.text,
          'Unmatched query',
        );
      } finally {
        if (!release.isCompleted) release.complete();
        memory.data!.beforeCommit = null;
      }
      for (
        var i = 0;
        i < 200 && wallet.phase != ExperimentalWalletPhase.ready;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(
        wallet.reviewedListing!.trips!.trips.single.schedule!.remindBeforeDays,
        1,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('tripDocumentSearch')))
            .controller!
            .text,
        'Unmatched query',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'task autosave keeps the sheet open; document access and member removal still work',
    (tester) async {
      final stay = wallet.documents.singleWhere(
        (doc) => doc.kind == ExperimentalDocumentKind.stays,
      );
      final task = ExperimentalTripTask(
        id: 'dddddddddddddddddddddddddddddd02',
        title: 'Collect visa',
      );
      final trip = ExperimentalPrivateTrip(
        id: 'dddddddddddddddddddddddddddddd01',
        name: 'Quiet trip',
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
        travelerIds: {'self', 'family'},
        documentIds: {
          stay.documentId
              .map((b) => b.toRadixString(16).padLeft(2, '0'))
              .join(),
        },
        schedule: ExperimentalTripSchedule(start: ReminderDay(2027, 1, 4)),
        tasks: [task],
      );
      await wallet.putTrip(
        trip: trip,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await tester.pumpWidget(
        DocSafeApp(home: ExperimentalEnrolledWalletPage(controller: wallet)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quiet trip'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('open-trip-tasks')));
      await tester.tap(find.byKey(const ValueKey('open-trip-tasks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('complete-task-${task.id}')));
      await tester.pumpAndSettle();
      expect(
        wallet.reviewedListing!.trips!.trips.single.tasks.single.completed,
        isTrue,
      );
      expect(find.byKey(const ValueKey('trip-tasks-sheet')), findsOneWidget);
      expect(find.text('Wallet locked'), findsNothing);
      await tester.drag(
        find.byKey(const ValueKey('trip-tasks-sheet')),
        const Offset(0, 650),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Fictional Stay').hitTestable(),
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Fictional Stay'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Edit document name'), findsOneWidget);
      await tester.tap(find.byType(BackButton).first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('Edit trip').hitTestable(),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Edit trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tripTravelers')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('Manage trip members').hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Manage trip members'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Fictional traveler'),
      );
      await tester.tap(find.byTooltip('Save trip members'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save trip'));
      await tester.pumpAndSettle();
      final saved = wallet.reviewedListing!.trips!.trips.single;
      expect(saved.travelerIds, {'self'});
      expect(saved.schedule!.start, ReminderDay(2027, 1, 4));
      expect(saved.tasks.single.completed, isTrue);
      expect(wallet.reviewedListing!.documents.length, 2);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('trip Save remains above the keyboard and publishes the draft', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetViewInsets);
    await show(tester);
    await tester.enterText(
      find.byKey(const ValueKey('tripName')),
      'Keyboard trip',
    );
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byTooltip('Save trip')).bottom,
      lessThanOrEqualTo(544),
    );
    await tester.tap(find.byTooltip('Save trip'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tripName')), findsNothing);
    expect(wallet.reviewedListing!.trips!.trips.single.name, 'Keyboard trip');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'new trip filters only existing types and keeps a brief-switch draft',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Fictional trip draft',
      );
      await tester.scrollUntilVisible(
        find.byTooltip('Filter document type').hitTestable(),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Filter document type'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Passport'),
        findsNothing,
      );
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Stays'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'PAN'),
        findsNothing,
      );
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Stays'),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.widgetWithText(CheckboxListTile, 'Fictional Stay').hitTestable(),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.widgetWithText(CheckboxListTile, 'Fictional Stay'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckboxListTile, 'Fictional Passport'),
        findsNothing,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump(const Duration(seconds: 15));
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tripName')),
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fictional trip draft'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'custom-type filters are distinct and follow the selected family scope',
    (tester) async {
      for (final entry in [
        ('Rental agreement', 'Generated rent', 'self'),
        ('Medical certificate', 'Generated medical', 'family'),
      ]) {
        await wallet.importDocument(
          plaintext: Stream.value(Uint8List.fromList([7])),
          sourceDisplayName: 'generated.bin',
          friendlyName: entry.$2,
          customTypeName: entry.$1,
          kind: ExperimentalDocumentKind.custom,
          personIds: {entry.$3},
          knownPeople: {'self', 'family'},
        );
      }
      await show(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('Filter document type').hitTestable(),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byTooltip('Filter document type'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Rental agreement'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(
          CheckedPopupMenuItem<String>,
          'Medical certificate',
        ),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Custom document'),
        findsNothing,
      );
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Rental agreement'),
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckboxListTile, 'Generated rent'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckboxListTile, 'Generated medical'),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Filter by family member'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Fictional traveler'),
      );
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckboxListTile, 'Generated medical'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(CheckboxListTile, 'Generated rent'),
        findsNothing,
      );
      await tester.tap(find.byTooltip('Filter document type'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Rental agreement'),
        findsNothing,
      );
      expect(
        find.widgetWithText(
          CheckedPopupMenuItem<String>,
          'Medical certificate',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.widgetWithText(
          CheckedPopupMenuItem<String>,
          'Medical certificate',
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Trip creates encrypted links, survives relock and exposes traveler IDs without copies',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Fictional Holiday',
      );
      await tester.tap(find.byKey(const ValueKey('tripTravelers')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage trip members'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Fictional traveler'),
      );
      await tester.tap(find.byTooltip('Save trip members'));
      await tester.pumpAndSettle();
      final stay = find.widgetWithText(CheckboxListTile, 'Fictional Stay');
      await tester.scrollUntilVisible(
        stay,
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(stay);
      await tester.pumpAndSettle();
      final save = find.byTooltip('Save trip');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final trip = wallet.reviewedListing!.trips!.trips.single;
      expect(trip.travelerIds, {'self', 'family'});
      expect(trip.documentIds.length, 1);
      expect(wallet.reviewedListing!.documents.length, 2);
      await wallet.lock();
      await wallet.unlock();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fictional Holiday'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Fictional Stay'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fictional Stay'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tripTravelers')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('tripTravelers')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('trip-person-self')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('trip-person-self')));
      await tester.pumpAndSettle();
      expect(find.text('Fictional Passport'), findsOneWidget);
      expect(wallet.reviewedListing!.documents.length, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'saved trip adds existing documents without copying and manages members',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Linked holiday',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Save trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Linked holiday'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('Add documents to trip'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add documents to trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Choose wallet documents'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ExperimentalTripDocumentPicker),
          matching: find.widgetWithText(CheckboxListTile, 'Fictional Stay'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add selected documents'));
      await tester.pumpAndSettle();
      expect(wallet.reviewedListing!.trips!.trips.single.documentIds.length, 1);
      expect(wallet.reviewedListing!.documents.length, 2);
      await tester.scrollUntilVisible(
        find.text('Fictional Stay'),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fictional Stay'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('tripTravelers')),
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('tripTravelers')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Manage trip members'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(CheckboxListTile, 'Fictional traveler'),
      );
      await tester.tap(find.byTooltip('Save trip members'));
      await tester.pumpAndSettle();
      expect(wallet.reviewedListing!.trips!.trips.single.travelerIds, {
        'self',
        'family',
      });
      expect(wallet.reviewedListing!.trips!.trips.single.documentIds.length, 1);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'lock revokes an open trip attachment picker and clears selections',
    (tester) async {
      await show(tester);
      await tester.scrollUntilVisible(
        find.byTooltip('Add documents to trip'),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add documents to trip'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Choose wallet documents'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ExperimentalTripDocumentPicker),
          matching: find.widgetWithText(CheckboxListTile, 'Fictional Stay'),
        ),
      );
      await wallet.lock();
      await wallet.unlock();
      await tester.pumpAndSettle();
      expect(find.text('Fictional Stay'), findsNothing);
      expect(find.byTooltip('Add selected documents'), findsNothing);
      expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
      expect(wallet.reviewedListing!.documents.length, 2);
    },
  );
  testWidgets(
    'trip draft is concealed and cannot revive after lock and a new unlock',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Fictional private draft',
      );
      await wallet.lock();
      await wallet.unlock();
      await tester.pumpAndSettle();
      expect(find.text('Fictional private draft'), findsNothing);
      expect(find.text('Fictional traveler'), findsNothing);
      expect(find.byTooltip('Save trip'), findsNothing);
      expect(
        find.text('Wallet changed or locked. Reopen this trip.'),
        findsOneWidget,
      );
      expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
    },
  );
  testWidgets('Back confirms discard and preserving a draft keeps editing', (
    tester,
  ) async {
    await show(tester);
    await tester.enterText(
      find.byKey(const ValueKey('tripName')),
      'Fictional unfinished trip',
    );
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Fictional unfinished trip'), findsOneWidget);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tripName')), findsNothing);
    expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
  });
  testWidgets('trip editor fits narrow screens with 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: DocSafeApp(
          home: ExperimentalEnrolledWalletPage(controller: wallet),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapWalletAction(tester, 'Create trip');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('Save trip'),
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 25,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
