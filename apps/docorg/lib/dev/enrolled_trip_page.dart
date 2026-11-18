import '../l10n/interface_text.dart';

import 'package:vault_core/experimental_preferences.dart';

// Encrypted trip links over the candidate wallet; no document copies/cloud.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';

import 'trip_document_picker.dart';
import 'profile_photos.dart';
import 'reminder_notifications.dart';
import '../widgets/trip_planning_section.dart';

import '../widgets/document_kind_icon.dart';
import '../widgets/document_kind_label.dart';
import '../main.dart' show DocSafeIconAction, accent, muted, panel;
import '../widgets/compact_timestamp.dart';
import '../widgets/document_search_toolbar.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

String _typeKey(ExperimentalStoredDocument doc) =>
    doc.kind == ExperimentalDocumentKind.custom && doc.customTypeName != null
    ? 'custom:${doc.customTypeName}'
    : doc.kind.name;

enum _TripAddChoice { wallet, select, capture }

/// A saved trip continues into a new-file flow only after its route closes.
/// This avoids accepting arbitrary head changes inside a stale trip editor.
class ExperimentalTripDocumentRequest {
  const ExperimentalTripDocumentRequest(this.tripId, [this.source]);
  final String tripId;
  final ExperimentalIntakeRoute? source;
}

class ExperimentalEnrolledTripPage extends StatefulWidget {
  const ExperimentalEnrolledTripPage({
    super.key,
    required this.wallet,
    required this.revision,
    required this.openDocument,
    this.trip,
    this.canUpload = false,
    this.folder = false,
    this.initialDocumentIds = const {},
  });
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final Future<void> Function(ExperimentalStoredDocument, Uint8List)
  openDocument;
  final ExperimentalPrivateTrip? trip;
  final bool canUpload, folder;
  final Set<String> initialDocumentIds;
  @override
  State<ExperimentalEnrolledTripPage> createState() => _TripState();
}

