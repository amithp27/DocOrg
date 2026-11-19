import 'l10n/interface_text.dart';

// Separate generated-data target. Launch through CatalogBridgeProbeActivity;
// normal main.dart remains the fictional preview with real intake disabled.
import 'dart:async';
import 'dart:typed_data';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_enrollment_publication.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';
import 'package:vault_crypto/experimental_wallet_creation.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_user_backup.dart';
import 'package:vault_crypto/experimental_user_restore.dart';
import 'package:vault_crypto/experimental_local_repair_input.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_password_backup_input.dart';
import 'package:vault_crypto/experimental_password_backup_target.dart';

import 'dev/password_backup_key_source.dart';
import 'dev/password_backup_setup.dart';

import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_media.dart';

import 'dev/experimental_android_document_source.dart';
import 'dev/experimental_android_persistent_index.dart';
import 'dev/experimental_android_selection_discovery.dart';

import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'dev/experimental_android_private_view.dart';
import 'dev/experimental_android_recovery_files.dart';
import 'dev/experimental_android_archive_destination.dart';
import 'dev/experimental_android_archive_handoff.dart';
import 'dev/experimental_android_restore_files.dart';
import 'dev/experimental_android_local_repair.dart';
import 'dev/android_original_download_services.dart';
import 'dev/recovery_page.dart';
import 'dev/wallet_creation_page.dart';

import 'dev/enrolled_wallet_page.dart';
import 'dev/experimental_android_root_custody.dart';
import 'dev/experimental_android_ciphertext_store.dart';
import 'main.dart' show DocSafeApp, DocSafeIconAction, muted;

void main() =>
    runApp(const DocSafeApp(home: ExperimentalExistingWalletEntry()));

class ExperimentalExistingWalletEntry extends StatefulWidget {
  const ExperimentalExistingWalletEntry({super.key});
  @override
  State<ExperimentalExistingWalletEntry> createState() =>
      _ExistingWalletState();
}

