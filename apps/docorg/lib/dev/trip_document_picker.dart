import '../l10n/interface_text.dart';

import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'profile_photos.dart';

import 'package:vault_crypto/experimental_wallet_documents.dart';

import '../widgets/document_kind_icon.dart';
import '../widgets/document_kind_label.dart';
import '../main.dart' show DocSafeIconAction;

/// Adds existing IDs only; it neither imports nor copies original bytes.
class ExperimentalTripDocumentPicker extends StatefulWidget {
  const ExperimentalTripDocumentPicker({
    super.key,
    required this.documents,
    required this.alreadyLinked,
    required this.people,
    required this.revision,
    required this.isCurrent,
  });
  final List<ExperimentalStoredDocument> documents;
  final Set<String> alreadyLinked;
  final Map<String, String> people;
  final ValueNotifier<int> revision;
  final bool Function() isCurrent;
  @override
  State<ExperimentalTripDocumentPicker> createState() => _PickerState();
}

class _PickerState extends State<ExperimentalTripDocumentPicker> {
  final search = TextEditingController();
  final selected = <String>{};
  String id(ExperimentalStoredDocument doc) =>
      doc.documentId.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
  }

  void changed() {
    if (!widget.isCurrent()) {
      search.clear();
      selected.clear();
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.isCurrent(),
        query = search.text.trim().toLowerCase();
    final candidates = current
        ? widget.documents
              .where((doc) => !widget.alreadyLinked.contains(id(doc)))
              .toList()
        : <ExperimentalStoredDocument>[];
    final results = candidates
        .where(
          (doc) =>
              doc.name.toLowerCase().contains(query) ||
              docSafeDocumentTypeMatches(
                context,
                doc.kind,
                doc.customTypeName,
                query,
              ) ||
              doc.personIds.any(
                (person) =>
                    (widget.people[person] ?? '').toLowerCase().contains(query),
              ),
        )
        .toList();
    return FractionallySizedBox(
      heightFactor: .9,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            24,
            20,
            24,
            MediaQuery.viewInsetsOf(context).bottom + 12,
          ),
          child: !current
              ? const Center(
                  child: DocSafeText(
                    'Wallet changed or locked. Reopen the trip.',
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      child: CustomScrollView(
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              children: [
                                DocSafeText(
                                  'Wallet documents',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                const SizedBox(height: 16),
                                TextField(
                                  key: const ValueKey(
                                    'tripWalletDocumentSearch',
                                  ),
                                  controller: search,
                                  maxLength: 256,
                                  decoration: InputDecoration(
                                    hintText: interfaceMessage(
                                      context,
                                      'Search documents or family',
                                    ),
                                    counterText: '',
                                    prefixIcon: Icon(Icons.search_rounded),
                                  ),
                                  onChanged: (_) => setState(() {}),
                                ),
                                const SizedBox(height: 12),
                                if (results.isEmpty)
                                  Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: DocSafeText(
                                      query.isNotEmpty
                                          ? 'No matching documents'
                                          : widget.documents.isEmpty
                                          ? 'Your wallet is empty. Use Select or Capture to add a file.'
                                          : 'All wallet documents are already in this trip.',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          SliverList.builder(
                            itemCount: results.length,
                            itemBuilder: (_, index) {
                              final doc = results[index], key = id(doc);
                              return CheckboxListTile(
                                secondary: Icon(docSafeDocumentIcon(doc.kind)),
                                value: selected.contains(key),
                                title: Text(doc.name),
                                subtitle: Text(
                                  '${docSafeDocumentTypeLabel(context, doc.kind, doc.customTypeName)} · ${doc.personIds.map((id) => widget.people[id] ?? interfaceMessage(context, 'Family member')).join(', ')}',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                onChanged: (value) => setState(() {
                                  if (value == true) {
                                    selected.add(key);
                                  } else {
                                    selected.remove(key);
                                  }
                                }),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    DocSafeIconAction(
                      icon: Icons.playlist_add_rounded,
                      label: 'Add',
                      tooltip: 'Add selected documents',
                      onPressed: selected.isEmpty
                          ? null
                          : () {
                              if (widget.isCurrent()) {
                                Navigator.pop(
                                  context,
                                  Set<String>.of(selected),
                                );
                              }
                            },
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

class ExperimentalTripMemberPicker extends StatefulWidget {
  const ExperimentalTripMemberPicker({
    super.key,
    required this.people,
    this.wallet,
    this.title = 'Trip members',
    required this.selected,
    required this.revision,
    required this.isCurrent,
  });
  final ExperimentalWalletController? wallet;
  final String title;
  final Map<String, String> people;
  final Set<String> selected;
  final ValueNotifier<int> revision;
  final bool Function() isCurrent;
  @override
  State<ExperimentalTripMemberPicker> createState() => _MemberState();
}

class _MemberState extends State<ExperimentalTripMemberPicker> {
  late final selected = Set<String>.of(widget.selected);
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
  }

  void changed() {
    if (!widget.isCurrent()) {
      selected.clear();
    }
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    heightFactor: .7,
    child: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: !widget.isCurrent()
            ? const Center(
                child: DocSafeText(
                  'Wallet changed or locked. Reopen the trip.',
                ),
              )
            : Column(
                children: [
                  DocSafeText(
                    widget.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final person in widget.people.entries)
                          CheckboxListTile(
                            title: widget.wallet == null
                                ? Text(person.value)
                                : Align(
                                    alignment: Alignment.centerLeft,
                                    child: DocSafePerson(
                                      wallet: widget.wallet!,
                                      personId: person.key,
                                      name: person.value,
                                      selected: selected.contains(person.key),
                                    ),
                                  ),
                            value: selected.contains(person.key),
                            onChanged: (value) => setState(() {
                              if (value == true) {
                                selected.add(person.key);
                              } else {
                                selected.remove(person.key);
                              }
                            }),
                          ),
                        if (widget.people.length < 2)
                          const Padding(
                            padding: EdgeInsets.all(16),
                            child: DocSafeText(
                              'Add family members in User → Family to include them here.',
                            ),
                          ),
                      ],
                    ),
                  ),
                  DocSafeIconAction(
                    icon: Icons.check_rounded,
                    label: 'Done',
                    tooltip: 'Save trip members',
                    onPressed: () {
                      if (widget.isCurrent()) {
                        Navigator.pop(context, Set<String>.of(selected));
                      }
                    },
                  ),
                ],
              ),
      ),
    ),
  );
}
