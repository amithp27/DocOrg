import 'package:test/test.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_reminder_schedule.dart';

void main() {
  ExperimentalUserPreferences prefs(
    DateTime start, {
    BackupReminderFrequency frequency = BackupReminderFrequency.monthly,
    VerifiedBackupReceipt? receipt,
  }) => ExperimentalUserPreferences(
    backupReminder: frequency,
    remindersEnabledAtUtc: start.toUtc(),
    lastVerifiedBackup: receipt,
  );
  test('backup off has no due date; weekly retains missed due date', () {
    expect(nextBackupReminderDay(ExperimentalUserPreferences()), isNull);
    expect(
      nextBackupReminderDay(
        prefs(
          DateTime(2026, 11, 15),
          frequency: BackupReminderFrequency.weekly,
        ),
      ),
      ReminderDay(2026, 11, 22),
    );
  });
  test(
    'calendar month clamps January 31 and leap day without rolling into March',
    () {
      expect(
        nextBackupReminderDay(prefs(DateTime(2026, 1, 31))),
        ReminderDay(2026, 2, 28),
      );
      expect(
        nextBackupReminderDay(prefs(DateTime(2028, 1, 31))),
        ReminderDay(2028, 2, 29),
      );
      expect(
        nextBackupReminderDay(prefs(DateTime(2026, 12, 31))),
        ReminderDay(2027, 1, 31),
      );
    },
  );
  test('verified backup resets anchor; old receipt cannot move new enable date backwards', () {
    final receipt = VerifiedBackupReceipt(
      verifiedAtUtc: DateTime(2026, 11, 20).toUtc(),
      archiveDigest: 'a' * 64,
    );
    expect(
      nextBackupReminderDay(prefs(DateTime(2026, 11, 15), receipt: receipt)),
      ReminderDay(2026, 12, 20),
    );
    expect(
      nextBackupReminderDay(prefs(DateTime(2026, 12, 1), receipt: receipt)),
      ReminderDay(2027, 1, 1),
    );
  });
  test(
    'past one-shot reminder remains visible; disabled reminder is hidden',
    () {
      final reminder = DocumentExpiryReminder(
        documentId: '1' * 32,
        sourceAssetIds: {'2' * 32},
        expiresOn: ReminderDay(2026, 11, 20),
      );
      expect(
        visibleDocumentReminderDay(reminder, ReminderDay(2026, 12, 1)),
        ReminderDay(2026, 11, 13),
      );
      final disabled = DocumentExpiryReminder(
        documentId: reminder.documentId,
        sourceAssetIds: reminder.sourceAssetIds,
        expiresOn: reminder.expiresOn,
        enabled: false,
      );
      expect(
        visibleDocumentReminderDay(disabled, ReminderDay(2026, 12, 1)),
        isNull,
      );
    },
  );
}