class _TripState extends State<ExperimentalEnrolledTripPage> {
  late ExperimentalWalletAction scope;
  late Uint8List head;
  late final String tripId;
  late final DateTime created;
  final name = TextEditingController(), search = TextEditingController();
  final travelers = <String>{}, documents = <String>{};
  Map<String, String> people = {};
  List<ExperimentalStoredDocument> available = [];
  bool editing = false, dirty = false, pending = false, revoked = false;
  bool _publishing = false, _requestPhoneOnSave = false;
  ExperimentalTripSchedule? schedule;
  List<ExperimentalTripTask> tasks = [];
  late DateTime _updated;
  String? error;
  String? typeFilter;
  String? personFilter;
  bool newest = true;
  bool get isFolder => widget.trip?.isFolder ?? widget.folder;
  bool get current =>
      !revoked &&
      widget.wallet.isCurrentAction(scope) &&
      listEquals(widget.wallet.reviewedListing?.head, head);
  @override
  void initState() {
    super.initState();
    scope = widget.wallet.beginAction();
    head = widget.wallet.reviewedListing!.head;
    newest =
        widget.wallet.reviewedListing!.household?.profile.preferences?.sort !=
        PreferredDocumentSort.oldestFirst;
    available = widget.wallet.reviewedListing!.documents
        .where((d) => !isProfilePortrait(d))
        .toList();
    people = {...?widget.wallet.reviewedListing!.household?.people};
    people.putIfAbsent('self', () => 'Myself');
    final old = widget.trip;
    created = old?.createdAtUtc ?? DateTime.now().toUtc();
    _updated = old?.updatedAtUtc ?? created;
    schedule = old?.schedule;
    tasks = [...?old?.tasks];
    final random = Random.secure();
    tripId =
        old?.id ??
        List.generate(
          16,
          (_) => random.nextInt(256),
        ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    name.text = old?.name ?? '';
    travelers.addAll(old?.travelerIds ?? (isFolder ? <String>{} : {'self'}));
    documents.addAll(old?.documentIds ?? widget.initialDocumentIds);
    editing = old == null;
    widget.revision.addListener(changed);
  }

  void changed() {
    if (_publishing &&
        widget.wallet.isCurrentAction(scope) &&
        (widget.wallet.phase == ExperimentalWalletPhase.ready ||
            widget.wallet.phase == ExperimentalWalletPhase.working)) {
      if (mounted) setState(() {});
      return;
    }
    if (!current) {
      revoked = true;
      name.clear();
      search.clear();
      travelers.clear();
      documents.clear();
      schedule = null;
      tasks = [];
      people = {};
      available = [];
      dirty = false;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    name.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> leave() async {
    if (!dirty || !current) {
      Navigator.pop(context);
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (context, _, child) => current
            ? AlertDialog(
                title: const DocSafeText('Discard unsaved changes?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const DocSafeText('Keep editing'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const DocSafeText('Discard'),
                  ),
                ],
              )
            : const AlertDialog(content: DocSafeText('Wallet locked')),
      ),
    );
    if (!mounted || discard != true || !current) return;
    setState(() => dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  bool managedIdentity(ExperimentalStoredDocument doc) =>
      !isFolder &&
      {
        ExperimentalDocumentKind.passport,
        ExperimentalDocumentKind.taxPan,
        ExperimentalDocumentKind.aadhaar,
        ExperimentalDocumentKind.drivingLicence,
      }.contains(doc.kind) &&
      doc.personIds.any(people.containsKey);

  bool autoLinkedId(ExperimentalStoredDocument doc) =>
      managedIdentity(doc) &&
      (doc.personIds.any(travelers.contains) ||
          (editing && !documents.contains(_hex(doc.documentId))));

  Future<void> save({
    bool reopen = false,
    bool stayOpen = false,
    ExperimentalIntakeRoute? source,
  }) async {
    if (!current || pending) return;
    await waitForProfilePortraits(widget.wallet);
    if (!mounted || !current || pending) return;
    try {
      final now = DateTime.now().toUtc();
      final previous = _updated;
      final value = ExperimentalPrivateTrip(
        id: tripId,
        isFolder: isFolder,
        name: name.text,
        createdAtUtc: created,
        updatedAtUtc: now.isBefore(previous) ? previous : now,
        travelerIds: travelers,
        documentIds: documents,
        schedule: schedule,
        tasks: tasks,
      );
      // Reject prototype metadata limits before beginning a storage mutation or
      // requesting permission. No saved state is changed by this preflight.
      final checked =
          (widget.wallet.reviewedListing!.trips ?? ExperimentalPrivateTrips([]))
              .put(value)
              .encode();
      checked.fillRange(0, checked.length, 0);
      setState(() => pending = true);
      bool? phone;
      Set<String> reminderSignatures(ExperimentalPrivateTrip? trip) => {
        if (trip?.schedule?.reminderDay != null)
          'trip:${trip!.schedule!.reminderDay}',
        for (final task in trip?.tasks ?? <ExperimentalTripTask>[])
          if (!task.completed && task.reminder?.enabled == true)
            'task:${task.id}:${task.reminder!.date}:${task.reminder!.leadDays}:${task.reminder!.repeat.name}',
      };
      final oldTrip = widget.wallet.reviewedListing!.trips?.trips
          .where((t) => t.id == tripId)
          .firstOrNull;
      final introducedReminder = reminderSignatures(value)
          .difference(reminderSignatures(oldTrip))
          .isNotEmpty;
      if (_requestPhoneOnSave &&
          introducedReminder &&
          widget
                  .wallet
                  .reviewedListing!
                  .household
                  ?.profile
                  .preferences
                  ?.phoneNotificationsRequested !=
              true &&
          DocSafeReminderNotifications.supported) {
        phone = await DocSafeReminderNotifications.requestPermission();
        if (!mounted || !current) return;
      }
      _publishing = true;
      await widget.wallet.putTrip(
        trip: value,
        phoneNotificationsRequested: phone,
        reviewedHead: head,
        action: scope,
      );
      if (mounted) {
        head = widget.wallet.reviewedListing!.head;
        scope = widget.wallet.beginAction();
        _updated = value.updatedAtUtc;
        _requestPhoneOnSave = false;
        setState(() {
          dirty = false;
          revoked = false;
        });
        if (phone == false) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: DocSafeText(
                'Phone permission blocked · in-app reminders remain available',
              ),
            ),
          );
        }
        if (stayOpen) return;
        setState(() => editing = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && current && ModalRoute.of(context)?.isCurrent == true) {
            Navigator.pop(
              context,
              reopen ? ExperimentalTripDocumentRequest(tripId, source) : null,
            );
          }
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          editing = true;
          error = 'Could not save changes. Your saved trip is unchanged or needs reopening to check.';
        });
      }
    } finally {
      _publishing = false;
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> changeSchedule(ExperimentalTripSchedule? value) async {
    if (!current || pending) return;
    if (value?.reminderDay != null &&
        (value!.reminderDay != schedule?.reminderDay)) {
      _requestPhoneOnSave = true;
    }
    setState(() {
      schedule = value;
      dirty = true;
    });
    if (!editing) await save(stayOpen: true);
  }

  Future<void> changeTasks(List<ExperimentalTripTask> values) async {
    if (!current || pending) return;
    for (final value in values) {
      final old = tasks.where((t) => t.id == value.id).firstOrNull;
      if (!value.completed &&
          value.reminder?.enabled == true &&
          value.reminder != old?.reminder) {
        _requestPhoneOnSave = true;
      }
    }
    setState(() {
      tasks = values;
      dirty = true;
    });
    if (!editing) {
      await save(stayOpen: true);
      if (dirty || !current) throw StateError('Task publication not confirmed');
    }
  }

  Future<void> addDocuments() async {
    if (!current || pending) return;
    final choice = await showModalBottomSheet<_TripAddChoice>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            runSpacing: 16,
            children: [
              DocSafeIconAction(
                icon: Icons.folder_copy_outlined,
                label: 'Wallet',
                tooltip: 'Choose wallet documents',
                onPressed: () => Navigator.pop(sheet, _TripAddChoice.wallet),
              ),
              DocSafeIconAction(
                icon: Icons.folder_open_rounded,
                label: 'Select',
                tooltip: 'Select a new trip file',
                onPressed: widget.canUpload
                    ? () => Navigator.pop(sheet, _TripAddChoice.select)
                    : null,
              ),
              DocSafeIconAction(
                icon: Icons.photo_camera_outlined,
                label: 'Capture',
                tooltip: 'Capture a new trip photo',
                onPressed: widget.canUpload
                    ? () => Navigator.pop(sheet, _TripAddChoice.capture)
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || !current || choice == null) return;
    if (choice == _TripAddChoice.wallet) {
      final values = await showModalBottomSheet<Set<String>>(
        context: context,
        isScrollControlled: true,
        builder: (_) => ExperimentalTripDocumentPicker(
          documents: available.where((d) => !managedIdentity(d)).toList(),
          alreadyLinked: Set.of(documents),
          people: people,
          revision: widget.revision,
          isCurrent: () => mounted && current,
        ),
      );
      if (!mounted || !current || values == null || values.isEmpty) return;
      final wasEditing = editing;
      setState(() {
        documents.addAll(values);
        dirty = true;
        search.clear();
        typeFilter = null;
        personFilter = null;
      });
      if (!wasEditing) await save(reopen: true);
    } else {
      if (name.text.trim().isEmpty) {
        setState(
          () => error =
              'Give your ${isFolder ? 'folder' : 'trip'} a name before adding a new file.',
        );
        return;
      }
      await save(
        reopen: true,
        source: choice == _TripAddChoice.select
            ? ExperimentalIntakeRoute.select
            : ExperimentalIntakeRoute.capture,
      );
    }
  }

  Future<void> chooseMembers() async {
    if (!current || pending) return;
    final values = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ExperimentalTripMemberPicker(
        title: isFolder ? 'Members' : 'Trip members',
        wallet: widget.wallet,
        people: people,
        selected: Set.of(travelers),
        revision: widget.revision,
        isCurrent: () => mounted && current,
      ),
    );
    if (!mounted ||
        !current ||
        values == null ||
        setEquals(values, travelers)) {
      return;
    }
    final wasEditing = editing;
    setState(() {
      travelers
        ..clear()
        ..addAll(values);
      dirty = true;
    });
    if (!wasEditing) await save(reopen: true);
  }

  Future<void> remove() async {
    if (!current || pending) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (context, _, child) => current
            ? AlertDialog(
                title: DocSafeText(
                  isFolder ? 'Delete folder?' : 'Delete trip?',
                ),
                content: const DocSafeText(
                  'Your documents will stay in your wallet.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const DocSafeText('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const DocSafeText('Delete'),
                  ),
                ],
              )
            : const AlertDialog(content: DocSafeText('Wallet locked')),
      ),
    );
    if (!mounted || approved != true || !current) return;
    setState(() => pending = true);
    try {
      await widget.wallet.deleteTrip(
        tripId: tripId,
        reviewedHead: head,
        action: scope,
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not delete. Return and reopen the trip.');
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  List<ExperimentalStoredDocument> get selected {
    final query = search.text.trim().toLowerCase();
    final result = available
        .where(
          (doc) =>
              !autoLinkedId(doc) &&
              (editing || documents.contains(_hex(doc.documentId))) &&
              (typeFilter == null || _typeKey(doc) == typeFilter) &&
              (personFilter == null || doc.personIds.contains(personFilter)) &&
              (doc.name.toLowerCase().contains(query) ||
                  docSafeDocumentTypeMatches(
                    context,
                    doc.kind,
                    doc.customTypeName,
                    query,
                  ) ||
                  doc.personIds.any(
                    (id) => (people[id] ?? '').toLowerCase().contains(query),
                  )),
        )
        .toList();
    result.sort((a, b) {
      final time = a.createdAtUtc.compareTo(b.createdAtUtc);
      final order = time != 0
          ? time
          : _hex(a.documentId).compareTo(_hex(b.documentId));
      return newest ? -order : order;
    });
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final visible =
        current ||
        (_publishing &&
            widget.wallet.isCurrentAction(scope) &&
            (widget.wallet.phase == ExperimentalWalletPhase.ready ||
                widget.wallet.phase == ExperimentalWalletPhase.working));
    final results = visible ? selected : <ExperimentalStoredDocument>[];
    final types = <String, String>{
      for (final doc in available.where(
        (doc) =>
            !autoLinkedId(doc) &&
            (editing || documents.contains(_hex(doc.documentId))) &&
            (personFilter == null || doc.personIds.contains(personFilter)),
      ))
        _typeKey(doc): docSafeDocumentTypeLabel(
          context,
          doc.kind,
          doc.customTypeName,
        ),
    };
    final orderedTypes = types.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    return PopScope(
      canPop: !editing || !visible,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await leave();
      },
      child: Scaffold(
        bottomNavigationBar: visible && editing
            ? Visibility(
                key: const ValueKey('trip-form-save-visibility'),
                visible: ModalRoute.of(context)?.isCurrent ?? true,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: SafeArea(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      0,
                      12,
                      0,
                      12 + MediaQuery.viewInsetsOf(context).bottom,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        DocSafeIconAction(
                          icon: Icons.save_outlined,
                          label: 'Save',
                          tooltip: isFolder ? 'Save folder' : 'Save trip',
                          onPressed: pending || name.text.trim().isEmpty
                              ? null
                              : save,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : null,
        appBar: AppBar(
          title: DocSafeText(
            visible
                ? (widget.trip == null
                      ? (isFolder ? 'New folder' : 'New trip')
                      : (isFolder ? 'Folder' : 'Trip'))
                : 'Collection',
          ),
        ),
        body: !visible
            ? const Center(
                child: DocSafeText(
                  'Wallet changed or locked. Reopen this trip.',
                ),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.all(24),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            if (editing)
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey('tripName'),
                                      controller: name,
                                      maxLength: 120,
                                      enabled: !pending,
                                      decoration: InputDecoration(
                                        labelText: interfaceMessage(
                                          context,
                                          isFolder
                                              ? 'Folder name'
                                              : 'Trip name',
                                        ),
                                      ),
                                      onChanged: (_) =>
                                          setState(() => dirty = true),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                              )
                            else
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Tooltip(
                                      message: name.text,
                                      child: Text(
                                        name.text,
                                        key: const ValueKey('tripHeading'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 24,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  DocSafeIconAction(
                                    compact: true,
                                    icon: Icons.edit_outlined,
                                    label: 'Edit',
                                    tooltip: isFolder
                                        ? 'Edit folder'
                                        : 'Edit trip',
                                    onPressed: pending
                                        ? null
                                        : () => setState(() => editing = true),
                                  ),
                                  const SizedBox(width: 8),
                                  DocSafeIconAction(
                                    compact: true,
                                    icon: Icons.delete_outline_rounded,
                                    label: 'Delete',
                                    tooltip: isFolder
                                        ? 'Delete folder'
                                        : 'Delete trip',
                                    onPressed: pending ? null : remove,
                                  ),
                                ],
                              ),
                            const SizedBox(height: 24),
                            if (!isFolder)
                              ExcludeFocus(
                                excluding: pending,
                                child: AbsorbPointer(
                                  absorbing: pending,
                                  child: DocSafeTripPlanning(
                                    schedule: schedule,
                                    tasks: tasks,
                                    revision: widget.revision,
                                    enabled: visible,
                                    isCurrent: () =>
                                        mounted &&
                                        (current ||
                                            (_publishing &&
                                                widget.wallet.isCurrentAction(
                                                  scope,
                                                ))),
                                    onSchedule: changeSchedule,
                                    onTasks: changeTasks,
                                  ),
                                ),
                              ),
                            const SizedBox(height: 12),
                            if (isFolder) ...[
                              Row(
                                children: [
                                  const Expanded(child: DocSafeText('Members')),
                                  DocSafeIconAction(
                                    compact: true,
                                    icon: Icons.group_outlined,
                                    label: 'Members',
                                    tooltip: 'Manage folder members',
                                    onPressed: pending ? null : chooseMembers,
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 12,
                                runSpacing: 12,
                                children: [
                                  for (final id in travelers)
                                    DocSafePerson(
                                      wallet: widget.wallet,
                                      personId: id,
                                      name: people[id] ?? 'Member',
                                    ),
                                ],
                              ),
                            ] else
                              Card(
                                margin: EdgeInsets.zero,
                                child: ExpansionTile(
                                  key: const ValueKey('tripTravelers'),
                                  backgroundColor: Colors.transparent,
                                  collapsedBackgroundColor: Colors.transparent,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  collapsedShape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  tilePadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 4,
                                  ),
                                  childrenPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  title: Row(
                                    children: [
                                      const Flexible(
                                        child: DocSafeText(
                                          'Traveller IDs',
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: interfaceMessage(
                                          context,
                                          'About traveller IDs',
                                        ),
                                        icon: const Icon(
                                          Icons.info_outline_rounded,
                                          size: 20,
                                        ),
                                        onPressed: () => showDialog<void>(
                                          context: context,
                                          builder: (_) => const AlertDialog(
                                            title: DocSafeText('Traveller IDs'),
                                            content: DocSafeText(
                                              'Only Aadhar, PAN, driving licence and passport documents linked to each traveller appear here. Other documents stay in the trip’s document list.',
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  children: [
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: DocSafeIconAction(
                                        compact: true,
                                        icon: Icons.group_outlined,
                                        label: 'Members',
                                        tooltip: 'Manage trip members',
                                        onPressed: pending
                                            ? null
                                            : chooseMembers,
                                      ),
                                    ),
                                    for (final person in travelers)
                                      ExpansionTile(
                                        key: ValueKey('trip-person-$person'),
                                        shape: const Border(),
                                        collapsedShape: const Border(),
                                        title: Align(
                                          alignment: Alignment.centerLeft,
                                          child: DocSafePerson(
                                            wallet: widget.wallet,
                                            personId: person,
                                            size: 36,
                                            nameColor: Theme.of(context)
                                                .colorScheme
                                                .primary,
                                            name:
                                                people[person] ??
                                                'Family member',
                                          ),
                                        ),
                                        children: [
                                          for (final doc in available.where(
                                            (d) =>
                                                d.personIds.contains(person) &&
                                                {
                                                  ExperimentalDocumentKind
                                                      .passport,
                                                  ExperimentalDocumentKind
                                                      .taxPan,
                                                  ExperimentalDocumentKind
                                                      .drivingLicence,
                                                  ExperimentalDocumentKind
                                                      .aadhaar,
                                                }.contains(d.kind),
                                          ))
                                            ListTile(
                                              leading: Icon(
                                                docSafeDocumentIcon(doc.kind),
                                              ),
                                              title: Text(doc.name),
                                              subtitle: Text(
                                                docSafeDocumentTypeLabel(
                                                  context,
                                                  doc.kind,
                                                  doc.customTypeName,
                                                ),
                                              ),
                                              onTap: () => widget.openDocument(
                                                doc,
                                                head,
                                              ),
                                            ),
                                        ],
                                      ),
                                  ],
                                ),
                              ),
                            const SizedBox(height: 28),
                            DocSafeDocumentSearch(
                              searchKey: const ValueKey('tripDocumentSearch'),
                              compactFilters: true,
                              trailing: DocSafeIconAction(
                                compact: true,
                                icon: Icons.add_rounded,
                                label: 'Document',
                                tooltip: isFolder
                                    ? 'Add documents to folder'
                                    : 'Add documents to trip',
                                onPressed: pending ? null : addDocuments,
                              ),
                              controller: search,
                              enabled: visible,
                              onChanged: (_) => setState(() {}),
                              people: people,
                              personId: personFilter,
                              onPersonChanged: (value) => setState(() {
                                personFilter = value;
                                if (typeFilter != null &&
                                    !available.any(
                                      (doc) =>
                                          (editing ||
                                              documents.contains(
                                                _hex(doc.documentId),
                                              )) &&
                                          (value == null ||
                                              doc.personIds.contains(value)) &&
                                          _typeKey(doc) == typeFilter,
                                    )) {
                                  typeFilter = null;
                                }
                              }),
                              types: Map.fromEntries(orderedTypes),
                              type: typeFilter,
                              onTypeChanged: types.isEmpty
                                  ? null
                                  : (value) =>
                                        setState(() => typeFilter = value),
                              newestFirst: newest,
                              onSortChanged: (value) =>
                                  setState(() => newest = value),
                            ),
                            const SizedBox(height: 12),
                            if (editing) ...[
                              if (results.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: DocSafeText(
                                    search.text.isNotEmpty ||
                                            typeFilter != null ||
                                            personFilter != null
                                        ? 'No matching documents. Try another search or reset filters.'
                                        : 'No documents yet',
                                    style: const TextStyle(color: muted),
                                  ),
                                ),
                              for (final doc in results)
                                CheckboxListTile(
                                  value: documents.contains(
                                    _hex(doc.documentId),
                                  ),
                                  title: Text(doc.name),
                                  subtitle: Text(
                                    docSafeDocumentTypeLabel(
                                      context,
                                      doc.kind,
                                      doc.customTypeName,
                                    ),
                                  ),
                                  onChanged: pending
                                      ? null
                                      : (value) => setState(() {
                                          final id = _hex(doc.documentId);
                                          if (value == true) {
                                            documents.add(id);
                                          } else {
                                            documents.remove(id);
                                          }
                                          dirty = true;
                                        }),
                                ),
                            ] else if (results.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(24),
                                child: DocSafeText(
                                  search.text.isNotEmpty ||
                                          typeFilter != null ||
                                          personFilter != null
                                      ? 'No matching documents. Try another search or reset filters.'
                                      : 'No linked documents',
                                  style: TextStyle(color: muted),
                                ),
                              )
                            else
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: results.length,
                                gridDelegate:
                                    SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: max(
                                        1,
                                        ((min(
                                                      MediaQuery.sizeOf(context)
                                                          .width,
                                                      640,
                                                    ) -
                                                    48) /
                                                (150 *
                                                    MediaQuery.textScalerOf(
                                                      context,
                                                    ).scale(1).clamp(1, 2)))
                                            .floor(),
                                      ),
                                      childAspectRatio: 1,
                                      crossAxisSpacing: 12,
                                      mainAxisSpacing: 12,
                                    ),
                                itemBuilder: (context, index) {
                                  final doc = results[index];
                                  return Card(
                                    color: panel,
                                    child: InkWell(
                                      onTap: () =>
                                          widget.openDocument(doc, head),
                                      child: Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: [
                                            Icon(
                                              docSafeDocumentIcon(doc.kind),
                                              color: accent,
                                            ),
                                            const SizedBox(height: 12),
                                            Text(
                                              doc.name,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              textAlign: TextAlign.center,
                                            ),
                                            Text(
                                              docSafeDocumentTypeLabel(
                                                context,
                                                doc.kind,
                                                doc.customTypeName,
                                              ),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                color: muted,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            if (error != null)
                              Text(
                                error!,
                                style: const TextStyle(color: muted),
                              ),
                          ]),
                        ),
                      ),
                      if (widget.trip != null)
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                            child: Align(
                              alignment: Alignment.bottomRight,
                              child: DocSafeRecordDates(
                                created: created,
                                updated: widget.trip!.updatedAtUtc,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
