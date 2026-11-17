import '../l10n/interface_text.dart';

import 'package:flutter/material.dart';

import 'profile_photos.dart';
import 'reminder_notifications.dart';
import '../widgets/expiry_reminder_editor.dart';

import 'package:vault_core/experimental_preferences.dart';

import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_core/experimental_document_draft.dart';

import '../main.dart' show DocSafeIconAction;

class ExperimentalDocumentRenameSheet extends StatefulWidget {
  const ExperimentalDocumentRenameSheet({
    super.key,
    required this.wallet,
    required this.revision,
    required this.action,
    required this.initialName,
    required this.kind,
    required this.people,
    required this.personIds,
    this.reminder,
    this.sourceReview = false,
  });
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final ExperimentalWalletAction action;
  final String initialName;
  final ExperimentalDocumentKind kind;
  final Map<String, String> people;
  final Set<String> personIds;
  final DocumentReminderDraft? reminder;
  final bool sourceReview;
  @override
  State<ExperimentalDocumentRenameSheet> createState() => _RenameState();
}

class _RenameState extends State<ExperimentalDocumentRenameSheet> {
  late final name = TextEditingController(text: widget.initialName);
  late final selected = Set<String>.of(widget.personIds);
  String? error, nameError, ownerError;
  late DocumentReminderDraft? reminder = widget.reminder;
  bool submitted = false;
  bool get current => widget.wallet.isCurrentAction(widget.action);
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
  }

  void changed() {
    if (!current) {
      name.clear();
      reminder = null;
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!current || submitted) {
      return;
    }
    if (name.text.trim().isEmpty || name.text.trim().runes.length > 120) {
      setState(() => nameError = 'Enter a name, up to 120 characters.');
      return;
    }
    if (selected.isEmpty || !widget.people.keys.toSet().containsAll(selected)) {
      setState(() => ownerError = 'Choose who this document belongs to.');
      return;
    }
    final submittedName = name.text.trim(),
        submittedPeople = Set<String>.of(selected);
    setState(() {
      submitted = true;
      nameError = null;
      ownerError = null;
      error = null;
    });
    try {
      await waitForProfilePortraits(widget.wallet);
    } catch (_) {
      if (mounted) setState(() => submitted = false);
      return;
    }
    if (!mounted || !current) return;
    final prepared = await prepareDocSafeReminderPermission(
      reminder,
      widget.wallet.reviewedListing?.household?.profile.preferences,
    );
    if (!mounted || !current) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    Navigator.pop(context, (
      name: submittedName,
      personIds: submittedPeople,
      reminder: prepared.draft,
    ));
    if (prepared.denied) {
      messenger?.showSnackBar(
        const SnackBar(
          content: DocSafeText(
            'Phone notifications are blocked. The reminder will be saved in DocSafe. Enable notifications in Preferences.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        24 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DocSafeText(
            current ? 'Edit document' : 'Wallet locked',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (current) ...[
            const SizedBox(height: 20),
            TextField(
              key: const ValueKey('editDocumentName'),
              enabled: !submitted,
              controller: name,
              onChanged: (_) {
                if (nameError != null) setState(() => nameError = null);
              },
              maxLength: 120,
              autofocus: true,
              decoration: InputDecoration(
                labelText: interfaceMessage(context, 'Document name'),
                errorText: nameError == null
                    ? null
                    : interfaceMessage(context, nameError!),
              ),
              onSubmitted: (_) => save(),
            ),
            if (widget.kind.supportsDocumentReminder) ...[
              const SizedBox(height: 20),
              DocSafeReminderDraftField(
                kind: widget.kind,
                value: reminder,
                revision: widget.revision,
                isCurrent: () => current,
                sourceReview: widget.sourceReview,
                enabled: !submitted,
                onChanged: (value) {
                  if (mounted && current) setState(() => reminder = value);
                },
              ),
            ],
            const SizedBox(height: 24),
            const DocSafeText('Belongs to'),
            if (ownerError != null)
              Semantics(
                liveRegion: true,
                child: DocSafeText(
                  ownerError!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final person in widget.people.entries)
                  DocSafePerson(
                    wallet: widget.wallet,
                    personId: person.key,
                    name: person.value,
                    selected: selected.contains(person.key),
                    onTap: submitted
                        ? null
                        : () => setState(() {
                            ownerError = null;
                            final value = !selected.contains(person.key);
                            if (widget.kind.isPersonalIdentity) {
                              selected
                                ..clear()
                                ..add(person.key);
                            } else if (value) {
                              if (selected.length < 32) {
                                selected.add(person.key);
                              }
                            } else {
                              selected.remove(person.key);
                            }
                          }),
                  ),
              ],
            ),
            if (error != null)
              Semantics(
                liveRegion: true,
                child: DocSafeText(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            const SizedBox(height: 16),
            DocSafeIconAction(
              icon: Icons.save_outlined,
              label: 'Save',
              tooltip: 'Save document changes',
              onPressed: save,
            ),
          ],
        ],
      ),
    ),
  );
}
