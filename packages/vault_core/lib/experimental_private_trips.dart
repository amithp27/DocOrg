/// Portable, immutable trip links. Encryption/storage and UI consent are external.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'experimental_reminder_values.dart';

/// Optional calendar dates. A return date and notification are never required.
final class ExperimentalTripSchedule {
  ExperimentalTripSchedule({
    required this.start,
    this.end,
    this.remindBeforeDays,
  }) {
    if ((end != null && end!.compareTo(start) < 0) ||
        (remindBeforeDays != null &&
            !const {0, 1, 7, 30, 90}.contains(remindBeforeDays))) {
      throw ArgumentError('Invalid trip dates or advance notice');
    }
    if (remindBeforeDays != null) start.addDays(-remindBeforeDays!);
  }
  final ReminderDay start;
  final ReminderDay? end;
  final int? remindBeforeDays;
  ReminderDay? get reminderDay =>
      remindBeforeDays == null ? null : start.addDays(-remindBeforeDays!);
  Map<String, Object?> toJson() => {
    'start': start.toString(),
    'end': end?.toString(),
    'lead': remindBeforeDays,
  };
  factory ExperimentalTripSchedule.fromJson(Map value) {
    if (value.length != 3 ||
        !value.keys.toSet().containsAll({'start', 'end', 'lead'}) ||
        value['start'] is! String ||
        (value['end'] != null && value['end'] is! String) ||
        (value['lead'] != null && value['lead'] is! int))
      throw const FormatException('Trip date fields');
    return ExperimentalTripSchedule(
      start: ReminderDay.parse(value['start'] as String),
      end: value['end'] == null
          ? null
          : ReminderDay.parse(value['end'] as String),
      remindBeforeDays: value['lead'] as int?,
    );
  }
}

/// A trip preparation item; it has no file/identity relationship of its own.
final class ExperimentalTripTask {
  ExperimentalTripTask({
    required String id,
    required String title,
    this.completed = false,
    this.reminder,
  }) : id = _id(id),
       title = title.trim() {
    if (!_text(this.title, 120)) throw ArgumentError('Task title bounds');
  }
  final String id, title;
  final bool completed;
  final DocumentReminderDraft? reminder;
  ExperimentalTripTask copyWith({
    String? title,
    bool? completed,
    DocumentReminderDraft? reminder,
    bool clearReminder = false,
  }) => ExperimentalTripTask(
    id: id,
    title: title ?? this.title,
    completed: completed ?? this.completed,
    reminder: clearReminder ? null : reminder ?? this.reminder,
  );
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'done': completed,
    'reminder': reminder == null
        ? null
        : {
            'date': reminder!.date.toString(),
            'lead': reminder!.leadDays,
            'repeat': reminder!.repeat.name,
            'enabled': reminder!.enabled,
          },
  };
  factory ExperimentalTripTask.fromJson(Map value) {
    if (value.length != 4 ||
        !value.keys.toSet().containsAll({'id', 'title', 'done', 'reminder'}) ||
        value['id'] is! String ||
        value['title'] is! String ||
        value['done'] is! bool) {
      throw const FormatException('Task fields');
    }
    final raw = value['reminder'];
    DocumentReminderDraft? reminder;
    if (raw != null) {
      if (raw is! Map ||
          raw.length != 4 ||
          !raw.keys.toSet().containsAll({
            'date',
            'lead',
            'repeat',
            'enabled',
          }) ||
          raw['date'] is! String ||
          raw['lead'] is! int ||
          raw['repeat'] is! String ||
          raw['enabled'] is! bool) {
        throw const FormatException('Task reminder fields');
      }
      reminder = DocumentReminderDraft(
        date: ReminderDay.parse(raw['date'] as String),
        leadDays: raw['lead'] as int,
        repeat: ExpiryReminderRepeat.values.byName(raw['repeat'] as String),
        enabled: raw['enabled'] as bool,
      );
    }
    return ExperimentalTripTask(
      id: value['id'] as String,
      title: value['title'] as String,
      completed: value['done'] as bool,
      reminder: reminder,
    );
  }
}

String _id(String value) {
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(value) ||
      value == '00000000000000000000000000000000') {
    throw ArgumentError('Trip identity bounds');
  }
  return value;
}

bool _text(String value, int maximum) =>
    value.trim().isNotEmpty &&
    value.runes.length <= maximum &&
    utf8.encode(value).length <= maximum * 4 &&
    utf8.decode(utf8.encode(value), allowMalformed: false) == value &&
    !value.runes.any((r) => r < 32 || r == 127);

