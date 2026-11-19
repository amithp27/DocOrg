import '../l10n/interface_text.dart';
import '../l10n/locale_admission.dart';
import 'device_preferences.dart';
import 'reminder_center_page.dart';
import 'reminder_notifications.dart';

import 'dart:convert' show jsonEncode;

import '../widgets/expiry_reminder_editor.dart';

import 'package:vault_core/experimental_preferences.dart';

import 'dart:math' show min;
// Controlled generated-data UI. Never imported by normal main.dart.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:vault_core/experimental_document_file_metadata.dart';

import 'profile_photos.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals, setEquals;
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_media.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';
import 'package:vault_crypto/experimental_user_original_download.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';

import '../widgets/document_search_toolbar.dart';
import 'enrolled_account_page.dart';
import 'recovery_page.dart';
import 'private_document_view_adapter.dart';
import 'private_document_page.dart';
import 'enrolled_trip_page.dart';
import 'document_metadata_sheet.dart';
import 'document_rename_sheet.dart';
import 'original_download_services.dart';

import 'package:vault_core/experimental_private_trips.dart';

import '../widgets/compact_timestamp.dart';
import '../widgets/document_kind_icon.dart';
import '../widgets/document_kind_label.dart';
import '../widgets/wallet_add_menu.dart';
import '../widgets/action_grid.dart';
import '../main.dart'
    show accent, ink, muted, panel, DocSafeMark, DocSafeIconAction;

