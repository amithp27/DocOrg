import 'password_backup_setup.dart';
import '../l10n/interface_text.dart';
import '../widgets/action_card.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_user_backup.dart';
import 'package:vault_crypto/experimental_user_restore.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../main.dart' show DocSafeIconAction, muted;

/// Native capabilities are injected only after their admission checks. The
/// screen works without account login; it never renders or edits a key string.
final class ExperimentalRecoveryServices {
  const ExperimentalRecoveryServices({
    this.passwordBackups = false,
    this.setBackupPassword,
    this.createLegacyRestore,
    this.createSetup,
    this.createCheck,
    this.createBackup,
    this.createRestore,
    this.createRepair,
    this.openRestoredWallet,
    this.checkKey,
    this.exportBackup,
    this.restoreBackup,
    this.cancelAction,
    this.actionBusy,
    this.actionCleanupRequired,
    this.awaitingExternalSelection,
    this.actionProgress,
  }) : assert(
         (checkKey == null && exportBackup == null && restoreBackup == null) ||
             cancelAction != null,
       ),
       assert(actionBusy == null || cancelAction != null);
  final bool passwordBackups;
  final Future<bool> Function()? setBackupPassword;
  final ExperimentalUserRestore Function(void Function() changed)?
  createLegacyRestore;
  final ExperimentalRecoverySetup Function(void Function() changed)?
  createSetup;
  final ExperimentalRecoveryCheck Function(void Function() changed)?
  createCheck;
  final ExperimentalUserBackup Function(void Function() changed)? createBackup;
  final ExperimentalUserRestore Function(void Function() changed)?
  createRestore;
  final ExperimentalUserRestore Function(void Function() changed)? createRepair;
  final Future<void> Function(String enrollmentId)? openRestoredWallet;

  /// true only after verified completion; false is cancellation, never success.
  final Future<bool> Function()? checkKey, exportBackup, restoreBackup;
  final Future<void> Function()? cancelAction;
  final bool Function()? actionBusy,
      actionCleanupRequired,
      awaitingExternalSelection;
  final String? Function()? actionProgress;
}

class ExperimentalRecoveryPage extends StatefulWidget {
  const ExperimentalRecoveryPage({
    super.key,
    this.wallet,
    this.revision,
    this.services,
    this.authenticationOwnsFocus,
    this.workflowLocking = false,
  });
  final ExperimentalWalletController? wallet;
  final ValueNotifier<int>? revision;
  final ExperimentalRecoveryServices? services;
  final bool Function()? authenticationOwnsFocus;
  final bool workflowLocking;
  @override
  State<ExperimentalRecoveryPage> createState() => _RecoveryState();
}

