import 'package:flutter/material.dart';

/// Compact local date/time with the exact instant available in a tooltip.
class DocSafeTimestamp extends StatelessWidget {
  const DocSafeTimestamp({super.key, required this.label, required this.date});
  final String label;
  final DateTime date;
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final local = date.toLocal();
    final localizations = MaterialLocalizations.of(context);
    final time = localizations.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final short =
        '${localizations.formatShortMonthDay(local)} ${local.year} · $time';
    return Tooltip(
      message: '$label ${local.toIso8601String()} (${local.timeZoneName})',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.calendar_today_outlined, size: 13, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$label $short',
              style: TextStyle(color: color, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// Quiet date-only footer; tooltips retain the exact local timestamp and zone.
class DocSafeRecordDates extends StatelessWidget {
  const DocSafeRecordDates({super.key, required this.created, this.updated});
  final DateTime created;
  final DateTime? updated;
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant
        .withValues(alpha: .75);
    Widget stamp(String label, DateTime date) {
      final local = date.toLocal();
      final value =
          '${MaterialLocalizations.of(context).formatShortMonthDay(local)} ${local.year}';
      return Tooltip(
        message: '$label ${local.toIso8601String()} (${local.timeZoneName})',
        child: Text(
          '$label $value',
          style: TextStyle(color: color, fontSize: 10),
        ),
      );
    }

    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 12,
      runSpacing: 4,
      children: [
        stamp('Created', created),
        if (updated != null) stamp('Updated', updated!),
      ],
    );
  }
}
