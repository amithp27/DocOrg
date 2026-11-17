import 'l10n/interface_text.dart';
import 'l10n/generated/app_localizations.dart';
import 'l10n/offline_fonts.dart';
import 'l10n/locale_admission.dart';
import 'dev/device_preferences.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_family_documents.dart';
import 'package:vault_core/experimental_language_options.dart';
import 'package:vault_core/experimental_trip_travelers.dart';

import 'brand/brand_colors.dart';
export 'brand/brand_colors.dart';

void main() => runApp(const DocSafeApp());

class DocSafeApp extends StatefulWidget {
  const DocSafeApp({
    super.key,
    this.home = const WalletPage(),
    this.reviewNotice,
  });
  final Widget home;
  final String? reviewNotice;
  @override
  State<DocSafeApp> createState() => _DocSafeAppState();
}

class _DocSafeAppState extends State<DocSafeApp> {
  final DocSafeLocaleController _locale = DocSafeLocaleController();
  @override
  void initState() {
    super.initState();
    registerDocSafeFontLicenses();
    _restoreLanguageHint();
  }

  Future<void> _restoreLanguageHint() async {
    final revision = _locale.revision;
    final code = await DocSafeDevicePreferences.readLanguageHint();
    if (!mounted ||
        revision != _locale.revision ||
        code == null ||
        !docSafeReadyLocales.contains(Locale(code))) {
      return;
    }
    _locale.select(code);
  }

  @override
  void dispose() {
    _locale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DocSafeLocaleScope(
    controller: _locale,
    child: ValueListenableBuilder<Locale>(
      valueListenable: _locale,
      builder: (context, locale, _) => MaterialApp(
        locale: locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: docSafeReadyLocales,
        title: 'DocSafe',
        debugShowCheckedModeBanner: false,
        builder: widget.reviewNotice == null
            ? null
            : (context, child) => Column(
                children: [
                  Material(
                    color: const Color(0xFF302A1E),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: Text(
                          widget.reviewNotice!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFFFDE98),
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(child: child ?? const SizedBox.shrink()),
                ],
              ),
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: ink,
          colorScheme: const ColorScheme.dark(
            primary: accent,
            onPrimary: ink,
            primaryContainer: brandPrimaryContainer,
            onPrimaryContainer: accentHighlight,
            secondary: Color(0xFFC9BBA5),
            onSecondary: ink,
            secondaryContainer: Color(0xFF403A31),
            onSecondaryContainer: Color(0xFFF0E4D2),
            tertiary: Color(0xFFB3BDCC),
            surface: panel,
            onSurface: Color(0xFFF3F0EA),
            onSurfaceVariant: muted,
            surfaceContainerLowest: ink,
            surfaceContainerLow: Color(0xFF1D212C),
            surfaceContainer: panel,
            surfaceContainerHigh: Color(0xFF2D3341),
            surfaceContainerHighest: Color(0xFF353B49),
            outline: Color(0xFF626570),
            outlineVariant: Color(0xFF414653),
          ),
          disabledColor: disabledForeground,
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              disabledBackgroundColor: disabledSurface,
              disabledForegroundColor: disabledForeground,
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(
              disabledForegroundColor: disabledForeground,
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              disabledForegroundColor: disabledForeground,
            ),
          ),
          iconButtonTheme: IconButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? disabledForeground
                    : null,
              ),
            ),
          ),
          iconTheme: const IconThemeData(color: accent),
          appBarTheme: const AppBarTheme(
            centerTitle: true,
            backgroundColor: ink,
            foregroundColor: Color(0xFFF3F0EA),
            iconTheme: IconThemeData(color: accent),
          ),
          useMaterial3: true,
          bottomSheetTheme: const BottomSheetThemeData(
            backgroundColor: panel,
            showDragHandle: true,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
          ),
          // One app-owned type hierarchy; retain platform calendar/headline roles.
          textTheme: const TextTheme(
            headlineSmall: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            bodyLarge: TextStyle(fontSize: 14, height: 1.4),
            bodyMedium: TextStyle(fontSize: 14, height: 1.4),
            bodySmall: TextStyle(fontSize: 12, height: 1.4),
            labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
          ),
          fontFamily: 'sans-serif',
          fontFamilyFallback: docSafeFontFallbacks,
        ),
        home: widget.home,
      ),
    ),
  );
}

