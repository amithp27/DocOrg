import 'package:flutter/material.dart';

import '../l10n/interface_text.dart';

/// One timing-menu design for document and trip reminders. The date or the
/// menu's default option determines whether a reminder exists; no extra switch.
class DocSafeReminderTimingRow extends StatelessWidget {
  const DocSafeReminderTimingRow({
    super.key,
    required this.id,
    required this.label,
    required this.leadDays,
    required this.onLeadChanged,
    this.enabled = true,
    this.choices = const {
      0: 'On the date',
      1: '1 day before',
      7: '7 days before',
      30: '30 days before',
      90: '90 days before',
    },
  });
  final String id, label;
  final bool enabled;
  final int leadDays;
  final ValueChanged<int> onLeadChanged;
  final Map<int, String> choices;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    key: ValueKey('$id-timing'),
    tooltip: interfaceMessage(context, label),
    enabled: enabled,
    initialValue: leadDays,
    onSelected: (lead) {
      if (enabled) onLeadChanged(lead);
    },
    itemBuilder: (_) => [
      for (final entry in choices.entries)
        PopupMenuItem(value: entry.key, child: DocSafeText(entry.value)),
    ],
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: interfaceMessage(context, label),
          enabled: enabled,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        child: Row(
          children: [
            Expanded(
              child: DocSafeText(
                choices[leadDays] ?? 'Select',
                style: TextStyle(
                  color: enabled
                      ? Theme.of(context).colorScheme.onSurface
                      : Theme.of(context).disabledColor,
                ),
              ),
            ),
            Icon(
              Icons.arrow_drop_down_rounded,
              size: 20,
              color: enabled ? null : Theme.of(context).disabledColor,
            ),
          ],
        ),
      ),
    ),
  );
}