class _RecoveryState extends State<ExperimentalRecoveryPage>
    with WidgetsBindingObserver {
  ExperimentalRecoverySetup? _setup;
  ExperimentalRecoveryCheck? _check;
  ExperimentalUserBackup? _backup;
  ExperimentalUserRestore? _restore;
  String? _restoredId;
  bool _pending = false;
  bool _openingRestored = false;
  bool _repairing = false;
  bool _otherAction = false;
  String? _message;
  bool get busy =>
      _pending ||
      (_setup?.isBusy ?? false) ||
      (_check?.isBusy ?? false) ||
      (_backup?.isBusy ?? false) ||
      (_restore?.isBusy ?? false) ||
      (widget.services?.actionBusy?.call() ?? false);
  bool get cleanupRequired =>
      _setup?.phase == ExperimentalRecoverySetupPhase.cleanupRequired ||
      _check?.phase == ExperimentalRecoveryCheckPhase.cleanupRequired ||
      _backup?.phase == ExperimentalUserBackupPhase.cleanupRequired ||
      _restore?.phase == ExperimentalUserRestorePhase.cleanupRequired ||
      (widget.services?.actionCleanupRequired?.call() ?? false);
  bool get unlocked => widget.wallet?.phase == ExperimentalWalletPhase.ready;
  bool get restoreNeedsReview =>
      _restore?.phase == ExperimentalUserRestorePhase.reconciliationRequired;
  bool _legacyRestoreActive = false;
  bool get passwordBackups => widget.services?.passwordBackups ?? true;
  bool get passwordReady =>
      widget.wallet?.reviewedListing?.recovery?.activePasswordRegistration !=
      null;
  int get keys => widget.wallet?.reviewedListing?.recovery?.entries.length ?? 0;
  @override
  void initState() {
    super.initState();
    widget.revision?.addListener(changed);
    WidgetsBinding.instance.addObserver(this);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!widget.workflowLocking) return;
    final ownAuth =
        state == AppLifecycleState.inactive &&
        (widget.wallet?.phase == ExperimentalWalletPhase.unlocking ||
            _restore?.phase == ExperimentalUserRestorePhase.restoring) &&
        widget.authenticationOwnsFocus?.call() == true;
    if (state != AppLifecycleState.resumed &&
        !ownAuth &&
        !(_setup?.awaitingExternalSelection ?? false) &&
        !(_check?.awaitingExternalSelection ?? false) &&
        !(_backup?.awaitingExternalSelection ?? false) &&
        !(_restore?.awaitingExternalSelection ?? false) &&
        !(widget.services?.awaitingExternalSelection?.call() ?? false)) {
      unawaited(_cancel());
    }
  }

  @override
  void dispose() {
    widget.revision?.removeListener(changed);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_setup?.dispose().catchError((Object _) {}));
    unawaited(_check?.dispose().catchError((Object _) {}));
    unawaited(_backup?.dispose().catchError((Object _) {}));
    unawaited(_restore?.dispose().catchError((Object _) {}));
    if (_otherAction) {
      unawaited(
        widget.services?.cancelAction?.call().catchError((Object _) {}),
      );
    }
    super.dispose();
  }

  Future<void> _cancel() async {
    final wasCleanup = cleanupRequired;
    final backupCleanup =
        _backup?.phase == ExperimentalUserBackupPhase.cleanupRequired;
    final restoreCleanup =
        _restore?.phase == ExperimentalUserRestorePhase.cleanupRequired;
    try {
      await Future.wait([
        if (_setup != null) _setup!.cancel(),
        if (_check != null) _check!.cancel(),
        if (_backup != null) _backup!.cancel(),
        if (_restore != null) _restore!.cancel(),
        if (_otherAction && widget.services?.cancelAction != null)
          widget.services!.cancelAction!(),
        if (widget.wallet != null && !passwordBackups) widget.wallet!.lock(),
      ]);
      if (!(widget.services?.actionBusy?.call() ?? false)) _otherAction = false;
      if (wasCleanup && mounted && !busy) {
        _message = restoreCleanup
            ? 'Cleanup finished. Keep your original files.'
            : backupCleanup
            ? 'Cleanup finished. Keep the selected backup file.'
            : 'Cleanup finished. Check your saved key.';
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message = 'Cleanup could not finish. Retry before leaving.',
        );
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _leave() async {
    if (_openingRestored) {
      return; // Verified, locked-wallet navigation owns this transition.
    }
    if (!busy) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DocSafeText(
          _restore?.isBusy == true
              ? (_repairing ? 'Stop recovery?' : 'Stop restore?')
              : _backup?.isBusy == true
              ? 'Stop backup?'
              : _check?.isBusy == true
              ? 'Stop key check?'
              : 'Stop key setup?',
        ),
        content: const DocSafeText(
          'Your existing wallet will be kept. A file already created may remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const DocSafeText('Keep going'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const DocSafeText('Stop'),
          ),
        ],
      ),
    );
    if (stop != true || !mounted) return;
    await _cancel();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || busy) return;
    Navigator.pop(context);
  }

  Future<void> _saveKey() async {
    final services = widget.services;
    if (services?.createSetup == null || widget.wallet == null || busy) return;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: DocSafeText(
          keys > 0 ? 'Save a new recovery key' : 'Save a recovery key',
        ),
        content: DocSafeText(
          keys > 0
              ? 'Older backups still need their matching keys. Keep those files. Save the new key separately from your backup.'
              : 'Anyone with this key and your backup can open your documents. Save it somewhere safe, separately from the backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const DocSafeText('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const DocSafeText('Save to file'),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    setState(() {
      _pending = true;
      _message = null;
    });
    try {
      await _setup?.dispose();
      if (!mounted) return;
      final setup = services!.createSetup!(changed);
      if (!identical(setup.wallet, widget.wallet)) {
        throw StateError('Recovery wallet scope mismatch');
      }
      _setup = setup;
      changed();
      final result = await setup.start();
      if (mounted) {
        _message = result == ExperimentalRecoverySetupOutcome.saved
            ? 'Recovery key saved and checked.'
            : null;
      }
    } on ExperimentalCommitOutcomeUnknown {
      if (mounted) _message = 'Setup may have finished. Check your saved key before creating another.';
    } on ExperimentalRecoverySetupCleanupRequired {
      if (mounted) _message = 'Cleanup could not finish. Retry before leaving.';
    } catch (_) {
      if (mounted) {
        _message =
            'Key setup did not finish. Your existing wallet has been kept.';
      }
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  Future<void> _action(Future<bool> Function()? action, String success) async {
    if (action == null || busy) return;
    setState(() {
      _pending = true;
      _otherAction = true;
      _message = null;
    });
    try {
      final completed = await action();
      if (mounted) _message = completed ? success : null;
    } on DocSafePasswordSetupNeedsReview {
      if (mounted) {
        _message =
            'Password setup may have finished. Check before changing it.';
      }
    } catch (_) {
      if (mounted) {
        _message = 'This could not finish. Your existing wallet has been kept.';
      }
    } finally {
      _otherAction = widget.services?.actionBusy?.call() ?? false;
      if (mounted) setState(() => _pending = false);
    }
  }

  Future<void> _checkSavedKey() async {
    if (busy) return;
    final factory = widget.services?.createCheck;
    if (factory == null) return;
    final check = factory(changed);
    if (!identical(check.wallet, widget.wallet)) {
      await check.dispose();
      throw StateError('Recovery check belongs to another wallet');
    }
    _check = check;
    await _action(check.start, 'This key opens your wallet.');
  }

  Future<void> _exportBackup() async {
    if (busy) return;
    final factory = widget.services?.createBackup;
    if (factory == null) return;
    final backup = factory(changed);
    if (!identical(backup.wallet, widget.wallet)) {
      await backup.dispose();
      throw StateError('Backup belongs to another wallet');
    }
    _backup = backup;
    setState(() {
      _pending = true;
      _message = null;
    });
    try {
      final saved = await backup.start();
      var historySaved = !saved;
      if (saved) {
        // Recording history is a separate encrypted publication. Its failure
        // must never turn a good external backup into an automatic re-export.
        try {
          final wallet = widget.wallet;
          final listing = wallet?.reviewedListing;
          final household =
              listing?.household ??
              ExperimentalPrivateHousehold(
                profile: ExperimentalPrivateProfile(),
              );
          final receipt = backup.verifiedBackupReceipt;
          if (wallet != null && listing != null && receipt != null) {
            final preferences =
                household.profile.preferences ?? ExperimentalUserPreferences();
            await wallet.updateHousehold(
              household: household.withProfile(
                household.profile.copyWith(
                  preferences: preferences.copyWith(
                    lastVerifiedBackup: receipt,
                  ),
                ),
              ),
              reviewedHead: listing.head,
              action: wallet.beginAction(),
            );
            historySaved = true;
          }
        } catch (_) {
          /* Keep the checked external backup. */
        }
      }
      if (mounted) {
        _message = saved
            ? historySaved
                  ? 'Encrypted backup saved and checked.'
                  : 'Encrypted backup saved and checked. Backup history could not be updated.'
            : backup.privateBackupPrepared
            ? 'Saving cancelled. A prepared backup remains on this phone.'
            : null;
      }
    } on ExperimentalUserBackupFailure catch (error) {
      if (mounted) {
        _message = error.cleanupRequired
            ? (error.externalReadbackVerified
                  ? 'The file was checked. Cleanup needs another try.'
                  : 'Cleanup needs another try. Your wallet has been kept.')
            : error.externalWriteAttempted
            ? 'Saving did not finish. Keep the selected file until it is checked.'
            : error.privatePublicationUncertain
            ? 'Backup preparation needs review. Your wallet has been kept.'
            : 'Backup did not finish. Your wallet has been kept.';
      }
    } catch (_) {
      if (mounted) {
        _message = 'Backup did not finish. Your wallet has been kept.';
      }
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  Future<void> _restoreBackup({bool local = false, bool legacy = false}) async {
    if (busy) return;
    final factory = local
        ? widget.services?.createRepair
        : legacy
        ? widget.services?.createLegacyRestore
        : widget.services?.createRestore;
    if (factory == null) return;
    setState(() {
      _pending = true;
      _message = null;
      _restoredId = null;
      _repairing = local;
      _legacyRestoreActive = legacy || local;
    });
    try {
      await _restore?.dispose();
      if (!mounted) return;
      final restore = _restore = factory(changed);
      final locator = await restore.start();
      if (mounted) {
        _restoredId = locator;
        _message = locator == null
            ? null
            : local
            ? 'Wallet recovered separately. Your existing files were kept.'
            : 'Backup restored into a separate wallet.';
      }
    } on ExperimentalUserRestoreFailure catch (error) {
      if (mounted) {
        if (error.cleanupRequired) {
          _message = 'Cleanup needs another try. Your files have been kept.';
        } else if (error.newEnrollmentMayExist) {
          _message = local
              ? 'Recovery needs a check. Your existing files have been kept.'
              : 'Restore needs a check. Your existing files have been kept.';
        } else if (error.sourceNeedsUpgrade) {
          _message = passwordBackups && !_legacyRestoreActive
              ? 'This wallet needs a storage update. Keep your original backup.'
              : 'This wallet needs a storage update. Keep your original files and recovery key.';
        } else {
          _message = local
              ? 'Recovery did not finish. Check your saved key.'
              : passwordBackups && !_legacyRestoreActive
              ? 'Restore did not finish. Your existing files have been kept.'
              : 'Restore did not finish. Check your key and backup.';
        }
      }
    } catch (_) {
      if (mounted) {
        _message = local
            ? 'Recovery did not finish. Your existing files have been kept.'
            : 'Restore did not finish. Your existing files have been kept.';
      }
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  Future<void> _openRestored() async {
    final locator = _restoredId, open = widget.services?.openRestoredWallet;
    if (busy || locator == null || open == null) return;
    setState(() {
      _pending = true;
      _openingRestored = true;
    });
    try {
      await open(locator);
    } catch (_) {
      if (mounted) {
        _message = 'Could not open it. Your restored wallet has been kept.';
      }
    } finally {
      if (mounted) {
        setState(() {
          _pending = false;
          _openingRestored = false;
        });
      }
    }
  }

  String? get progress => _openingRestored
      ? 'Opening your wallet…'
      : widget.services?.actionProgress?.call() ??
            switch (_restore?.phase) {
              ExperimentalUserRestorePhase.choosingKey =>
                passwordBackups && !_legacyRestoreActive
                    ? 'Enter your backup password.'
                    : 'Choose your saved recovery key.',
              ExperimentalUserRestorePhase.choosingArchive =>
                _repairing
                    ? 'Opening encrypted files on this phone…'
                    : 'Choose your encrypted backup.',
              ExperimentalUserRestorePhase.readingKey =>
                passwordBackups && !_legacyRestoreActive
                    ? 'Checking your encrypted backup…'
                    : 'Reading your recovery key…',
              ExperimentalUserRestorePhase.readingArchive =>
                _repairing
                    ? 'Checking this phone’s encrypted wallet…'
                    : 'Checking your encrypted backup…',
              ExperimentalUserRestorePhase.restoring =>
                _repairing
                    ? 'Recovering and checking a separate wallet…'
                    : 'Restoring and checking your wallet…',
              ExperimentalUserRestorePhase.cleanupRequired =>
                'Cleanup needs another try.',
              _ => null,
            } ??
            switch (_backup?.phase) {
              ExperimentalUserBackupPhase.choosingTarget =>
                'Choose where to save the encrypted backup.',
              ExperimentalUserBackupPhase.choosingKey =>
                passwordBackups
                    ? 'Enter your backup password.'
                    : 'Choose your saved recovery key.',
              ExperimentalUserBackupPhase.unlocking =>
                'Unlock your wallet to continue.',
              ExperimentalUserBackupPhase.checkingKey =>
                passwordBackups
                    ? 'Checking your encrypted backup…'
                    : 'Checking your recovery key…',
              ExperimentalUserBackupPhase.exporting =>
                'Preparing your encrypted backup…',
              ExperimentalUserBackupPhase.acquiringSource =>
                'Opening the prepared backup…',
              ExperimentalUserBackupPhase.copying =>
                'Saving and checking your encrypted backup…',
              ExperimentalUserBackupPhase.cleanupRequired =>
                'Cleanup needs another try.',
              _ => null,
            } ??
            switch (_check?.phase) {
              ExperimentalRecoveryCheckPhase.choosing =>
                'Choose your saved recovery key.',
              ExperimentalRecoveryCheckPhase.unlocking =>
                'Unlock your wallet to check this key.',
              ExperimentalRecoveryCheckPhase.checking =>
                'Checking your saved key…',
              ExperimentalRecoveryCheckPhase.cleanupRequired =>
                'Cleanup needs another try.',
              _ => null,
            } ??
            switch (_setup?.phase) {
              ExperimentalRecoverySetupPhase.choosing =>
                'Choose where to save your key.',
              ExperimentalRecoverySetupPhase.unlocking =>
                'Unlock your wallet to continue.',
              ExperimentalRecoverySetupPhase.preparing =>
                'Preparing your recovery key…',
              ExperimentalRecoverySetupPhase.saving =>
                'Saving your recovery key…',
              ExperimentalRecoverySetupPhase.checking =>
                'Checking the saved key…',
              ExperimentalRecoverySetupPhase.registering =>
                'Finishing key setup…',
              ExperimentalRecoverySetupPhase.cleanupRequired =>
                'Cleanup needs another try.',
              _ => null,
            };
  Widget _backupLocation(ExperimentalBackupDestinationInfo info) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: DocSafeText(
                _backup?.verifiedBackupReceipt != null
                    ? 'Backup location'
                    : 'Selected backup location',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.info_outline_rounded, size: 18),
              tooltip: interfaceMessage(context, 'About backup location'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const DocSafeText('Backup location'),
                  content: const DocSafeText(
                    'Android supplies this location. Some providers show a storage identifier instead of a complete folder path.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const DocSafeText('Close'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (info.name != null) SelectableText(info.name!),
        const SizedBox(height: 4),
        Text(info.provider, style: const TextStyle(fontSize: 12, color: muted)),
        SelectableText(
          info.identifier,
          textDirection: TextDirection.ltr,
          style: const TextStyle(fontSize: 12, color: muted),
        ),
        if (_backup?.verifiedBackupReceipt != null) ...[
          const SizedBox(height: 12),
          const DocSafeText(
            'Copy this encrypted file to another safe location. Keep the original until you verify the copy.',
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ],
    ),
  );

  Widget _passwordActions(ExperimentalRecoveryServices? services) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: MediaQuery.sizeOf(context).height * .35,
        ),
        child: Center(
          child: LayoutBuilder(
            builder: (context, bounds) {
              final large = MediaQuery.textScalerOf(context).scale(11) > 16.5;
              final columns = large && bounds.maxWidth < 408 ? 2 : 3;
              final extent = ((bounds.maxWidth - 12 * (columns - 1)) / columns)
                  .clamp(80.0, large ? 128.0 : 112.0);
              return Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (widget.wallet != null) ...[
                    DocSafeActionCard(
                      extent: extent,
                      labelFontSize: 11.5,
                      icon: Icons.password_rounded,
                      label: 'Password',
                      tooltip: 'Set backup password',
                      onPressed:
                          busy ||
                              !unlocked ||
                              services?.setBackupPassword == null
                          ? null
                          : () => _action(
                              services!.setBackupPassword,
                              'Backup password saved and checked.',
                            ),
                    ),
                    DocSafeActionCard(
                      extent: extent,
                      labelFontSize: 11.5,
                      icon: Icons.save_alt_rounded,
                      label: 'Backup',
                      tooltip: 'Export encrypted backup',
                      onPressed:
                          busy ||
                              !unlocked ||
                              !passwordReady ||
                              services?.createBackup == null
                          ? null
                          : _exportBackup,
                    ),
                  ],
                  DocSafeActionCard(
                    extent: extent,
                    labelFontSize: 11.5,
                    icon: _restoredId == null
                        ? Icons.restore_rounded
                        : Icons.folder_open_rounded,
                    label: _restoredId == null ? 'Restore' : 'Open',
                    tooltip: _restoredId == null
                        ? 'Restore encrypted backup'
                        : 'Open restored wallet',
                    onPressed: busy || restoreNeedsReview
                        ? null
                        : _restoredId != null
                        ? services?.openRestoredWallet == null
                              ? null
                              : _openRestored
                        : services?.createRestore == null
                        ? null
                        : _restoreBackup,
                  ),
                ],
              );
            },
          ),
        ),
      ),
      if (services?.createLegacyRestore != null ||
          services?.createRepair != null) ...[
        const SizedBox(height: 28),
        ExpansionTile(
          title: const DocSafeText('Older backups'),
          childrenPadding: const EdgeInsets.only(bottom: 16),
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: DocSafeText(
                'Older backups need their original key file. A new password will not open them.',
              ),
            ),
            Wrap(
              spacing: 20,
              runSpacing: 16,
              children: [
                if (services?.createLegacyRestore != null)
                  DocSafeIconAction(
                    icon: Icons.history_rounded,
                    label: 'Restore',
                    tooltip: 'Restore an older backup',
                    onPressed: busy || restoreNeedsReview || _restoredId != null
                        ? null
                        : () => _restoreBackup(legacy: true),
                  ),
                if (services?.createRepair != null)
                  DocSafeIconAction(
                    icon: Icons.healing_outlined,
                    label: 'Recover',
                    tooltip: 'Recover files on this phone',
                    onPressed: busy || restoreNeedsReview || _restoredId != null
                        ? null
                        : () => _restoreBackup(local: true),
                  ),
              ],
            ),
          ],
        ),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    final foregroundPage = ModalRoute.of(context)?.isCurrent ?? true;
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(title: const DocSafeText('Backup & recovery')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (!passwordBackups) ...[
                    DocSafeText(
                      widget.wallet == null
                          ? (services?.createRepair != null &&
                                    services?.createRestore == null
                                ? 'Recover your wallet'
                                : 'Restore your wallet')
                          : unlocked
                          ? (keys > 0
                                ? 'Recovery key set up'
                                : 'Set up your recovery key')
                          : 'Backup & recovery',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                  ],
                  DocSafeText(
                    passwordBackups
                        ? 'Save an encrypted backup with a password. Copy it to another safe location and keep the original.'
                        : 'Keep your recovery key separate from your encrypted backup. Both are needed on a new phone.',
                    style: const TextStyle(color: muted),
                  ),
                  const SizedBox(height: 24),
                  if (passwordBackups) _passwordActions(services),
                  if (!passwordBackups)
                    Wrap(
                      spacing: 20,
                      runSpacing: 16,
                      children: [
                        if (widget.wallet != null) ...[
                          DocSafeIconAction(
                            icon: Icons.key_rounded,
                            label: 'Key',
                            tooltip: 'Save recovery key',
                            onPressed: services?.createSetup == null || busy
                                ? null
                                : _saveKey,
                          ),
                          DocSafeIconAction(
                            icon: Icons.fact_check_outlined,
                            label: 'Check',
                            tooltip: 'Check recovery key',
                            onPressed:
                                (services?.checkKey == null &&
                                        services?.createCheck == null) ||
                                    busy
                                ? null
                                : services?.createCheck != null
                                ? _checkSavedKey
                                : () => _action(
                                    services!.checkKey,
                                    'This key opens your wallet.',
                                  ),
                          ),
                          DocSafeIconAction(
                            icon: Icons.save_alt_rounded,
                            label: 'Backup',
                            tooltip: 'Export encrypted backup',
                            onPressed:
                                (services?.exportBackup == null &&
                                        services?.createBackup == null) ||
                                    busy ||
                                    !unlocked ||
                                    keys == 0
                                ? null
                                : services?.createBackup != null
                                ? _exportBackup
                                : () => _action(
                                    services!.exportBackup,
                                    'Encrypted backup saved and checked.',
                                  ),
                          ),
                        ],
                        DocSafeIconAction(
                          icon: Icons.restore_rounded,
                          label: 'Restore',
                          tooltip: 'Restore encrypted backup',
                          onPressed:
                              (services?.restoreBackup == null &&
                                      services?.createRestore == null) ||
                                  busy ||
                                  restoreNeedsReview ||
                                  _restoredId != null
                              ? null
                              : services?.createRestore != null
                              ? _restoreBackup
                              : () => _action(
                                  services!.restoreBackup,
                                  'Backup restored into a separate wallet.',
                                ),
                        ),
                        if (services?.createRepair != null)
                          DocSafeIconAction(
                            icon: Icons.healing_outlined,
                            label: 'Recover',
                            tooltip: 'Recover files on this phone',
                            onPressed:
                                busy ||
                                    restoreNeedsReview ||
                                    _restoredId != null ||
                                    _repairing &&
                                        (_restore?.sourceNeedsUpgrade ?? false)
                                ? null
                                : () => _restoreBackup(local: true),
                          ),
                      ],
                    ),
                  if (!passwordBackups && services?.createRepair != null)
                    const Padding(
                      padding: EdgeInsets.only(top: 16),
                      child: DocSafeText(
                        'Restore uses a backup file. Recover checks encrypted files already on this phone.',
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                  const SizedBox(height: 24),
                  if (services == null)
                    const DocSafeText(
                      'Recovery file access is not enabled in this build.',
                      style: TextStyle(color: muted),
                    ),
                  if (_backup?.destinationInfo != null)
                    _backupLocation(_backup!.destinationInfo!),
                  if (!passwordBackups &&
                      _restoredId != null &&
                      !busy &&
                      services?.openRestoredWallet != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: DocSafeIconAction(
                          icon: Icons.folder_open_rounded,
                          label: 'Open',
                          tooltip: 'Open restored wallet',
                          onPressed: _openRestored,
                        ),
                      ),
                    ),
                  if (foregroundPage && busy && !cleanupRequired) ...[
                    const SizedBox(height: 12),
                    const LinearProgressIndicator(),
                    const SizedBox(height: 12),
                  ],
                  if (foregroundPage && busy && progress != null)
                    DocSafeText(
                      progress!,
                      style: const TextStyle(color: muted),
                    ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: DocSafeText(_message!),
                    ),
                  if (foregroundPage && busy && !_openingRestored)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: _cancel,
                        child: DocSafeText(
                          cleanupRequired ? 'Retry cleanup' : 'Cancel',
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
  }
}
