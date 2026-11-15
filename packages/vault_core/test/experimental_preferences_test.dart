import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';

String id(int n) => n.toRadixString(16).padLeft(32, '0');

DocumentExpiryReminder reminder({
  int lead = 7,
  ExpiryReminderRepeat repeat = ExpiryReminderRepeat.once,
  bool enabled = true,
}) => DocumentExpiryReminder(
  documentId: id(1),
  sourceAssetIds: {id(100)},
  expiresOn: ReminderDay(2026, 12, 31),
  leadDays: lead,
  repeat: repeat,
  enabled: enabled,
);

void main() {
  test(
    'calendar validation accepts leap days without normalizing invalid input',
    () {
      expect(ReminderDay.parse('2000-02-29').toString(), '2000-02-29');
      for (final value in [
        '1900-02-29',
        '2026-02-29',
        '2026-02-30',
        '2026-13-01',
        '2026-00-01',
        '2026-01-00',
        '0000-01-01',
        '2026-1-01',
        ' 2026-01-01',
        '2026-01-01T00:00:00Z',
        '२०२६-०१-०१',
      ]) {
        expect(
          () => ReminderDay.parse(value),
          throwsFormatException,
          reason: value,
        );
      }
    },
  );

  test(
    'calendar arithmetic crosses leap/month/year boundaries consistently',
    () {
      expect(ReminderDay(2024, 3, 1).addDays(-1), ReminderDay(2024, 2, 29));
      expect(ReminderDay(2026, 1, 1).addDays(-1), ReminderDay(2025, 12, 31));
      expect(ReminderDay(2026, 3, 9).addDays(7), ReminderDay(2026, 3, 16));
      expect(ReminderDay(2026, 11, 1).addDays(7), ReminderDay(2026, 11, 8));
    },
  );

  test('expiry prompts use a deliberate allowlist rather than every ID', () {
    final eligible = ExperimentalDocumentKind.values
        .where(mayOfferExpiryReminder)
        .toSet();
    expect(eligible, {
      ExperimentalDocumentKind.passport,
      ExperimentalDocumentKind.drivingLicence,
      ExperimentalDocumentKind.visa,
      ExperimentalDocumentKind.insurance,
      ExperimentalDocumentKind.workOrEducationId,
      ExperimentalDocumentKind.vehicleRegistration,
      ExperimentalDocumentKind.flights,
      ExperimentalDocumentKind.stays,
      ExperimentalDocumentKind.cabsRentals,
      ExperimentalDocumentKind.travelDocument,
      ExperimentalDocumentKind.property,
      ExperimentalDocumentKind.custom,
    });
    expect(mayOfferExpiryReminder(ExperimentalDocumentKind.taxPan), isFalse);
    expect(mayOfferExpiryReminder(ExperimentalDocumentKind.aadhaar), isFalse);
    expect(mayOfferExpiryReminder(ExperimentalDocumentKind.custom), isTrue);
  });

  test('one-shot and disabled reminders do not repeat after their date', () {
    final value = reminder();
    expect(
      value.nextOnOrAfter(ReminderDay(2026, 12, 1)),
      ReminderDay(2026, 12, 24),
    );
    expect(
      value.nextOnOrAfter(ReminderDay(2026, 12, 24)),
      ReminderDay(2026, 12, 24),
    );
    expect(value.nextOnOrAfter(ReminderDay(2026, 12, 25)), isNull);
    expect(
      reminder(enabled: false).nextOnOrAfter(ReminderDay(2026, 12, 1)),
      isNull,
    );
  });

  test('weekly recurrence retains its anchor and handles distant dates in one step', () {
    final value = reminder(repeat: ExpiryReminderRepeat.weekly);
    expect(
      value.nextOnOrAfter(ReminderDay(2026, 12, 25)),
      ReminderDay(2026, 12, 31),
    );
    expect(
      value.nextOnOrAfter(ReminderDay(2027, 1, 1)),
      ReminderDay(2027, 1, 7),
    );
    expect(value.nextOnOrAfter(ReminderDay(9000, 1, 1)), isNotNull);
    final daily = reminder(repeat: ExpiryReminderRepeat.daily);
    expect(
      daily.nextOnOrAfter(ReminderDay(2027, 1, 1)),
      ReminderDay(2027, 1, 1),
    );
  });

  test('notice offset and opaque document reference are bounded', () {
    for (final lead in [0, 1, 7, 30, 90]) {
      expect(reminder(lead: lead).leadDays, lead);
    }
    for (final lead in [-1, 2, 999999]) {
      expect(() => reminder(lead: lead), throwsArgumentError);
    }
    for (final value in [
      '',
      'abc',
      id(0),
      id(10).toUpperCase(),
      '../private',
    ]) {
      expect(
        () => DocumentExpiryReminder(
          documentId: value,
          sourceAssetIds: {id(100)},
          expiresOn: ReminderDay(2026, 12, 31),
        ),
        throwsArgumentError,
      );
    }
    expect(
      () => DocumentExpiryReminder(
        documentId: id(1),
        sourceAssetIds: {id(100)},
        expiresOn: ReminderDay(1, 1, 1),
      ),
      throwsArgumentError,
    );
  });

  test(
    'preferences have conservative defaults and intent is not permission',
    () {
      final value = ExperimentalUserPreferences();
      expect(value.sort, PreferredDocumentSort.newestFirst);
      expect(value.backupReminder, BackupReminderFrequency.off);
      expect(value.phoneNotificationsRequested, isFalse);
      expect(value.lastVerifiedBackup, isNull);
      expect(value.expiryReminders, isEmpty);
      expect(value.toJson().containsKey('language'), isFalse);
    },
  );

  test('enabled backup reminder has a stable, canonical UTC start', () {
    expect(
      () => ExperimentalUserPreferences(
        backupReminder: BackupReminderFrequency.weekly,
      ),
      throwsArgumentError,
    );
    final value = ExperimentalUserPreferences(
      backupReminder: BackupReminderFrequency.weekly,
      remindersEnabledAtUtc: DateTime.utc(2026, 11, 15),
    );
    expect(
      ExperimentalUserPreferences.fromJson(value.toJson())
          .remindersEnabledAtUtc,
      DateTime.utc(2026, 11, 15),
    );
    expect(
      () => ExperimentalUserPreferences(
        remindersEnabledAtUtc: DateTime(2026, 11, 15),
      ),
      throwsFormatException,
    );
  });

  test('receipt roundtrip retains verified snapshot identity separately from preferences', () {
    final receipt = VerifiedBackupReceipt(
      verifiedAtUtc: DateTime.utc(2026, 11, 15),
      archiveDigest: ''.padLeft(64, 'a'),
    );
    final value = ExperimentalUserPreferences(
      lastVerifiedBackup: receipt,
      sort: PreferredDocumentSort.oldestFirst,
      expiryReminders: [reminder()],
    );
    final restored = ExperimentalUserPreferences.fromJson(value.toJson());
    expect(restored.toJson(), value.toJson());
    expect(restored.lastVerifiedBackup!.archiveDigest, ''.padLeft(64, 'a'));
    expect(() => restored.expiryReminders.clear(), throwsUnsupportedError);
  });

  test(
    'preference parser refuses unknown fields, enums and malformed data',
    () {
      final value = ExperimentalUserPreferences().toJson();
      for (final change in <Map<String, Object?>>[
        {'extra': true},
        {'v': 2},
        {'v': 1.0},
        {'sort': 'random'},
        {'phoneNotificationsRequested': 'true'},
        {'expiry': {}},
        {'remindersEnabledAt': '2026-11-15T00:00:00+00:00'},
        {'lastVerifiedBackup': {}},
        {
          'expiry': [null],
        },
      ]) {
        expect(
          () => ExperimentalUserPreferences.fromJson({...value, ...change}),
          throwsFormatException,
          reason: change.toString(),
        );
      }
    },
  );

  test('reminder references cannot silently survive deletion or become PAN reminders', () {
    final value = ExperimentalUserPreferences(expiryReminders: [reminder()]);
    expect(
      () => value.requireDocuments({id(1): ExperimentalDocumentKind.passport}),
      returnsNormally,
    );
    expect(() => value.requireDocuments({}), throwsStateError);
    expect(
      () => value.requireDocuments({id(1): ExperimentalDocumentKind.taxPan}),
      throwsStateError,
    );
  });

  test('duplicate reminders and oversized collections are refused', () {
    expect(
      () => ExperimentalUserPreferences(
        expiryReminders: [reminder(), reminder()],
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalUserPreferences(
        expiryReminders: [
          for (var n = 1; n <= 129; n++)
            DocumentExpiryReminder(
              documentId: id(n),
              sourceAssetIds: {id(100)},
              expiresOn: ReminderDay(2026, 12, 31),
            ),
        ],
      ),
      throwsArgumentError,
    );
  });

  test(
    're-uploaded sources require date confirmation; source set is immutable',
    () {
      final source = {id(100)};
      final value = DocumentExpiryReminder(
        documentId: id(1),
        sourceAssetIds: source,
        expiresOn: ReminderDay(2026, 12, 31),
      );
      source.add(id(101));
      expect(value.needsSourceReview({id(100)}), isFalse);
      expect(value.needsSourceReview({id(101)}), isTrue);
      expect(value.needsSourceReview({id(100), id(101)}), isTrue);
      expect(() => value.sourceAssetIds.clear(), throwsUnsupportedError);
      final encoded = value.toJson();
      expect(
        () => DocumentExpiryReminder.fromJson({
          ...encoded,
          'assets': [id(100), id(100)],
        }),
        throwsFormatException,
      );
      expect(
        () => DocumentExpiryReminder.fromJson({
          ...encoded,
          'assets': List.filled(256, id(100)),
        }),
        throwsFormatException,
      );
    },
  );

  test('sorting or reminder edits retain verification evidence; delete removes references', () {
    final receipt = VerifiedBackupReceipt(
      verifiedAtUtc: DateTime.utc(2026, 11, 15),
      archiveDigest: ''.padLeft(64, 'a'),
    );
    final original = ExperimentalUserPreferences(lastVerifiedBackup: receipt)
        .withExpiry(reminder());
    final changed = original.copyWith(sort: PreferredDocumentSort.oldestFirst);
    expect(changed.lastVerifiedBackup, same(receipt));
    expect(changed.expiryReminders.single.toJson(), reminder().toJson());
    expect(changed.withoutDocument(id(1)).expiryReminders, isEmpty);
    expect(changed.withoutDocument(id(2)), same(changed));
    expect(original.expiryReminders, hasLength(1));
    expect(original.sort, PreferredDocumentSort.newestFirst);
  });
}