class _ExistingWalletState extends State<ExperimentalExistingWalletEntry>
    with WidgetsBindingObserver {
  List<String>? _enrollments;
  static const _pagedPilot = bool.fromEnvironment(
    'DOCSAFE_PAGED_STORAGE_PILOT',
  );
  // Process-local completed intent, retained until preference publication is
  // verified. Process death before first unlock still needs durable intent work.
  static String? _heldRestoredLocator;
  bool _failed = false, _discovering = false;
  int _discoveryGeneration = 0;
  Uint8List? _selection;
  ExperimentalPendingWalletSelection? _pendingHint, _liveHint;
  bool _reviewKeptWallets = false;
  static _PreferredWalletMetadata? _retainedPendingMetadata;
  _PreferredWalletMetadata? _pendingDiscovery;
  String? _hintTarget, _selectionGuidance;
  ExperimentalAndroidSelectionDiscovery? _discovery;
  bool _unsupportedFormat = false;
  bool _discoverAfterCreationCleanup = false;
  String? _creationGuidance;
  ExperimentalWalletController? _controller;
  ExperimentalAndroidRootCustody? _custody;
  ExperimentalAndroidRootCustody? _restoreCustody;
  Completer<void>? _foregroundReady;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ExperimentalWalletCreationPage.creationChanges.addListener(
      _creationChanged,
    );
    unawaited(_discover());
  }

  Future<Uint8List?> _readPilotSelection() async {
    await ExperimentalAndroidSelectionDiscovery.retryRetainedCleanup();
    if (!mounted) throw StateError('Wallet discovery entry closed');
    final owner = ExperimentalAndroidSelectionDiscovery();
    _discovery = owner; // Reachable before any native metadata IO.
    try {
      await owner.retryCleanup();
      if (!mounted) throw StateError('Wallet discovery entry closed');
      return await owner.read();
    } finally {
      await owner.close(); // Failure stays in static retained owner for retry.
      if (identical(_discovery, owner)) _discovery = null;
    }
  }

  Future<ExperimentalPendingWalletSelection?> _readPendingPilot() async {
    final old = _retainedPendingMetadata;
    if (old != null) {
      await old.close();
      if (identical(old, _retainedPendingMetadata)) {
        _retainedPendingMetadata = null;
      }
    }
    final owner = _PreferredWalletMetadata(ExperimentalAndroidRootCustody());
    _retainedPendingMetadata = owner;
    _pendingDiscovery = owner; // Before metadata IO, retained on failed close.
    try {
      final raw = await owner.readPending();
      return raw == null
          ? null
          : ExperimentalPendingWalletSelection.decode(raw);
    } finally {
      await owner.close();
      if (identical(owner, _retainedPendingMetadata)) {
        _retainedPendingMetadata = null;
      }
      if (identical(owner, _pendingDiscovery)) _pendingDiscovery = null;
    }
  }

  _PendingEnrollmentHook _publicationHook(
    ExperimentalAndroidRootCustody custody,
    ExperimentalPendingWalletSelectionKind kind,
  ) => _PendingEnrollmentHook(
    custody,
    kind,
    onKnown: (hint) {
      _liveHint = hint;
    },
  );

  Future<void> _reviewPendingWallet() async {
    final hint = _pendingHint;
    if (hint == null || _discovering) return;
    final locator = hint.locator
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    if (_enrollments?.contains(locator) != true) {
      setState(
        () => _selectionGuidance = 'This recovery has not finished publishing its wallet. Your files were kept. Use recovery or keep the current wallet.',
      );
      return;
    }
    _hintTarget = null; // Explicit review only; authentication/confirmation still required.
    _select(
      locator,
      preferenceKind: hint.kind == ExperimentalPendingWalletSelectionKind.create
          ? ExperimentalWalletSelectionKind.create
          : ExperimentalWalletSelectionKind.restore,
      pendingHint: hint,
      coldReview: true,
    );
  }

  Future<void> _returnToPendingChoices() async {
    final controller = _controller;
    if (controller == null || _pendingHint == null || _discovering) return;
    setState(() => _discovering = true);
    try {
      // Keep the exact controller reachable until its opening/confirmation,
      // metadata, store and Root owners have all joined. No selection mutation.
      await controller.dispose();
      await _custody?.close();
      await _restoreCustody?.close();
      if (!mounted || !identical(_controller, controller)) return;
      setState(() {
        _controller = null;
        _custody = null;
        _restoreCustody = null;
        _hintTarget = null;
        _failed = false;
        _selectionGuidance = null;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _selectionGuidance = 'Wallet review cleanup is still pending. Your choice and files were kept. Retry Back to wallet choices.',
        );
      }
    } finally {
      if (mounted) setState(() => _discovering = false);
    }
  }

  Future<void> _keepCurrentWallet() async {
    final hint = _pendingHint;
    if (hint == null || _discovering) return;
    setState(() => _discovering = true);
    _PreferredWalletMetadata? owner;
    try {
      final previous = _retainedPendingMetadata;
      if (previous != null) {
        await previous.close();
        if (identical(previous, _retainedPendingMetadata)) {
          _retainedPendingMetadata = null;
        }
      }
      owner = _PreferredWalletMetadata(ExperimentalAndroidRootCustody());
      _retainedPendingMetadata = owner;
      _pendingDiscovery = owner;
      final actual = await owner.readPending();
      if (actual == null || !listEquals(actual, hint.encode())) {
        throw StateError('Pending review changed');
      }
      try {
        await owner.clearPending(hint.encode());
      } catch (_) {
        if (await owner.readPending() != null) rethrow;
      }
      final selection = await owner.read();
      await owner.close();
      if (!mounted) return;
      setState(() {
        _pendingHint = null;
        _liveHint = null;
        _heldRestoredLocator = null;
        _selection = selection;
        _hintTarget = null;
        _reviewKeptWallets = true;
        _selectionGuidance = 'The other wallet and its files were kept. You can review saved wallets at any time.';
        _failed = false;
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _selectionGuidance = 'The saved choice could not be confirmed. Both wallets were kept. Retry review.',
        );
      }
    } finally {
      try {
        await owner?.close();
        if (identical(_retainedPendingMetadata, owner)) {
          _retainedPendingMetadata = null;
        }
        if (identical(_pendingDiscovery, owner)) _pendingDiscovery = null;
      } catch (_) {
        /* Exact metadata owner stays retained for retry. */
      }
      if (mounted) setState(() => _discovering = false);
    }
  }

  Future<void> _reviewSavedWallets() async {
    try {
      final entries = _enrollments;
      if (entries == null || _discovering) return;
      final chosen = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('Review saved wallets'),
          content: const Text(
            'Unlock a wallet to review its name and document count. No files will be deleted.',
          ),
          actions: [
            for (var i = 0; i < entries.length; i++)
              TextButton(
                onPressed: () => Navigator.of(context).pop(entries[i]),
                child: Text('Wallet ${i + 1}'),
              ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      );
      if (chosen == null || !mounted) return;
      await _controller?.dispose();
      await _restoreCustody?.close();
      if (!mounted) return;
      final selection = await _readPilotSelection();
      final hint = await _readPendingPilot();
      if (!mounted) return;
      setState(() {
        _controller = null;
        _custody = null;
        _restoreCustody = null;
        _selection = selection;
        _pendingHint = hint;
        _hintTarget = null;
      });
      // A newly discovered unresolved hint returns to explicit choices. It must
      // never redirect an old-wallet selection straight back into target review.
      if (hint != null) return;
      final selected = selection == null
          ? null
          : ExperimentalWalletSelection.inspect(selection).target.locator
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join();
      _select(
        chosen,
        preferenceKind: selected == chosen
            ? null
            : ExperimentalWalletSelectionKind.restore,
        coldReview: selected != chosen,
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _selectionGuidance = 'Wallet review could not finish. All files were kept. Retry review or recovery.',
        );
      }
    }
  }

  Future<void> _discover() async {
    if (!mounted || _discovering) return;
    final generation = ++_discoveryGeneration;
    setState(() {
      _discovering = true;
      _failed = false;
      _unsupportedFormat = false;
      _selectionGuidance = null;
    });
    try {
      final selection = _pagedPilot ? await _readPilotSelection() : null;
      final pendingHint = _pagedPilot ? await _readPendingPilot() : null;
      if (!mounted || generation != _discoveryGeneration) return;
      final entryRead = ExperimentalAndroidRootCustody.listEnrollments();
      final entries = _pagedPilot
          ? await entryRead.timeout(const Duration(seconds: 6))
          : await entryRead;
      if (!mounted || generation != _discoveryGeneration) return;
      final optionRead = ExperimentalAndroidCiphertextStore.probeOptions();
      final options = _pagedPilot
          ? await optionRead.timeout(const Duration(seconds: 6))
          : await optionRead;
      if (!mounted || generation != _discoveryGeneration) return;
      if (entries == null) {
        throw const FormatException('Missing enrollment discovery');
      }
      final requested = options?['enrollment'];
      final held = _pagedPilot ? _heldRestoredLocator : null;
      if (pendingHint == null &&
          held != null &&
          requested != null &&
          held != requested) {
        throw const FormatException('Explicit restore choice conflict');
      }
      final chosen = pendingHint == null
          ? experimentalSelectionHintLocator(
              enrollments: entries,
              requested: held ?? requested,
              selection: selection,
            )
          : null;
      setState(() {
        _enrollments = List.unmodifiable(entries);
        _selection = selection == null ? null : Uint8List.fromList(selection);
        _pendingHint = pendingHint;
        _hintTarget = selection == null ? null : chosen;
        _discovering = false;
      });
      if (ExperimentalWalletCreationPage.hasPendingCreation) return;
      if (chosen != null) _select(chosen);
    } catch (error) {
      if (mounted && generation == _discoveryGeneration) {
        setState(() {
          _failed = true;
          if (_pagedPilot && _heldRestoredLocator != null) _selectionGuidance = 'The restored wallet was kept separately. The saved selection still names another wallet.';
          _unsupportedFormat =
              error is ExperimentalUnsupportedStorageFormat ||
              error is ExperimentalUnsupportedWalletSelectionFormat;
        });
      }
    } finally {
      if (mounted && generation == _discoveryGeneration) {
        setState(() => _discovering = false);
      }
    }
  }

  Future<void> _foreground() async {
    if (!mounted) throw StateError('Wallet view closed');
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      return;
    }
    final ready = Completer<void>();
    _foregroundReady = ready;
    try {
      await ready.future.timeout(const Duration(seconds: 10));
    } finally {
      if (identical(_foregroundReady, ready)) _foregroundReady = null;
    }
  }

  void _select(
    String locator, {
    ExperimentalWalletSelectionKind? preferenceKind,
    ExperimentalPendingWalletSelection? pendingHint,
    bool coldReview = false,
  }) {
    if (_controller != null || _discovering) return;
    if (_pagedPilot && _hintTarget != null && locator != _hintTarget) {
      setState(() {
        _failed = true;
        _selectionGuidance = 'The saved wallet selection names another wallet. Your files were kept.';
      });
      return;
    }
    final frozenSelection = _selection == null
        ? null
        : Uint8List.fromList(_selection!);
    final priorTarget = frozenSelection == null
        ? null
        : ExperimentalWalletSelection.inspect(frozenSelection).target;
    final alreadySelected =
        pendingHint != null &&
        priorTarget != null &&
        listEquals(priorTarget.locator, pendingHint.locator) &&
        listEquals(priorTarget.storeId, pendingHint.storeId) &&
        listEquals(priorTarget.enrollmentSha256, pendingHint.enrollmentSha256);
    // An explicit new-wallet replacement uses RESTORE journal semantics (opaque
    // predecessor, no inherited old-root guards). Its CREATE hint still forces
    // the private verifier to require empty genesis.
    final replacingNewWallet =
        preferenceKind == ExperimentalWalletSelectionKind.create &&
        frozenSelection != null &&
        !alreadySelected;
    final publicationKind = replacingNewWallet
        ? ExperimentalWalletSelectionKind.restore
        : preferenceKind;
    final needsConfirmation =
        (coldReview || replacingNewWallet) && !alreadySelected;
    final confirmation = _PendingWalletConfirmation(
      () => context,
      newWallet: replacingNewWallet,
    );
    Uint8List? knownPreference;
    late final ExperimentalWalletController controller;
    controller = ExperimentalWalletController(
      locator: locator,
      createSelectionGuard: _pagedPilot
          ? () {
              // A completed explicit restore establishes a new trust anchor. The old
              // journal is only a predecessor hash, never this target's unlock guard.
              final raw =
                  knownPreference ??
                  (preferenceKind == null || alreadySelected
                      ? frozenSelection
                      : null);
              return raw == null
                  ? null
                  : experimentalAndroidSelectionGuard(raw);
            }
          : null,
      preferencePublication: !_pagedPilot || preferenceKind == null
          ? null
          : ExperimentalWalletPreferencePublication(
              kind: publicationKind!,
              pendingHint: pendingHint,
              alreadySelected: alreadySelected,
              confirmUseWallet: needsConfirmation ? confirmation.ask : null,
              cancelConfirmation: needsConfirmation
                  ? confirmation.cancel
                  : null,
              createPorts: () {
                final custody = _custody;
                if (!mounted ||
                    custody == null ||
                    !identical(_controller, controller) ||
                    (custody.enrollmentId != null &&
                        custody.enrollmentId != locator)) {
                  throw StateError('Exact preference custody unavailable');
                }
                return experimentalAndroidPreferredWalletPorts(custody);
              },
              onPublished: (raw) {
                knownPreference = Uint8List.fromList(raw);
                if (!mounted || !identical(_controller, controller)) {
                  throw StateError('Preference view replaced');
                }
                setState(() {
                  _selection = Uint8List.fromList(raw);
                  _hintTarget = locator;
                  _heldRestoredLocator = null;
                  _pendingHint = null;
                  _liveHint = null;
                  _selectionGuidance = null;
                });
              },
            ),
      enableAppend: const bool.fromEnvironment('DOCSAFE_PAGED_STORAGE_PILOT'),
      createPersistentIndex:
          const bool.fromEnvironment('DOCSAFE_PERSISTENT_INDEX_PILOT')
          ? () {
              final store = _custody?.storeId;
              if (store == null) {
                throw StateError('Index requires an authenticated store');
              }
              return ExperimentalAndroidPersistentIndex(
                enrollment: locator,
                storeId: store,
              );
            }
          : null,
      createPort: () {
        final custody = ExperimentalAndroidRootCustody(
          waitForForeground: _foreground,
        );
        _custody = custody;
        return custody;
      },
    );
    setState(() => _controller = controller);
  }

  Future<void> _importGenerated(
    ExperimentalDocumentIntakeMetadata metadata,
    ExperimentalWalletAction action,
    Uint8List reviewedHead,
  ) async {
    final controller = _controller!, custody = _custody;
    controller.requireAction(action);
    final store = custody?.storeId;
    if (store == null) {
      throw StateError('No authenticated source/store binding');
    }
    ExperimentalAndroidDocumentSource? source;
    var cancelled = false;
    Future<void> closeInput() async {
      cancelled = true;
      await source?.close();
    }

    Stream<Uint8List> input() async* {
      source = await ExperimentalAndroidDocumentSource.generatedImage();
      if (cancelled) throw StateError('Generated input revoked');
      controller.requireAction(action);
      yield* source!.read(enrollment: controller.locator, storeId: store);
    }

    try {
      await controller.importDocument(
        action: action,
        reviewedHead: reviewedHead,
        plaintext: input(),
        sourceDisplayName: 'Generated camera image',
        friendlyName: metadata.friendlyName,
        customTypeName: metadata.customTypeName,
        reminder: metadata.reminder,
        kind: metadata.kind,
        personIds: metadata.personIds,
        knownPeople:
            controller.reviewedListing?.household?.personIds ?? {'self'},
        cancelSource: closeInput,
      );
    } finally {
      await source?.close();
    }
  }

  Future<ExperimentalIntakeSource?> _pickSource(
    ExperimentalIntakeRoute route,
  ) async {
    final controller = _controller;
    final expectedStore = _custody?.storeId;
    if (!mounted || controller == null || expectedStore == null) {
      throw StateError('No selected source wallet');
    }
    final source = route == ExperimentalIntakeRoute.select
        ? await ExperimentalAndroidDocumentSource.select()
        : await ExperimentalAndroidDocumentSource.capture();
    if (source == null) return null;
    return _AndroidIntakeSource(source, () {
      // Resolve only after returning to the app and authenticating again.
      final custody = _custody, store = custody?.storeId;
      if (!mounted ||
          !identical(_controller, controller) ||
          custody?.enrollmentId != controller.locator ||
          store == null ||
          !listEquals(store, expectedStore) ||
          !{
            ExperimentalWalletPhase.ready,
            ExperimentalWalletPhase.working,
          }.contains(controller.phase)) {
        throw StateError('No authenticated source/store binding');
      }
      return source.read(enrollment: controller.locator, storeId: store);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _foregroundReady?.isCompleted == false) {
      _foregroundReady!.complete();
    }
  }

  ExperimentalRecoveryFileScope? _recoveryScope(
    ExperimentalWalletController controller,
  ) {
    final store = _custody?.storeId;
    if (!mounted ||
        !identical(_controller, controller) ||
        store == null ||
        !{
          ExperimentalWalletPhase.ready,
          ExperimentalWalletPhase.working,
        }.contains(controller.phase)) {
      return null;
    }
    return (enrollment: controller.locator, store: store);
  }

  DocSafePasswordBackupSetup? _passwordSetup;

  Future<bool> _setBackupPassword(
    ExperimentalWalletController controller,
    VoidCallback changed,
  ) {
    if (_passwordSetup?.isBusy ?? false) {
      throw StateError('Finish password setup cleanup first');
    }
    final setup = _passwordSetup = DocSafePasswordBackupSetup(
      wallet: controller,
      context: () => context,
      isCurrent: () => mounted && identical(_controller, controller),
      changed: changed,
    );
    return setup.start();
  }

  ExperimentalUserBackup _createBackup(
    ExperimentalWalletController controller,
    void Function() changed,
  ) {
    ExperimentalAndroidArchiveDestination? prepared;
    DocSafePasswordBackupKeySource? passwordSource;
    final protectedHeader = controller
        .reviewedListing
        ?.recovery
        ?.activePasswordRegistration
        ?.passwordBackupHeader;
    if (protectedHeader == null) {
      throw StateError('Set a backup password first');
    }
    ExperimentalRecoveryFileScope scope() =>
        _recoveryScope(controller) ??
        (throw StateError('No authenticated backup store'));
    bool current() => mounted && identical(_controller, controller);
    return ExperimentalUserBackup(
      reauthenticate: false,
      wallet: controller,
      chooseTarget: () async {
        final target = await ExperimentalAndroidArchiveTarget.choose(
          isCurrent: current,
          passwordFile: true,
        );
        return target == null
            ? null
            : ExperimentalPasswordBackupTarget(
                target: _AndroidUserBackupTarget(target, scope),
                header: protectedHeader,
              );
      },
      chooseKey: () async => passwordSource = DocSafePasswordBackupKeySource(
        context: () => context,
        isCurrent: current,
        readHint: () async =>
            ExperimentalPasswordBackupHeader.inspect(protectedHeader).text,
        unlock: (password) async {
          final codec = await ExperimentalPasswordBackupHeader.create();
          return codec.open(
            encoded: protectedHeader,
            password: password,
            checkActive: () {
              if (!current()) throw StateError('Backup revoked');
            },
          );
        },
      ),
      cancelTargetSelection: ExperimentalAndroidArchiveTarget.cancelSelection,
      cancelKeySelection: () => passwordSource?.interrupt() ?? Future.value(),
      waitForForeground: _foreground,
      createPrivateDestination: ({required isCurrent, required registerOwner}) {
        final binding = scope();
        return ExperimentalAndroidArchiveDestination.create(
          enrollment: binding.enrollment,
          storeId: binding.store,
          isCurrent: isCurrent,
          registerOwner: (owner) {
            prepared = owner;
            registerOwner(owner);
          },
        );
      },
      createPublishedSource:
          ({required receipt, required isCurrent, required registerOwner}) {
            final binding = scope(), archive = prepared?.archiveId;
            if (archive == null) {
              throw StateError('Exact prepared backup unavailable');
            }
            return ExperimentalAndroidPublishedArchiveSource.create(
              enrollment: binding.enrollment,
              storeId: binding.store,
              archiveId: archive,
              length: receipt.bytes,
              isCurrent: isCurrent,
              registerOwner: registerOwner,
            );
          },
      onChanged: changed,
    );
  }

  ExperimentalUserRestore _createRestore(
    ExperimentalWalletController? controller,
    VoidCallback changed,
  ) {
    bool current() => mounted && identical(_controller, controller);
    final inputs = ExperimentalAndroidRestoreFiles(
      isCurrent: current,
      archiveOnly: true,
    );
    ExperimentalPasswordBackupInput? input;
    DocSafePasswordBackupKeySource? key;
    return ExperimentalUserRestore(
      archiveFirst: true,
      lockAfterSelection: true,
      lockExistingWallet: () => controller?.lock() ?? Future.value(),
      chooseArchive: () async {
        final selected = await inputs.chooseArchive();
        if (selected == null) return null;
        if (!current()) throw StateError('Restore selection revoked');
        return input = await ExperimentalPasswordBackupInput.create(
          source: selected,
          checkActive: () {
            if (!current()) throw StateError('Restore revoked');
          },
        );
      },
      chooseKey: () async {
        final selected = input ?? (throw StateError('Select backup first'));
        return key = DocSafePasswordBackupKeySource(
          context: () => context,
          isCurrent: current,
          readHint: () async => (await selected.inspect()).text,
          unlock: selected.unlock,
          interruptInput: selected.interrupt,
        );
      },
      cancelKeySelection: () => key?.interrupt() ?? Future.value(),
      cancelArchiveSelection: () =>
          input?.close() ?? inputs.cancelArchiveSelection(),
      waitForForeground: _foreground,
      isCurrent: current,
      createPublicationHook: !_pagedPilot
          ? null
          : (port) {
              if (port is! ExperimentalAndroidRootCustody) {
                throw StateError('Fresh native custody required');
              }
              return _publicationHook(
                port,
                ExperimentalPendingWalletSelectionKind.restore,
              );
            },
      createFreshPort: () => _restoreCustody = ExperimentalAndroidRootCustody(
        createEnrollment: true,
        waitForForeground: _foreground,
      ),
      onChanged: changed,
    );
  }

  ExperimentalUserRestore _createLegacyRestore(
    ExperimentalWalletController? controller,
    void Function() changed,
  ) {
    bool current() => mounted && identical(_controller, controller);
    final inputs = ExperimentalAndroidRestoreFiles(isCurrent: current);
    return ExperimentalUserRestore(
      lockAfterSelection: true,
      lockExistingWallet: () => controller?.lock() ?? Future.value(),
      chooseKey: inputs.chooseKey,
      chooseArchive: inputs.chooseArchive,
      cancelKeySelection: inputs.cancelKeySelection,
      cancelArchiveSelection: inputs.cancelArchiveSelection,
      waitForForeground: _foreground,
      isCurrent: current,
      createPublicationHook: !_pagedPilot
          ? null
          : (port) {
              if (port is! ExperimentalAndroidRootCustody) {
                throw StateError('Fresh native custody required');
              }
              return _publicationHook(
                port,
                ExperimentalPendingWalletSelectionKind.restore,
              );
            },
      createFreshPort: () => _restoreCustody = ExperimentalAndroidRootCustody(
        createEnrollment: true,
        waitForForeground: _foreground,
      ),
      onChanged: changed,
    );
  }

  ExperimentalUserRestore _createRepair(
    ExperimentalWalletController controller,
    void Function() changed,
  ) {
    bool current() => mounted && identical(_controller, controller);
    final key = ExperimentalAndroidRestoreFiles(
      isCurrent: current,
      keyOnly: true,
    );
    ExperimentalAndroidLocalRepairSource? native;
    ExperimentalLocalRepairArchiveInput? local;
    return ExperimentalUserRestore(
      lockExistingWallet: controller.lock,
      chooseKey: key.chooseKey,
      chooseArchive: () async {
        final source = native = ExperimentalAndroidLocalRepairSource(
          isCurrent: current,
        );
        await source.open(controller.locator);
        return local = ExperimentalLocalRepairArchiveInput(
          source: source,
          selection: source.selection,
          isCurrent: current,
          cancelSource: source.interrupt,
          closeSource: source.close,
        );
      },
      cancelKeySelection: key.cancelKeySelection,
      cancelArchiveSelection: () async {
        if (local != null) {
          await local!.close();
        } else {
          await native?.close();
        }
      },
      waitForForeground: _foreground,
      isCurrent: current,
      archiveSelectionIsExternal: false,
      prepareArchive: (selected, sodium, secret, vault, envelope) {
        if (selected is! ExperimentalLocalRepairArchiveInput) {
          throw StateError('Wrong local repair owner');
        }
        selected.prepare(
          sodium: sodium,
          recoveryKey: secret,
          vaultId: vault,
          envelopeId: envelope,
        );
      },
      createPublicationHook: !_pagedPilot
          ? null
          : (port) {
              if (port is! ExperimentalAndroidRootCustody) {
                throw StateError('Fresh native custody required');
              }
              return _publicationHook(
                port,
                ExperimentalPendingWalletSelectionKind.restore,
              );
            },
      createFreshPort: () => _restoreCustody = ExperimentalAndroidRootCustody(
        createEnrollment: true,
        waitForForeground: _foreground,
      ),
      onChanged: changed,
    );
  }

  Future<void> _openRestored(
    String locator, {
    ExperimentalWalletSelectionKind preferenceKind =
        ExperimentalWalletSelectionKind.restore,
  }) async {
    if (_discovering) {
      throw StateError('Wallet discovery must join before restored selection');
    }
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator) ||
        locator == '00000000000000000000000000000000') {
      throw const FormatException('Invalid restored locator');
    }
    if (_pagedPilot) _heldRestoredLocator = locator;
    // Every old domain joins before any new target authentication can begin.
    // Preserve exact owners on failure; do not hide a failed close by replacing.
    await _controller?.dispose();
    await _restoreCustody?.close();
    if (!mounted) return;
    final entries = await ExperimentalAndroidRootCustody.listEnrollments();
    if (!mounted ||
        entries == null ||
        entries.length > 16 ||
        entries.toSet().length != entries.length ||
        entries.any(
          (entry) =>
              !RegExp(r'^[0-9a-f]{32}$').hasMatch(entry) ||
              entry == '00000000000000000000000000000000',
        ) ||
        !entries.contains(locator)) {
      throw StateError('Restored enrollment unavailable');
    }
    final selection = _pagedPilot ? await _readPilotSelection() : null;
    if (!mounted) return;
    // The completed journey verified/restored its exact target and joined all
    // restore/create resources. Defer durable selection to its existing Unlock
    // action, with the old raw journal used only as the RESTORE predecessor.
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _controller = null;
      _custody = null;
      _restoreCustody = null;
      _selection = selection;
      _pendingHint = _liveHint;
      _hintTarget = null;
      _selectionGuidance = null;
      _enrollments = List.unmodifiable(entries);
      _failed = false;
      _unsupportedFormat = false;
    });
    _select(
      locator,
      preferenceKind: _pagedPilot ? preferenceKind : null,
      pendingHint: _pagedPilot ? _liveHint : null,
    );
    // Existing explicit Unlock remains; ready requires known durable publication.
  }

  Future<void> _restoreWithoutWallet() async {
    if (_controller != null ||
        ExperimentalWalletCreationPage.hasPendingCreation) {
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExperimentalRecoveryPage(
          authenticationOwnsFocus: () =>
              _restoreCustody?.awaitingAuthentication == true,
          services: ExperimentalRecoveryServices(
            passwordBackups: true,
            createLegacyRestore: (changed) =>
                _createLegacyRestore(null, changed),
            createRestore: (changed) => _createRestore(null, changed),
            openRestoredWallet: _openRestored,
          ),
        ),
      ),
    );
  }

  void _creationChanged() {
    if (!mounted) return;
    setState(() {});
    if (_discoverAfterCreationCleanup &&
        !ExperimentalWalletCreationPage.hasPendingCreation) {
      _discoverAfterCreationCleanup = false;
      unawaited(_discover());
    }
  }

  Future<void> _createWallet() async {
    if (_controller != null ||
        _failed ||
        _enrollments?.isEmpty != true ||
        !ExperimentalAndroidDocumentSource.developerIntakePilot ||
        ExperimentalWalletCreationPage.hasPendingCreation) {
      return;
    }
    ExperimentalAndroidRootCustody? custody;
    final locator = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => ExperimentalWalletCreationPage(
          authenticationOwnsFocus: () =>
              custody?.awaitingAuthentication == true,
          create: (changed) {
            final port = ExperimentalAndroidRootCustody(
              createEnrollment: true,
              waitForForeground: _foreground,
            );
            custody = port;
            return ExperimentalWalletCreation(
              port: port,
              beforeEnrollmentPublication: !_pagedPilot
                  ? null
                  : _publicationHook(
                      port,
                      ExperimentalPendingWalletSelectionKind.create,
                    ),
              onChanged: changed,
              pagedStorage: const bool.fromEnvironment(
                'DOCSAFE_PAGED_STORAGE_PILOT',
              ),
            );
          },
        ),
      ),
    );
    if (!mounted) return;
    if (ExperimentalWalletCreationPage.hasPendingCreation) {
      setState(() => _discoverAfterCreationCleanup = true);
    } else if (locator != null) {
      // An explicit completed creation selects its exact published wallet.
      await _openRestored(
        locator,
        preferenceKind: ExperimentalWalletSelectionKind.create,
      );
    } else {
      await _discover();
    }
  }

  Future<void> _finishCreation() async {
    _discoverAfterCreationCleanup = false;
    try {
      await ExperimentalWalletCreationPage.finishPendingCleanup();
      if (mounted) {
        setState(() => _creationGuidance = null);
        await _discover();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _creationGuidance =
              'Wallet setup cleanup is still pending. Your files were kept.',
        );
      }
    }
  }

  @override
  void dispose() {
    _discoveryGeneration++;
    final pendingDiscovery = _pendingDiscovery;
    if (pendingDiscovery != null) {
      unawaited(pendingDiscovery.close().catchError((Object _) {}));
    }
    final discovery = _discovery;
    if (discovery != null) {
      // Native cleanup cannot be awaited by Widget.dispose. The exact static
      // owner remains reachable on failure; new discovery must retry its join.
      unawaited(discovery.close().catchError((Object _) {}));
    }
    unawaited(_passwordSetup?.cancel().catchError((Object _) {}));
    ExperimentalWalletCreationPage.creationChanges.removeListener(
      _creationChanged,
    );
    WidgetsBinding.instance.removeObserver(this);
    if (_foregroundReady?.isCompleted == false) {
      _foregroundReady!.completeError(StateError('Wallet view closed'));
    }
    super.dispose(); // Child page owns controller disposal and native release.
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller != null) {
      final wallet = ExperimentalEnrolledWalletPage(
        key: ObjectKey(controller),
        controller: controller,
        authenticationOwnsFocus: () =>
            _custody?.awaitingAuthentication == true ||
            _restoreCustody?.awaitingAuthentication == true,
        recoveryServices: ExperimentalRecoveryServices(
          passwordBackups: true,
          setBackupPassword: () => _setBackupPassword(controller, () {
            if (mounted) setState(() {});
          }),
          actionProgress: () =>
              (_passwordSetup?.isBusy ?? false) ? 'Protect your backup' : null,
          actionBusy: () => _passwordSetup?.isBusy ?? false,
          actionCleanupRequired: () => _passwordSetup?.cleanupRequired ?? false,
          cancelAction: () => _passwordSetup?.cancel() ?? Future.value(),
          createLegacyRestore: (changed) =>
              _createLegacyRestore(controller, changed),
          createRestore: (changed) => _createRestore(controller, changed),
          createRepair: (changed) => _createRepair(controller, changed),
          openRestoredWallet: _openRestored,
          createBackup: (changed) => _createBackup(controller, changed),
          createCheck: (changed) => ExperimentalRecoveryCheck(
            reauthenticate: false,
            wallet: controller,
            chooseSource: () => ExperimentalAndroidRecoveryFile.chooseSource(
              isCurrent: () => mounted && identical(_controller, controller),
              scope: () {
                final store = _custody?.storeId;
                if (!mounted ||
                    store == null ||
                    !{
                      ExperimentalWalletPhase.ready,
                      ExperimentalWalletPhase.working,
                    }.contains(controller.phase)) {
                  return null;
                }
                return (enrollment: controller.locator, store: store);
              },
            ),
            cancelSelection: ExperimentalAndroidRecoveryFile.cancelSelection,
            waitForForeground: _foreground,
            onChanged: changed,
          ),
          createSetup: (changed) => ExperimentalRecoverySetup(
            reauthenticate: false,
            wallet: controller,
            chooseDestination: () => ExperimentalAndroidRecoveryFile.choose(
              isCurrent: () => mounted && identical(_controller, controller),
              scope: () {
                final store = _custody?.storeId;
                if (!mounted ||
                    store == null ||
                    !{
                      ExperimentalWalletPhase.ready,
                      ExperimentalWalletPhase.working,
                    }.contains(controller.phase)) {
                  return null;
                }
                return (enrollment: controller.locator, store: store);
              },
            ),
            cancelSelection: ExperimentalAndroidRecoveryFile.cancelSelection,
            waitForForeground: _foreground,
            onChanged: changed,
          ),
        ),
        importGenerated: _importGenerated,
        sourceIntakeAvailable:
            ExperimentalAndroidDocumentSource.sourceIntakeEnabledForBuild,
        developerInputPilot:
            ExperimentalAndroidDocumentSource.developerIntakePilot,
        pickSource: _pickSource,
        cancelSourceSelection:
            ExperimentalAndroidDocumentSource.cancelSelection,
        waitForSourceForeground: _foreground,
        originalDownloadServices:
            ExperimentalAndroidOriginalDownloadServices.enabledForBuild
            ? ExperimentalAndroidOriginalDownloadServices.create(
                scope: () {
                  final custody = _custody;
                  final store = custody?.storeId;
                  if (!mounted ||
                      !identical(_controller, controller) ||
                      custody?.enrollmentId != controller.locator ||
                      store == null) {
                    return null;
                  }
                  // Locked selection and fresh unlock may replace custody.
                  // The factory checks the exact enrollment/store throughout.
                  return (enrollment: controller.locator, store: store);
                },
                waitForForeground: _foreground,
              )
            : null,
        shareServices:
            ExperimentalAndroidOriginalDownloadServices.enabledForBuild
            ? ExperimentalAndroidOriginalDownloadServices.create(
                sharing: true,
                scope: () {
                  final store = _custody?.storeId;
                  if (!mounted ||
                      !identical(_controller, controller) ||
                      store == null) {
                    return null;
                  }
                  return (enrollment: controller.locator, store: store);
                },
                waitForForeground: _foreground,
              )
            : null,
        privateViewFactory: () {
          final store = _custody?.storeId;
          if (store == null) {
            throw StateError('No authenticated private view binding');
          }
          return ExperimentalAndroidPrivateView(
            enrollment: controller.locator,
            storeId: store,
          );
        },
      );
      if (_pagedPilot && _pendingHint != null) {
        return PopScope<Object?>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) unawaited(_returnToPendingChoices());
          },
          child: Column(
            children: [
              SafeArea(
                bottom: false,
                child: MaterialBanner(
                  content: Text(
                    _selectionGuidance ?? 'Review this wallet, or return to keep your current choice.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: _discovering ? null : _returnToPendingChoices,
                      child: const Text('Back to wallet choices'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  child: wallet,
                ),
              ),
            ],
          ),
        );
      }
      if (!_pagedPilot || (_enrollments?.length ?? 0) < 2) return wallet;
      return Column(
        children: [
          SafeArea(
            bottom: false,
            child: MaterialBanner(
              content: Text(
                _selectionGuidance ?? 'Saved wallets are kept separately.',
              ),
              actions: [
                TextButton(
                  onPressed: _reviewSavedWallets,
                  child: const Text('Review saved wallets'),
                ),
              ],
            ),
          ),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: wallet,
            ),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('DocSafe')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pagedPilot && _pendingHint != null) ...[
                    const Text(
                      'An interrupted wallet recovery needs your review.',
                    ),
                    const SizedBox(height: 16),
                    TextButton(
                      onPressed: _discovering ? null : _reviewPendingWallet,
                      child: const Text('Review wallet'),
                    ),
                    TextButton(
                      onPressed: _discovering ? null : _keepCurrentWallet,
                      child: const Text('Keep current wallet'),
                    ),
                    if (_selectionGuidance != null) Text(_selectionGuidance!),
                  ] else if (_failed)
                    DocSafeText(
                      _selectionGuidance ??
                          (_unsupportedFormat
                              ? 'This wallet needs a compatible version of DocSafe. Your files have been kept.'
                              : 'Existing wallet could not be loaded. Nothing was reset.'),
                    )
                  else if (_discovering || _enrollments == null)
                    const CircularProgressIndicator()
                  else if (_enrollments!.isEmpty)
                    if (ExperimentalAndroidDocumentSource.developerIntakePilot)
                      Column(
                        children: [
                          const DocSafeText(
                            'Create your encrypted wallet on this phone.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 20),
                          DocSafeIconAction(
                            icon: Icons.lock_outline_rounded,
                            label: 'Create',
                            tooltip: 'Create encrypted wallet',
                            onPressed:
                                ExperimentalWalletCreationPage
                                    .hasPendingCreation
                                ? null
                                : _createWallet,
                          ),
                        ],
                      )
                    else
                      const DocSafeText(
                        'No generated test wallet yet. Prepare an enrollment with the storage probe first.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: muted),
                      )
                  else ...[
                    DocSafeText(
                      _reviewKeptWallets
                          ? 'Review a saved wallet or keep the current choice'
                          : _pagedPilot
                          ? 'Choose a saved wallet'
                          : 'Choose the exact test wallet',
                    ),
                    const SizedBox(height: 24),
                    for (final locator in _enrollments!)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: DocSafeIconAction(
                          icon: Icons.lock_outline_rounded,
                          label: _pagedPilot
                              ? 'Wallet ${_enrollments!.indexOf(locator) + 1}'
                              : locator.substring(0, 8),
                          tooltip: _pagedPilot
                              ? 'Unlock saved wallet for review'
                              : 'Open test wallet $locator',
                          onPressed: () {
                            if (_pagedPilot && _reviewKeptWallets) {
                              _hintTarget = null;
                              final current = _selection == null
                                  ? null
                                  : ExperimentalWalletSelection.inspect(
                                          _selection!,
                                        ).target.locator
                                        .map(
                                          (b) => b
                                              .toRadixString(16)
                                              .padLeft(2, '0'),
                                        )
                                        .join();
                              _select(
                                locator,
                                preferenceKind: current == locator
                                    ? null
                                    : ExperimentalWalletSelectionKind.restore,
                                coldReview: current != locator,
                              );
                            } else {
                              _select(locator);
                            }
                          },
                        ),
                      ),
                  ],
                  if (_pagedPilot && _failed && _controller == null)
                    DocSafeIconAction(
                      icon: Icons.refresh_rounded,
                      label: 'Retry',
                      tooltip: 'Retry wallet discovery and cleanup',
                      onPressed: _discovering ? null : _discover,
                    ),
                  if (_creationGuidance != null)
                    Text(_creationGuidance!, textAlign: TextAlign.center),
                  if (ExperimentalWalletCreationPage.hasPendingCreation)
                    DocSafeIconAction(
                      icon: Icons.refresh_rounded,
                      label: 'Finish',
                      tooltip: 'Finish wallet setup cleanup',
                      onPressed: _finishCreation,
                    ),
                  if (_enrollments != null || _failed) ...[
                    const SizedBox(height: 24),
                    DocSafeIconAction(
                      icon: Icons.restore_rounded,
                      label: 'Restore',
                      tooltip: 'Restore a separate wallet',
                      onPressed:
                          ExperimentalWalletCreationPage.hasPendingCreation ||
                              _discovering
                          ? null
                          : _restoreWithoutWallet,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

final class _AndroidIntakeSource implements ExperimentalIntakeMediaSource {
  _AndroidIntakeSource(this.source, this._read);
  final ExperimentalAndroidDocumentSource source;
  final Stream<Uint8List> Function() _read;
  @override
  String get displayName => source.displayName;
  @override
  int? get sizeHint => source.sizeHint;
  @override
  ExperimentalDocumentMedia? get declaredMedia => source.declaredMedia;
  @override
  Stream<Uint8List> read() => _read();
  @override
  Future<void> close() => source.close();
}

final class _PendingWalletConfirmation {
  _PendingWalletConfirmation(this.context, {this.newWallet = false});
  final bool newWallet;
  final BuildContext Function() context;
  Completer<bool>? _result;
  DialogRoute<bool>? _route;
  NavigatorState? _navigator;
  Future<bool> ask(
    ExperimentalDocumentList listing,
    bool previousChoiceChanged,
  ) async {
    if (_result != null) throw StateError('Wallet confirmation already active');
    final gate = Completer<bool>();
    _result = gate;
    final ctx = context(),
        name = listing.household?.profile.officialName?.trim();
    final route = DialogRoute<bool>(
      context: ctx,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: Text(
          previousChoiceChanged
              ? 'Wallet choice changed. Use this wallet instead?'
              : newWallet
              ? 'Use new wallet?'
              : 'Use this wallet?',
        ),
        content: Text(
          '${name == null || name.isEmpty ? 'Unlocked wallet' : name}\n${listing.documents.length} saved documents.\nThis will become your selected wallet. Other wallets and files will be kept.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(newWallet ? 'Use new wallet' : 'Use wallet'),
          ),
        ],
      ),
    );
    final navigator = Navigator.of(ctx);
    _navigator = navigator;
    _route = route;
    navigator
        .push(route)
        .then(
          (value) {
            if (!gate.isCompleted) gate.complete(value == true);
          },
          onError: (Object _, StackTrace _) {
            if (!gate.isCompleted) gate.complete(false);
          },
        );
    try {
      return await gate.future;
    } finally {
      if (identical(_result, gate)) {
        _result = null;
        _route = null;
        _navigator = null;
      }
    }
  }

  Future<void> cancel() async {
    final route = _route, navigator = _navigator, gate = _result;
    if (gate != null && !gate.isCompleted) gate.complete(false);
    if (route != null &&
        navigator != null &&
        navigator.mounted &&
        route.isActive) {
      navigator.removeRoute(route);
    }
  }
}

