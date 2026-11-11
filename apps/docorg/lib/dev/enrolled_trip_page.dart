// Encrypted trip links over the candidate wallet; no document copies/cloud.
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import '../main.dart' show DocSafeIconAction, accent, muted, panel;

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

class _TripDate extends StatelessWidget {
  const _TripDate({required this.label, required this.date});
  final String label;
  final DateTime date;
  @override
  Widget build(BuildContext context) {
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
          const Icon(Icons.calendar_today_outlined, size: 13, color: muted),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              '$label $short',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

String tripDocumentKindLabel(ExperimentalDocumentKind kind) => switch (kind) {
  ExperimentalDocumentKind.passport => 'Passport',
  ExperimentalDocumentKind.drivingLicence => 'Driving licence',
  ExperimentalDocumentKind.taxPan => 'PAN',
  ExperimentalDocumentKind.aadhaar => 'Aadhar',
  ExperimentalDocumentKind.voterId => 'Voter ID',
  ExperimentalDocumentKind.workOrEducationId => 'Work / education ID',
  ExperimentalDocumentKind.insurance => 'Insurance',
  ExperimentalDocumentKind.property => 'Property',
  ExperimentalDocumentKind.vehicleRegistration => 'Vehicle RC',
  ExperimentalDocumentKind.visa => 'VISA',
  ExperimentalDocumentKind.travelDocument => 'Travel tickets',
  ExperimentalDocumentKind.flights => 'Flights',
  ExperimentalDocumentKind.stays => 'Stays',
  ExperimentalDocumentKind.cabsRentals => 'Cabs/Rentals',
  ExperimentalDocumentKind.custom => 'Custom document',
  ExperimentalDocumentKind.creditCardPlaceholder => 'Credit card',
  ExperimentalDocumentKind.debitCardPlaceholder => 'Debit card',
};

class ExperimentalEnrolledTripPage extends StatefulWidget {
  const ExperimentalEnrolledTripPage({
    super.key,
    required this.wallet,
    required this.revision,
    required this.openDocument,
    this.trip,
  });
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final Future<void> Function(ExperimentalStoredDocument) openDocument;
  final ExperimentalPrivateTrip? trip;
  @override
  State<ExperimentalEnrolledTripPage> createState() => _TripState();
}

class _TripState extends State<ExperimentalEnrolledTripPage> {
  late final ExperimentalWalletAction scope;
  late final Uint8List head;
  late final String tripId;
  late final DateTime created;
  final name = TextEditingController(), search = TextEditingController();
  final travelers = <String>{}, documents = <String>{};
  Map<String, String> people = {};
  List<ExperimentalStoredDocument> available = [];
  bool editing = false, dirty = false, pending = false, revoked = false;
  String? error;
  ExperimentalDocumentKind? kind;
  bool newest = true;
  bool get current =>
      !revoked &&
      widget.wallet.isCurrentAction(scope) &&
      listEquals(widget.wallet.reviewedListing?.head, head);
  @override
  void initState() {
    super.initState();
    scope = widget.wallet.beginAction();
    head = widget.wallet.reviewedListing!.head;
    available = [...widget.wallet.reviewedListing!.documents];
    people = {...?widget.wallet.reviewedListing!.household?.people};
    people.putIfAbsent('self', () => 'Myself');
    final old = widget.trip;
    created = old?.createdAtUtc ?? DateTime.now().toUtc();
    final random = Random.secure();
    tripId =
        old?.id ??
        List.generate(
          16,
          (_) => random.nextInt(256),
        ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    name.text = old?.name ?? '';
    travelers.addAll(old?.travelerIds ?? {'self'});
    documents.addAll(old?.documentIds ?? {});
    editing = old == null;
    widget.revision.addListener(changed);
  }

  void changed() {
    if (!current) {
      revoked = true;
      name.clear();
      search.clear();
      travelers.clear();
      documents.clear();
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
                title: const Text('Discard unsaved changes?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Keep editing'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Discard'),
                  ),
                ],
              )
            : const AlertDialog(content: Text('Wallet locked')),
      ),
    );
    if (!mounted || discard != true || !current) return;
    setState(() => dirty = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.pop(context);
    });
  }

  Future<void> save() async {
    if (!current || pending) return;
    try {
      final now = DateTime.now().toUtc();
      final previous = widget.trip?.updatedAtUtc ?? created;
      final value = ExperimentalPrivateTrip(
        id: tripId,
        name: name.text,
        createdAtUtc: created,
        updatedAtUtc: now.isBefore(previous) ? previous : now,
        travelerIds: travelers,
        documentIds: documents,
      );
      setState(() => pending = true);
      await widget.wallet.putTrip(
        trip: value,
        reviewedHead: head,
        action: scope,
      );
      if (mounted) {
        setState(() => dirty = false);
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Could not save this trip. Check the name, or return and reopen it.',
        );
      }
    } finally {
      if (mounted) setState(() => pending = false);
    }
  }

  Future<void> remove() async {
    if (!current || pending) return;
    final approved = await showDialog<bool>(
      context: context,
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: widget.revision,
        builder: (context, _, child) => current
            ? AlertDialog(
                title: const Text('Delete trip?'),
                content: const Text('Your documents will stay in your wallet.'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Delete'),
                  ),
                ],
              )
            : const AlertDialog(content: Text('Wallet locked')),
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
              (editing || documents.contains(_hex(doc.documentId))) &&
              (kind == null || doc.kind == kind) &&
              (doc.name.toLowerCase().contains(query) ||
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
    final visible = current;
    return PopScope(
      canPop: !editing || !visible,
      onPopInvokedWithResult: (didPop, _) async {
        if (!didPop) await leave();
      },
      child: Scaffold(
        bottomNavigationBar: visible && editing
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DocSafeIconAction(
                        icon: Icons.check_rounded,
                        label: 'Save',
                        tooltip: 'Save trip',
                        onPressed: pending || name.text.trim().isEmpty
                            ? null
                            : save,
                      ),
                    ],
                  ),
                ),
              )
            : null,
        appBar: AppBar(
          title: Text(
            visible ? (widget.trip == null ? 'New trip' : 'Trip') : 'Trip',
          ),
        ),
        body: !visible
            ? const Center(
                child: Text('Wallet changed or locked. Reopen this trip.'),
              )
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      if (editing)
                        TextField(
                          key: const ValueKey('tripName'),
                          controller: name,
                          maxLength: 120,
                          enabled: !pending,
                          decoration: const InputDecoration(
                            labelText: 'Trip name',
                          ),
                          onChanged: (_) => setState(() => dirty = true),
                        )
                      else
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Flexible(
                              child: Tooltip(
                                message: name.text,
                                child: Text(
                                  name.text,
                                  key: const ValueKey('tripHeading'),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            DocSafeIconAction(
                              icon: Icons.edit_outlined,
                              label: 'Edit',
                              tooltip: 'Edit trip',
                              onPressed: pending
                                  ? null
                                  : () => setState(() => editing = true),
                            ),
                            const SizedBox(width: 8),
                            DocSafeIconAction(
                              icon: Icons.delete_outline_rounded,
                              label: 'Delete',
                              tooltip: 'Delete trip',
                              onPressed: pending ? null : remove,
                            ),
                          ],
                        ),
                      if (widget.trip != null) ...[
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 18,
                          runSpacing: 8,
                          children: [
                            _TripDate(label: 'Created', date: created),
                            _TripDate(
                              label: 'Updated',
                              date: widget.trip!.updatedAtUtc,
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 24),
                      const Text(
                        'Travelers',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 12),
                      if (editing)
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final person in people.entries)
                              FilterChip(
                                label: Text(person.value),
                                selected: travelers.contains(person.key),
                                onSelected: pending
                                    ? null
                                    : (value) => setState(() {
                                        if (value) {
                                          travelers.add(person.key);
                                        } else {
                                          travelers.remove(person.key);
                                        }
                                        dirty = true;
                                      }),
                              ),
                          ],
                        )
                      else if (travelers.isEmpty)
                        const Text(
                          'No travelers selected',
                          style: TextStyle(color: muted),
                        )
                      else ...[
                        for (final person in travelers)
                          ExpansionTile(
                            title: Text(people[person] ?? 'Family member'),
                            subtitle: const Text(
                              'Linked IDs',
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                            children: [
                              for (final doc in available.where(
                                (d) =>
                                    d.personIds.contains(person) &&
                                    {
                                      ExperimentalDocumentKind.passport,
                                      ExperimentalDocumentKind.taxPan,
                                      ExperimentalDocumentKind.aadhaar,
                                    }.contains(d.kind),
                              ))
                                ListTile(
                                  title: Text(doc.name),
                                  subtitle: Text(
                                    tripDocumentKindLabel(doc.kind),
                                  ),
                                  onTap: () => widget.openDocument(doc),
                                ),
                            ],
                          ),
                      ],
                      const SizedBox(height: 28),
                      TextField(
                        controller: search,
                        maxLength: 256,
                        decoration: const InputDecoration(
                          hintText: 'Search documents',
                          counterText: '',
                          prefixIcon: Icon(Icons.search),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child:
                                DropdownButtonFormField<
                                  ExperimentalDocumentKind
                                >(
                                  initialValue: kind,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Document type',
                                  ),
                                  items: [
                                    const DropdownMenuItem(
                                      value: null,
                                      child: Text('All types'),
                                    ),
                                    for (final choice
                                        in ExperimentalDocumentKind.values
                                            .where(
                                              (v) => !v.isDeferredPaymentCard,
                                            ))
                                      DropdownMenuItem(
                                        value: choice,
                                        child: Text(
                                          tripDocumentKindLabel(choice),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (value) =>
                                      setState(() => kind = value),
                                ),
                          ),
                          PopupMenuButton<bool>(
                            tooltip: 'Sort trip documents',
                            initialValue: newest,
                            onSelected: (value) =>
                                setState(() => newest = value),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: true,
                                child: Text('Newest first'),
                              ),
                              PopupMenuItem(
                                value: false,
                                child: Text('Oldest first'),
                              ),
                            ],
                            icon: const Icon(Icons.sort),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      if (editing) ...[
                        for (final doc in selected)
                          CheckboxListTile(
                            value: documents.contains(_hex(doc.documentId)),
                            title: Text(doc.name),
                            subtitle: Text(tripDocumentKindLabel(doc.kind)),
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
                      ] else if (selected.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'No linked documents',
                            style: TextStyle(color: muted),
                          ),
                        )
                      else
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: selected.length,
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                                maxCrossAxisExtent: 240,
                                childAspectRatio: 1,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemBuilder: (context, index) {
                            final doc = selected[index];
                            return Card(
                              color: panel,
                              child: InkWell(
                                onTap: () => widget.openDocument(doc),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.description_outlined,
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
                                        tripDocumentKindLabel(doc.kind),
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
                        Text(error!, style: const TextStyle(color: muted)),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
