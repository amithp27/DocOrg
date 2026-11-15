import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';

import '../l10n/interface_text.dart';

typedef ExpiryReminderEdit = ({DocumentExpiryReminder? reminder});
typedef ReminderDraftEdit = ({DocumentReminderDraft? reminder});

String documentReminderTitle(ExperimentalDocumentKind kind) => switch (kind) {
  ExperimentalDocumentKind.property => 'Property tax reminder',
  ExperimentalDocumentKind.flights ||
  ExperimentalDocumentKind.stays ||
  ExperimentalDocumentKind.cabsRentals ||
  ExperimentalDocumentKind.travelDocument => 'Travel reminder',
  ExperimentalDocumentKind.custom => 'Reminder',
  _ => kind.usesRenewalReminder ? 'Renewal reminder' : 'Expiry reminder',
};
String documentReminderDateLabel(ExperimentalDocumentKind kind) =>
    switch (kind) {
      ExperimentalDocumentKind.property => 'Tax due date',
      ExperimentalDocumentKind.stays => 'Check-in date',
      ExperimentalDocumentKind.flights ||
      ExperimentalDocumentKind.cabsRentals ||
      ExperimentalDocumentKind.travelDocument => 'Travel date',
      ExperimentalDocumentKind.custom => 'Reminder date',
      _ => kind.usesRenewalReminder ? 'Renewal date' : 'Expiry date',
    };

Future<ReminderDraftEdit?> showDocSafeReminderDraft(
  BuildContext context, {
  required ExperimentalDocumentKind kind,
  DocumentReminderDraft? initial,
  bool sourceReview = false,
  ValueListenable<int>? revision,
  bool Function()? isCurrent,
}) => showDialog<ReminderDraftEdit>(
  context: context,
  builder: (context) {
    Widget dialog() => _ReminderDialog(
      kind: kind,
      initial: initial,
      sourceReview: sourceReview,
      revision: revision,
      isCurrent: isCurrent,
      onSave: (value) {
        if (isCurrent?.call() != false) {
          Navigator.pop<ReminderDraftEdit>(context, (reminder: value));
        }
      },
    );
    return revision == null
        ? dialog()
        : ValueListenableBuilder<int>(
            valueListenable: revision,
            builder: (context, _, child) => isCurrent?.call() == false
                ? const AlertDialog(content: DocSafeText('Wallet locked'))
                : dialog(),
          );
  },
);

/// Shared optional Add/Edit field. File data and authentication are external.
class DocSafeReminderDraftField extends StatelessWidget {
  const DocSafeReminderDraftField({
    super.key,
    required this.kind,
    this.value,
    required this.onChanged,
    this.enabled = true,
    this.sourceReview = false,
    this.revision,
    this.isCurrent,
  });
  final ExperimentalDocumentKind kind;
  final DocumentReminderDraft? value;
  final ValueChanged<DocumentReminderDraft?> onChanged;
  final bool enabled, sourceReview;
  final ValueListenable<int>? revision;
  final bool Function()? isCurrent;
  @override
  Widget build(BuildContext context) {
    if (!kind.supportsDocumentReminder) return const SizedBox.shrink();
    return DocSafeReminderTile(
      key: const ValueKey('documentReminderDraft'),
      kind: kind,
      value: value,
      sourceReview: sourceReview,
      onTap: !enabled
          ? null
          : () async {
              FocusManager.instance.primaryFocus?.unfocus();
              final result = await showDocSafeReminderDraft(
                context,
                kind: kind,
                initial: value,
                sourceReview: sourceReview,
                revision: revision,
                isCurrent: isCurrent,
              );
              if (context.mounted &&
                  result != null &&
                  isCurrent?.call() != false) {
                onChanged(result.reminder);
              }
            },
    );
  }
}

