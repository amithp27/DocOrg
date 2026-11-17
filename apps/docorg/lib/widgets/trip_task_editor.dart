import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_reminder_values.dart';

import '../l10n/interface_text.dart';
import 'expiry_reminder_editor.dart';

Future<ExperimentalTripTask?> showDocSafeTripTaskEditor(
  BuildContext context, {
  ExperimentalTripTask? task,
  required ValueListenable<int> revision,
  required bool Function() isCurrent,
}) => showDialog<ExperimentalTripTask>(
  context: context,
  builder: (_) => ValueListenableBuilder<int>(
    valueListenable: revision,
    builder: (_, _, _) => isCurrent()
        ? _TaskDialog(task: task, isCurrent: isCurrent)
        : const AlertDialog(content: DocSafeText('Wallet locked')),
  ),
);

class _TaskDialog extends StatefulWidget {
  const _TaskDialog({this.task, required this.isCurrent});
  final ExperimentalTripTask? task;
  final bool Function() isCurrent;
  @override
  State<_TaskDialog> createState() => _TaskDialogState();
}

class _TaskDialogState extends State<_TaskDialog> {
  late final title = TextEditingController(text: widget.task?.title ?? '');
  late DocumentReminderDraft? reminder = widget.task?.reminder;
  String? error;
  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: DocSafeText(widget.task == null ? 'Add task' : 'Edit task'),
    content: SizedBox(
      width: 400,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('trip-task-title'),
              controller: title,
              maxLength: 120,
              autofocus: false,
              decoration: InputDecoration(
                label: const DocSafeText('Task name'),
                errorText: error == null
                    ? null
                    : interfaceMessage(context, error!),
              ),
            ),
            const SizedBox(height: 12),
            DocSafeReminderDraftField(
              kind: ExperimentalDocumentKind.custom,
              value: reminder,
              isCurrent: widget.isCurrent,
              onChanged: (value) => setState(() => reminder = value),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const DocSafeText('Cancel'),
      ),
      TextButton(
        key: const ValueKey('save-trip-task'),
        onPressed: () {
          if (!widget.isCurrent()) {
            Navigator.pop(context);
            return;
          }
          try {
            final random = Random.secure();
            final id =
                widget.task?.id ??
                List.generate(
                  16,
                  (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
                ).join();
            Navigator.pop(
              context,
              ExperimentalTripTask(
                id: id,
                title: title.text,
                completed: widget.task?.completed ?? false,
                reminder: reminder,
              ),
            );
          } on ArgumentError {
            setState(
              () => error = interfaceMessage(context, 'Enter a task name.'),
            );
          }
        },
        child: const DocSafeText('Save'),
      ),
    ],
  );
}
