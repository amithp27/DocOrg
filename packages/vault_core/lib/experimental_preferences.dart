/// Portable preference/reminder values. No file reads, OCR, notification API,
/// encryption, persistence or legal document-validity assessment happens here.
library;

import 'experimental_document_draft.dart';
import 'experimental_reminder_values.dart';

export 'experimental_reminder_values.dart';

enum PreferredDocumentSort { newestFirst, oldestFirst }

enum BackupReminderFrequency { off, weekly, monthly }

/// PAN/Aadhar have no assumed expiry; travel/custom/property use opt-in due dates.
bool mayOfferExpiryReminder(ExperimentalDocumentKind kind) =>
    kind.supportsDocumentReminder;

void _identifier(String value, int length) {
  if (!RegExp('^[0-9a-f]{$length}\$').hasMatch(value) ||
      value == ''.padLeft(length, '0')) {
    throw ArgumentError('Invalid preference reference');
  }
}

T _choice<T extends Enum>(List<T> values, Object? value) {
  for (final choice in values) {
    if (choice.name == value) return choice;
  }
  throw const FormatException('Unknown preference choice');
}

void _keys(Map<String, Object?> value, Set<String> required) {
  if (value.length != required.length || !value.keys.every(required.contains)) {
    throw const FormatException('Unknown preference fields');
  }
}

DateTime _utcDate(Object? value) {
  if (value is! String) throw const FormatException('Missing preference time');
  final parsed = DateTime.tryParse(value);
  if (parsed == null ||
      !parsed.isUtc ||
      parsed.year < 1970 ||
      parsed.year > 9999 ||
      parsed.toIso8601String() != value) {
    throw const FormatException('Invalid preference UTC time');
  }
  return parsed;
}

final class DocumentExpiryReminder {
  factory DocumentExpiryReminder.fromDraft({
    required String documentId,
    required Iterable<String> sourceAssetIds,
    required DocumentReminderDraft draft,
  }) => DocumentExpiryReminder(
    documentId: documentId,
    sourceAssetIds: sourceAssetIds,
    expiresOn: draft.date,
    leadDays: draft.leadDays,
    repeat: draft.repeat,
    enabled: draft.enabled,
  );
  DocumentExpiryReminder({
    required this.documentId,
    required Iterable<String> sourceAssetIds,
    required this.expiresOn,
    this.leadDays = 7,
    this.repeat = ExpiryReminderRepeat.once,
    this.enabled = true,
  }) : sourceAssetIds = Set.unmodifiable(sourceAssetIds) {
    _identifier(documentId, 32);
    if (this.sourceAssetIds.isEmpty || this.sourceAssetIds.length > 255) {
      throw ArgumentError('Expiry date needs a bounded source revision');
    }
    for (final id in this.sourceAssetIds) {
      _identifier(id, 32);
    }
    if (!const {0, 1, 7, 30, 90}.contains(leadDays)) {
      throw ArgumentError('Unsupported reminder advance notice');
    }
    expiresOn.addDays(-leadDays); // Reject calendar underflow explicitly.
  }

  final String documentId;
  final Set<String> sourceAssetIds;
  final ReminderDay expiresOn;
  final int leadDays;
  final ExpiryReminderRepeat repeat;
  final bool enabled;
  DocumentReminderDraft get draft => DocumentReminderDraft(
    date: expiresOn,
    leadDays: leadDays,
    repeat: repeat,
    enabled: enabled,
  );

  /// Re-upload preserves the date as a draft but must suspend notifications
  /// until the user confirms that it still belongs to the new source.
  bool needsSourceReview(Set<String> currentAssets) =>
      sourceAssetIds.length != currentAssets.length ||
      !sourceAssetIds.every(currentAssets.contains);

