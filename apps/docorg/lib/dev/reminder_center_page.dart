import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_reminder_schedule.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import '../l10n/interface_text.dart';
import '../widgets/expiry_reminder_editor.dart';
import '../main.dart' show muted;

String _hex(Uint8List bytes) =>
    bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

/// Names/dates are shown only from the currently authenticated wallet listing.
class DocSafeReminderCenterPage extends StatelessWidget {
  const DocSafeReminderCenterPage({
    super.key,
    required this.wallet,
    required this.revision,
    required this.onOpenDocument,
    this.onOpenTrip,
  });
  final ExperimentalWalletController wallet;
  final ValueListenable<int> revision;
  final Future<void> Function(ExperimentalStoredDocument) onOpenDocument;
  final Future<void> Function(ExperimentalPrivateTrip)? onOpenTrip;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: revision,
    builder: (context, _, child) {
      final listing = wallet.reviewedListing;
      final ready =
          wallet.phase == ExperimentalWalletPhase.ready && listing != null;
      final preferences = ready ? listing.household?.profile.preferences : null;
      final today = ReminderDay.fromDate(DateTime.now());
      final documents = {
        if (ready)
          for (final doc in listing.documents) _hex(doc.documentId): doc,
      };
      final reminders =
          <
              ({
                DocumentExpiryReminder reminder,
                ExperimentalStoredDocument document,
                ReminderDay day,
                bool review,
              })
            >[
              if (ready)
                for (final reminder
                    in preferences?.expiryReminders ??
                        const <DocumentExpiryReminder>[])
                  if (documents.containsKey(reminder.documentId) &&
                      reminder.enabled)
                    (
                      reminder: reminder,
                      document: documents[reminder.documentId]!,
                      day: visibleDocumentReminderDay(reminder, today)!,
                      review: reminder.needsSourceReview(
                        documents[reminder.documentId]!.payloadIds
                            .map(_hex)
                            .toSet(),
                      ),
                    ),
            ]
            ..sort((a, b) {
              final date = a.day.compareTo(b.day);
              return date != 0
                  ? date
                  : a.reminder.documentId.compareTo(b.reminder.documentId);
            });
      final backup = preferences == null
          ? null
          : nextBackupReminderDay(preferences);
      final planning =
          <
              ({
                ExperimentalPrivateTrip trip,
                String title,
                String label,
                ReminderDay day,
              })
            >[
              if (ready)
                for (final trip
                    in listing.trips?.trips ?? <ExperimentalPrivateTrip>[]) ...[
                  if (trip.schedule?.reminderDay != null)
                    (
                      trip: trip,
                      title: trip.name,
                      label: 'Trip reminder',
                      day: trip.schedule!.reminderDay!,
                    ),
                  for (final task in trip.tasks)
                    if (!task.completed && task.reminder?.enabled == true)
                      (
                        trip: trip,
                        title: task.title,
                        label: 'Task reminder',
                        day:
                            nextCalendarReminderDay(task.reminder!, today) ??
                            task.reminder!.date.addDays(
                              -task.reminder!.leadDays,
                            ),
                      ),
                ],
            ]
            ..sort((a, b) => a.day.compareTo(b.day));
      String format(ReminderDay day) =>
          MaterialLocalizations.of(context)
              .formatMediumDate(DateTime(day.year, day.month, day.day));
      return Scaffold(
        appBar: AppBar(title: const DocSafeText('Reminders')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: !ready
                  ? const Center(child: DocSafeText('Wallet locked'))
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (backup != null)
                          Card(
                            child: ListTile(
                              leading: const Icon(Icons.backup_outlined),
                              title: const DocSafeText('Wallet backup'),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DocSafeText(
                                    backup.compareTo(today) <= 0
                                        ? 'Backup due'
                                        : 'Next backup reminder',
                                  ),
                                  Text(format(backup)),
                                ],
                              ),
                            ),
                          ),
                        for (final entry in reminders)
                          Card(
                            child: ListTile(
                              key: ValueKey(
                                'reminder-${entry.reminder.documentId}',
                              ),
                              leading: Icon(
                                entry.review
                                    ? Icons.event_busy_outlined
                                    : Icons.event_available_outlined,
                              ),
                              title: Text(entry.document.name),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  DocSafeText(
                                    entry.review
                                        ? 'File replaced · confirm the date'
                                        : documentReminderTitle(
                                            entry.document.kind,
                                          ),
                                  ),
                                  Text(format(entry.day)),
                                ],
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => onOpenDocument(entry.document),
                            ),
                          ),
                        for (final entry in planning)
                          Card(
                            child: ListTile(
                              leading: Icon(
                                entry.label == 'Task reminder'
                                    ? Icons.task_alt_rounded
                                    : Icons.flight_takeoff_rounded,
                              ),
                              title: Text(entry.title),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (entry.label == 'Task reminder')
                                    Text(
                                      entry.trip.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  DocSafeText(entry.label),
                                  Text(format(entry.day)),
                                ],
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: onOpenTrip == null
                                  ? null
                                  : () => onOpenTrip!(entry.trip),
                            ),
                          ),
                        if (backup == null &&
                            reminders.isEmpty &&
                            planning.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(
                              vertical: 48,
                              horizontal: 16,
                            ),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.notifications_none_rounded,
                                  size: 40,
                                ),
                                SizedBox(height: 16),
                                DocSafeText(
                                  'No reminders yet',
                                  textAlign: TextAlign.center,
                                ),
                                SizedBox(height: 8),
                                DocSafeText(
                                  'Set an expiry date on an eligible document, or enable backup reminders in Preferences.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: muted),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ),
      );
    },
  );
}