/// Owns this exact controller until route disposal; use a distinct key for a
/// replacement controller. Returned metadata strings are not securely erasable.
String _id(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

class ExperimentalEnrolledWalletPage extends StatefulWidget {
  const ExperimentalEnrolledWalletPage({
    super.key,
    required this.controller,
    this.authenticationOwnsFocus,
    this.importGenerated,
    this.privateViewFactory,
    this.pickSource,
    this.cancelSourceSelection,
    this.waitForSourceForeground,
    this.sourceIntakeAvailable = false,
    this.developerInputPilot = false,
    this.recoveryServices,
    this.originalDownloadServices,
    this.shareServices,
    this.showDevelopmentNotice = true,
    this.workflowLocking = false,
    this.requireSavedProfile = true,
  }) : assert(!developerInputPilot || sourceIntakeAvailable),
       assert(
         !sourceIntakeAvailable ||
             (pickSource != null &&
                 cancelSourceSelection != null &&
                 waitForSourceForeground != null),
       );
  final bool sourceIntakeAvailable;
  final bool developerInputPilot;
  final ExperimentalRecoveryServices? recoveryServices;
  final ExperimentalOriginalDownloadServices? originalDownloadServices,
      shareServices;
  final bool showDevelopmentNotice;
  final bool workflowLocking;
  final bool requireSavedProfile;
  final Future<ExperimentalIntakeSource?> Function(ExperimentalIntakeRoute)?
  pickSource;
  final Future<void> Function()? cancelSourceSelection, waitForSourceForeground;
  final ExperimentalWalletController controller;
  final ExperimentalPrivateDocumentView Function()? privateViewFactory;

  final bool Function()? authenticationOwnsFocus;
  final Future<void> Function(
    ExperimentalDocumentIntakeMetadata metadata,
    ExperimentalWalletAction action,
    Uint8List reviewedHead,
  )?
  importGenerated;
  @override
  State<ExperimentalEnrolledWalletPage> createState() => _WalletState();
}

/// Retain an unresolved journey across route/home disposal. Never evict a
/// failed owner; a later home can explicitly retry its exact cleanup.
class _OriginalDownloadSlot {
  static ExperimentalUserOriginalDownload? owner;
  static void enter(ExperimentalUserOriginalDownload value) {
    if (owner != null) throw StateError('Finish the previous Download');
    owner = value;
  }

  static void release(ExperimentalUserOriginalDownload value) {
    if (identical(owner, value) && !value.isBusy) owner = null;
  }

  static Future<void> cancel() async {
    final value = owner;
    if (value == null) return;
    await value.cancel();
    release(value);
  }
}

class _WalletState extends State<ExperimentalEnrolledWalletPage>
    with WidgetsBindingObserver {
  final _revision = ValueNotifier<int>(0), _search = TextEditingController();
  ExperimentalWalletIntake? _intake;
  ExperimentalUserOriginalDownload? _download;
  String? _downloadGuidance;
  String _searchScope = 'all';
  bool _initialProfileActive = false;
  bool _inputProblem = false;
  String? _inputGuidance;
  ExperimentalWalletController get wallet => widget.controller;
  static const _backgroundGrace = Duration(minutes: 2);
  Timer? _backgroundTimer;
  Stopwatch? _away;
  ExperimentalWalletAction? _backgroundAction;
  bool get hasMetadata =>
      wallet.phase == ExperimentalWalletPhase.ready ||
      wallet.phase == ExperimentalWalletPhase.working;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    wallet.onChanged = _changed;
    if (widget.sourceIntakeAvailable) {
      _intake = ExperimentalWalletIntake(
        wallet: wallet,
        pick: widget.pickSource!,
        cancelSelection: widget.cancelSourceSelection!,
        waitForForeground: widget.waitForSourceForeground!,
        review: _reviewSource,
        confirmReplacement: _confirmReplacement,
      );
    }
  }

  void _changed() {
    if (!mounted) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (widget.workflowLocking &&
        wallet.phase == ExperimentalWalletPhase.working &&
        state != null &&
        state != AppLifecycleState.resumed) {
      // A late review/SDK callback cannot start IO after the lifecycle event.
      // Reentrant revocation is supported by the controller before work starts.
      unawaited(_safely(wallet.lock));
    }
    if (!hasMetadata) {
      clearProfilePortraits(wallet);
      _search.clear();
      _clearBackgroundGrace();
    }
    _syncWalletLanguage();
    _syncTypeSearchLabels();
    _syncReminderNotifications();
    _revision.value++;
  }

  Future<void>? _notificationSync;
  String? _notificationSignature;
  bool _notificationDirty = false;
  void _syncReminderNotifications() {
    if (!DocSafeReminderNotifications.supported ||
        wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    if (_notificationSync != null) {
      _notificationDirty = true;
      return;
    }
    final listing = wallet.reviewedListing;
    if (listing == null) return;
    final signature = jsonEncode(docSafeNotificationRules(listing));
    if (signature == _notificationSignature) return;
    _notificationSync =
        () async {
          if (await DocSafeReminderNotifications.replaceSchedule(listing)) {
            _notificationSignature = signature;
          }
        }().whenComplete(() {
          _notificationSync = null;
          if (_notificationDirty && mounted) {
            _notificationDirty = false;
            _syncReminderNotifications();
          }
        });
  }

  String? _appliedWalletLanguage;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncWalletLanguage();
    _syncTypeSearchLabels();
  }

  bool _typeSearchSyncScheduled = false;
  void _syncTypeSearchLabels() {
    if (!mounted || !hasMetadata || _typeSearchSyncScheduled) {
      return;
    }
    _typeSearchSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _typeSearchSyncScheduled = false;
      if (!mounted || !hasMetadata) return;
      final labels = <ExperimentalDocumentKind, String>{};
      for (final kind in ExperimentalDocumentKind.values) {
        final label = docSafeDocumentKindLabel(context, kind);
        if (label != kind.displayLabel) labels[kind] = label;
      }
      wallet.setDocumentTypeSearchLabels(labels);
    });
  }

  void _syncWalletLanguage() {
    if (!mounted || !hasMetadata) return;
    final code = wallet.reviewedListing?.household?.profile.languageTag;
    if (code == null ||
        _appliedWalletLanguage == code ||
        !docSafeReadyLocales.contains(Locale(code))) {
      return;
    }
    _appliedWalletLanguage = code;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          wallet.reviewedListing?.household?.profile.languageTag != code) {
        return;
      }
      DocSafeLocaleScope.maybeOf(context)?.select(code);
      unawaited(DocSafeDevicePreferences.saveLanguageHint(code));
    });
  }

  void _clearBackgroundGrace() {
    _backgroundTimer?.cancel();
    _backgroundTimer = null;
    _away = null;
    _backgroundAction = null;
  }

  void _expireBackgroundGrace() {
    final action = _backgroundAction;
    _clearBackgroundGrace();
    if (action != null && wallet.isCurrentAction(action)) {
      if (_intake?.isBusy == true) unawaited(_safely(_intake!.cancel));
      unawaited(_safely(wallet.lock));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Reconcile OS permission/settings changes without locking the workflow.
      _notificationSignature = null;
      _syncReminderNotifications();
    }
    if (!widget.workflowLocking) return;
    if (state == AppLifecycleState.resumed) {
      if ((_away?.elapsed ?? Duration.zero) >= _backgroundGrace) {
        _expireBackgroundGrace();
      } else {
        _clearBackgroundGrace();
      }
      return;
    }
    final ownedAuth =
        state == AppLifecycleState.inactive &&
        {
          ExperimentalWalletPhase.unlocking,
          ExperimentalWalletPhase.locked,
        }.contains(wallet.phase) &&
        widget.authenticationOwnsFocus?.call() == true;
    if (state != AppLifecycleState.resumed && !ownedAuth) {
      final input = _intake;
      final download = _download;
      final sensitiveInput =
          input != null &&
          input.isBusy &&
          !input.awaitingExternalSource &&
          !input.isReviewing;
      if (state != AppLifecycleState.detached &&
          wallet.phase == ExperimentalWalletPhase.ready &&
          !sensitiveInput &&
          download?.isBusy != true) {
        _away ??= Stopwatch()..start();
        _backgroundAction ??= wallet.beginAction();
        _backgroundTimer ??= Timer(_backgroundGrace, _expireBackgroundGrace);
        return;
      }
      if (input != null && input.isBusy && !input.awaitingExternalSource) {
        unawaited(_safely(input.cancel));
      }
      if (download != null &&
          download.isBusy &&
          !download.awaitingExternalSelection) {
        unawaited(_cancelDownload());
      }
      unawaited(_safely(wallet.lock));
    }
  }

  @override
  void dispose() {
    _clearBackgroundGrace();
    WidgetsBinding.instance.removeObserver(this);
    wallet.onChanged = null;
    clearProfilePortraits(wallet);
    unawaited(_intake?.dispose().catchError((Object _) {}));
    if (_download != null &&
        identical(_OriginalDownloadSlot.owner, _download)) {
      unawaited(_OriginalDownloadSlot.cancel().catchError((Object _) {}));
    }
    unawaited(wallet.dispose().catchError((Object _) {}));
    _search.dispose();
    _revision.dispose();
    super.dispose();
  }

  Future<void> _safely(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      /* Controller owns generic state; never log document details. */
    }
  }

  Future<void> _photo(String personId) async {
    if (widget.pickSource == null) {
      return;
    }
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final route = await showModalBottomSheet<ExperimentalIntakeRoute>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 24,
            children: [
              DocSafeIconAction(
                icon: Icons.photo_library_outlined,
                label: 'Select',
                tooltip: 'Select profile photo',
                onPressed: () =>
                    Navigator.pop(sheet, ExperimentalIntakeRoute.select),
              ),
              DocSafeIconAction(
                icon: Icons.photo_camera_outlined,
                label: 'Capture',
                tooltip: 'Capture profile photo',
                onPressed: () =>
                    Navigator.pop(sheet, ExperimentalIntakeRoute.capture),
              ),
            ],
          ),
        ),
      ),
    );
    if (route == null || !mounted) return;
    final bytes = await _pickPortrait(route);
    if (bytes == null) return;
    try {
      await _storePortrait(personId, bytes);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  Future<Uint8List?> _pickPortrait(ExperimentalIntakeRoute route) async {
    await waitForProfilePortraits(wallet);
    final action = wallet.beginAction(), head = wallet.reviewedListing!.head;
    ExperimentalIntakeSource? source;
    final input = BytesBuilder(copy: true);
    Uint8List? bytes, png;
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      source = await widget.pickSource!(route);
      if (source == null) return null;
      await widget.waitForSourceForeground?.call();
      if (!wallet.isCurrentAction(action) ||
          !listEquals(head, wallet.reviewedListing?.head)) {
        throw StateError('Profile changed');
      }
      if (source.sizeHint != null && source.sizeHint! > 16 * 1024 * 1024) {
        throw StateError('Photo too large');
      }
      var count = 0;
      await for (final chunk in source.read()) {
        if (!wallet.isCurrentAction(action) ||
            chunk.length > 65536 ||
            (count += chunk.length) > 16 * 1024 * 1024) {
          throw StateError('Photo bounds');
        }
        input.add(chunk);
      }
      bytes = input.takeBytes();
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      if (descriptor.width * descriptor.height > 50000000) {
        throw StateError('Photo dimensions');
      }
      final longest = descriptor.width > descriptor.height
          ? descriptor.width
          : descriptor.height;
      codec = await descriptor.instantiateCodec(
        targetWidth: (descriptor.width * 256 / longest).round().clamp(1, 256),
        targetHeight: (descriptor.height * 256 / longest).round().clamp(1, 256),
      );
      final original = (await codec.getNextFrame()).image;
      final recorder = ui.PictureRecorder();
      final side = original.width < original.height
          ? original.width.toDouble()
          : original.height.toDouble();
      Canvas(recorder).drawImageRect(
        original,
        Rect.fromLTWH(
          (original.width - side) / 2,
          (original.height - side) / 2,
          side,
          side,
        ),
        const Rect.fromLTWH(0, 0, 128, 128),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      try {
        image = await picture.toImage(128, 128);
      } finally {
        original.dispose();
        picture.dispose();
      }
      final encoded = await image.toByteData(format: ui.ImageByteFormat.png);
      if (encoded == null || encoded.lengthInBytes > maxPortraitBytes) {
        throw StateError('Portrait bounds');
      }
      png = Uint8List.fromList(
        encoded.buffer.asUint8List(
          encoded.offsetInBytes,
          encoded.lengthInBytes,
        ),
      );
      if (!wallet.isCurrentAction(action) ||
          !listEquals(head, wallet.reviewedListing?.head)) {
        throw StateError('Profile changed');
      }
      return Uint8List.fromList(png);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: DocSafeText(
              'Choose a JPEG or PNG photo up to 16 MiB. Your previous photo was kept.',
            ),
          ),
        );
      }
      return null;
    } finally {
      try {
        await source?.close();
      } finally {
        image?.dispose();
        codec?.dispose();
        descriptor?.dispose();
        buffer?.dispose();
        bytes?.fillRange(0, bytes.length, 0);
        png?.fillRange(0, png.length, 0);
        final pending = input.takeBytes();
        pending.fillRange(0, pending.length, 0);
      }
    }
  }

  Future<void> _storePortrait(String personId, Uint8List png) async {
    await waitForProfilePortraits(wallet);
    final listing = wallet.reviewedListing!, action = wallet.beginAction();
    final people = listing.household?.people ?? {'self': 'Myself'};
    if (!people.containsKey(personId)) throw StateError('Member changed');
    final previous =
        listing.documents
            .where(
              (d) => isProfilePortrait(d) && d.personIds.contains(personId),
            )
            .toList()
          ..sort((a, b) => b.createdAtUtc.compareTo(a.createdAtUtc));
    final metadata = ExperimentalDocumentFileMetadata(
      sourceName: 'Profile photo.png',
      declaredMediaType: 'image/png',
      importedAtUtc: DateTime.now().toUtc(),
    );
    if (previous.isNotEmpty) {
      final old = previous.first;
      await wallet.replaceDocumentAsset(
        plaintext: Stream.value(png),
        documentId: old.documentId,
        payloadId: old.payloadIds.single,
        reviewedHead: listing.head,
        fileMetadata: metadata,
        action: action,
      );
    } else {
      await wallet.importDocument(
        plaintext: Stream.value(png),
        sourceDisplayName: 'Profile photo.png',
        friendlyName: '${people[personId]} photo',
        customTypeName: profilePhotoType,
        kind: ExperimentalDocumentKind.custom,
        personIds: {personId},
        knownPeople: people.keys.toSet(),
        fileMetadata: metadata,
        action: action,
        reviewedHead: listing.head,
      );
    }
  }

  bool _creationMenuOpen = false;
  bool _refreshingHome = false;
  Future<void> _refreshHome() async {
    if (_refreshingHome || wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    _refreshingHome = true;
    try {
      await waitForProfilePortraits(wallet);
      if (!mounted || wallet.phase != ExperimentalWalletPhase.ready) return;
      final action = wallet.beginAction();
      await wallet.refresh();
      if (!mounted ||
          !wallet.isCurrentAction(action) ||
          wallet.phase != ExperimentalWalletPhase.ready) {
        return;
      }
      FocusScope.of(context).unfocus();
      _search.clear();
      wallet.setQuery('');
      wallet.setPersonFilter(null);
      setState(() => _searchScope = 'all');
    } catch (_) {
      // The controller owns failure/reconciliation; never replace its session.
    } finally {
      _refreshingHome = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _chooseCreation() async {
    if (_creationMenuOpen) return;
    _creationMenuOpen = true;
    try {
      await waitForProfilePortraits(wallet);
      if (!mounted || wallet.phase != ExperimentalWalletPhase.ready) return;
      final action = wallet.beginAction();
      final choice = await showDialog<String>(
        context: context,
        barrierLabel: 'Close add menu',
        builder: (dialog) => ValueListenableBuilder<int>(
          valueListenable: _revision,
          builder: (context, _, child) => DocSafeWalletCreateMenu(
            documentTooltip: _intake == null
                ? 'Add generated document'
                : 'Add document',
            onDocument: wallet.isCurrentAction(action)
                ? () => Navigator.pop(dialog, 'document')
                : null,
            onTrip: wallet.isCurrentAction(action)
                ? () => Navigator.pop(dialog, 'trip')
                : null,
          ),
        ),
      );
      if (!mounted || !wallet.isCurrentAction(action)) return;
      if (choice == 'document') await _add();
      if (choice == 'trip') await _trip();
    } catch (_) {
      // Joining a revoked session never starts a new creation workflow.
    } finally {
      _creationMenuOpen = false;
    }
  }

  Future<void> _add() async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted || wallet.phase != ExperimentalWalletPhase.ready) return;
    if (_intake != null) {
      await _chooseSource();
      return;
    }
    final action = wallet.beginAction();
    final head = wallet.reviewedListing!.head;
    final people =
        wallet.reviewedListing!.household?.people ?? {'self': 'Myself'};
    final metadata =
        await showModalBottomSheet<ExperimentalDocumentIntakeMetadata>(
          context: context,
          isScrollControlled: true,
          builder: (context) => ExperimentalDocumentMetadataSheet(
            revision: _revision,
            wallet: wallet,
            action: action,
            reviewedHead: head,
            people: people,
          ),
        );
    if (!mounted ||
        metadata == null ||
        !wallet.isCurrentAction(action) ||
        !listEquals(head, wallet.reviewedListing?.head)) {
      return;
    }
    final nativeImport = widget.importGenerated;
    if (nativeImport != null) {
      await _safely(() => nativeImport(metadata, action, head));
      return;
    }
    await _safely(
      () => wallet.importDocument(
        action: action,
        reviewedHead: head,
        plaintext: Stream.value(
          Uint8List.fromList(List.generate(4096, (i) => i % 251)),
        ),
        sourceDisplayName: 'Generated document',
        friendlyName: metadata.friendlyName,
        customTypeName: metadata.customTypeName,
        reminder: metadata.reminder,
        kind: metadata.kind,
        personIds: metadata.personIds,
        knownPeople: people.keys.toSet(),
      ),
    );
  }

  Future<ExperimentalDocumentIntakeMetadata?> _reviewSource(
    String sourceName,
    ExperimentalWalletAction action,
    Uint8List head,
    Map<String, String> people,
  ) => showModalBottomSheet<ExperimentalDocumentIntakeMetadata>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => ExperimentalDocumentMetadataSheet(
      wallet: wallet,
      revision: _revision,
      action: action,
      reviewedHead: head,
      people: people,
      generated: false,
      sourceName: sourceName,
      onRevoked: () {
        if (ModalRoute.of(sheetContext)?.isCurrent == true) {
          Navigator.of(sheetContext).pop();
        }
      },
    ),
  );

  Future<bool> _confirmReplacement(
    String documentName,
    String sourceName,
    ExperimentalWalletAction action,
    Uint8List head,
  ) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (dialog) => ValueListenableBuilder<int>(
            valueListenable: _revision,
            builder: (_, _, _) {
              final current =
                  wallet.isCurrentAction(action) &&
                  wallet.phase == ExperimentalWalletPhase.ready &&
                  listEquals(head, wallet.reviewedListing?.head);
              if (!current) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (dialog.mounted &&
                      ModalRoute.of(dialog)?.isCurrent == true) {
                    Navigator.pop(dialog, false);
                  }
                });
              }
              return AlertDialog(
                title: DocSafeText(
                  current ? 'Replace file?' : 'Wallet changed',
                ),
                content: current
                    ? Text(
                        interfaceStrings(
                          context,
                        ).replaceDocumentConfirmation(documentName, sourceName),
                      )
                    : null,
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const DocSafeText('Cancel'),
                  ),
                  if (current)
                    TextButton(
                      onPressed: () => Navigator.pop(dialog, true),
                      child: const DocSafeText('Replace'),
                    ),
                ],
              );
            },
          ),
        ) ??
        false;
  }

  Future<bool> _chooseSource({
    ExperimentalStoredDocument? replacing,
    ExperimentalIntakeRoute? directRoute,
    Uint8List? reviewedHead,
    ExperimentalWalletAction? action,
  }) async {
    if (!mounted) return false;
    final input = _intake!;
    if (input.isBusy) {
      setState(() => _inputProblem = true);
      return false;
    }
    final route =
        directRoute ??
        await showModalBottomSheet<Object>(
          context: context,
          builder: (sheetContext) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 24,
                runSpacing: 16,
                children: [
                  if (replacing == null)
                    DocSafeIconAction(
                      icon: Icons.create_new_folder_outlined,
                      label: 'Folder',
                      tooltip: 'Create custom folder',
                      onPressed: () => Navigator.pop(sheetContext, 'folder'),
                    ),
                  DocSafeIconAction(
                    icon: Icons.folder_open_rounded,
                    label: 'Select',
                    tooltip: 'Select file',
                    onPressed: () => Navigator.pop(
                      sheetContext,
                      ExperimentalIntakeRoute.select,
                    ),
                  ),
                  DocSafeIconAction(
                    icon: Icons.photo_camera_outlined,
                    label: 'Capture',
                    tooltip: 'Capture photo',
                    onPressed: () => Navigator.pop(
                      sheetContext,
                      ExperimentalIntakeRoute.capture,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    if (!mounted || route == null) return false;
    if (route == 'folder') {
      await _trip(null, true);
      return false;
    }
    if (route is! ExperimentalIntakeRoute) return false;
    final oldIds =
        wallet.reviewedListing?.documents
            .map((d) => _id(d.documentId))
            .toSet() ??
        <String>{};
    try {
      final outcome = replacing == null
          ? await input.start(route)
          : await input.replaceAsset(
              route,
              documentId: replacing.documentId,
              payloadId: replacing.payloadIds.single,
              reviewedHead: reviewedHead!,
              action: action!,
            );
      if (mounted) {
        setState(() {
          _inputProblem = false;
          _inputGuidance = null;
        });
      }
      if (mounted &&
          replacing == null &&
          directRoute == null &&
          outcome == ExperimentalIntakeOutcome.saved) {
        final added =
            wallet.reviewedListing?.documents
                .where((d) => !oldIds.contains(_id(d.documentId)))
                .toList() ??
            [];
        if (added.length == 1 &&
            added.single.kind == ExperimentalDocumentKind.visa) {
          await _offerVisaTrip(added.single);
        }
      }
      return outcome == ExperimentalIntakeOutcome.saved;
    } catch (error) {
      if (mounted) {
        setState(() {
          _inputProblem = true;
          _inputGuidance = error is ExperimentalDocumentMediaRejected
              ? 'Use a PDF, JPEG or PNG with a complete file header. Unlock and try another file.'
              : null;
        });
      }
      return false;
    }
  }

  Future<void> _offerVisaTrip(ExperimentalStoredDocument document) async {
    await waitForProfilePortraits(wallet);
    if (!mounted) return;
    final trips =
        wallet.reviewedListing!.trips?.trips
            .where((t) => !t.isFolder)
            .toList() ??
        [];
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * .75,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(24),
            children: [
              DocSafeText(
                'Add VISA to a trip?',
                style: Theme.of(sheet).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const DocSafeText(
                'Optional. Your document is already saved in the wallet.',
              ),
              const SizedBox(height: 16),
              for (final trip in trips)
                ListTile(
                  leading: const Icon(Icons.flight_takeoff_rounded),
                  title: Text(trip.name),
                  onTap: () => Navigator.pop(sheet, trip.id),
                ),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 24,
                children: [
                  DocSafeIconAction(
                    icon: Icons.flight_takeoff_rounded,
                    label: 'New trip',
                    tooltip: 'Create trip for VISA',
                    onPressed: () => Navigator.pop(sheet, 'new'),
                  ),
                  DocSafeIconAction(
                    icon: Icons.skip_next_rounded,
                    label: 'Skip',
                    tooltip: 'Keep VISA without a trip',
                    onPressed: () => Navigator.pop(sheet),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted ||
        choice == null ||
        wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    if (choice == 'new') {
      await _trip(null, false, {_id(document.documentId)});
      return;
    }
    final old = trips.where((t) => t.id == choice).firstOrNull;
    final latest = _savedTrip(choice);
    if (old == null || latest == null || !_sameTrip(old, latest)) return;
    final now = DateTime.now().toUtc();
    try {
      await wallet.putTrip(
        trip: ExperimentalPrivateTrip(
          id: latest.id,
          isFolder: latest.isFolder,
          name: latest.name,
          createdAtUtc: latest.createdAtUtc,
          updatedAtUtc: now.isBefore(latest.updatedAtUtc)
              ? latest.updatedAtUtc
              : now,
          travelerIds: latest.travelerIds,
          schedule: latest.schedule,
          tasks: latest.tasks,
          documentIds: {...latest.documentIds, _id(document.documentId)},
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: DocSafeText(
              'VISA is saved in your wallet. Reopen the trip to check its links.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _cancelDownload() async {
    final previous = _OriginalDownloadSlot.owner;
    try {
      await _OriginalDownloadSlot.cancel();
      if (mounted) {
        setState(() {
          _download = null;
          _downloadGuidance = previous?.writeAttempted == true
              ? 'Download did not finish. A decrypted copy may remain in the selected folder.'
              : null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _downloadGuidance =
              'Finish closing Download before trying again.',
        );
      }
    }
  }

  Future<bool> _downloadOriginal(
    ExperimentalStoredDocument document,
    Uint8List head,
    ExperimentalWalletAction action, {
    bool sharing = false,
  }) async {
    final services = sharing
        ? widget.shareServices
        : widget.originalDownloadServices;
    if (services == null ||
        _OriginalDownloadSlot.owner != null ||
        _intake?.isBusy == true ||
        !wallet.isCurrentAction(action) ||
        wallet.phase != ExperimentalWalletPhase.ready) {
      return false;
    }
    DialogRoute<bool>? consentRoute;
    Future<bool?>? consentResult;
    late final ExperimentalUserOriginalDownload flow;
    flow = ExperimentalUserOriginalDownload(
      reauthenticate: widget.workflowLocking,
      wallet: wallet,
      reviewedAction: action,
      documentId: document.documentId,
      payloadId: document.payloadIds.single,
      reviewedHead: head,
      confirmOriginal: () async {
        if (!mounted) return false;
        final navigator = Navigator.of(context);
        final route = DialogRoute<bool>(
          context: context,
          builder: (dialog) => ValueListenableBuilder<int>(
            valueListenable: _revision,
            builder: (context, _, child) {
              final current =
                  wallet.isCurrentAction(action) &&
                  wallet.phase == ExperimentalWalletPhase.ready &&
                  listEquals(head, wallet.reviewedListing?.head);
              return AlertDialog(
                title: DocSafeText(
                  sharing ? 'Share original?' : 'Download original?',
                ),
                content: const DocSafeText(
                  'This saves a decrypted copy outside DocSafe. Other apps may be able to read it.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => navigator.pop(false),
                    child: const DocSafeText('Cancel'),
                  ),
                  TextButton(
                    onPressed: current ? () => navigator.pop(true) : null,
                    child: DocSafeText(sharing ? 'Share' : 'Download'),
                  ),
                ],
              );
            },
          ),
        );
        consentRoute = route;
        consentResult = navigator.push<bool>(route);
        return await consentResult ?? false;
      },
      cancelConfirmation: () async {
        final route = consentRoute;
        if (route != null && route.isActive) {
          route.navigator?.removeRoute<bool>(route, false);
        }
        await consentResult;
      },
      chooseTarget: services.chooseTarget,
      cancelSelection: services.cancelSelection,
      waitForForeground: services.waitForForeground,
      onChanged: () {
        if (mounted) setState(() {});
      },
    );
    _OriginalDownloadSlot.enter(flow);
    _download = flow;
    if (mounted) setState(() => _downloadGuidance = null);
    try {
      final saved = await flow.start();
      if (saved && mounted) {
        if (services.publish != null) {
          if (!wallet.isCurrentAction(action) ||
              !listEquals(head, wallet.reviewedListing?.head)) {
            throw StateError('Share context changed');
          }
          await services.publish!();
        }
        if (!mounted) return saved;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: DocSafeText(
              sharing ? 'Choose an app to share with' : 'Downloaded',
            ),
          ),
        );
      }
      return saved;
    } on ExperimentalOriginalCopyFailure catch (error) {
      if (mounted) {
        setState(
          () => _downloadGuidance = error.cleanupRequired
              ? 'Finish closing Download before trying again.'
              : error.writeAttempted
              ? 'Download did not finish. A decrypted copy may remain in the selected folder.'
              : 'Download did not finish. Your encrypted original was kept.',
        );
      }
      return false;
    } catch (_) {
      if (mounted) {
        setState(
          () => _downloadGuidance =
              'Download did not finish. Your encrypted original was kept.',
        );
      }
      return false;
    } finally {
      _OriginalDownloadSlot.release(flow);
      if (mounted) {
        setState(() {
          if (!flow.isBusy) _download = null;
        });
      }
    }
  }

  Future<void> _open(ExperimentalStoredDocument document) async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted || wallet.phase != ExperimentalWalletPhase.ready) return;
    final scope = wallet.beginAction();
    final head = wallet.reviewedListing!.head;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => _PersistedDetail(
          document: document,
          workflowLocking: widget.workflowLocking,
          scope: scope,
          wallet: wallet,
          revision: _revision,
          reviewedHead: head,
          createView: widget.privateViewFactory,
          share: widget.shareServices == null
              ? null
              : (action) =>
                    _downloadOriginal(document, head, action, sharing: true),
          download: widget.originalDownloadServices == null
              ? null
              : (action) => _downloadOriginal(document, head, action),
          replace: _intake == null
              ? null
              : (action) => _chooseSource(
                  replacing: document,
                  reviewedHead: head,
                  action: action,
                ),
        ),
      ),
    );
  }

  ExperimentalPrivateTrip? _savedTrip(String id) {
    for (final trip
        in wallet.reviewedListing?.trips?.trips ??
            const <ExperimentalPrivateTrip>[]) {
      if (trip.id == id) return trip;
    }
    return null;
  }

  bool _sameTrip(ExperimentalPrivateTrip a, ExperimentalPrivateTrip b) =>
      a.id == b.id &&
      a.isFolder == b.isFolder &&
      a.name == b.name &&
      a.createdAtUtc == b.createdAtUtc &&
      a.updatedAtUtc == b.updatedAtUtc &&
      setEquals(a.travelerIds, b.travelerIds) &&
      setEquals(a.documentIds, b.documentIds);

  Future<void> _trip([
    ExperimentalPrivateTrip? trip,
    bool folder = false,
    Set<String> initialDocumentIds = const {},
  ]) async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    var next = trip;
    while (wallet.phase == ExperimentalWalletPhase.ready) {
      try {
        await waitForProfilePortraits(wallet);
      } catch (_) {
        return;
      }
      if (!mounted) return;
      final displayedTrip = next;
      final request = await Navigator.push<ExperimentalTripDocumentRequest>(
        context,
        MaterialPageRoute(
          builder: (tripContext) => ExperimentalEnrolledTripPage(
            wallet: wallet,
            revision: _revision,
            trip: displayedTrip,
            initialDocumentIds: displayedTrip == null
                ? initialDocumentIds
                : const {},
            folder: folder,
            openDocument: (document, tripHead) async {
              if (!listEquals(tripHead, wallet.reviewedListing?.head)) return;
              final action = wallet.beginAction();
              await _open(document);
              // A child edit/delete/replacement invalidates this read-only
              // collection snapshot. Close it and let the outer loop create a
              // fresh route; never refresh an editor against a different head.
              if (!tripContext.mounted ||
                  displayedTrip == null ||
                  wallet.phase != ExperimentalWalletPhase.ready ||
                  !wallet.isCurrentAction(action) ||
                  listEquals(tripHead, wallet.reviewedListing?.head) ||
                  ModalRoute.of(tripContext)?.isCurrent != true) {
                return;
              }
              Navigator.pop(
                tripContext,
                ExperimentalTripDocumentRequest(displayedTrip.id),
              );
            },
            canUpload: _intake != null,
          ),
        ),
      );
      if (!mounted ||
          request == null ||
          wallet.phase != ExperimentalWalletPhase.ready) {
        return;
      }
      final savedTrip = _savedTrip(request.tripId);
      if (savedTrip == null) return;
      if (request.source != null && _intake != null) {
        final action = wallet.beginAction();
        final oldIds = wallet.reviewedListing!.documents
            .map((d) => _id(d.documentId))
            .toSet();
        final saved = await _chooseSource(directRoute: request.source);
        if (!mounted || wallet.phase != ExperimentalWalletPhase.ready) return;
        if (saved) {
          final added = wallet.reviewedListing!.documents
              .where((d) => !oldIds.contains(_id(d.documentId)))
              .toList();
          final latest = _savedTrip(savedTrip.id);
          if (wallet.isCurrentAction(action) &&
              added.length == 1 &&
              latest != null &&
              _sameTrip(savedTrip, latest)) {
            final now = DateTime.now().toUtc();
            try {
              await wallet.putTrip(
                trip: ExperimentalPrivateTrip(
                  id: latest.id,
                  isFolder: latest.isFolder,
                  name: latest.name,
                  createdAtUtc: latest.createdAtUtc,
                  updatedAtUtc: now.isBefore(latest.updatedAtUtc)
                      ? latest.updatedAtUtc
                      : now,
                  travelerIds: latest.travelerIds,
                  schedule: latest.schedule,
                  tasks: latest.tasks,
                  documentIds: {
                    ...latest.documentIds,
                    _id(added.single.documentId),
                  },
                ),
                reviewedHead: wallet.reviewedListing!.head,
                action: action,
              );
            } catch (_) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: DocSafeText(
                      'The file is saved in your wallet. Reopen the trip to check its links.',
                    ),
                  ),
                );
              }
            }
          } else {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: DocSafeText(
                  'Document saved in your wallet. Add it from the trip when ready.',
                ),
              ),
            );
          }
        }
      }
      if (wallet.phase != ExperimentalWalletPhase.ready) return;
      next = _savedTrip(request.tripId);
      if (next == null) return;
    }
  }

  void _loadNextSearchPage() {
    if (!mounted ||
        wallet.phase != ExperimentalWalletPhase.ready ||
        _searchScope == 'trips' ||
        _searchScope == 'user' ||
        !wallet.hasMoreDocuments ||
        wallet.loadingMoreDocuments) {
      return;
    }
    unawaited(_safely(wallet.loadMoreDocuments));
  }

  List<Widget> _results(List<ExperimentalPrivateTrip> trips, bool ready) {
    final rows = <({DateTime date, String id, Widget child})>[];
    if (_searchScope == 'user') {
      final people =
          wallet.reviewedListing?.household?.people ?? {'self': 'Myself'};
      final matchingPeople = people.entries
          .where(
            (p) => p.value.toLowerCase().contains(
              wallet.query.trim().toLowerCase(),
            ),
          )
          .toList();
      if (matchingPeople.isEmpty) {
        return const [
          Padding(
            padding: EdgeInsets.all(24),
            child: DocSafeText('No matching results'),
          ),
        ];
      }
      return [
        for (final person in matchingPeople)
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: !ready
                  ? null
                  : () {
                      _search.clear();
                      wallet.setQuery('');
                      wallet.setPersonFilter(person.key);
                      setState(() => _searchScope = 'documents');
                    },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    DocSafePerson(
                      wallet: wallet,
                      personId: person.key,
                      name: person.value,
                    ),
                    const SizedBox(width: 12),
                    const Expanded(child: DocSafeText('View documents')),
                    const Icon(Icons.chevron_right_rounded),
                  ],
                ),
              ),
            ),
          ),
      ];
    }
    if (_searchScope != 'trips') {
      for (final doc in wallet.documents.where((d) => !isProfilePortrait(d))) {
        rows.add((
          date: doc.createdAtUtc,
          id: 'd:${_id(doc.documentId)}',
          child: Card(
            color: panel,
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 20,
                vertical: 12,
              ),
              leading: Icon(docSafeDocumentIcon(doc.kind), color: accent),
              title: Text(doc.name),
              subtitle: Text(
                '${docSafeDocumentTypeLabel(context, doc.kind, doc.customTypeName)} · ${interfaceStrings(context).documentFileCount(doc.fileCount)}',
              ),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: ready ? () => _open(doc) : null,
            ),
          ),
        ));
      }
    }
    for (final trip in trips.where(
      (t) => _searchScope != 'trips' || !t.isFolder,
    )) {
      if (_searchScope == 'documents' && !trip.isFolder) continue;
      rows.add((
        date: trip.createdAtUtc,
        id: 't:${trip.id}',
        child: Card(
          color: panel,
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 12,
            ),
            leading: Icon(
              trip.isFolder
                  ? Icons.folder_outlined
                  : Icons.flight_takeoff_rounded,
              color: accent,
            ),
            title: Text(trip.name),
            subtitle: Text(
              trip.isFolder
                  ? interfaceStrings(context).folderContentsSummary(
                      trip.documentIds.length,
                      trip.travelerIds.length,
                    )
                  : interfaceStrings(context).tripContentsSummary(
                      trip.documentIds.length,
                      trip.travelerIds.length,
                    ),
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: ready ? () => _trip(trip) : null,
          ),
        ),
      ));
    }
    rows.sort((a, b) {
      final time = a.date.compareTo(b.date);
      final order = time != 0 ? time : a.id.compareTo(b.id);
      return wallet.newestFirst ? -order : order;
    });
    if (rows.isEmpty && wallet.hasMoreDocuments && _searchScope != 'trips') {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _loadNextSearchPage(),
      );
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (rows.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 44),
          child: DocSafeText(
            wallet.query.isEmpty &&
                    wallet.personFilter == null &&
                    _searchScope == 'all'
                ? 'No documents yet'
                : 'No matching results',
            textAlign: TextAlign.center,
            style: TextStyle(color: muted),
          ),
        ),
      ];
    }
    return [
      for (final row in rows)
        Padding(padding: const EdgeInsets.only(bottom: 12), child: row.child),
    ];
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _revision,
    builder: (context, _, child) {
      final ready = wallet.phase == ExperimentalWalletPhase.ready;
      final profile = wallet.reviewedListing?.household?.profile;
      final hasSavedName =
          profile?.officialName?.trim().isNotEmpty == true ||
          profile?.preferredName?.trim().isNotEmpty == true;
      if (widget.requireSavedProfile &&
          (_initialProfileActive || (hasMetadata && !hasSavedName))) {
        _initialProfileActive = true;
        return ExperimentalEnrolledAccountPage(
          key: const ValueKey('initialProfile'),
          initialSetup: true,
          onSetupComplete: () => setState(() => _initialProfileActive = false),
          workflowLocking: widget.workflowLocking,
          wallet: wallet,
          revision: _revision,
          uploadPhoto: widget.sourceIntakeAvailable ? _photo : null,
          pickPortrait: widget.sourceIntakeAvailable ? _pickPortrait : null,
          storePortrait: widget.sourceIntakeAvailable ? _storePortrait : null,
          recoveryServices: widget.recoveryServices,
          authenticationOwnsFocus: widget.authenticationOwnsFocus,
        );
      }
      final trips =
          [...?wallet.reviewedListing?.trips?.trips].where((trip) {
            final query = wallet.query.trim().toLowerCase();
            return (wallet.personFilter == null ||
                    trip.travelerIds.contains(wallet.personFilter)) &&
                (trip.name.toLowerCase().contains(query) ||
                    trip.travelerIds.any(
                      (id) =>
                          (wallet.reviewedListing?.household?.people[id] ??
                                  (id == 'self' ? 'Myself' : ''))
                              .toLowerCase()
                              .contains(query),
                    ));
          }).toList()..sort((a, b) {
            final time = a.createdAtUtc.compareTo(b.createdAtUtc);
            final order = time != 0 ? time : a.id.compareTo(b.id);
            return wallet.newestFirst ? -order : order;
          });
      return Scaffold(
        floatingActionButton:
            ready && MediaQuery.viewInsetsOf(context).bottom == 0
            ? Padding(
                padding: EdgeInsets.only(
                  right: ((MediaQuery.sizeOf(context).width - 560) / 2).clamp(
                    0.0,
                    double.infinity,
                  ),
                ),
                child: DocSafeWalletAddButton(onPressed: _chooseCreation),
              )
            : null,
        bottomNavigationBar: wallet.phase == ExperimentalWalletPhase.locked
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.only(top: 16, bottom: 32),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.filled(
                        tooltip: 'Unlock wallet',
                        style: IconButton.styleFrom(
                          backgroundColor: accent,
                          foregroundColor: ink,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(20),
                          ),
                        ),
                        iconSize: 36,
                        constraints: const BoxConstraints(
                          minWidth: 72,
                          minHeight: 72,
                        ),
                        onPressed: () => _safely(wallet.unlock),
                        icon: const Icon(Icons.lock_rounded),
                      ),
                      const DocSafeText(
                        'Tap to unlock',
                        style: TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              )
            : null,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: NotificationListener<ScrollNotification>(
                onNotification: (notification) {
                  if (notification.depth == 0 &&
                      notification.metrics.extentAfter < 320) {
                    _loadNextSearchPage();
                  }
                  return false;
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 112),
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Semantics(
                            container: true,
                            excludeSemantics: true,
                            button: true,
                            label: 'DocSafe, refresh wallet',
                            onTap: ready && !_refreshingHome
                                ? _refreshHome
                                : null,
                            child: Tooltip(
                              message: 'Refresh wallet',
                              child: Material(
                                color: Colors.transparent,
                                child: InkWell(
                                  onTap: ready && !_refreshingHome
                                      ? _refreshHome
                                      : null,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Row(
                                    children: [
                                      const DocSafeMark(),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (context, constraints) =>
                                              constraints.maxWidth < 70
                                              ? const SizedBox.shrink()
                                              : const FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: Text(
                                                    'DocSafe',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 22,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        DocSafeIconAction(
                          key: const ValueKey('reminderCenter'),
                          icon: Icons.notifications_none_rounded,
                          label: 'Reminders',
                          tooltip: 'Reminders',
                          onPressed: ready
                              ? () => Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (_) => DocSafeReminderCenterPage(
                                      wallet: wallet,
                                      revision: _revision,
                                      onOpenDocument: _open,
                                      onOpenTrip: (trip) => _trip(trip),
                                    ),
                                  ),
                                )
                              : null,
                        ),
                        DocSafeIconAction(
                          icon: Icons.person_outline_rounded,
                          label: 'User',
                          tooltip: 'User',
                          onPressed: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ExperimentalEnrolledAccountPage(
                                workflowLocking: widget.workflowLocking,
                                wallet: wallet,
                                revision: _revision,
                                uploadPhoto: widget.sourceIntakeAvailable
                                    ? _photo
                                    : null,
                                pickPortrait: widget.sourceIntakeAvailable
                                    ? _pickPortrait
                                    : null,
                                storePortrait: widget.sourceIntakeAvailable
                                    ? _storePortrait
                                    : null,
                                recoveryServices: widget.recoveryServices,
                                authenticationOwnsFocus:
                                    widget.authenticationOwnsFocus,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (widget.showDevelopmentNotice ||
                        widget.developerInputPilot)
                      DocSafeText(
                        widget.developerInputPilot
                            ? 'Developer test · fictional files only'
                            : 'Development · Generated documents only',
                        style: const TextStyle(fontSize: 11, color: muted),
                      ),
                    const SizedBox(height: 16),
                    if (hasMetadata) ...[
                      _WalletSearchTools(
                        wallet: wallet,
                        controller: _search,
                        scope: _searchScope,
                        onScopeChanged: (value) =>
                            setState(() => _searchScope = value),
                      ),
                      const SizedBox(height: 20),
                      if (wallet.phase == ExperimentalWalletPhase.working)
                        const LinearProgressIndicator(),
                      ..._results(trips, ready),
                      if (wallet.hasMoreDocuments &&
                          _searchScope != 'trips' &&
                          _searchScope != 'user')
                        Center(
                          child: wallet.loadingMoreDocuments
                              ? const Padding(
                                  padding: EdgeInsets.all(16),
                                  child: SizedBox.square(
                                    dimension: 24,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                )
                              : DocSafeIconAction(
                                  onPressed: ready ? _loadNextSearchPage : null,
                                  icon: Icons.expand_more_rounded,
                                  label: MaterialLocalizations.of(context)
                                      .moreButtonTooltip,
                                  tooltip: MaterialLocalizations.of(context)
                                      .moreButtonTooltip,
                                ),
                        ),
                    ] else ...[
                      const SizedBox(height: 64),
                      const DocSafeText(
                        'Your wallet is locked',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (wallet.phase == ExperimentalWalletPhase.unlocking ||
                          wallet.phase == ExperimentalWalletPhase.locking)
                        const Center(child: CircularProgressIndicator()),
                      if (wallet.phase == ExperimentalWalletPhase.blocked)
                        Center(
                          child: DocSafeIconAction(
                            icon: Icons.refresh_rounded,
                            label: 'Retry',
                            tooltip: 'Retry wallet release',
                            onPressed: () => _safely(wallet.lock),
                          ),
                        ),
                    ],
                    if (_downloadGuidance != null ||
                        _OriginalDownloadSlot.owner?.phase ==
                            ExperimentalUserOriginalPhase.cleanupRequired)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Column(
                          children: [
                            DocSafeText(
                              _downloadGuidance ??
                                  'Finish closing the previous Download.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: muted),
                            ),
                            if (_OriginalDownloadSlot.owner?.isBusy == true)
                              DocSafeIconAction(
                                icon: Icons.refresh_rounded,
                                label: 'Retry',
                                tooltip: 'Finish closing Download',
                                onPressed: _cancelDownload,
                              ),
                          ],
                        ),
                      ),
                    if (_inputProblem)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: Column(
                          children: [
                            DocSafeText(
                              _inputGuidance ?? 'Could not finish document input. Reopen the wallet to check saved documents.',
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: muted),
                            ),
                            if (_intake?.isBusy == true)
                              DocSafeIconAction(
                                icon: Icons.refresh_rounded,
                                label: 'Retry',
                                tooltip: 'Finish closing document input',
                                onPressed: () async {
                                  try {
                                    await _intake!.cancel();
                                    if (mounted) {
                                      setState(() => _inputProblem = false);
                                    }
                                  } catch (_) {
                                    /* Retain retry. */
                                  }
                                },
                              ),
                          ],
                        ),
                      ),
                    if (wallet.problem != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 24),
                        child: DocSafeText(
                          wallet.problem ==
                                  ExperimentalWalletProblem.cleanupFailed
                              ? 'Wallet locked. Finish releasing the previous session before trying again.'
                              : wallet.problem ==
                                    ExperimentalWalletProblem.historyCapacity
                              ? 'This wallet needs a storage update. Your existing files have been kept.'
                              : wallet.problem ==
                                    ExperimentalWalletProblem.unsupportedFormat
                              ? 'This wallet needs a compatible version of DocSafe. Your files have been kept.'
                              : 'Could not finish. Unlock again to check your saved wallet.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: muted),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _WalletSearchTools extends StatelessWidget {
  const _WalletSearchTools({
    required this.wallet,
    required this.controller,
    required this.scope,
    required this.onScopeChanged,
  });
  final ExperimentalWalletController wallet;
  final TextEditingController controller;
  final String scope;
  final ValueChanged<String> onScopeChanged;

  bool get active =>
      wallet.phase == ExperimentalWalletPhase.ready ||
      wallet.phase == ExperimentalWalletPhase.working;
  @override
  Widget build(BuildContext context) {
    final people = <String, String>{
      'self': wallet.reviewedListing?.household?.people['self'] ?? 'Myself',
      for (final entry
          in wallet.reviewedListing?.household?.people.entries ??
              const <MapEntry<String, String>>[])
        if (entry.key != 'self') entry.key: entry.value,
    };
    return DocSafeDocumentSearch(
      filterAlignment: WrapAlignment.center,
      compactFilters: true,
      showPersonFilter: false,
      sortIconOnly: true,
      sortLast: true,
      hint: 'Search names, file types, members or trips',
      searchKey: const ValueKey('storedDocumentSearch'),
      controller: controller,
      enabled: active,
      onChanged: wallet.setQuery,
      people: people,
      personId: wallet.personFilter,
      onPersonChanged: wallet.setPersonFilter,
      newestFirst: wallet.newestFirst,
      onSortChanged: wallet.setNewestFirst,
      actions: [
        for (final item in const [
          ('trips', Icons.flight_takeoff_rounded, 'Trips'),
          ('documents', Icons.description_outlined, 'Documents'),
          ('user', Icons.people_outline_rounded, 'Members'),
        ])
          Semantics(
            selected: scope == item.$1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scope == item.$1
                    ? Theme.of(context).colorScheme.primary
                          .withValues(alpha: .16)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: DocSafeIconAction(
                compact: true,
                icon: item.$2,
                label: item.$3,
                tooltip: switch (item.$1) {
                  'trips' => 'Search trips',
                  'documents' => 'Search documents',
                  _ => 'Search members',
                },
                onPressed: () =>
                    onScopeChanged(scope == item.$1 ? 'all' : item.$1),
              ),
            ),
          ),
      ],
    );
  }
}

class _PersistedDetail extends StatefulWidget {
  const _PersistedDetail({
    required this.document,
    this.workflowLocking = false,
    required this.scope,
    required this.wallet,
    required this.revision,
    required this.reviewedHead,
    this.createView,
    this.replace,
    this.download,
    this.share,
  });
  final bool workflowLocking;
  final ExperimentalStoredDocument document;
  final ExperimentalWalletAction scope;
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final Uint8List reviewedHead;
  final ExperimentalPrivateDocumentView Function()? createView;
  final Future<bool> Function(ExperimentalWalletAction action)? replace;
  final Future<bool> Function(ExperimentalWalletAction action)? download, share;
  @override
  State<_PersistedDetail> createState() => _PersistedDetailState();
}

class _PersistedDetailState extends State<_PersistedDetail> {
  late ExperimentalWalletAction scope = widget.scope;
  ExperimentalStoredDocument get document => widget.document;
  ExperimentalWalletController get wallet => widget.wallet;
  ValueNotifier<int> get revision => widget.revision;
  bool viewStarting = false,
      replacementStarting = false,
      downloadStarting = false;
  bool get current =>
      wallet.isCurrentAction(scope) &&
      listEquals(wallet.reviewedListing?.head, widget.reviewedHead);
  Future<void> _view() async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!current ||
        viewStarting ||
        replacementStarting ||
        downloadStarting ||
        wallet.phase != ExperimentalWalletPhase.ready ||
        widget.createView == null ||
        document.fileCount != 1) {
      return;
    }
    setState(() => viewStarting = true);
    try {
      // Optional strict policy re-enters custody; the normal entry-only
      // policy retains the existing authenticated session.
      if (widget.workflowLocking) {
        await wallet.lock();
        await wallet.unlock();
      }
      if (!mounted ||
          wallet.phase != ExperimentalWalletPhase.ready ||
          !listEquals(wallet.reviewedListing?.head, widget.reviewedHead)) {
        return;
      }
      setState(() => scope = wallet.beginAction());
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ExperimentalPrivateDocumentPage(
            wallet: wallet,
            workflowLocking: widget.workflowLocking,
            revision: revision,
            scope: scope,
            documentId: document.documentId,
            payloadId: document.payloadIds.single,
            reviewedHead: widget.reviewedHead,
            createView: widget.createView!,
          ),
        ),
      );
    } catch (_) {
      /* No alternate viewer, authentication or plaintext fallback. */
    } finally {
      if (mounted) setState(() => viewStarting = false);
    }
  }

  DocumentExpiryReminder? get expiryReminder {
    for (final reminder
        in wallet
                .reviewedListing
                ?.household
                ?.profile
                .preferences
                ?.expiryReminders ??
            const <DocumentExpiryReminder>[]) {
      if (reminder.documentId == _id(document.documentId)) return reminder;
    }
    return null;
  }

  Future<void> _editExpiry() async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted || !current || wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    final listing = wallet.reviewedListing!;
    final household = listing.household;
    if (household == null) return;
    final action = wallet.beginAction();
    final result = await showDialog<ExpiryReminderEdit>(
      context: context,
      builder: (context) => ValueListenableBuilder<int>(
        valueListenable: revision,
        builder: (context, _, child) => !current
            ? const AlertDialog(content: DocSafeText('Reopen this document'))
            : DocSafeExpiryReminderEditor(
                documentId: _id(document.documentId),
                kind: document.kind,
                revision: revision,
                isCurrent: () => current,
                sourceAssetIds: document.payloadIds.map(_id).toSet(),
                initial: expiryReminder,
              ),
      ),
    );
    if (!mounted ||
        result == null ||
        !current ||
        !wallet.isCurrentAction(action)) {
      return;
    }
    final preferences =
        household.profile.preferences ?? ExperimentalUserPreferences();
    var next = result.reminder == null
        ? preferences.withoutDocument(_id(document.documentId))
        : preferences.withExpiry(result.reminder!);
    bool? firstReminderPermission;
    if (result.reminder?.enabled == true &&
        preferences.expiryReminders.isEmpty &&
        DocSafeReminderNotifications.supported) {
      // The first explicit Save is the contextual notification opt-in. Cancel,
      // merely opening a date editor, and ordinary app launch never prompt.
      firstReminderPermission =
          await DocSafeReminderNotifications.requestPermission();
      if (!mounted || !current || !wallet.isCurrentAction(action)) return;
      next = next.copyWith(
        phoneNotificationsRequested: firstReminderPermission,
      );
    }
    try {
      await wallet.updateHousehold(
        household: household.withProfile(
          household.profile.copyWith(preferences: next),
        ),
        reviewedHead: listing.head,
        action: action,
      );
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context);
        if (firstReminderPermission == false) {
          messenger.showSnackBar(
            const SnackBar(
              content: DocSafeText(
                'Reminder saved in DocSafe. Phone notifications are blocked. Enable them in Preferences.',
              ),
            ),
          );
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: DocSafeText(
              'Reminder changes were not confirmed. Reopen the document before retrying.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _editName() async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!current || wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    final action = wallet.beginAction();
    final value =
        await showModalBottomSheet<
          ({
            String name,
            Set<String> personIds,
            DocumentReminderDraft? reminder,
          })
        >(
          context: context,
          isScrollControlled: true,
          builder: (_) => ExperimentalDocumentRenameSheet(
            wallet: wallet,
            revision: revision,
            action: action,
            initialName: document.name,
            kind: document.kind,
            reminder: expiryReminder?.draft,
            sourceReview:
                expiryReminder?.needsSourceReview(
                  document.payloadIds.map(_id).toSet(),
                ) ??
                false,
            people:
                wallet.reviewedListing?.household?.people ?? {'self': 'Myself'},
            personIds: document.personIds,
          ),
        );
    if (!mounted ||
        value == null ||
        !current ||
        !wallet.isCurrentAction(action)) {
      return;
    }
    try {
      await wallet.renameDocument(
        documentId: document.documentId,
        reviewedHead: widget.reviewedHead,
        name: value.name,
        personIds: value.personIds,
        updateReminder: document.kind.supportsDocumentReminder,
        reminder: value.reminder,
        action: action,
      );
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (_) {
      /* Exact outcome is reconciled through the locked wallet. */
    }
  }

  Future<void> _delete(BuildContext context) async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!context.mounted) return;
    final reviewed = wallet.reviewedListing;
    if (reviewed == null ||
        !current ||
        wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    final action = wallet.beginAction();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => ValueListenableBuilder<int>(
        valueListenable: revision,
        builder: (context, _, child) {
          if (!wallet.isCurrentAction(action) ||
              wallet.phase != ExperimentalWalletPhase.ready) {
            return const AlertDialog(content: DocSafeText('Wallet locked'));
          }
          return AlertDialog(
            title: const DocSafeText('Delete document?'),
            content: const DocSafeText(
              'Remove this document from your wallet?',
            ),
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
          );
        },
      ),
    );
    if (!context.mounted ||
        confirmed != true ||
        !wallet.isCurrentAction(action)) {
      return;
    }
    try {
      await wallet.deleteDocument(
        documentId: document.documentId,
        reviewedHead: reviewed.head,
        action: action,
      );
      if (context.mounted) Navigator.pop(context);
    } catch (_) {
      /* Preserve state; generic lock/reconciliation state is already visible. */
    }
  }

  Future<void> _replace() async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!current ||
        viewStarting ||
        replacementStarting ||
        downloadStarting ||
        widget.replace == null ||
        document.fileCount != 1 ||
        wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    setState(() => replacementStarting = true);
    try {
      final saved = await widget.replace!(scope);
      if (!mounted) return;
      if (saved ||
          wallet.phase != ExperimentalWalletPhase.ready ||
          !listEquals(widget.reviewedHead, wallet.reviewedListing?.head)) {
        if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      } else {
        setState(() => scope = wallet.beginAction());
      }
    } finally {
      if (mounted) setState(() => replacementStarting = false);
    }
  }

  Future<void> _downloadOriginal({bool sharing = false}) async {
    try {
      await waitForProfilePortraits(wallet);
    } catch (_) {
      return;
    }
    if (!mounted) return;
    final callback = sharing ? widget.share : widget.download;
    if (!current ||
        viewStarting ||
        replacementStarting ||
        downloadStarting ||
        callback == null ||
        document.fileCount != 1 ||
        wallet.phase != ExperimentalWalletPhase.ready) {
      return;
    }
    setState(() => downloadStarting = true);
    try {
      await callback(scope);
      if (!mounted) return;
      if (wallet.phase != ExperimentalWalletPhase.ready ||
          !listEquals(widget.reviewedHead, wallet.reviewedListing?.head)) {
        if (ModalRoute.of(context)?.isCurrent == true) Navigator.pop(context);
      } else {
        setState(() => scope = wallet.beginAction());
      }
    } finally {
      if (mounted) setState(() => downloadStarting = false);
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: revision,
    builder: (context, _, child) {
      final visible = current;
      return Scaffold(
        appBar: AppBar(title: const DocSafeText('Document')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: LayoutBuilder(
                builder: (context, constraints) => CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 24, 16, 16),
                      sliver: SliverToBoxAdapter(
                        child: !visible
                            ? DocSafeText(
                                wallet.phase == ExperimentalWalletPhase.ready ||
                                        wallet.phase ==
                                            ExperimentalWalletPhase.working
                                    ? 'Reopen this document'
                                    : 'Wallet locked',
                              )
                            : Text(
                                document.name,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                      ),
                    ),
                    if (visible)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                          child: Column(
                            children: [
                              Expanded(
                                child: Center(
                                  child: DocSafeActionGrid(
                                    width: min(360, constraints.maxWidth - 32),
                                    key: const ValueKey('documentActions'),
                                    children: [
                                      DocSafeIconAction(
                                        icon: Icons.visibility_outlined,
                                        label: 'View',
                                        tooltip: widget.createView == null
                                            ? 'Private viewer not connected'
                                            : 'View document',
                                        onPressed:
                                            widget.createView == null ||
                                                viewStarting ||
                                                replacementStarting ||
                                                downloadStarting ||
                                                wallet.phase !=
                                                    ExperimentalWalletPhase
                                                        .ready ||
                                                document.fileCount != 1
                                            ? null
                                            : () => _view(),
                                      ),
                                      DocSafeIconAction(
                                        icon: Icons.edit_outlined,
                                        label: 'Edit',
                                        tooltip: 'Edit document name',
                                        onPressed:
                                            wallet.phase ==
                                                    ExperimentalWalletPhase
                                                        .ready &&
                                                !viewStarting &&
                                                !replacementStarting &&
                                                !downloadStarting
                                            ? _editName
                                            : null,
                                      ),
                                      DocSafeIconAction(
                                        icon: Icons.share_outlined,
                                        label: 'Share',
                                        tooltip: widget.share == null
                                            ? 'Sharing not connected'
                                            : 'Share document',
                                        onPressed:
                                            widget.share == null ||
                                                viewStarting ||
                                                replacementStarting ||
                                                downloadStarting ||
                                                wallet.phase !=
                                                    ExperimentalWalletPhase
                                                        .ready ||
                                                document.fileCount != 1
                                            ? null
                                            : () => _downloadOriginal(
                                                sharing: true,
                                              ),
                                      ),
                                      DocSafeIconAction(
                                        icon: Icons.download_outlined,
                                        label: 'Download',
                                        tooltip: widget.download == null
                                            ? 'Download not connected'
                                            : 'Download original document',
                                        onPressed:
                                            widget.download == null ||
                                                downloadStarting ||
                                                viewStarting ||
                                                replacementStarting ||
                                                document.fileCount != 1 ||
                                                wallet.phase !=
                                                    ExperimentalWalletPhase
                                                        .ready
                                            ? null
                                            : _downloadOriginal,
                                      ),
                                      DocSafeIconAction(
                                        icon: Icons.delete_outline_rounded,
                                        label: 'Delete',
                                        tooltip: 'Delete document',
                                        onPressed:
                                            wallet.phase ==
                                                    ExperimentalWalletPhase
                                                        .ready &&
                                                !downloadStarting
                                            ? () => _delete(context)
                                            : null,
                                      ),
                                      DocSafeIconAction(
                                        icon: Icons.upload_file_outlined,
                                        label: 'Re-upload',
                                        tooltip: widget.replace == null
                                            ? 'File selection not connected'
                                            : 'Replace document file',
                                        onPressed:
                                            widget.replace != null &&
                                                document.fileCount == 1 &&
                                                wallet.phase ==
                                                    ExperimentalWalletPhase
                                                        .ready &&
                                                !viewStarting &&
                                                !replacementStarting &&
                                                !downloadStarting
                                            ? _replace
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              if (mayOfferExpiryReminder(document.kind)) ...[
                                DocSafeReminderTile(
                                  key: const ValueKey('documentExpiryReminder'),
                                  kind: document.kind,
                                  value: expiryReminder?.draft,
                                  sourceReview:
                                      expiryReminder?.needsSourceReview(
                                        document.payloadIds.map(_id).toSet(),
                                      ) ??
                                      false,
                                  onTap:
                                      wallet.phase ==
                                              ExperimentalWalletPhase.ready &&
                                          !viewStarting &&
                                          !downloadStarting &&
                                          !replacementStarting
                                      ? _editExpiry
                                      : null,
                                ),
                              ],
                              const SizedBox(height: 16),
                              Text(
                                interfaceStrings(context)
                                    .encryptedFileCount(document.fileCount),
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Align(
                                alignment: Alignment.centerRight,
                                child: DocSafeRecordDates(
                                  created: document.createdAtUtc,
                                  updated: document.updatedAtUtc,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