/// Shared document/shield mark; lock remains white in every wallet surface.
class DocSafeMark extends StatelessWidget {
  const DocSafeMark({super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 42,
    height: 42,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [accentHighlight, accent, accentDeep],
        stops: [0, .56, 1],
      ),
      borderRadius: BorderRadius.circular(14),
    ),
    child: const Stack(
      alignment: Alignment.center,
      children: [
        Icon(Icons.description_outlined, color: ink, size: 26),
        Positioned(
          right: 1,
          bottom: 1,
          child: Icon(Icons.shield_rounded, color: ink, size: 22),
        ),
        Positioned(
          right: 6,
          bottom: 6,
          child: Icon(Icons.lock_rounded, color: Colors.white, size: 11),
        ),
      ],
    ),
  );
}

class SampleDocument {
  const SampleDocument(
    this.title,
    this.subtitle,
    this.icon,
    this.color, {
    this.isTrip = false,
    this.sampleOwnerId = 'self',
    this.kind,
    this.emptyTrip = false,
    this.previewCreatedAtUtc,
  });
  final String title, subtitle;
  final IconData icon;
  final Color color;
  final bool isTrip;
  final String sampleOwnerId;
  final ExperimentalDocumentKind? kind;
  final bool emptyTrip;
  final DateTime? previewCreatedAtUtc;
  bool get singlePerson => kind?.isPersonalIdentity ?? false;
  bool get comingLater => kind?.isDeferredPaymentCard ?? false;
}

const samples = [
  SampleDocument(
    'Passport',
    'Identity · Sample document',
    Icons.public_rounded,
    accent,
    kind: ExperimentalDocumentKind.passport,
  ),
  SampleDocument(
    'Driving licence',
    'Identity · Sample document',
    Icons.badge_outlined,
    Color(0xFFC9BBA5),
    sampleOwnerId: 'family',
    kind: ExperimentalDocumentKind.drivingLicence,
  ),
  SampleDocument(
    'Travel itinerary',
    'Trip · 5 sample documents',
    Icons.folder_outlined,
    Color(0xFFB3BDCC),
    isTrip: true,
  ),
];

const customDocument = SampleDocument(
  'Custom document',
  '',
  Icons.note_add_outlined,
  accent,
  kind: ExperimentalDocumentKind.custom,
);

const additionalDocumentTemplates = [
  SampleDocument(
    'PAN',
    '',
    Icons.badge_outlined,
    accent,
    kind: ExperimentalDocumentKind.taxPan,
  ),
  SampleDocument(
    'Aadhar',
    '',
    Icons.badge_outlined,
    accent,
    kind: ExperimentalDocumentKind.aadhaar,
  ),
  SampleDocument(
    'Voter ID',
    '',
    Icons.how_to_vote_outlined,
    accent,
    kind: ExperimentalDocumentKind.voterId,
  ),
  SampleDocument(
    'Credit card',
    '',
    Icons.credit_card_rounded,
    accent,
    kind: ExperimentalDocumentKind.creditCardPlaceholder,
  ),
  SampleDocument(
    'Debit card',
    '',
    Icons.credit_card_rounded,
    accent,
    kind: ExperimentalDocumentKind.debitCardPlaceholder,
  ),
  SampleDocument(
    'Work or education ID',
    '',
    Icons.school_outlined,
    accent,
    kind: ExperimentalDocumentKind.workOrEducationId,
  ),
  SampleDocument(
    'Insurance',
    '',
    Icons.health_and_safety_outlined,
    accent,
    kind: ExperimentalDocumentKind.insurance,
  ),
  SampleDocument(
    'Property',
    '',
    Icons.home_outlined,
    accent,
    kind: ExperimentalDocumentKind.property,
  ),
  SampleDocument(
    'Vehicle RC',
    '',
    Icons.directions_car_outlined,
    accent,
    kind: ExperimentalDocumentKind.vehicleRegistration,
  ),
  SampleDocument(
    'Visa',
    '',
    Icons.public_rounded,
    accent,
    kind: ExperimentalDocumentKind.visa,
  ),
  SampleDocument(
    'Travel tickets',
    '',
    Icons.flight_takeoff_rounded,
    accent,
    kind: ExperimentalDocumentKind.travelDocument,
  ),
  SampleDocument(
    'Stays',
    '',
    Icons.hotel_outlined,
    accent,
    kind: ExperimentalDocumentKind.travelDocument,
  ),
  SampleDocument(
    'Cabs/Rentals',
    '',
    Icons.directions_car_outlined,
    accent,
    kind: ExperimentalDocumentKind.travelDocument,
  ),
];