/// Actual fresh-custody metadata owner. No secret/key/store crosses this seam.
final class _PendingEnrollmentHook
    implements ExperimentalBeforeEnrollmentPublication {
  _PendingEnrollmentHook(this.custody, this.kind, {required this.onKnown})
    : metadata = _PreferredWalletMetadata(custody);
  final ExperimentalAndroidRootCustody custody;
  final ExperimentalPendingWalletSelectionKind kind;
  final void Function(ExperimentalPendingWalletSelection) onKnown;
  final _PreferredWalletMetadata metadata;
  Future<void>? _running, _closing;
  bool _revoked = false;
  void _check() {
    if (_revoked) throw StateError('Pending enrollment hook revoked');
  }

  @override
  Future<void> beforePublication(Uint8List enrollment, Uint8List verifiedHead) {
    if (_running != null) {
      throw StateError('Pending enrollment hook is one-shot');
    }
    if (enrollment.length != 223 || verifiedHead.length != 129) {
      throw ArgumentError('Verified destination bounds');
    }
    final record = Uint8List.fromList(enrollment),
        head = Uint8List.fromList(verifiedHead);
    final settled = Completer<void>();
    _running = settled.future; // Before callback IO.
    () async {
      _check();
      final before = await metadata.read();
      _check();
      final locator = custody.enrollmentId, store = custody.storeId;
      if (locator == null || store == null) {
        throw StateError('Fresh destination binding unavailable');
      }
      final random = Random.secure();
      Uint8List? operation;
      for (var i = 0; i < 8; i++) {
        final candidate = Uint8List.fromList(
          List.generate(16, (_) => random.nextInt(256)),
        );
        if (candidate.any((b) => b != 0)) {
          operation = candidate;
          break;
        }
      }
      if (operation == null) {
        throw StateError('Pending operation identity unavailable');
      }
      final hint = ExperimentalPendingWalletSelection(
        kind: kind,
        operationId: operation,
        locator: Uint8List.fromList([
          for (var i = 0; i < 32; i += 2)
            int.parse(locator.substring(i, i + 2), radix: 16),
        ]),
        storeId: store,
        enrollmentSha256:
            ExperimentalPendingWalletSelection.observedSelectionDigest(record),
        verifiedHeadSha256:
            ExperimentalPendingWalletSelection.observedSelectionDigest(head),
        observedSelectionSha256:
            ExperimentalPendingWalletSelection.observedSelectionDigest(before),
      );
      final bytes = hint.encode();
      try {
        await metadata.stagePending(bytes, record);
      } on ExperimentalPendingWalletSelectionUncertain {
        // Join actual stage body/native metadata, then observe; never retry STAGE.
        if (!listEquals(await metadata.readPending(), bytes)) rethrow;
      }
      _check();
      if (!listEquals(await metadata.readPending(), bytes)) {
        throw StateError('Pending hint readback differs');
      }
      _check();
      onKnown(hint);
    }().then(
      (_) => settled.complete(),
      onError: (Object e, StackTrace s) => settled.completeError(e, s),
    );
    _running!.ignore();
    return settled.future;
  }

  @override
  void revoke() {
    _revoked = true;
  }

  @override
  Future<void> close() {
    final existing = _closing;
    if (existing != null) return existing;
    _revoked = true;
    final done = Completer<void>();
    _closing = done.future;
    () async {
      await metadata.close(); // Native ACK + actual local bodies before Root/store cancel.
      try {
        await _running;
      } catch (_) {
        /* Original operation outcome is preserved by caller. */
      }
    }().then(
      (_) => done.complete(),
      onError: (Object e, StackTrace s) {
        _closing = null;
        done.completeError(e, s);
      },
    );
    return done.future;
  }
}

