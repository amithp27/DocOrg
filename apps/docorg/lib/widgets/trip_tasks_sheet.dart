import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:vault_core/experimental_private_trips.dart';

import '../l10n/interface_text.dart';
import '../main.dart' show DocSafeIconAction;
import 'trip_task_editor.dart';

/// Scrolls within a 60% modal sheet. The trip owns staged/atomic publication.
class DocSafeTripTasksSheet extends StatefulWidget {
  const DocSafeTripTasksSheet({
    super.key,
    required this.initial,
    required this.onChanged,
    required this.revision,
    required this.isCurrent,
    required this.scrollController,
  });
  final List<ExperimentalTripTask> initial;
  final Future<void> Function(List<ExperimentalTripTask>) onChanged;
  final ValueListenable<int> revision;
  final bool Function() isCurrent;
  final ScrollController scrollController;
  @override
  State<DocSafeTripTasksSheet> createState() => _TripTasksState();
}

class _TripTasksState extends State<DocSafeTripTasksSheet> {
  late List<ExperimentalTripTask> tasks = [...widget.initial];
  bool busy = false;
  String? error;
  Future<void> apply(List<ExperimentalTripTask> values) async {
    if (busy || !widget.isCurrent()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.onChanged(values);
      if (mounted && widget.isCurrent()) setState(() => tasks = values);
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Changes not saved. Return to the trip to check before retrying.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([ExperimentalTripTask? old]) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final next = await showDocSafeTripTaskEditor(
      context,
      task: old,
      revision: widget.revision,
      isCurrent: widget.isCurrent,
    );
    if (next == null || !mounted || !widget.isCurrent()) return;
    await apply([
      for (final task in tasks) task.id == next.id ? next : task,
      if (!tasks.any((task) => task.id == next.id)) next,
    ]);
  }

  Future<void> remove(ExperimentalTripTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (_, _, _) => !widget.isCurrent()
            ? const AlertDialog(content: DocSafeText('Wallet locked'))
            : AlertDialog(
                title: const DocSafeText('Delete task?'),
                content: Text(task.title),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const DocSafeText('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const DocSafeText('Delete'),
                  ),
                ],
              ),
      ),
    );
    if (confirmed == true && mounted && widget.isCurrent()) {
      await apply(tasks.where((t) => t.id != task.id).toList());
    }
  }

  Widget row(ExperimentalTripTask task) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: CheckboxListTile(
              key: ValueKey('complete-task-${task.id}'),
              value: task.completed,
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
              onChanged: busy
                  ? null
                  : (value) => apply([
                      for (final current in tasks)
                        current.id == task.id
                            ? current.copyWith(completed: value!)
                            : current,
                    ]),
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.title,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.4,
                      decoration: task.completed
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                  if (task.reminder != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          const Icon(Icons.event_outlined, size: 13),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              MaterialLocalizations.of(context)
                                  .formatMediumDate(
                                    task.reminder!.date.utcCalendar,
                                  ),
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            key: ValueKey('task-options-${task.id}'),
            tooltip: interfaceMessage(context, 'Task options'),
            enabled: !busy,
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (value) => value == 'edit' ? edit(task) : remove(task),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: DocSafeText('Edit')),
              PopupMenuItem(value: 'delete', child: DocSafeText('Delete')),
            ],
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: widget.revision,
    builder: (context, _, _) {
      if (!widget.isCurrent()) {
        return const Center(child: DocSafeText('Wallet locked'));
      }
      final done = tasks.where((t) => t.completed).toList();
      return ListView(
        key: const ValueKey('trip-tasks-sheet'),
        controller: widget.scrollController,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final largeText = MediaQuery.textScalerOf(context).scale(24) > 32;
              final ratio = Text(
                '${done.length} / ${tasks.length}',
                key: const ValueKey('trip-task-progress'),
                textDirection: TextDirection.ltr,
                style: Theme.of(context).textTheme.bodySmall,
              );
              const title = DocSafeText(
                'Tasks',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
              );
              final add = DocSafeIconAction(
                key: const ValueKey('add-trip-task'),
                icon: Icons.add_rounded,
                label: 'Task',
                tooltip: 'Add task',
                onPressed:
                    busy || tasks.length >= ExperimentalPrivateTrip.maxTasks
                    ? null
                    : () => edit(),
              );
              return largeText
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        title,
                        Row(
                          children: [
                            if (tasks.isNotEmpty) ratio,
                            const Spacer(),
                            add,
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        const Expanded(child: title),
                        if (tasks.isNotEmpty) ratio,
                        const SizedBox(width: 16),
                        add,
                      ],
                    );
            },
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: DocSafeText(error!),
            ),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          if (tasks.isNotEmpty) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: done.length / tasks.length,
              minHeight: 3,
              borderRadius: BorderRadius.circular(4),
            ),
            const SizedBox(height: 28),
          ],
          if (tasks.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 56),
              child: Column(
                children: [
                  Icon(Icons.checklist_rounded, size: 40),
                  SizedBox(height: 20),
                  DocSafeText(
                    'No tasks yet',
                    style: TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          for (final task in tasks.where((t) => !t.completed)) row(task),
          if (done.isNotEmpty)
            ExpansionTile(
              key: const PageStorageKey('completed-trip-tasks'),
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              collapsedShape: const Border(),
              title: const DocSafeText('Completed'),
              trailing: Text('${done.length}'),
              children: [for (final task in done) row(task)],
            ),
        ],
      );
    },
  );
}