class WalletPage extends StatefulWidget {
  const WalletPage({super.key});
  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  String search = '';
  final searchController = TextEditingController();
  String ownerFilter = 'all';
  bool oldestFirst = false;
  final List<SampleDocument> previewTrips = [];

  Future<void> createTrip() async {
    final name = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(builder: (_) => const NewTripPage()),
    );
    if (!mounted || name == null) return;
    searchController.clear();
    setState(() {
      search = '';
      ownerFilter = 'all';
      previewTrips.insert(
        0,
        SampleDocument(
          name,
          'Trip · Preview only',
          Icons.folder_outlined,
          accent,
          isTrip: true,
          emptyTrip: true,
          previewCreatedAtUtc: DateTime.now().toUtc(),
        ),
      );
    });
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final normalizedSearch = search.trim().toLowerCase();
    final matching = [...previewTrips, ...samples].where((d) {
      final person = d.sampleOwnerId == 'family' ? 'jordan' : 'myself';
      final matches =
          d.title.toLowerCase().contains(normalizedSearch) ||
          (!d.isTrip && person.contains(normalizedSearch));
      return matches &&
          (ownerFilter == 'all' ||
              (!d.isTrip && d.sampleOwnerId == ownerFilter));
    }).toList();
    final shown = oldestFirst ? matching.reversed.toList() : matching;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              children: [
                Row(
                  children: [
                    const DocSafeMark(),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text(
                        'DocSafe',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.5,
                        ),
                      ),
                    ),
                    DocSafeIconAction(
                      label: 'Document',
                      tooltip: 'Add document',
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const AddPage(),
                        ),
                      ),
                      icon: Icons.add_rounded,
                    ),
                    DocSafeIconAction(
                      label: 'Trip',
                      tooltip: 'Create trip',
                      onPressed: createTrip,
                      icon: Icons.luggage_rounded,
                    ),
                    DocSafeIconAction(
                      label: 'User',
                      tooltip: 'Account',
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => const ProfilePreviewPage(),
                        ),
                      ),
                      icon: Icons.account_circle_outlined,
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                TextField(
                  controller: searchController,
                  onChanged: (value) => setState(() => search = value),
                  decoration: InputDecoration(
                    hintText: 'Search documents or people',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupMenuButton<String>(
                          tooltip: 'Filter by person',
                          icon: Icon(
                            Icons.people_outline_rounded,
                            color: ownerFilter == 'all' ? muted : accent,
                          ),
                          initialValue: ownerFilter,
                          onSelected: (value) =>
                              setState(() => ownerFilter = value),
                          itemBuilder: (_) => const [
                            PopupMenuItem(
                              value: 'all',
                              child: DocSafeText('Everyone'),
                            ),
                            PopupMenuItem(
                              value: 'self',
                              child: DocSafeText('Myself'),
                            ),
                            PopupMenuItem(
                              value: 'family',
                              child: Text('Jordan (sample)'),
                            ),
                          ],
                        ),
                        _SortMenu(
                          oldestFirst: oldestFirst,
                          onSelected: (value) =>
                              setState(() => oldestFirst = value),
                        ),
                      ],
                    ),
                    filled: true,
                    fillColor: panel,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (ownerFilter != 'all') ...[
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InputChip(
                      label: Text(
                        ownerFilter == 'self' ? 'Myself' : 'Jordan (sample)',
                      ),
                      onDeleted: () => setState(() => ownerFilter = 'all'),
                      deleteButtonTooltipMessage: 'Clear person filter',
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (shown.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: DocSafeText(
                      'No sample documents found.',
                      style: TextStyle(color: muted),
                    ),
                  ),
                for (final doc in shown) ...[
                  Material(
                    color: panel,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => doc.isTrip
                              ? TripPreviewPage(trip: doc)
                              : DetailPage(doc: doc),
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Container(
                              width: 50,
                              height: 50,
                              decoration: BoxDecoration(
                                color: doc.color.withValues(alpha: .15),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(doc.icon, color: doc.color),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    doc.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    doc.subtitle,
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right_rounded,
                              color: muted,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
                const SizedBox(height: 18),
                const DocSafeText(
                  'Preview only · Sample information · Nothing is saved',
                  style: TextStyle(color: muted, fontSize: 12, height: 1.4),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class DocSafeIconAction extends StatelessWidget {
  const DocSafeIconAction({
    super.key,
    required this.label,
    required this.tooltip,
    required this.icon,
    this.onPressed,
    this.compact = false,
  });
  final bool compact;
  final String label, tooltip;
  final IconData icon;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: interfaceMessage(context, tooltip),
    child: Semantics(
      container: true,
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(14),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: compact ? 48 : 64,
              minHeight: 48,
            ),
            child: SizedBox(
              width: compact ? 48 : 64,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    color: onPressed == null
                        ? Theme.of(context).disabledColor
                        : null,
                    size: compact ? 20 : 24,
                  ),
                  const SizedBox(height: 4),
                  DocSafeText(
                    label,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: onPressed == null
                          ? Theme.of(context).disabledColor
                          : muted,
                      fontSize: compact ? 8.5 : 9.5,
                      height: 1.15,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class DetailPage extends StatelessWidget {
  const DetailPage({super.key, required this.doc});
  final SampleDocument doc;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: ink,
      title: const DocSafeText('Document'),
      leading: BackButton(
        onPressed: () => Navigator.popUntil(context, (route) => route.isFirst),
      ),
      centerTitle: true,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Container(
                height: 210,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF664A21), panel],
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(doc.icon, color: Colors.white, size: 32),
                      const Spacer(),
                      const DocSafeText(
                        'SAMPLE DOCUMENT',
                        style: TextStyle(
                          fontSize: 11,
                          letterSpacing: 1.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        doc.title,
                        style: const TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                doc.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const DocSafeText(
                'A fictional example to explore the layout.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 28),
              const Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                runSpacing: 8,
                children: [
                  _DocumentAction(
                    icon: Icons.visibility_outlined,
                    label: 'View',
                  ),
                  _DocumentAction(
                    icon: Icons.ios_share_rounded,
                    label: 'Share',
                  ),
                  _DocumentAction(
                    icon: Icons.download_rounded,
                    label: 'Download',
                  ),
                  _DocumentAction(
                    icon: Icons.delete_outline_rounded,
                    label: 'Delete',
                  ),
                  _DocumentAction(
                    icon: Icons.upload_file_rounded,
                    label: 'Re-upload',
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const DocSafeText(
                'Available after a document is uploaded.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
              if (doc.kind?.isPersonalIdentity ?? false) ...[
                const SizedBox(height: 24),
                const DocSafeText(
                  'DETAILS',
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    letterSpacing: 1.5,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Column(
                    children: [
                      _DetailRow('Name', 'Alex Morgan'),
                      Divider(height: 32),
                      _DetailRow(
                        'Document number',
                        '•••• •••• 1234',
                        copyable: false,
                      ),
                      Divider(height: 32),
                      _DetailRow('Status', 'Sample only'),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 24),
              const DocSafeText(
                'This is a design preview. Document storage and security are still being built.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    ),
  );
}

class _DocumentAction extends StatelessWidget {
  const _DocumentAction({required this.icon, required this.label});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => DocSafeIconAction(
    compact: true,
    icon: icon,
    label: label,
    tooltip: '$label available after upload',
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value, {this.copyable = true});
  final String label, value;
  final bool copyable;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(color: muted)),
            const SizedBox(height: 6),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
        ),
      ),
      DocSafeIconAction(
        label: 'Copy',
        tooltip: copyable
            ? 'Copy $label'
            : 'Full number unavailable in preview',
        onPressed: copyable
            ? () async {
                await Clipboard.setData(ClipboardData(text: value));
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                      .showSnackBar(SnackBar(content: Text('$label copied')));
                }
              }
            : null,
        icon: Icons.copy_rounded,
      ),
    ],
  );
}

class _SortMenu extends StatelessWidget {
  const _SortMenu({required this.oldestFirst, required this.onSelected});
  final bool oldestFirst;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<bool>(
    tooltip: 'Sort documents',
    initialValue: oldestFirst,
    onSelected: onSelected,
    itemBuilder: (_) => const [
      PopupMenuItem(value: false, child: DocSafeText('Newest first')),
      PopupMenuItem(value: true, child: DocSafeText('Oldest first')),
    ],
    child: const SizedBox(
      width: 48,
      height: 48,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort_rounded, size: 20),
            DocSafeText('Sort', style: TextStyle(fontSize: 8.5)),
          ],
        ),
      ),
    ),
  );
}

class TripPreviewPage extends StatefulWidget {
  const TripPreviewPage({super.key, required this.trip});
  final SampleDocument trip;

  @override
  State<TripPreviewPage> createState() => _TripPreviewPageState();
}

class _TripPreviewPageState extends State<TripPreviewPage> {
  bool oldestFirst = false;
  late final ExperimentalTripTravelers travelers;
  String? selectedType;

  @override
  void initState() {
    super.initState();
    final family = ExperimentalFamilyDocuments(selfId: 'self');
    family.addFamilyMember(id: 'family', name: 'Jordan (sample)');
    for (final personId in ['self', 'family']) {
      for (final item in [
        (ExperimentalDocumentKind.aadhaar, 'Aadhar'),
        (ExperimentalDocumentKind.taxPan, 'PAN'),
        (ExperimentalDocumentKind.passport, 'Passport'),
      ]) {
        family.addDocument(
          ExperimentalDocumentDraft(
            id: '$personId-${item.$1.name}',
            kind: item.$1,
            name: item.$2,
            personIds: {personId},
          ),
        );
      }
    }
    travelers = ExperimentalTripTravelers(family);
    if (!widget.trip.emptyTrip) travelers.tag('self');
  }

  static const documents = [
    SampleDocument(
      'VISA',
      'Sample document',
      Icons.public_rounded,
      accent,
      kind: ExperimentalDocumentKind.visa,
    ),
    SampleDocument(
      'Flights',
      'Sample document',
      Icons.flight_takeoff_rounded,
      accent,
    ),
    SampleDocument('Stays', 'Sample document', Icons.hotel_outlined, accent),
    SampleDocument(
      'Cabs/Rentals',
      'Sample document',
      Icons.directions_car_outlined,
      accent,
    ),
    SampleDocument(
      'Passport',
      'Sample document',
      Icons.badge_outlined,
      accent,
      kind: ExperimentalDocumentKind.passport,
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.trip.title),
      centerTitle: true,
      actions: [
        _SortMenu(
          oldestFirst: oldestFirst,
          onSelected: (value) => setState(() => oldestFirst = value),
        ),
      ],
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              const Row(
                children: [
                  Expanded(
                    child: DocSafeText(
                      'Sample trip · Nothing is saved',
                      style: TextStyle(color: muted),
                    ),
                  ),
                  DocSafeIconAction(
                    icon: Icons.add_rounded,
                    label: 'Document',
                    tooltip: 'Add to trip coming later',
                  ),
                ],
              ),
              if (widget.trip.previewCreatedAtUtc != null) ...[
                const SizedBox(height: 8),
                Text(
                  'Created (preview): ${MaterialLocalizations.of(context).formatMediumDate(widget.trip.previewCreatedAtUtc!.toLocal())}',
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
              ],
              const SizedBox(height: 20),
              const DocSafeText(
                'Travelers',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final person in [
                    ('self', 'Myself'),
                    ('family', 'Jordan (sample)'),
                  ])
                    FilterChip(
                      label: Text(person.$2),
                      selected: travelers.tagged.contains(person.$1),
                      onSelected: (selected) => setState(() {
                        if (selected) {
                          travelers.tag(person.$1);
                        } else {
                          travelers.untag(person.$1);
                        }
                      }),
                    ),
                ],
              ),
              for (final person in travelers.identityDocuments().entries)
                ExpansionTile(
                  title: Text(
                    '${person.key == 'self' ? 'Myself' : 'Jordan (sample)'} · IDs',
                  ),
                  children: [
                    for (final document in person.value)
                      ListTile(
                        title: Text(document.name),
                        subtitle: const DocSafeText('Sample document'),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => DetailPage(
                              doc: SampleDocument(
                                document.name,
                                'Sample document',
                                Icons.badge_outlined,
                                accent,
                                kind: document.kind,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              const SizedBox(height: 16),
              DocumentTypePicker(
                types: widget.trip.emptyTrip
                    ? const <SampleDocument>[]
                    : documents,
                allowCustom: false,
                onSelected: (doc) => setState(() => selectedType = doc.title),
              ),
              if (selectedType != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: InputChip(
                    label: Text(selectedType!),
                    onDeleted: () => setState(() => selectedType = null),
                    deleteButtonTooltipMessage: 'Clear trip type filter',
                  ),
                ),
              const SizedBox(height: 16),
              if (widget.trip.emptyTrip)
                const DocSafeText(
                  'No documents yet',
                  style: TextStyle(color: muted),
                ),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                children: [
                  for (final document
                      in (widget.trip.emptyTrip
                          ? <SampleDocument>[]
                          : (oldestFirst ? documents.reversed : documents)))
                    if (selectedType == null || selectedType == document.title)
                      Material(
                        color: panel,
                        borderRadius: BorderRadius.circular(18),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => DetailPage(doc: document),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                document.icon,
                                color: document.color,
                                size: 30,
                              ),
                              const SizedBox(height: 8),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: Text(
                                  document.title,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

// Local design-only profile; persisted review uses the encrypted profile page.
class ProfilePreviewPage extends StatelessWidget {
  const ProfilePreviewPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const DocSafeText('Profile'), centerTitle: true),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              const Icon(
                Icons.account_circle_outlined,
                size: 60,
                color: accent,
              ),
              const SizedBox(height: 20),
              const DocSafeText(
                'Preview only · Nothing is saved',
                textAlign: TextAlign.center,
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 28),
              for (final label in ['Full name']) ...[
                TextField(
                  decoration: InputDecoration(
                    labelText: label,
                    filled: true,
                    fillColor: panel,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const SizedBox(height: 20),
              const DocSafeText(
                'Family members',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const DocSafeIconAction(
                icon: Icons.person_add_alt_1_outlined,
                label: 'Add',
                tooltip: 'Add family member coming later',
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 16,
                children: [
                  DocSafeIconAction(
                    icon: Icons.language_rounded,
                    label: 'Language',
                    tooltip: 'Language preferences',
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const LanguagePreviewPage(),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class LanguagePreviewPage extends StatelessWidget {
  const LanguagePreviewPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const DocSafeText('Language'), centerTitle: true),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const DocSafeText(
          'English is available. More languages are coming later.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 16),
        for (final language in ExperimentalLanguage.values)
          ListTile(
            title: Text(language.nativeName),
            enabled: language.availableInPreview,
            trailing: language.availableInPreview
                ? const Icon(Icons.check_rounded, color: accent)
                : const DocSafeText('Later'),
          ),
      ],
    ),
  );
}

class NewTripPage extends StatefulWidget {
  const NewTripPage({super.key});
  @override
  State<NewTripPage> createState() => _NewTripPageState();
}

class _NewTripPageState extends State<NewTripPage> {
  String name = '';
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const DocSafeText('New trip'), centerTitle: true),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              TextField(
                onChanged: (value) => setState(() => name = value),
                maxLength: 256,
                decoration: const InputDecoration(
                  labelText: 'Trip name',
                  hintText: 'e.g. Family holiday',
                  filled: true,
                ),
              ),
              const SizedBox(height: 24),
              const DocSafeText(
                'Preview only · Nothing is saved',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: name.trim().isEmpty
                    ? null
                    : () => Navigator.pop(context, name.trim()),
                child: const DocSafeText('Create trip'),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const DocSafeText('Back to wallet'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class AddPage extends StatelessWidget {
  const AddPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const DocSafeText('Add document'), centerTitle: true),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              DocumentTypePicker(
                types: [
                  ...samples.where((doc) => !doc.isTrip),
                  ...additionalDocumentTemplates,
                  customDocument,
                ],
                onSelected: (doc) => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => AddDraftPage(
                      doc: doc,
                      isCustom: doc.kind == ExperimentalDocumentKind.custom,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const DocSafeText(
                'Preview only. File selection and saving are not available yet. Please use fictional information.',
                style: TextStyle(color: muted, height: 1.5),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Preview-only searchable type chooser; custom types are not persisted.
class DocumentTypePicker extends StatefulWidget {
  const DocumentTypePicker({
    super.key,
    required this.types,
    required this.onSelected,
    this.allowCustom = true,
  });
  final List<SampleDocument> types;
  final ValueChanged<SampleDocument> onSelected;
  final bool allowCustom;
  @override
  State<DocumentTypePicker> createState() => _DocumentTypePickerState();
}

class _DocumentTypePickerState extends State<DocumentTypePicker> {
  String query = '';
  bool expanded = false;
  final controller = TextEditingController();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void select(SampleDocument doc) {
    controller.clear();
    setState(() {
      query = '';
      expanded = false;
    });
    widget.onSelected(doc);
  }

  @override
  Widget build(BuildContext context) {
    final filtered = widget.types
        .where(
          (doc) => doc.title.toLowerCase().contains(query.trim().toLowerCase()),
        )
        .toList();
    final canAdd =
        widget.allowCustom &&
        query.trim().isNotEmpty &&
        !widget.types.any(
          (doc) => doc.title.toLowerCase() == query.trim().toLowerCase(),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: controller,
          onTap: () => setState(() => expanded = true),
          onChanged: (value) => setState(() {
            query = value;
            expanded = true;
          }),
          decoration: InputDecoration(
            labelText: 'Document type',
            hintText: 'Search or select a type',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(
              tooltip: expanded
                  ? 'Close document types'
                  : 'Show document types',
              onPressed: () => setState(() => expanded = !expanded),
              icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
            ),
            filled: true,
            fillColor: panel,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 8),
          for (final doc in filtered)
            ListTile(
              leading: Icon(doc.icon, color: doc.color),
              title: Text(doc.title),
              trailing: doc.comingLater
                  ? const DocSafeText(
                      'Later',
                      style: TextStyle(color: muted, fontSize: 11),
                    )
                  : null,
              enabled: !doc.comingLater,
              onTap: doc.comingLater ? null : () => select(doc),
            ),
          if (canAdd)
            ListTile(
              leading: const Icon(Icons.note_add_outlined, color: accent),
              title: Text('Add “${query.trim()}”'),
              onTap: () => select(
                SampleDocument(
                  query.trim(),
                  '',
                  Icons.note_add_outlined,
                  accent,
                  kind: ExperimentalDocumentKind.custom,
                ),
              ),
            ),
        ],
      ],
    );
  }
}

class AddDraftPage extends StatefulWidget {
  const AddDraftPage({super.key, required this.doc, this.isCustom = false});
  final SampleDocument doc;
  final bool isCustom;

  @override
  State<AddDraftPage> createState() => _AddDraftPageState();
}

class _AddDraftPageState extends State<AddDraftPage> {
  final selectedPeople = <String>{'self'};
  SampleDocument get doc => widget.doc;
  bool get isCustom => widget.isCustom;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      backgroundColor: ink,
      title: const DocSafeText('New document'),
      centerTitle: true,
    ),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
            children: [
              Icon(doc.icon, color: doc.color, size: 44),
              const SizedBox(height: 20),
              Text(
                isCustom ? 'Add a document' : 'Add ${doc.title.toLowerCase()}',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              DocSafeText(
                isCustom
                    ? 'Give your document a name you’ll recognise.'
                    : 'Add an optional name you’ll recognise.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 28),
              TextFormField(
                initialValue: isCustom && doc.title != customDocument.title
                    ? doc.title
                    : null,
                decoration: InputDecoration(
                  labelText: isCustom
                      ? 'Document name'
                      : 'Friendly name (optional)',
                  hintText: isCustom
                      ? 'e.g. Insurance policy'
                      : 'e.g. My ${doc.title.toLowerCase()}',
                  filled: true,
                  fillColor: panel,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              const DocSafeText('Belongs to', style: TextStyle(color: muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final person in [
                    ('self', 'Myself'),
                    ('family', 'Jordan (sample)'),
                  ])
                    if (doc.singlePerson)
                      ChoiceChip(
                        label: Text(person.$2),
                        selected: selectedPeople.contains(person.$1),
                        onSelected: (_) => setState(() {
                          selectedPeople
                            ..clear()
                            ..add(person.$1);
                        }),
                      )
                    else
                      FilterChip(
                        label: Text(person.$2),
                        selected: selectedPeople.contains(person.$1),
                        onSelected: (selected) => setState(() {
                          if (selected) {
                            selectedPeople.add(person.$1);
                          } else if (selectedPeople.length > 1) {
                            selectedPeople.remove(person.$1);
                          }
                        }),
                      ),
                ],
              ),
              const SizedBox(height: 24),
              const Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  DocSafeIconAction(
                    icon: Icons.folder_open_rounded,
                    label: 'Select',
                    tooltip: 'Select file coming soon',
                  ),
                  DocSafeIconAction(
                    icon: Icons.photo_camera_outlined,
                    label: 'Capture',
                    tooltip: 'Capture photo coming soon',
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const DocSafeText(
                'File selection and camera capture are coming soon.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 24),
              const DocSafeText(
                'This is a preview. Nothing you enter will be saved.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 24),
              OutlinedButton(
                onPressed: () =>
                    Navigator.popUntil(context, (route) => route.isFirst),
                child: const DocSafeText('Back to wallet'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
