import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_reminder_values.dart';

import '../l10n/interface_text.dart';
import 'trip_tasks_sheet.dart';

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

  Future<void> date(BuildContext context, bool returning) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final first = returning ? schedule!.start.utcCalendar : DateTime(1970);
    final initial =
        (returning ? schedule?.end : schedule?.start)?.utcCalendar ??
        schedule?.start.utcCalendar ??
        DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: DateTime(9999, 12, 31),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      builder: (_, child) => guard(child!),
      helpText: interfaceMessage(
        context,
        returning ? 'Return date' : 'Start date',
      ),
    );
    if (picked == null || !context.mounted || !isCurrent()) return;
    final day = ReminderDay.fromDate(picked);
    final next = returning
        ? ExperimentalTripSchedule(
            start: schedule!.start,
            end: day,
            remindBeforeDays: schedule!.remindBeforeDays,
          )
        : ExperimentalTripSchedule(
            start: day,
            end: schedule?.end != null && schedule!.end!.compareTo(day) >= 0
                ? schedule!.end
                : null,
            remindBeforeDays: schedule?.remindBeforeDays,
          );
    await onSchedule(next);
  }

  String format(BuildContext context, ReminderDay day) =>
      MaterialLocalizations.of(context).formatMediumDate(day.utcCalendar);
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 16),
      Row(
        children: [
          const Icon(Icons.date_range_outlined, size: 20),
          const SizedBox(width: 8),
          const Expanded(
            child: DocSafeText(
              'Trip dates',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (schedule != null)
            IconButton(
              tooltip: interfaceMessage(context, 'Clear dates'),
              onPressed: enabled ? () => onSchedule(null) : null,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ActionChip(
            key: const ValueKey('trip-start-date'),
            avatar: const Icon(Icons.flight_takeoff, size: 18),
            label: schedule == null
                ? const DocSafeText('Start date · optional')
                : Text(format(context, schedule!.start)),
            onPressed: enabled ? () => date(context, false) : null,
          ),
          InputChip(
            key: const ValueKey('trip-return-date'),
            avatar: const Icon(Icons.flight_land, size: 18),
            label: schedule?.end == null
                ? const DocSafeText('Return date · optional')
                : Text(format(context, schedule!.end!)),
            onPressed: enabled && schedule != null
                ? () => date(context, true)
                : null,
            onDeleted: enabled && schedule?.end != null
                ? () => onSchedule(
                    ExperimentalTripSchedule(
                      start: schedule!.start,
                      remindBeforeDays: schedule!.remindBeforeDays,
                    ),
                  )
                : null,
          ),
        ],
      ),
      if (schedule != null)
        Row(
          children: [
            const Expanded(child: DocSafeText('Trip reminder')),
            Switch(
              key: const ValueKey('trip-reminder-toggle'),
              value: schedule!.remindBeforeDays != null,
              onChanged: !enabled
                  ? null
                  : (value) => onSchedule(
                      ExperimentalTripSchedule(
                        start: schedule!.start,
                        end: schedule!.end,
                        remindBeforeDays: value ? 1 : null,
                      ),
                    ),
            ),
          ],
        ),
      if (schedule?.remindBeforeDays != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PopupMenuButton<int>(
            tooltip: interfaceMessage(context, 'Remind me'),
            enabled: enabled,
            onSelected: (lead) => onSchedule(
              ExperimentalTripSchedule(
                start: schedule!.start,
                end: schedule!.end,
                remindBeforeDays: lead,
              ),
            ),
            itemBuilder: (_) => [
              for (final entry in const {
                0: 'On the day',
                1: 'One day before',
                7: 'One week before',
                30: 'One month before',
              }.entries)
                PopupMenuItem(
                  value: entry.key,
                  child: DocSafeText(entry.value),
                ),
            ],
            child: Chip(
              label: DocSafeText(switch (schedule!.remindBeforeDays) {
                0 => 'On the day',
                1 => 'One day before',
                7 => 'One week before',
                _ => 'One month before',
              }),
            ),
          ),
        ),
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          key: const ValueKey('open-trip-tasks'),
          leading: const Icon(Icons.checklist_rounded),
          title: const DocSafeText('Tasks'),
          subtitle: tasks.isEmpty
              ? const DocSafeText('Prepare for your trip')
              : Text(
                  '${tasks.where((t) => t.completed).length} / ${tasks.length}',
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