  /// Calendar arithmetic, never repeated 24-hour local durations across DST.
  /// The platform adapter chooses a local delivery time and handles permission.
  ReminderDay? nextOnOrAfter(ReminderDay day) {
    if (!enabled) return null;
    final first = expiresOn.addDays(-leadDays);
    if (first.compareTo(day) >= 0) return first;
    if (repeat == ExpiryReminderRepeat.once) return null;
    final interval = repeat == ExpiryReminderRepeat.daily ? 1 : 7;
    final elapsed = day.utcCalendar.difference(first.utcCalendar).inDays;
    final steps = (elapsed + interval - 1) ~/ interval;
    final result = first.utcCalendar.add(Duration(days: steps * interval));
    return result.year > 9999 ? null : ReminderDay.fromDate(result);
  }

  Map<String, Object?> toJson() => {
    'document': documentId,
    'assets': sourceAssetIds.toList()..sort(),
    'expiry': expiresOn.toString(),
    'leadDays': leadDays,
    'repeat': repeat.name,
    'enabled': enabled,
  };

  factory DocumentExpiryReminder.fromJson(Map<String, Object?> value) {
    _keys(value, {
      'document',
      'assets',
      'expiry',
      'leadDays',
      'repeat',
      'enabled',
    });
    final assets = value['assets'];
    if (assets is! List ||
        assets.isEmpty ||
        assets.length > 255 ||
        assets.toSet().length != assets.length) {
      throw const FormatException('Invalid reminder source count');
    }
    try {
      return DocumentExpiryReminder(
        documentId: value['document'] as String,
        sourceAssetIds: assets.cast<String>(),
        expiresOn: ReminderDay.parse(value['expiry'] as String),
        leadDays: value['leadDays'] as int,
        repeat: _choice(ExpiryReminderRepeat.values, value['repeat']),
        enabled: value['enabled'] as bool,
      );
    } on TypeError {
      throw const FormatException('Invalid expiry preference types');
    } on ArgumentError {
      throw const FormatException('Invalid expiry preference values');
    }
  }
}

/// Only complete archive verification/publication may create this receipt.
/// Key-only Check, an attempted export or a file's existence is insufficient.
final class VerifiedBackupReceipt {
  VerifiedBackupReceipt({
    required this.verifiedAtUtc,
    required this.archiveDigest,
  }) {
    _utcDate(verifiedAtUtc.toIso8601String());
    _identifier(archiveDigest, 64);
  }
  final DateTime verifiedAtUtc;
  final String archiveDigest;
  Map<String, Object?> toJson() => {
    'verifiedAt': verifiedAtUtc.toIso8601String(),
    'digest': archiveDigest,
  };
  factory VerifiedBackupReceipt.fromJson(Map<String, Object?> value) {
    _keys(value, {'verifiedAt', 'digest'});
    try {
      return VerifiedBackupReceipt(
        verifiedAtUtc: _utcDate(value['verifiedAt']),
        archiveDigest: value['digest'] as String,
      );
    } on TypeError {
      throw const FormatException('Invalid backup receipt types');
    } on ArgumentError {
      throw const FormatException('Invalid backup receipt references');
    }
  }
}

final class ExperimentalUserPreferences {
  ExperimentalUserPreferences({
    this.sort = PreferredDocumentSort.newestFirst,
    this.backupReminder = BackupReminderFrequency.off,
    this.phoneNotificationsRequested = false,
    this.remindersEnabledAtUtc,
    this.lastVerifiedBackup,
    Iterable<DocumentExpiryReminder> expiryReminders = const [],
  }) : expiryReminders = List.unmodifiable(expiryReminders) {
    if (this.expiryReminders.length > 128 ||
        this.expiryReminders.map((r) => r.documentId).toSet().length !=
            this.expiryReminders.length) {
      throw ArgumentError('Reminder count or duplicate document');
    }
    final started = remindersEnabledAtUtc;
    if (started != null) _utcDate(started.toIso8601String());
    if (backupReminder != BackupReminderFrequency.off && started == null) {
      throw ArgumentError('Enabled backup reminder needs a stable start time');
    }
  }

  final PreferredDocumentSort sort;
  final BackupReminderFrequency backupReminder;

