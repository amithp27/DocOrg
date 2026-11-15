import 'package:docorg/main.dart';
import 'package:docorg/widgets/trip_planning_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_private_trips.dart';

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

  testWidgets(
    'dates are optional calendar dialogs; cancellation and clearing preserve tasks',
    (tester) async {
      await show(tester);
      await tester.tap(find.byKey(const ValueKey('trip-start-date')));
      await tester.pumpAndSettle();
      expect(find.byType(CalendarDatePicker), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(schedule, isNull);
      expect(writes, 0);
      await tester.tap(find.byKey(const ValueKey('trip-start-date')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(schedule!.end, isNull);
      expect(schedule!.reminderDay, isNull);
      await tester.tap(find.byKey(const ValueKey('trip-return-date')));
      await tester.pumpAndSettle();
      final calendar = tester.widget<CalendarDatePicker>(
        find.byType(CalendarDatePicker),
      );
      expect(calendar.firstDate.year, schedule!.start.year);
      expect(calendar.firstDate.month, schedule!.start.month);
      expect(calendar.firstDate.day, schedule!.start.day);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(schedule!.end, schedule!.start);
      await tester.tap(find.byKey(const ValueKey('trip-reminder-toggle')));
      await tester.pumpAndSettle();
      expect(schedule!.reminderDay, schedule!.start.addDays(-1));
      await tester.tap(find.byTooltip('Clear dates'));
      await tester.pumpAndSettle();
      expect(schedule, isNull);
      expect(tasks, isEmpty);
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
}
