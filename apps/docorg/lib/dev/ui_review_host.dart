import '../l10n/interface_text.dart';

// Browser/mobile UI review only. No real provider, hardware key or persistence.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:vault_core/experimental_account_session.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_original_file_hint.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_user_original_download.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';

import 'enrolled_wallet_page.dart';
import 'original_download_services.dart';
import 'ui_review_adapters.dart';
import '../main.dart' show accent, ink;

class UiReviewHost extends StatefulWidget {
  const UiReviewHost({super.key});
  @override
  State<UiReviewHost> createState() => _UiReviewHostState();
}

class _UiReviewHostState extends State<UiReviewHost> {
  late final UiReviewRootPort port = UiReviewRootPort(
    confirmUnlock: _unlock,
    cancelUnlock: _cancelUnlock,
  );
  ExperimentalWalletController? wallet;
  Uint8List? sample;
  String? problem;
  bool ready = false, disposed = false;
  DialogRoute<bool>? authRoute, sourceRoute, targetRoute;
  Future<bool?>? authResult, sourceResult, targetResult;
  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    try {
      sample = await _sampleImage();
      if (disposed) return;
      await prepareSyntheticDeviceEnrollment(
        port: port,
        registerKeyRevocation: (_) {},
      );
      if (disposed) return;
      final controller = ExperimentalWalletController(
        locator: port.enrollmentId,
        createPort: () => port,
      );
      wallet = controller;
      await controller.unlock();
      final household = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(
          preferredName: 'Aarav Example',
          officialName: 'Aarav Example',
          languageTag: 'en',
        ),
        members: [
          ExperimentalFamilyMember(id: 'sample-anaya', name: 'Anaya Example'),
        ],
      );
      await controller.updateHousehold(
        household: household,
        reviewedHead: controller.reviewedListing!.head,
        action: controller.beginAction(),
      );
      for (final entry in [
        ('Sample passport', ExperimentalDocumentKind.passport, {'self'}),
        (
          'Family insurance',
          ExperimentalDocumentKind.insurance,
          {'self', 'sample-anaya'},
        ),
        (
          'Sample flight ticket',
          ExperimentalDocumentKind.flights,
          {'self', 'sample-anaya'},
        ),
      ]) {
        if (disposed) return;
        await controller.importDocument(
          plaintext: Stream.value(sample!),
          sourceDisplayName: '${entry.$1}.png',
          friendlyName: entry.$1,
          kind: entry.$2,
          personIds: entry.$3,
          knownPeople: household.personIds,
        );
      }
      final today = ReminderDay.fromDate(DateTime.now());
      final reminders = <DocumentExpiryReminder>[
        for (final doc in controller.documents.where(
          (d) => d.kind != ExperimentalDocumentKind.flights,
        ))
          DocumentExpiryReminder.fromDraft(
            documentId: doc.documentId
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join(),
            sourceAssetIds: doc.payloadIds.map(
              (id) => id.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
            ),
            draft: DocumentReminderDraft(
              date: today.addDays(
                doc.kind == ExperimentalDocumentKind.passport ? 30 : 3,
              ),
              leadDays: 1,
            ),
          ),
      ];
      await controller.updateHousehold(
        household: household.withProfile(
          household.profile.copyWith(
            preferences: ExperimentalUserPreferences(
              backupReminder: BackupReminderFrequency.monthly,
              remindersEnabledAtUtc: DateTime.now().toUtc().subtract(
                const Duration(days: 40),
              ),
              expiryReminders: reminders,
            ),
          ),
        ),
        reviewedHead: controller.reviewedListing!.head,
        action: controller.beginAction(),
      );
      await controller.putTrip(
        trip: ExperimentalPrivateTrip(
          id: 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa01',
          name: 'Sample Kerala trip',
          createdAtUtc: DateTime.utc(2026, 11, 1),
          updatedAtUtc: DateTime.utc(2026, 11, 1),
          travelerIds: {'self', 'sample-anaya'},
          schedule: ExperimentalTripSchedule(
            start: today.addDays(7),
            end: today.addDays(12),
            remindBeforeDays: 1,
          ),
          tasks: [
            ExperimentalTripTask(
              id: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb01',
              title: 'Collect the visa',
              reminder: DocumentReminderDraft(date: today, leadDays: 0),
            ),
            ExperimentalTripTask(
              id: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb02',
              title: 'Exchange currency',
              reminder: DocumentReminderDraft(
                date: today.addDays(2),
                leadDays: 0,
              ),
            ),
            ExperimentalTripTask(
              id: 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb03',
              title: 'Confirm the stay',
              completed: true,
            ),
          ],
          documentIds: {
            for (final doc in controller.documents)
              if (doc.kind != ExperimentalDocumentKind.passport)
                doc.documentId
                    .map((b) => b.toRadixString(16).padLeft(2, '0'))
                    .join(),
          },
        ),
        reviewedHead: controller.reviewedListing!.head,
        action: controller.beginAction(),
      );
      port.authenticate = true;
      if (mounted && !disposed) setState(() => ready = true);
    } catch (_) {
      if (mounted && !disposed) {
        setState(
          () => problem = 'UI review could not start. Refresh to retry.',
        );
      }
    } finally {
      if (disposed) {
        await wallet?.dispose();
        port.destroy();
      }
    }
  }

  Future<bool?> _dialog(
    String title,
    Widget content,
    String accept,
    void Function(DialogRoute<bool>, Future<bool?>) own,
  ) {
    if (!mounted || disposed) return Future.value(false);
    final navigator = Navigator.of(context);
    final route = DialogRoute<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: content,
        actions: [
          TextButton(
            onPressed: () => navigator.pop(false),
            child: const DocSafeText('Cancel'),
          ),
          TextButton(onPressed: () => navigator.pop(true), child: Text(accept)),
        ],
      ),
    );
    final result = navigator.push<bool>(route);
    own(route, result);
    return result;
  }

  Future<bool> _unlock() async =>
      await _dialog(
        'Preview unlock',
        const DocSafeText(
          'Simulated authentication for fictional data. No biometric or device credential is checked.',
        ),
        'Unlock preview',
        (route, result) {
          authRoute = route;
          authResult = result;
        },
      ) ??
      false;
  Future<void> _cancelUnlock() async {
    final route = authRoute;
    if (route != null && route.isActive) {
      route.navigator?.removeRoute<bool>(route, false);
    }
    await authResult;
  }

  Future<bool> _account(ExperimentalAccountProvider provider) async =>
      await _dialog(
        'Preview ${provider.name} account',
        const DocSafeText(
          'This opens a fictional profile. No Google or Apple account is contacted or signed in.',
        ),
        'Use preview account',
        (_, _) {},
      ) ??
      false;
  Future<ExperimentalIntakeSource?> _pick(ExperimentalIntakeRoute route) async {
    final captured = route == ExperimentalIntakeRoute.capture;
    final selected = await _dialog(
      captured ? 'Sample camera capture' : 'Select a sample',
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.memory(sample!, width: 260),
          const SizedBox(height: 12),
          DocSafeText(
            captured
                ? 'The camera is simulated here. Use this fictional image to review the upload flow.'
                : 'Use this fictional image. Real-file selection is tested separately on Android.',
          ),
        ],
      ),
      captured ? 'Use sample photo' : 'Use sample document',
      (owned, result) {
        sourceRoute = owned;
        sourceResult = result;
      },
    );
    if (selected != true) return null;
    return UiReviewIntakeSource(
      captured ? 'Sample capture.png' : 'Sample selected document.png',
      sample!,
    );
  }

  Future<void> _cancelSource() async {
    final route = sourceRoute;
    if (route != null && route.isActive) {
      route.navigator?.removeRoute<bool>(route, false);
    }
    await sourceResult;
  }

  Future<ExperimentalUserOriginalTarget?> _chooseTarget(
    ExperimentalOriginalFileHint hint,
    void Function(ExperimentalUserOriginalTarget) register,
  ) async {
    final target = UiReviewOriginalTarget(wallet!);
    register(target);
    final chosen = await _dialog(
      'Preview destination',
      Text(
        'Save ${hint.displayName} to the preview folder. This review does not create a file on your computer.',
      ),
      'Use preview folder',
      (route, result) {
        targetRoute = route;
        targetResult = result;
      },
    );
    return chosen == true ? target : null;
  }

  Future<void> _cancelTarget() async {
    final route = targetRoute;
    if (route != null && route.isActive) {
      route.navigator?.removeRoute<bool>(route, false);
    }
    await targetResult;
  }

  Future<void> _foreground() async {
    // Flutter preview dialogs stay inside this app; no external Activity/chooser.
    if (!mounted || disposed) throw StateError('Preview closed');
  }

  @override
  void dispose() {
    disposed = true;
    unawaited(() async {
      try {
        await wallet?.dispose();
      } finally {
        port.destroy();
      }
    }());
    sample?.fillRange(0, sample!.length, 0);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return Scaffold(
        body: Center(
          child: problem == null
              ? const CircularProgressIndicator()
              : Text(problem!),
        ),
      );
    }
    return ExperimentalEnrolledWalletPage(
      showDevelopmentNotice: false,
      key: ObjectKey(wallet),
      controller: wallet!,
      authenticationOwnsFocus: () => port.authenticating,
      privateViewFactory: UiReviewPrivateView.new,
      accountAdapters: {
        for (final provider in ExperimentalAccountProvider.values)
          provider: UiReviewAccountAdapter(provider, _account),
      },
      pickSource: _pick,
      cancelSourceSelection: _cancelSource,
      waitForSourceForeground: _foreground,
      sourceIntakeAvailable: true,
      shareServices: ExperimentalOriginalDownloadServices(
        chooseTarget: (hint, register) async {
          final target = UiReviewOriginalTarget(wallet!);
          register(target);
          return target;
        },
        cancelSelection: () async {},
        waitForForeground: _foreground,
        publish: () async {
          await _dialog(
            'Share preview',
            const DocSafeText(
              'On Android this opens the system app chooser. This browser review simulates the handoff and sends no file.',
            ),
            'Done',
            (_, _) {},
          );
        },
      ),
      originalDownloadServices: ExperimentalOriginalDownloadServices(
        chooseTarget: _chooseTarget,
        cancelSelection: _cancelTarget,
        waitForForeground: _foreground,
      ),
    );
  }
}

