/// User-entered reminder drafts; no document bytes, file references or platform API.
library;

enum ExpiryReminderRepeat { once, daily, weekly }

ReminderDay? nextCalendarReminderDay(
  DocumentReminderDraft reminder,
  ReminderDay day,
) {
  if (!reminder.enabled) return null;
  final first = reminder.date.addDays(-reminder.leadDays);
  if (first.compareTo(day) >= 0) return first;
  if (reminder.repeat == ExpiryReminderRepeat.once) return null;
  final interval = reminder.repeat == ExpiryReminderRepeat.daily ? 1 : 7;
  final elapsed = day.utcCalendar.difference(first.utcCalendar).inDays;
  final steps = (elapsed + interval - 1) ~/ interval;
  final result = first.utcCalendar.add(Duration(days: steps * interval));
  return result.year > 9999 ? null : ReminderDay.fromDate(result);
}

/// A user-confirmed calendar date, independent of locale and time zone.
final class ReminderDay implements Comparable<ReminderDay> {
  ReminderDay(this.year, this.month, this.day) {
    final date = DateTime.utc(year, month, day);
    if (year < 1 ||
        year > 9999 ||
        date.year != year ||
        date.month != month ||
        date.day != day) {
      throw ArgumentError('Invalid reminder calendar date');
    }
  }

  factory ReminderDay.parse(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw const FormatException('Invalid reminder date encoding');
    }
    try {
      return ReminderDay(
        int.parse(value.substring(0, 4)),
        int.parse(value.substring(5, 7)),
        int.parse(value.substring(8)),
      );
    } on ArgumentError {
      throw const FormatException('Invalid reminder date');
    }
  }

  factory ReminderDay.fromDate(DateTime value) =>
      ReminderDay(value.year, value.month, value.day);

  final int year, month, day;
  DateTime get utcCalendar => DateTime.utc(year, month, day);

  ReminderDay addDays(int days) =>
      ReminderDay.fromDate(utcCalendar.add(Duration(days: days)));

  @override
  int compareTo(ReminderDay other) => utcCalendar.compareTo(other.utcCalendar);
  @override
  bool operator ==(Object other) =>
      other is ReminderDay && compareTo(other) == 0;
  @override
  int get hashCode => Object.hash(year, month, day);
  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-'
      '${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

/// Unbound Add/Edit draft. Storage binds this to actual document/asset IDs in
/// the same publication that creates or edits the document.
final class DocumentReminderDraft {
  DocumentReminderDraft({
    required this.date,
    this.leadDays = 7,
    this.repeat = ExpiryReminderRepeat.once,
    this.enabled = true,
    this.enablePhoneNotifications,
  }) {
    if (!const {0, 1, 7, 30, 90}.contains(leadDays))
      throw ArgumentError('Unsupported reminder advance notice');
    date.addDays(-leadDays);
  }
  final ReminderDay date;
  final int leadDays;
  final ExpiryReminderRepeat repeat;
  final bool enabled;

  /// Null preserves the global choice; only explicit permission consent sets it.
  final bool? enablePhoneNotifications;
  DocumentReminderDraft withPhoneNotifications(bool enabled) =>
      DocumentReminderDraft(
        date: date,
        leadDays: leadDays,
        repeat: repeat,
        enabled: this.enabled,
        enablePhoneNotifications: enabled,
      );
}
