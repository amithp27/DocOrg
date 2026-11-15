import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_reminder_values.dart';

String id(int n) => n.toRadixString(16).padLeft(32, '0');
ExperimentalPrivateTrip trip({
  ExperimentalTripSchedule? schedule,
  List<ExperimentalTripTask> tasks = const [],
}) => ExperimentalPrivateTrip(
  id: id(1),
  name: 'Fictional trip',
  createdAtUtc: DateTime.utc(2026),
  updatedAtUtc: DateTime.utc(2026),
  travelerIds: {'self'},
  documentIds: {id(2)},
  schedule: schedule,
  tasks: tasks,
);

void main() {
  test(
    'optional dates keep legacy bytes and planned registry roundtrips as V3',
    () {
      final legacy = ExperimentalPrivateTrips([trip()]);
      expect(jsonDecode(utf8.decode(legacy.encode()))['version'], 1);
      final plan = trip(
        schedule: ExperimentalTripSchedule(
          start: ReminderDay(2027, 2, 28),
          end: ReminderDay(2027, 2, 28),
          remindBeforeDays: 1,
        ),
        tasks: [
          ExperimentalTripTask(
            id: id(3),
            title: 'Collect visa',
            reminder: DocumentReminderDraft(
              date: ReminderDay(2027, 2, 1),
              leadDays: 0,
            ),
          ),
        ],
      );
      final bytes = ExperimentalPrivateTrips([plan]).encode();
      expect(jsonDecode(utf8.decode(bytes))['version'], 3);
      final restored = ExperimentalPrivateTrips.decode(bytes).trips.single;
      expect(restored.schedule!.reminderDay, ReminderDay(2027, 2, 27));
      expect(restored.tasks.single.title, 'Collect visa');
      expect(restored.tasks.single.reminder!.date, ReminderDay(2027, 2, 1));
      expect(ExperimentalPrivateTrips([restored]).encode(), bytes);
    },
  );
  test(
    'unlink and member edits preserve planning; deleting a trip removes it',
    () {
      final original = trip(
        schedule: ExperimentalTripSchedule(start: ReminderDay(2027, 1, 1)),
        tasks: [ExperimentalTripTask(id: id(3), title: 'Currency')],
      );
      final registry = ExperimentalPrivateTrips([original]);
      final unlinked = registry
          .withoutDocument(id(2), changedAtUtc: DateTime.utc(2026, 2))
          .trips
          .single;
      expect(unlinked.documentIds, isEmpty);
      expect(unlinked.schedule!.start, original.schedule!.start);
      expect(unlinked.tasks.single.title, 'Currency');
      final changed = unlinked.copyWith(travelerIds: {});
      expect(changed.tasks.single.title, 'Currency');
      expect(registry.remove(original.id).trips, isEmpty);
    },
  );
  test('task completion/removal and date clearing are immutable', () {
    final task = ExperimentalTripTask(id: id(3), title: 'Visa');
    final original = trip(
      schedule: ExperimentalTripSchedule(start: ReminderDay(2027, 1, 1)),
      tasks: [task],
    );
    final changed = original.copyWith(
      tasks: [task.copyWith(completed: true)],
      clearSchedule: true,
    );
    expect(original.tasks.single.completed, isFalse);
    expect(original.schedule, isNotNull);
    expect(changed.tasks.single.completed, isTrue);
    expect(changed.schedule, isNull);
    expect(() => original.tasks.clear(), throwsUnsupportedError);
  });
  test(
    'invalid dates/tasks/folder planning and unknown fields are refused',
    () {
      expect(
        () => ExperimentalTripSchedule(
          start: ReminderDay(2027, 2, 2),
          end: ReminderDay(2027, 2, 1),
        ),
        throwsArgumentError,
      );
      expect(
        () => trip(
          tasks: List.generate(
            33,
            (n) => ExperimentalTripTask(id: id(n + 3), title: 'Task'),
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => trip(
          tasks: List.filled(2, ExperimentalTripTask(id: id(3), title: 'Task')),
        ),
        throwsArgumentError,
      );
      expect(
        () => ExperimentalTripTask(id: id(3), title: '  '),
        throwsArgumentError,
      );
      expect(
        () => ExperimentalPrivateTrip(
          id: id(1),
          name: 'Folder',
          isFolder: true,
          createdAtUtc: DateTime.utc(2026),
          updatedAtUtc: DateTime.utc(2026),
          schedule: ExperimentalTripSchedule(start: ReminderDay(2027, 1, 1)),
        ),
        throwsArgumentError,
      );
      final encoded = jsonDecode(
        utf8.decode(
          ExperimentalPrivateTrips([
            trip(
              tasks: [ExperimentalTripTask(id: id(3), title: 'Task')],
            ),
          ]).encode(),
        ),
      );
      encoded['trips'][0]['tasks'][0]['unknown'] = true;
      expect(
        () => ExperimentalPrivateTrips.decode(
          Uint8List.fromList(utf8.encode(jsonEncode(encoded))),
        ),
        throwsFormatException,
      );
    },
  );
}