  /// Intent only. Actual notification permission must be queried from the OS.
  final bool phoneNotificationsRequested;
  final DateTime? remindersEnabledAtUtc;
  final VerifiedBackupReceipt? lastVerifiedBackup;
  final List<DocumentExpiryReminder> expiryReminders;

  ExperimentalUserPreferences copyWith({
    PreferredDocumentSort? sort,
    BackupReminderFrequency? backupReminder,
    bool? phoneNotificationsRequested,
    DateTime? remindersEnabledAtUtc,
    VerifiedBackupReceipt? lastVerifiedBackup,
    Iterable<DocumentExpiryReminder>? expiryReminders,
  }) => ExperimentalUserPreferences(
    sort: sort ?? this.sort,
    backupReminder: backupReminder ?? this.backupReminder,
    phoneNotificationsRequested:
        phoneNotificationsRequested ?? this.phoneNotificationsRequested,
    remindersEnabledAtUtc: remindersEnabledAtUtc ?? this.remindersEnabledAtUtc,
    lastVerifiedBackup: lastVerifiedBackup ?? this.lastVerifiedBackup,
    expiryReminders: expiryReminders ?? this.expiryReminders,
  );

  ExperimentalUserPreferences withExpiry(DocumentExpiryReminder reminder) =>
      copyWith(
        expiryReminders: [
          ...expiryReminders.where((r) => r.documentId != reminder.documentId),
          reminder,
        ],
      );

  ExperimentalUserPreferences withoutDocument(String documentId) =>
      expiryReminders.any((r) => r.documentId == documentId)
      ? copyWith(
          expiryReminders: expiryReminders.where(
            (r) => r.documentId != documentId,
          ),
        )
      : this;

  void requireDocuments(Map<String, ExperimentalDocumentKind> documents) {
    for (final reminder in expiryReminders) {
      final kind = documents[reminder.documentId];
      if (kind == null || !mayOfferExpiryReminder(kind)) {
        throw StateError('Reminder requires an eligible existing document');
      }
    }
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'sort': sort.name,
    'backupReminder': backupReminder.name,
    'phoneNotificationsRequested': phoneNotificationsRequested,
    'remindersEnabledAt': remindersEnabledAtUtc?.toIso8601String(),
    'lastVerifiedBackup': lastVerifiedBackup?.toJson(),
    'expiry':
        (expiryReminders.toList()
              ..sort((a, b) => a.documentId.compareTo(b.documentId)))
            .map((r) => r.toJson())
            .toList(),
  };

  factory ExperimentalUserPreferences.fromJson(Map<String, Object?> value) {
    _keys(value, {
      'v',
      'sort',
      'backupReminder',
      'phoneNotificationsRequested',
      'remindersEnabledAt',
      'lastVerifiedBackup',
      'expiry',
    });
    if (value['v'] is! int ||
        value['v'] != 1 ||
        value['expiry'] is! List ||
        (value['expiry'] as List).length > 128) {
      throw const FormatException('Unknown or oversized preferences');
    }
    try {
      return ExperimentalUserPreferences(
        sort: _choice(PreferredDocumentSort.values, value['sort']),
        backupReminder: _choice(
          BackupReminderFrequency.values,
          value['backupReminder'],
        ),
        phoneNotificationsRequested:
            value['phoneNotificationsRequested'] as bool,
        remindersEnabledAtUtc: value['remindersEnabledAt'] == null
            ? null
            : _utcDate(value['remindersEnabledAt']),
        lastVerifiedBackup: value['lastVerifiedBackup'] == null
            ? null
            : VerifiedBackupReceipt.fromJson(
                Map<String, Object?>.from(value['lastVerifiedBackup'] as Map),
              ),
        expiryReminders: (value['expiry'] as List).map(
          (entry) => DocumentExpiryReminder.fromJson(
            Map<String, Object?>.from(entry as Map),
          ),
        ),
      );
    } on TypeError {
      throw const FormatException('Invalid preference types');
    } on ArgumentError {
      throw const FormatException('Invalid preference values');
    }
  }
}