/// Intrinsically sized content: wrapped text must expand even inside a sliver.
/// A ListTile's minimum intrinsic height undercounts long, scaled subtitles.
class DocSafeReminderTile extends StatelessWidget {
  const DocSafeReminderTile({
    super.key,
    required this.kind,
    this.value,
    this.sourceReview = false,
    this.onTap,
  });
  final ExperimentalDocumentKind kind;
  final DocumentReminderDraft? value;
  final bool sourceReview;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    child: Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                const Icon(Icons.event_available_outlined),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DocSafeText(
                        documentReminderTitle(kind),
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      if (value == null)
                        const DocSafeText('Optional · set a date')
                      else if (sourceReview)
                        const DocSafeText('File replaced · confirm the date')
                      else ...[
                        Text(
                          MaterialLocalizations.of(context).formatMediumDate(
                            DateTime(
                              value!.date.year,
                              value!.date.month,
                              value!.date.day,
                            ),
                          ),
                        ),
                        if (!value!.enabled) const DocSafeText('Off'),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Directionality.of(context) == TextDirection.rtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Bound detail editor reuses the same fields as document Add and Edit.
class DocSafeExpiryReminderEditor extends StatelessWidget {
  const DocSafeExpiryReminderEditor({
    super.key,
    required this.documentId,
    required this.sourceAssetIds,
    this.initial,
    this.kind = ExperimentalDocumentKind.passport,
    this.revision,
    this.isCurrent,
  });
  final String documentId;
  final Set<String> sourceAssetIds;
  final DocumentExpiryReminder? initial;
  final ExperimentalDocumentKind kind;
  final ValueListenable<int>? revision;
  final bool Function()? isCurrent;
  @override
  Widget build(BuildContext context) => _ReminderDialog(
    kind: kind,
    initial: initial?.draft,
    revision: revision,
    isCurrent: isCurrent,
    sourceReview: initial?.needsSourceReview(sourceAssetIds) ?? false,
    onSave: (draft) => Navigator.pop<ExpiryReminderEdit>(context, (
      reminder: draft == null
          ? null
          : DocumentExpiryReminder.fromDraft(
              documentId: documentId,
              sourceAssetIds: sourceAssetIds,
              draft: draft,
            ),
    )),
  );
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog({
    required this.kind,
    required this.initial,
    required this.onSave,
    this.sourceReview = false,
    this.revision,
    this.isCurrent,
  });
  final ExperimentalDocumentKind kind;
  final DocumentReminderDraft? initial;
  final ValueChanged<DocumentReminderDraft?> onSave;
  final bool sourceReview;
  final ValueListenable<int>? revision;
  final bool Function()? isCurrent;
  @override
  State<_ReminderDialog> createState() => _EditorState();
}

class _EditorState extends State<_ReminderDialog> {
  late ReminderDay? date = widget.initial?.date;
  late int lead =
      widget.initial?.leadDays ??
      (widget.kind == ExperimentalDocumentKind.custom ? 0 : 7);
  late ExpiryReminderRepeat repeat =
      widget.initial?.repeat ?? ExpiryReminderRepeat.once;
  late bool enabled = widget.initial?.enabled ?? true;
  String? error;
  Future<void> chooseDate() async {
    final value = date?.utcCalendar;
    final selected = await showDatePicker(
      context: context,
      initialDate: value == null
          ? DateTime.now()
          : DateTime(value.year, value.month, value.day),
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
      initialEntryMode: DatePickerEntryMode.calendarOnly,
      helpText: interfaceMessage(
        context,
        documentReminderDateLabel(widget.kind),
      ),
      builder: (context, child) => widget.revision == null
          ? child!
          : ValueListenableBuilder<int>(
              valueListenable: widget.revision!,
              builder: (context, _, unused) => widget.isCurrent?.call() == false
                  ? const AlertDialog(content: DocSafeText('Wallet locked'))
                  : child!,
            ),
    );
    if (selected != null && mounted && widget.isCurrent?.call() != false) {
      setState(() {
        date = ReminderDay.fromDate(selected);
        error = null;
      });
    }
  }

  void save() {
    if (date == null || widget.isCurrent?.call() == false) return;
    try {
      widget.onSave(
        DocumentReminderDraft(
          date: date!,
          leadDays: lead,
          repeat: repeat,
          enabled: enabled,
        ),
      );
    } catch (_) {
      setState(() => error = 'Choose a later date or less advance notice.');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: DocSafeText(documentReminderTitle(widget.kind)),
    scrollable: true,
    content: SizedBox(
      width: 400,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DocSafeText(
            widget.kind == ExperimentalDocumentKind.custom
                ? 'Choose when you would like to be reminded.'
                : 'Enter the date on your document. DocSafe does not read it automatically.',
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const ValueKey('expiryDate'),
            onPressed: chooseDate,
            icon: const Icon(Icons.event_outlined),
            label: date == null
                ? DocSafeText(documentReminderDateLabel(widget.kind))
                : Text(
                    MaterialLocalizations.of(context).formatMediumDate(
                      DateTime(date!.year, date!.month, date!.day),
                    ),
                  ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<int>(
            key: const ValueKey('expiryAdvance'),
            initialValue: lead,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: interfaceMessage(context, 'Remind me'),
            ),
            items: [
              for (final days in [0, 1, 7, 30, 90])
                DropdownMenuItem(
                  value: days,
                  child: DocSafeText(switch (days) {
                    0 => 'On the date',
                    1 => '1 day before',
                    7 => '7 days before',
                    30 => '30 days before',
                    _ => '90 days before',
                  }),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => lead = value);
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ExpiryReminderRepeat>(
            key: const ValueKey('expiryRepeat'),
            initialValue: repeat,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: interfaceMessage(context, 'Repeat'),
            ),
            items: [
              for (final value in ExpiryReminderRepeat.values)
                DropdownMenuItem(
                  value: value,
                  child: DocSafeText(switch (value) {
                    ExpiryReminderRepeat.once => 'Once',
                    ExpiryReminderRepeat.daily => 'Daily',
                    ExpiryReminderRepeat.weekly => 'Weekly',
                  }),
                ),
            ],
            onChanged: (value) {
              if (value != null) setState(() => repeat = value);
            },
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const DocSafeText('Reminder enabled'),
            value: enabled,
            onChanged: (value) => setState(() => enabled = value),
          ),
          if (widget.sourceReview)
            const DocSafeText(
              'File replaced. Save to confirm the date for this file.',
            ),
          if (error != null) DocSafeText(error!),
        ],
      ),
    ),
    actions: [
      if (widget.initial != null)
        TextButton(
          key: const ValueKey('expiryRemove'),
          onPressed: () => widget.onSave(null),
          child: const DocSafeText('Remove'),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const DocSafeText('Cancel'),
      ),
      FilledButton(
        key: const ValueKey('expirySave'),
        onPressed: date == null ? null : save,
        child: const DocSafeText('Save'),
      ),
    ],
  );
}
