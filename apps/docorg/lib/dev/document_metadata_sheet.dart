import '../l10n/interface_text.dart';

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import 'profile_photos.dart';
import 'reminder_notifications.dart';
import '../widgets/expiry_reminder_editor.dart';

import 'package:vault_core/experimental_preferences.dart';

import 'package:flutter/scheduler.dart' show SchedulerPhase;
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../widgets/document_kind_icon.dart';
import '../main.dart' show DocSafeIconAction, muted;
import '../widgets/document_kind_label.dart';

/// No source bytes or keys. The reviewed head/action and owner registry are
/// frozen before presentation; any lock or revision change cancels the draft.
class ExperimentalDocumentMetadataSheet extends StatefulWidget {
  ExperimentalDocumentMetadataSheet({
    super.key,
    required this.wallet,
    required this.revision,
    required this.action,
    required Uint8List reviewedHead,
    required Map<String, String> people,
    this.generated = true,
    this.sourceName,
    this.onRevoked,
  }) : reviewedHead = Uint8List.fromList(reviewedHead),
       people = Map.unmodifiable(people);
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final ExperimentalWalletAction action;
  final Uint8List reviewedHead;
  final Map<String, String> people;
  final bool generated;
  final String? sourceName;
  final VoidCallback? onRevoked;
  @override
  State<ExperimentalDocumentMetadataSheet> createState() => _MetadataState();
}

class _MetadataState extends State<ExperimentalDocumentMetadataSheet> {
  final name = TextEditingController(), typeSearch = TextEditingController();
  final people = <String>{'self'};
  var kind = ExperimentalDocumentKind.custom, revoked = false;
  String? error, customTypeName;
  DocumentReminderDraft? reminder;
  bool typeRefreshScheduled = false, searchingType = false, saving = false;
  final typeFocus = FocusNode();
  final typeMenu = MenuController();
  Map<ExperimentalDocumentKind, String>? _previousTypeLabels;
  bool get current =>
      !revoked &&
      widget.wallet.isCurrentAction(widget.action) &&
      listEquals(widget.wallet.reviewedListing?.head, widget.reviewedHead);
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
    typeSearch.addListener(typeChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final previous = _previousTypeLabels;
    final next = {
      for (final value in ExperimentalDocumentKind.values)
        value: docSafeDocumentKindLabel(context, value),
    };
    _previousTypeLabels = next;
    // Refresh a selected built-in caption on a locale change. Preserve an
    // unfinished search/custom-type entry instead of replacing user input.
    if (previous != null &&
        typeSearch.text == previous[kind] &&
        previous[kind] != next[kind]) {
      typeSearch.text = next[kind]!;
    }
  }