bool _time(DateTime value) =>
    value.isUtc &&
    value.millisecondsSinceEpoch >= 0 &&
    value.millisecondsSinceEpoch <= 253402300799999;

final class ExperimentalPrivateTrip {
  ExperimentalPrivateTrip({
    required String id,
    required String name,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.isFolder = false,
    Set<String> travelerIds = const {},
    Set<String> documentIds = const {},
    this.schedule,
    Iterable<ExperimentalTripTask> tasks = const [],
  }) : id = _id(id),
       name = name.trim(),
       travelerIds = Set.unmodifiable(travelerIds),
       documentIds = Set.unmodifiable(documentIds),
       tasks = List.unmodifiable(tasks.take(maxTasks + 1)) {
    if (!_text(this.name, 120) ||
        !_time(createdAtUtc) ||
        !_time(updatedAtUtc) ||
        updatedAtUtc.isBefore(createdAtUtc) ||
        travelerIds.length > 32 ||
        travelerIds.any((value) => !_text(value, 128)) ||
        documentIds.length > 128 ||
        this.tasks.length > maxTasks ||
        this.tasks.map((t) => t.id).toSet().length != this.tasks.length ||
        (isFolder && (schedule != null || this.tasks.isNotEmpty))) {
      throw ArgumentError('Trip metadata bounds');
    }
    for (final value in documentIds) {
      _id(value);
    }
  }
  final String id, name;
  final bool isFolder;
  final DateTime createdAtUtc, updatedAtUtc;
  final Set<String> travelerIds, documentIds;
  static const maxTasks = 32;
  final ExperimentalTripSchedule? schedule;
  final List<ExperimentalTripTask> tasks;
  bool get hasPlanning => schedule != null || tasks.isNotEmpty;

  ExperimentalPrivateTrip copyWith({
    String? name,
    DateTime? updatedAtUtc,
    Set<String>? travelerIds,
    Set<String>? documentIds,
    ExperimentalTripSchedule? schedule,
    bool clearSchedule = false,
    Iterable<ExperimentalTripTask>? tasks,
  }) => ExperimentalPrivateTrip(
    id: id,
    isFolder: isFolder,
    name: name ?? this.name,
    createdAtUtc: createdAtUtc,
    updatedAtUtc: updatedAtUtc ?? this.updatedAtUtc,
    travelerIds: travelerIds ?? this.travelerIds,
    documentIds: documentIds ?? this.documentIds,
    schedule: clearSchedule ? null : schedule ?? this.schedule,
    tasks: tasks ?? this.tasks,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'name': name,
    'created': createdAtUtc.millisecondsSinceEpoch,
    'updated': updatedAtUtc.millisecondsSinceEpoch,
    'travelers': travelerIds.toList()..sort(),
    'documents': documentIds.toList()..sort(),
    if (isFolder) 'folder': true,
    if (schedule != null) 'schedule': schedule!.toJson(),
    if (tasks.isNotEmpty) 'tasks': [for (final task in tasks) task.toJson()],
  };
}

final class ExperimentalPrivateTrips {
  ExperimentalPrivateTrips(Iterable<ExperimentalPrivateTrip> values)
    : trips = List.unmodifiable(values) {
    if (trips.length > maxTrips ||
        trips.map((t) => t.id).toSet().length != trips.length ||
        trips.fold<int>(0, (n, t) => n + t.documentIds.length) > maxLinks) {
      throw ArgumentError('Trip registry bounds');
    }
  }
  static const maxTrips = 64, maxLinks = 1024, maxEncodedBytes = 32768;
  final List<ExperimentalPrivateTrip> trips;

  ExperimentalPrivateTrips put(ExperimentalPrivateTrip next) {
    for (final previous in trips.where((t) => t.id == next.id)) {
      if (previous.isFolder != next.isFolder ||
          previous.createdAtUtc != next.createdAtUtc ||
          next.updatedAtUtc.isBefore(previous.updatedAtUtc)) {
        throw StateError('Trip creation/time cannot be rewritten');
      }
    }
    return ExperimentalPrivateTrips([
      for (final previous in trips)
        if (previous.id != next.id) previous,
      next,
    ]);
  }

  ExperimentalPrivateTrips remove(String id) {
    if (!trips.any((t) => t.id == id)) throw StateError('Trip missing');
    return ExperimentalPrivateTrips(trips.where((t) => t.id != id));
  }

