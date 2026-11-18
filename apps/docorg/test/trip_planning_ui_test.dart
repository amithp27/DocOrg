import 'dart:ui' show SemanticsAction;

import 'package:docorg/main.dart';
import 'package:docorg/widgets/trip_planning_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_reminder_values.dart';

void main() {
  late ValueNotifier<int> revision;
  List<ExperimentalTripTask> tasks = [];
  ExperimentalTripSchedule? schedule;
  var current = true, writes = 0;
  setUp(() {
    revision = ValueNotifier(0);
    tasks = [];
    schedule = null;
    current = true;
    writes = 0;
  });
  tearDown(() => revision.dispose());
  Future<void> show(WidgetTester tester) => tester.pumpWidget(
    DocSafeApp(
      home: Scaffold(
        body: StatefulBuilder(
          builder: (_, setState) => SingleChildScrollView(
            child: Column(
              children: [
                const Text('Trip background'),
                DocSafeTripPlanning(
                  schedule: schedule,
                  tasks: tasks,
                  enabled: true,
                  revision: revision,
                  isCurrent: () => current,
                  onSchedule: (next) async {
                    setState(() => schedule = next);
                    writes++;
                  },
                  onTasks: (next) async {
                    setState(() => tasks = next);
                    writes++;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('60% sheet supports task CRUD, completion and swipe dismissal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('open-trip-tasks')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<DraggableScrollableSheet>(
            find.byType(DraggableScrollableSheet),
          )
          .initialChildSize,
      .6,
    );
    expect(
      tester.getRect(find.byKey(const ValueKey('trip-tasks-sheet'))).top,
      greaterThan(200),
    );
    await tester.tap(find.byKey(const ValueKey('add-trip-task')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('trip-task-title')),
      'Collect visa',
    );
    await tester.tap(find.byKey(const ValueKey('save-trip-task')));
    await tester.pumpAndSettle();
    final id = tasks.single.id;
    expect(tasks.single.title, 'Collect visa');
    await tester.tap(find.byKey(ValueKey('task-options-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('trip-task-title')),
      'Collect updated visa',
    );
    await tester.tap(find.byKey(const ValueKey('save-trip-task')));
    await tester.pumpAndSettle();
    expect(tasks.single.id, id);
    await tester.tap(find.byKey(ValueKey('complete-task-$id')));
    await tester.pumpAndSettle();
    expect(tasks.single.completed, isTrue);
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('complete-task-$id')));
    await tester.pumpAndSettle();
    expect(tasks.single.completed, isFalse);
    await tester.tap(find.byKey(ValueKey('task-options-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(tasks, isEmpty);
    expect(writes, 5);
    await tester.drag(
      find.byKey(const ValueKey('trip-tasks-sheet')),
      const Offset(0, 650),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('trip-tasks-sheet')), findsNothing);
    expect(find.text('Trip background'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('task label and checkbox share one completion hit target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    addTearDown(semantics.dispose);
    tasks = [ExperimentalTripTask(id: '1' * 32, title: 'Generated task label')];
    await show(tester);
    await tester.tap(find.byKey(const ValueKey('open-trip-tasks')));
    await tester.pumpAndSettle();
    final tile = find.byKey(ValueKey('complete-task-${tasks.single.id}'));
    expect(
      tester.widget<CheckboxListTile>(tile).controlAffinity,
      ListTileControlAffinity.leading,
    );
    await tester.tap(find.text('Generated task label'));
    await tester.pumpAndSettle();
    expect(tasks.single.completed, isTrue);
    expect(writes, 1);
    await tester.tap(find.text('Completed'));
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(tasks.single.completed, isFalse);
    expect(writes, 2);
    final options = find.byKey(ValueKey('task-options-${tasks.single.id}'));
    expect(tester.getRect(options).width, greaterThanOrEqualTo(48));
    await tester.tap(options);
    await tester.pumpAndSettle();
    expect(tasks.single.completed, isFalse);
    expect(writes, 2);
    expect(find.text('Edit'), findsOneWidget);
  });
  testWidgets(
    'native drag handle accessibility action dismisses the task sheet',
    (tester) async {
      final semantics = tester.ensureSemantics();
      addTearDown(semantics.dispose);
      await show(tester);
      await tester.tap(find.byKey(const ValueKey('open-trip-tasks')));
      await tester.pumpAndSettle();
      final handle = find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.button == true &&
            widget.properties.label == 'Dismiss' &&
            widget.properties.onTap != null,
      );
      expect(handle, findsOneWidget);
      final node = tester.getSemantics(handle);
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        node.id,
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip-tasks-sheet')), findsNothing);
      expect(find.text('Trip background'), findsOneWidget);
    },
  );

  testWidgets(
    'one range calendar selects start then end; Cancel and Clear preserve tasks',
    (tester) async {
      final today = DateTime.now();
      tasks = [ExperimentalTripTask(id: '1' * 32, title: 'Keep this task')];
      await show(tester);
      await tester.tap(find.byKey(const ValueKey('trip-start-date')));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(schedule, isNull);
      expect(writes, 0);
      await tester.tap(find.byKey(const ValueKey('trip-return-date')));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(TextButton, 'Done');
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      await tester.tap(find.text('10').hitTestable().first);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      await tester.tap(find.text('15').hitTestable().first);
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(save).onPressed, isNotNull);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(schedule!.start, ReminderDay(today.year, today.month, 10));
      expect(schedule!.end, ReminderDay(today.year, today.month, 15));
      expect(writes, 1);
      final saved = schedule;
      await tester.tap(find.byKey(const ValueKey('trip-start-date')));
      await tester.pumpAndSettle();
      final range = tester
          .widget<DateRangePickerDialog>(find.byType(DateRangePickerDialog))
          .initialDateRange!;
      expect(ReminderDay.fromDate(range.start), saved!.start);
      expect(ReminderDay.fromDate(range.end), saved.end);
      await tester.tap(find.text('20').hitTestable().first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(identical(schedule, saved), isTrue);
      expect(writes, 1);
      await tester.tap(find.byKey(const ValueKey('trip-reminder-timing')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PopupMenuItem<int>, 'One day before'),
      );
      await tester.pumpAndSettle();
      expect(schedule!.reminderDay, schedule!.start.addDays(-1));
      await tester.tap(find.byKey(const ValueKey('trip-clear-dates')));
      await tester.pumpAndSettle();
      expect(schedule, isNull);
      expect(tasks.single.title, 'Keep this task');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'small screen, enlarged text, Cancel and revocation keep drafts private',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      addTearDown(tester.view.resetViewInsets);
      await show(tester);
      await tester.ensureVisible(find.byKey(const ValueKey('open-trip-tasks')));
      await tester.tap(find.byKey(const ValueKey('open-trip-tasks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-trip-task')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('trip-task-title')),
        'Private draft',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(const ValueKey('save-trip-task'))).bottom,
        lessThanOrEqualTo(380),
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding();
      expect(tasks, isEmpty);
      expect(writes, 0);
      await tester.tap(find.byKey(const ValueKey('add-trip-task')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('trip-task-title')),
        'Private draft',
      );
      current = false;
      revision.value++;
      await tester.pumpAndSettle();
      expect(find.text('Private draft'), findsNothing);
      expect(find.text('Wallet locked'), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [320.0, 390.0]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('date clear and reminder timing align at $width / $scale', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        schedule = ExperimentalTripSchedule(
          start: ReminderDay(2027, 3, 12),
          end: ReminderDay(2027, 3, 15),
        );
        await show(tester);
        final row = find.byKey(const ValueKey('trip-date-controls'));
        expect(
          find.descendant(of: row, matching: find.byTooltip('Clear dates')),
          findsOneWidget,
        );
        final clear = tester.widget<IconButton>(
          find.byKey(const ValueKey('trip-clear-dates')),
        );
        expect((clear.icon as Icon).icon, Icons.close_rounded);
        final timing = find.byKey(const ValueKey('trip-reminder-timing'));
        await tester.ensureVisible(timing);
        expect(find.byType(PopupMenuItem<int>), findsNothing);
        expect(find.byType(Switch), findsNothing);
        expect(schedule!.remindBeforeDays, isNull);
        expect(tester.widget<PopupMenuButton<int>>(timing).enabled, isTrue);
        await tester.tap(timing);
        await tester.pumpAndSettle();
        await tester.tap(
          find.widgetWithText(PopupMenuItem<int>, '90 days before'),
        );
        await tester.pumpAndSettle();
        expect(schedule!.remindBeforeDays, 90);
        await tester.tap(timing);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Select'));
        await tester.pumpAndSettle();
        expect(schedule!.reminderDay, isNull);
        await tester.ensureVisible(
          find.byKey(const ValueKey('trip-start-date')),
        );
        await tester.tap(find.byKey(const ValueKey('trip-start-date')));
        await tester.pumpAndSettle();
        expect(find.byType(DateRangePickerDialog), findsOneWidget);
        final popup = tester.getRect(
          find.byKey(const ValueKey('trip-range-popup')),
        );
        expect(popup.left, greaterThanOrEqualTo(16));
        expect(popup.right, lessThanOrEqualTo(width - 16));
        expect(popup.top, greaterThan(0));
        expect(popup.bottom, lessThan(844));
        expect(popup.height, lessThanOrEqualTo(620));
        expect(tester.takeException(), isNull);
        current = false;
        revision.value++;
        await tester.pumpAndSettle();
        expect(find.byType(DateRangePickerDialog), findsNothing);
        expect(find.text('Wallet locked'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