/// Metadata-only binding to the SAME authenticated target custody. Construction
/// performs no IO. Neither callbacks nor cleanup close/cancel root/store domains.
ExperimentalEnrolledPreferencePorts experimentalAndroidPreferredWalletPorts(
  ExperimentalAndroidRootCustody custody,
) {
  final owner = _PreferredWalletMetadata(custody);
  return ExperimentalEnrolledPreferencePorts(
    readSelection: owner.read,
    publishSelection: owner.publish,
    closeMetadataCallbacks: owner.close,
    readPendingHint: owner.readPending,
    clearPendingHint: owner.clearPending,
  );
}

final class _PreferredWalletMetadata {
  _PreferredWalletMetadata(this.custody);
  final ExperimentalAndroidRootCustody custody;
  final _pending = <Future<void>>{};
  bool _closed = false;
  Future<void>? _closing;
  Future<T> _call<T>(Future<T> Function() start) {
    if (_closed) {
      return Future<T>.error(StateError('Preference metadata closed'));
    }
    final settled = Completer<void>();
    _pending.add(settled.future); // Before any callback/metadata IO.
    return Future<T>.sync(start)
        .then((value) {
          if (_closed) throw StateError('Preference metadata result revoked');
          return value;
        })
        .whenComplete(() {
          _pending.remove(settled.future);
          settled.complete();
        });
  }