  /// Logical document deletion unlinks it from every trip in the same commit.
  ExperimentalPrivateTrips withoutDocument(
    String id, {
    required DateTime changedAtUtc,
  }) => ExperimentalPrivateTrips([
    for (final trip in trips)
      if (!trip.documentIds.contains(id))
        trip
      else
        ExperimentalPrivateTrip(
          id: trip.id,
          isFolder: trip.isFolder,
          name: trip.name,
          createdAtUtc: trip.createdAtUtc,
          updatedAtUtc: changedAtUtc.isBefore(trip.updatedAtUtc)
              ? trip.updatedAtUtc
              : changedAtUtc,
          travelerIds: trip.travelerIds,
          documentIds: trip.documentIds.difference({id}),
          schedule: trip.schedule,
          tasks: trip.tasks,
        ),
  ]);

  void requireReferences({
    required Set<String> people,
    required Set<String> documents,
  }) {
    for (final trip in trips) {
      if (!people.containsAll(trip.travelerIds) ||
          !documents.containsAll(trip.documentIds)) {
        throw StateError('Dangling trip reference');
      }
    }
  }

  Uint8List encode() {
    final ordered = [...trips]..sort((a, b) => a.id.compareTo(b.id));
    final bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'version': trips.any((trip) => trip.hasPlanning)
              ? 3
              : trips.any((trip) => trip.isFolder)
              ? 2
              : 1,
          'trips': [for (final trip in ordered) trip.toJson()],
        }),
      ),
    );
    if (bytes.length > maxEncodedBytes)
      throw const FormatException('Trip registry byte limit');
    return bytes;
  }

  static ExperimentalPrivateTrips decode(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxEncodedBytes)
      throw const FormatException('Trip registry byte bounds');
    try {
      final root = jsonDecode(utf8.decode(bytes, allowMalformed: false));
      if (root is! Map ||
          root.length != 2 ||
          ![1, 2, 3].contains(root['version']) ||
          root['trips'] is! List ||
          (root['trips'] as List).length > maxTrips)
        throw const FormatException('Unsupported trip registry');
      Set<String> strings(Object? raw) {
        if (raw is! List || raw.length > 128 || raw.any((v) => v is! String))
          throw const FormatException('Trip references');
        final values = raw.cast<String>().toSet();
        if (values.length != raw.length)
          throw const FormatException('Duplicate trip reference');
        return values;
      }

      final result = ExperimentalPrivateTrips([
        for (final raw in root['trips'] as List)
          () {
            if (raw is! Map ||
                !raw.keys.toSet().containsAll({
                  'id',
                  'name',
                  'created',
                  'updated',
                  'travelers',
                  'documents',
                }) ||
                !raw.keys.every(
                  {
                    'id',
                    'name',
                    'created',
                    'updated',
                    'travelers',
                    'documents',
                    if (root['version'] != 1) 'folder',
                    if (root['version'] == 3) ...['schedule', 'tasks'],
                  }.contains,
                ) ||
                (raw.containsKey('folder') && raw['folder'] != true) ||
                raw['id'] is! String ||
                raw['name'] is! String ||
                raw['created'] is! int ||
                raw['updated'] is! int)
              throw const FormatException('Trip fields');
            return ExperimentalPrivateTrip(
              id: raw['id'] as String,
              isFolder: raw['folder'] == true,
              name: raw['name'] as String,
              createdAtUtc: DateTime.fromMillisecondsSinceEpoch(
                raw['created'] as int,
                isUtc: true,
              ),
              updatedAtUtc: DateTime.fromMillisecondsSinceEpoch(
                raw['updated'] as int,
                isUtc: true,
              ),
              travelerIds: strings(raw['travelers']),
              documentIds: strings(raw['documents']),
              schedule: raw.containsKey('schedule')
                  ? ExperimentalTripSchedule.fromJson(raw['schedule'] as Map)
                  : null,
              tasks: raw.containsKey('tasks')
                  ? (raw['tasks'] as List).map(
                      (t) => ExperimentalTripTask.fromJson(t as Map),
                    )
                  : const [],
            );
          }(),
      ]);
      final canonical = result.encode();
      if (canonical.length != bytes.length)
        throw const FormatException('Noncanonical trip registry');
      for (var i = 0; i < bytes.length; i++) {
        if (canonical[i] != bytes[i])
          throw const FormatException('Noncanonical trip registry');
      }
      return result;
    } on ArgumentError {
      throw const FormatException('Invalid trip metadata');
    } on TypeError {
      throw const FormatException('Invalid trip field types');
    }
  }
}