  void typeChanged() {
    if (!mounted || !current) return;
    if (WidgetsBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (typeRefreshScheduled) return;
      typeRefreshScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        typeRefreshScheduled = false;
        if (mounted && current) setState(() {});
      });
    } else {
      setState(() {});
    }
  }

  void selectCustomType(String value) {
    if (isReservedPortraitType(value)) {
      setState(
        () => error =
            'Choose another document type. Profile photos are managed in User.',
      );
      return;
    }
    try {
      var name = experimentalDocumentTypeName(value);
      for (final doc in widget.wallet.reviewedListing!.documents) {
        final saved = doc.customTypeName;
        if (saved != null && saved.toLowerCase() == name.toLowerCase()) {
          name = saved;
          break;
        }
      }
      setState(() {
        kind = ExperimentalDocumentKind.custom;
        reminder = null;
        customTypeName = name;
        error = null;
        typeSearch.text = docSafeDocumentKindLabel(context, kind);
      });
    } catch (_) {
      setState(() => error = 'Use a type name of up to 80 characters.');
    }
  }

  void changed() {
    if (!current && !revoked) {
      revoked = true;
      name.clear();
      typeSearch.clear();
      people.clear();
      reminder = null;
      customTypeName = null;
      if (widget.onRevoked != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) widget.onRevoked?.call();
        });
      }
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    name.dispose();
    typeSearch.removeListener(typeChanged);
    typeSearch.dispose();
    typeFocus.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!current || saving) return;
    setState(() => saving = true);
    try {
      await waitForProfilePortraits(widget.wallet);
      if (!mounted || !current) return;
      if (typeSearch.text != docSafeDocumentKindLabel(context, kind)) {
        setState(() => error = 'Choose a document type from the list.');
        return;
      }
      final value = ExperimentalDocumentIntakeMetadata(
        kind: kind,
        personIds: people,
        friendlyName: name.text,
        customTypeName: customTypeName,
        reminder: reminder,
      );
      if (value.friendlyName == null && widget.sourceName != null) {
        ExperimentalDocumentIntakeMetadata(
          kind: kind,
          personIds: people,
          friendlyName: widget.sourceName,
        );
      }
      if (!widget.people.keys.toSet().containsAll(value.personIds)) {
        throw StateError('Unknown owner');
      }
      final prepared = await prepareDocSafeReminderPermission(
        value.reminder,
        widget.wallet.reviewedListing?.household?.profile.preferences,
      );
      if (!mounted || !current) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.pop(
        context,
        ExperimentalDocumentIntakeMetadata(
          kind: value.kind,
          personIds: value.personIds,
          friendlyName: value.friendlyName,
          customTypeName: value.customTypeName,
          reminder: prepared.draft,
        ),
      );
      if (prepared.denied) {
        messenger?.showSnackBar(
          const SnackBar(
            content: DocSafeText(
              'Phone notifications are blocked. The reminder will be saved in DocSafe. Enable notifications in Preferences.',
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      setState(
        () => error = 'Check the name and select who this document belongs to.',
      );
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: widget.revision,
    builder: (context, _, child) {
      if (!current) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: DocSafeText(
              widget.wallet.phase == ExperimentalWalletPhase.ready
                  ? 'Draft cancelled'
                  : 'Wallet locked',
            ),
          ),
        );
      }
      final size = MediaQuery.sizeOf(context),
          bottom = MediaQuery.viewInsetsOf(context).bottom;
      final choices =
          ExperimentalDocumentKind.values
              .where((v) => !v.isDeferredPaymentCard)
              .toList()
            ..sort((a, b) {
              if (a == b) return 0;
              if (a == ExperimentalDocumentKind.custom) return 1;
              if (b == ExperimentalDocumentKind.custom) return -1;
              return docSafeDocumentKindLabel(
                context,
                a,
              ).compareTo(docSafeDocumentKindLabel(context, b));
            });
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          if (typeMenu.isOpen) {
            typeMenu.close();
            typeFocus.unfocus();
          } else {
            Navigator.pop(context);
          }
        },
        child: Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: ((size.height - bottom) * .9)
                  .clamp(100.0, size.height)
                  .toDouble(),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DocSafeText(
                          widget.generated
                              ? 'Add generated document'
                              : 'Add document',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (widget.generated)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: DocSafeText(
                              'Save creates a fictional test image. The name is its label.',
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                          ),
                        if (!widget.generated && widget.sourceName != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              widget.sourceName!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: muted,
                              ),
                            ),
                          ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            Expanded(
                              child: Listener(
                                onPointerDown: (_) {
                                  if (!searchingType) {
                                    FocusManager.instance.primaryFocus
                                        ?.unfocus();
                                  }
                                },
                                child: DropdownMenu<ExperimentalDocumentKind>(
                                  key: const ValueKey('storedDocumentType'),
                                  controller: typeSearch,
                                  menuController: typeMenu,
                                  initialSelection: kind,
                                  enableFilter: true,
                                  enableSearch: true,
                                  requestFocusOnTap: searchingType,
                                  selectOnly: !searchingType,
                                  focusNode: typeFocus,
                                  // The anchor is already revealed by its scroll
                                  // view. Extra caret padding scrolls it again
                                  // and closes the newly opened type menu.
                                  scrollPadding: EdgeInsets.zero,
                                  menuHeight: 320,
                                  expandedInsets: EdgeInsets.zero,
                                  label: const DocSafeText('Document type'),
                                  dropdownMenuEntries: [
                                    for (final choice in choices)
                                      DropdownMenuEntry(
                                        value: choice,
                                        leadingIcon: Icon(
                                          docSafeDocumentIcon(choice),
                                        ),
                                        label: docSafeDocumentKindLabel(
                                          context,
                                          choice,
                                        ),
                                      ),
                                  ],
                                  onSelected: (value) {
                                    if (value == null) return;
                                    typeFocus.unfocus();
                                    setState(() {
                                      searchingType = false;
                                      if (kind != value) reminder = null;
                                      kind = value;
                                      customTypeName = null;
                                      if (kind.isPersonalIdentity &&
                                          people.length != 1) {
                                        people.clear();
                                      }
                                    });
                                  },
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: interfaceMessage(
                                context,
                                'Search document types',
                              ),
                              icon: const Icon(Icons.search_rounded),
                              onPressed: () {
                                setState(() => searchingType = true);
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted && current) {
                                    typeFocus.requestFocus();
                                    typeMenu.open();
                                    typeSearch.selection = TextSelection(
                                      baseOffset: 0,
                                      extentOffset: typeSearch.text.length,
                                    );
                                  }
                                });
                              },
                            ),
                          ],
                        ),
                        if (customTypeName != null) ...[
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: InputChip(
                              label: Text(customTypeName!),
                              onDeleted: () =>
                                  setState(() => customTypeName = null),
                              deleteButtonTooltipMessage:
                                  'Clear custom document type',
                            ),
                          ),
                        ],
                        if (typeSearch.text.trim().isNotEmpty &&
                            !choices.any(
                              (choice) =>
                                  docSafeDocumentKindLabel(
                                    context,
                                    choice,
                                  ).toLowerCase().contains(
                                    typeSearch.text.trim().toLowerCase(),
                                  ),
                            )) ...[
                          const SizedBox(height: 12),
                          for (final label
                              in ({
                                        for (final doc
                                            in widget
                                                .wallet
                                                .reviewedListing!
                                                .documents)
                                          if (doc.customTypeName != null &&
                                              !isProfilePortrait(doc) &&
                                              !isReservedPortraitType(
                                                doc.customTypeName!,
                                              ))
                                            doc.customTypeName!,
                                      }
                                      .where(
                                        (name) => name.toLowerCase().contains(
                                          typeSearch.text.trim().toLowerCase(),
                                        ),
                                      )
                                      .toList()
                                    ..sort())
                                  .take(5))
                            Align(
                              alignment: Alignment.centerLeft,
                              child: ActionChip(
                                avatar: const Icon(
                                  Icons.label_outline_rounded,
                                  size: 18,
                                ),
                                label: Text(label),
                                onPressed: () => selectCustomType(label),
                              ),
                            ),
                          if (!widget.wallet.reviewedListing!.documents.any(
                            (doc) =>
                                !isProfilePortrait(doc) &&
                                doc.customTypeName?.toLowerCase() ==
                                    typeSearch.text.trim().toLowerCase(),
                          ))
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    interfaceStrings(
                                      context,
                                    ).newDocumentType(typeSearch.text.trim()),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: muted,
                                    ),
                                  ),
                                ),
                                DocSafeIconAction(
                                  icon: Icons.add_rounded,
                                  label: 'Type',
                                  tooltip: 'Add document type',
                                  onPressed: () =>
                                      selectCustomType(typeSearch.text),
                                ),
                              ],
                            ),
                        ],
                        const SizedBox(height: 20),
                        TextField(
                          key: const ValueKey('generatedFriendlyName'),
                          controller: name,
                          maxLength: 120,
                          decoration: InputDecoration(
                            labelText: interfaceMessage(
                              context,
                              'Friendly name (optional)',
                            ),
                            counterText: '',
                          ),
                        ),
                        if (kind.supportsDocumentReminder) ...[
                          const SizedBox(height: 20),
                          DocSafeReminderDraftField(
                            kind: kind,
                            value: reminder,
                            revision: widget.revision,
                            isCurrent: () => current,
                            enabled: !saving,
                            onChanged: (value) {
                              if (mounted && current) {
                                setState(() => reminder = value);
                              }
                            },
                          ),
                        ],
                        const SizedBox(height: 32),
                        const DocSafeText(
                          'Belongs to',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final person in widget.people.entries)
                              DocSafePerson(
                                wallet: widget.wallet,
                                personId: person.key,
                                name: person.value,
                                selected: people.contains(person.key),
                                onTap:
                                    people.length >= 32 &&
                                        !people.contains(person.key) &&
                                        !kind.isPersonalIdentity
                                    ? null
                                    : () => setState(() {
                                        final value = !people.contains(
                                          person.key,
                                        );
                                        if (kind.isPersonalIdentity) {
                                          people
                                            ..clear()
                                            ..add(person.key);
                                        } else if (value) {
                                          people.add(person.key);
                                        } else {
                                          people.remove(person.key);
                                        }
                                      }),
                              ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        if (widget.generated)
                          const Wrap(
                            spacing: 20,
                            children: [
                              DocSafeIconAction(
                                icon: Icons.folder_open_rounded,
                                label: 'Select',
                                tooltip: 'File selection not connected',
                              ),
                              DocSafeIconAction(
                                icon: Icons.photo_camera_outlined,
                                label: 'Capture',
                                tooltip: 'Camera not connected',
                              ),
                            ],
                          ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: DocSafeText(
                              error!,
                              style: const TextStyle(color: muted),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        DocSafeIconAction(
                          icon: Icons.save_outlined,
                          label: 'Save',
                          tooltip: widget.generated
                              ? 'Save generated document'
                              : 'Save document',
                          onPressed: people.isEmpty || saving ? null : save,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