  Future<Uint8List?> read() => _call(() async {
    await custody.retryWalletSelectionCleanup();
    if (_closed) throw StateError('Preference metadata closed');
    return custody.readWalletSelection();
  });
  Future<Uint8List?> readPending() => _call(() async {
    await custody.retryWalletSelectionCleanup();
    if (_closed) throw StateError('Pending metadata closed');
    return custody.readPendingWalletSelection();
  });
  Future<void> clearPending(Uint8List expected) =>
      _call(() => custody.clearPendingWalletSelection(expected));
  Future<void> stagePending(Uint8List next, Uint8List record) => _call(
    () => custody.stagePendingWalletSelection(
      next: next,
      enrollmentRecord: record,
    ),
  );
  Future<void> publish(Uint8List? before, Uint8List next) =>
      _call(() => custody.publishWalletSelection(expected: before, next: next));
  Future<void> close() {
    _closed = true;
    final existing = _closing;
    if (existing != null) return existing;
    final done = Completer<void>();
    _closing = done.future;
    Future.wait<void>([
          custody.retryWalletSelectionCleanup(),
          ..._pending,
        ], eagerError: true)
        .timeout(const Duration(seconds: 6))
        .then(
          (_) => done.complete(),
          onError: (Object error, StackTrace trace) {
            _closing = null;
            done.completeError(error, trace);
          },
        );
    return done.future;
  }
}

final class _AndroidUserBackupTarget
    implements ExperimentalUserBackupTarget, ExperimentalBackupTargetLocation {
  _AndroidUserBackupTarget(this.target, this.scope);
  final ExperimentalAndroidArchiveTarget target;
  final ExperimentalRecoveryFileScope Function() scope;
  @override
  ExperimentalBackupDestinationInfo? get destinationInfo =>
      target.destinationInfo;
  @override
  Future<void> authorize() {
    final binding = scope();
    return target.authorize(
      enrollment: binding.enrollment,
      storeId: binding.store,
    );
  }

  @override
  Future<void> append(Uint8List ciphertext) => target.append(ciphertext);
  @override
  Future<void> finishWrites() => target.finishWrites();
  @override
  Stream<Uint8List> readback() => target.readback();
  @override
  Future<void> interrupt() => target.interrupt();
  @override
  Future<void> close() => target.close();
}
