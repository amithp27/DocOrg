/// Calendar-only reminder projection. No file reads or platform notifications.
library;

import 'experimental_preferences.dart';

/// A missed backup stays due until a new fully verified backup is recorded.
/// Monthly reminders clamp to the last day of the following calendar month.
ReminderDay? nextBackupReminderDay(ExperimentalUserPreferences preferences) {
  if (preferences.backupReminder == BackupReminderFrequency.off) return null;
  final started = preferences.remindersEnabledAtUtc;
  if (started == null) return null;
  final verified = preferences.lastVerifiedBackup?.verifiedAtUtc;
  final anchor = verified != null && verified.isAfter(started)
      ? verified
      : started;
  final day = ReminderDay.fromDate(anchor.toLocal());
  if (preferences.backupReminder == BackupReminderFrequency.weekly) {
    return day.year == 9999 && day.month == 12 && day.day > 24
        ? null
        : day.addDays(7);
  }
  if (day.year == 9999 && day.month == 12) return null;
  final next = DateTime.utc(day.year, day.month + 1);
  final last = DateTime.utc(next.year, next.month + 1, 0).day;
  return ReminderDay(next.year, next.month, day.day > last ? last : day.day);
}

/// Retain an overdue one-time reminder in the app instead of silently losing it.
/// Repeating reminders advance on their original calendar anchor.
ReminderDay? visibleDocumentReminderDay(
  DocumentExpiryReminder reminder,
  ReminderDay today,
) {
  if (!reminder.enabled) return null;
  return reminder.nextOnOrAfter(today) ??
      reminder.expiresOn.addDays(-reminder.leadDays);
}
