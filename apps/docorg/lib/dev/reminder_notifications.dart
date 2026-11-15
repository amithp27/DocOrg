import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_reminder_schedule.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

String _hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Future<({DocumentReminderDraft? draft, bool denied})>
prepareDocSafeReminderPermission(
  DocumentReminderDraft? draft,
  ExperimentalUserPreferences? existing,
) async {
  if (draft == null ||
      !draft.enabled ||
      existing?.expiryReminders.isNotEmpty == true ||
      !DocSafeReminderNotifications.supported) {
    return (draft: draft, denied: false);
  }
  final granted = await DocSafeReminderNotifications.requestPermission();
  return (draft: draft.withPhoneNotifications(granted), denied: !granted);
}

/// Minimal device schedule: opaque references, dates and recurrence only.
/// No names, document types, content, paths, keys or authenticated capabilities.
List<Map<String, String>> docSafeNotificationRules(
  ExperimentalDocumentList listing,
) {
  final preferences = listing.household?.profile.preferences;
  if (preferences == null || !preferences.phoneNotificationsRequested) {
    return const [];
  }
  final rules = <Map<String, String>>[];
  final backup = nextBackupReminderDay(preferences);
  if (backup != null) {
    rules.add({
      'id': 'backup',
      'first': backup.toString(),
      'repeat': preferences.backupReminder.name,
    });
  }
  final documents = {
    for (final document in listing.documents)
      _hex(document.documentId): document,
  };
  for (final reminder in preferences.expiryReminders) {
    final document = documents[reminder.documentId];
    if (!reminder.enabled ||
        document == null ||
        reminder.needsSourceReview(document.payloadIds.map(_hex).toSet())) {
      continue;
    }
    rules.add({
      'id': reminder.documentId,
      'first': reminder.expiresOn.addDays(-reminder.leadDays).toString(),
      'repeat': reminder.repeat.name,
    });
  }
  for (final trip in listing.trips?.trips ?? <ExperimentalPrivateTrip>[]) {
    final day = trip.schedule?.reminderDay;
    if (day != null) {
      rules.add({
        'id': 'trip:${trip.id}',
        'first': day.toString(),
        'repeat': 'once',
      });
    }
    for (final task in trip.tasks) {
      final reminder = task.reminder;
      if (task.completed || reminder == null || !reminder.enabled) continue;
      rules.add({
        'id': 'task:${trip.id}:${task.id}',
        'first': reminder.date.addDays(-reminder.leadDays).toString(),
        'repeat': reminder.repeat.name,
      });
    }
  }
  return List.unmodifiable(rules);
}

class DocSafeReminderNotifications {
  static const channel = MethodChannel('docsafe.experimental.reminders');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static Future<bool> _call(String method, [Object? arguments]) async {
    if (!supported) return false;
    try {
      return await channel.invokeMethod<Object?>(method, arguments) == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Call only after the user explicitly enables phone notifications.
  static Future<bool> requestPermission() => _call('requestPermission');
  static Future<bool> permissionGranted() => _call('permissionGranted');
  static Future<bool> replaceSchedule(ExperimentalDocumentList listing) =>
      _call('replaceSchedule', docSafeNotificationRules(listing));
  static Future<bool> clearSchedule() =>
      _call('replaceSchedule', const <Object>[]);
}
