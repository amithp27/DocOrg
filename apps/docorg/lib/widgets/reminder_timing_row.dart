import 'package:flutter/material.dart';

import '../l10n/interface_text.dart';

/// Consistent, accessible on/off and timing control across reminder workflows.
class DocSafeReminderTimingRow extends StatelessWidget {
  const DocSafeReminderTimingRow({
    super.key,
    required this.id,
    required this.label,
    required this.active,
    required this.leadDays,
    required this.onToggle,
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
  final bool enabled, active;
  final int leadDays;
  final ValueChanged<bool> onToggle;
  final ValueChanged<int> onLeadChanged;
  final Map<int, String> choices;

  @override
  Widget build(BuildContext context) => Row(
    key: ValueKey('$id-controls'),
    children: [
      Flexible(flex: 2, child: DocSafeText(label)),
      const SizedBox(width: 4),
      Semantics(
        label: interfaceMessage(context, label),
        child: Switch(
          key: ValueKey('$id-toggle'),
          value: active,
          onChanged: enabled ? onToggle : null,
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 3,
        child: PopupMenuButton<int>(
          key: ValueKey('$id-timing'),
          tooltip: interfaceMessage(context, 'Remind me'),
          enabled: enabled && active,
          onSelected: (lead) {
            if (enabled && active) onLeadChanged(lead);
          },
          itemBuilder: (_) => [
            for (final entry in choices.entries)
              PopupMenuItem(value: entry.key, child: DocSafeText(entry.value)),
          ],
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: InputDecorator(
              decoration: InputDecoration(
                enabled: enabled && active,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: DocSafeText(
                      choices[leadDays]!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: enabled && active
                            ? Theme.of(context).colorScheme.onSurface
                            : Theme.of(context).disabledColor,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_drop_down_rounded,
                    size: 18,
                    color: enabled && active
                        ? null
                        : Theme.of(context).disabledColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