Future<Uint8List> _sampleImage() async {
  final recorder = ui.PictureRecorder();
  // Use one owned recorder; no screenshot, user image or downloaded asset.
  final drawing = Canvas(recorder);
  drawing.drawRect(
    const Rect.fromLTWH(0, 0, 720, 420),
    Paint()..color = const Color(0xFFF4F0E7),
  );
  drawing.drawRect(const Rect.fromLTWH(0, 0, 720, 98), Paint()..color = ink);
  drawing.drawRect(const Rect.fromLTWH(0, 98, 720, 5), Paint()..color = accent);
  void text(String value, double x, double y, double size, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: TextStyle(
          fontSize: size,
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 650);
    painter.paint(drawing, Offset(x, y));
    painter.dispose();
  }

  text('DocSafe · Sample document', 34, 28, 28, Colors.white);
  text('Aarav Example', 34, 145, 29, ink);
  text('Reference: SAMPLE-2026', 34, 205, 21, ink);
  text('Fictional image for UI review', 34, 250, 21, ink);
  text(
    'NOT A REAL ID · DO NOT USE REAL DOCUMENTS',
    34,
    350,
    17,
    const Color(0xFF8B452D),
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(720, 420);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('Preview image unavailable');
    return Uint8List.fromList(
      bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  } finally {
    image.dispose();
    picture.dispose();
  }
}
