import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_reminder_values.dart';

import '../l10n/interface_text.dart';
import 'trip_tasks_sheet.dart';
import 'reminder_timing_row.dart';

/// Planning stays inside the trip; all edits are owned/published by its parent.
class DocSafeTripPlanning extends StatelessWidget {
  const DocSafeTripPlanning({
    super.key,
    required this.schedule,
    required this.tasks,
    required this.enabled,
    required this.isCurrent,
    required this.revision,
    required this.onSchedule,
    required this.onTasks,
  });
  final ExperimentalTripSchedule? schedule;
  final List<ExperimentalTripTask> tasks;
  final bool enabled;
  final bool Function() isCurrent;
  final ValueListenable<int> revision;
  final Future<void> Function(ExperimentalTripSchedule?) onSchedule;
  final Future<void> Function(List<ExperimentalTripTask>) onTasks;
  Widget guard(Widget child) => ValueListenableBuilder<int>(
    valueListenable: revision,
    builder: (_, _, _) => isCurrent()
        ? child
        : const AlertDialog(content: DocSafeText('Wallet locked')),
  );

  Future<void> date(BuildContext context) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: schedule == null
          ? null
          : DateTimeRange(
              start: schedule!.start.utcCalendar,
              end: (schedule!.end ?? schedule!.start).utcCalendar,
            ),
      firstDate: DateTime(1970),
      lastDate: DateTime(9999, 12, 31),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: interfaceMessage(context, 'Trip dates'),
      saveText: interfaceMessage(context, 'Save'),
      builder: (_, child) => guard(child!),
    );
    if (picked == null || !context.mounted || !isCurrent()) return;
    await onSchedule(
      ExperimentalTripSchedule(
        start: ReminderDay.fromDate(picked.start),
        end: ReminderDay.fromDate(picked.end),
        remindBeforeDays: schedule?.remindBeforeDays,
      ),
    );
  }

  String format(BuildContext context, ReminderDay day) =>
      MaterialLocalizations.of(context).formatMediumDate(day.utcCalendar);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 16),
      const DocSafeText(
        'Trip dates',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 8),
      Row(
        key: const ValueKey('trip-date-controls'),
        children: [
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  key: const ValueKey('trip-start-date'),
                  avatar: const Icon(Icons.flight_takeoff, size: 18),
                  label: schedule == null
                      ? const DocSafeText('Start date · optional')
                      : Text(format(context, schedule!.start)),
                  onPressed: enabled ? () => date(context) : null,
                ),
                ActionChip(
                  key: const ValueKey('trip-return-date'),
                  avatar: const Icon(Icons.flight_land, size: 18),
                  label: schedule?.end == null
                      ? const DocSafeText('Return date · optional')
                      : Text(format(context, schedule!.end!)),
                  onPressed: enabled ? () => date(context) : null,
                ),
              ],
            ),
          ),
          if (schedule != null) ...[
            const SizedBox(width: 8),
            IconButton(
              key: const ValueKey('trip-clear-dates'),
              tooltip: interfaceMessage(context, 'Clear dates'),
              onPressed: enabled ? () => onSchedule(null) : null,
              icon: const Icon(Icons.event_busy_outlined, size: 20),
            ),
          ],
        ],
      ),
      if (schedule != null) ...[
        const SizedBox(height: 8),
        DocSafeReminderTimingRow(
          id: 'trip-reminder',
          label: 'Trip reminder',
          active: schedule!.remindBeforeDays != null,
          leadDays: schedule!.remindBeforeDays ?? 1,
          enabled: enabled,
          choices: const {
            0: 'On the day',
            1: 'One day before',
            7: 'One week before',
            30: 'One month before',
            90: '90 days before',
          },
          onToggle: (value) {
            if (!isCurrent()) return;
            onSchedule(
              ExperimentalTripSchedule(
                start: schedule!.start,
                end: schedule!.end,
                remindBeforeDays: value ? 1 : null,
              ),
            );
          },
          onLeadChanged: (lead) {
            if (!isCurrent()) return;
            onSchedule(
              ExperimentalTripSchedule(
                start: schedule!.start,
                end: schedule!.end,
                remindBeforeDays: lead,
              ),
            );
          },
        ),
      ],
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          key: const ValueKey('open-trip-tasks'),
          leading: MediaQuery.textScalerOf(context).scale(16) > 22
              ? null
              : const Icon(Icons.checklist_rounded),
          title: const DocSafeText(
            'Tasks',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          subtitle: tasks.isEmpty
              ? const DocSafeText('Prepare for your trip')
              : Text(
                  '${tasks.where((t) => t.completed).length} / ${tasks.length}',
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: !enabled
              ? null
              : () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  showDragHandle: true,
                  enableDrag: true,
                  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
                      ? AnimationStyle.noAnimation
                      : const AnimationStyle(
                          duration: Duration(milliseconds: 280),
                          reverseDuration: Duration(milliseconds: 200),
                        ),
                  builder: (_) => DraggableScrollableSheet(
                    initialChildSize: .6,
                    minChildSize: .3,
                    maxChildSize: .9,
                    snap: !MediaQuery.disableAnimationsOf(context),
                    snapSizes: const [.6, .9],
                    expand: false,
                    builder: (_, controller) => DocSafeTripTasksSheet(
                      initial: tasks,
                      onChanged: onTasks,
                      revision: revision,
                      isCurrent: isCurrent,
                      scrollController: controller,
                    ),
                  ),
                ),
        ),
      ),
    ],
  );
}
