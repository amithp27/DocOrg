import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_user_backup.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../main.dart' show DocSafeIconAction, muted;

/// Native capabilities are injected only after their admission checks. The
/// screen works without account login; it never renders or edits a key string.
final class ExperimentalRecoveryServices {
  const ExperimentalRecoveryServices({
    required this.createSetup,
    this.createCheck,
    this.createBackup,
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
  final ExperimentalRecoverySetup Function(void Function() changed) createSetup;
  final ExperimentalRecoveryCheck Function(void Function() changed)?
  createCheck;
  final ExperimentalUserBackup Function(void Function() changed)? createBackup;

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
    required this.wallet,
    required this.revision,
    this.services,
    this.authenticationOwnsFocus,
  });
  final ExperimentalWalletController wallet;
  final ValueNotifier<int> revision;
  final ExperimentalRecoveryServices? services;
  final bool Function()? authenticationOwnsFocus;
  @override
  State<ExperimentalRecoveryPage> createState() => _RecoveryState();
}

class _RecoveryState extends State<ExperimentalRecoveryPage>
    with WidgetsBindingObserver {
  ExperimentalRecoverySetup? _setup;
  ExperimentalRecoveryCheck? _check;
  ExperimentalUserBackup? _backup;
  bool _pending = false;
  bool _otherAction = false;
  String? _message;
  bool get busy =>
      _pending ||
      (_setup?.isBusy ?? false) ||
      (_check?.isBusy ?? false) ||
      (_backup?.isBusy ?? false) ||
      (widget.services?.actionBusy?.call() ?? false);
  bool get cleanupRequired =>
      _setup?.phase == ExperimentalRecoverySetupPhase.cleanupRequired ||
      _check?.phase == ExperimentalRecoveryCheckPhase.cleanupRequired ||
      _backup?.phase == ExperimentalUserBackupPhase.cleanupRequired ||
      (widget.services?.actionCleanupRequired?.call() ?? false);
  bool get unlocked => widget.wallet.phase == ExperimentalWalletPhase.ready;
  int get keys => widget.wallet.reviewedListing?.recovery?.entries.length ?? 0;
  @override
  void initState() {
    super.initState();
    widget.revision.addListener(changed);
    WidgetsBinding.instance.addObserver(this);
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final ownAuth =
        state == AppLifecycleState.inactive &&
        widget.wallet.phase == ExperimentalWalletPhase.unlocking &&
        widget.authenticationOwnsFocus?.call() == true;
    if (state != AppLifecycleState.resumed &&
        !ownAuth &&
        !(_setup?.awaitingExternalSelection ?? false) &&
        !(_check?.awaitingExternalSelection ?? false) &&
        !(_backup?.awaitingExternalSelection ?? false) &&
        !(widget.services?.awaitingExternalSelection?.call() ?? false)) {
      unawaited(_cancel());
    }
  }

  @override
  void dispose() {
    widget.revision.removeListener(changed);
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_setup?.dispose().catchError((Object _) {}));
    unawaited(_check?.dispose().catchError((Object _) {}));
    unawaited(_backup?.dispose().catchError((Object _) {}));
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
    try {
      await Future.wait([
        if (_setup != null) _setup!.cancel(),
        if (_check != null) _check!.cancel(),
        if (_backup != null) _backup!.cancel(),
        if (_otherAction && widget.services?.cancelAction != null)
          widget.services!.cancelAction!(),
        widget.wallet.lock(),
      ]);
      if (!(widget.services?.actionBusy?.call() ?? false)) _otherAction = false;
      if (wasCleanup && mounted && !busy) {
        _message = backupCleanup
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
    if (!busy) {
      if (mounted) Navigator.pop(context);
      return;
    }
    final stop = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          _backup?.isBusy == true
              ? 'Stop backup?'
              : _check?.isBusy == true
              ? 'Stop key check?'
              : 'Stop key setup?',
        ),
        content: const Text(
          'Your existing wallet will be kept. A file already created may remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep going'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Stop'),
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

  Future<void> _unlock() async {
    setState(() {
      _pending = true;
      _message = null;
    });
    try {
      await widget.wallet.unlock();
    } catch (_) {
      if (mounted) {
        _message =
            'Wallet could not be unlocked. Your saved data has been kept.';
      }
    } finally {
      if (mounted) setState(() => _pending = false);
    }
  }

  Future<void> _saveKey() async {
    final services = widget.services;
    if (services == null || busy) return;
    final save = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          keys > 0 ? 'Save a new recovery key' : 'Save a recovery key',
        ),
        content: Text(
          keys > 0
              ? 'Older backups still need their matching keys. Keep those files. Save the new key separately from your backup.'
              : 'Anyone with this key and your backup can open your documents. Save it somewhere safe, separately from the backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save to file'),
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
      final setup = services.createSetup(changed);
      if (!identical(setup.wallet, widget.wallet)) {
        throw StateError('Recovery wallet scope mismatch');
      }
      _setup = setup;
      changed();
      final result = await setup.start();
      if (mounted) {
        _message = result == ExperimentalRecoverySetupOutcome.saved
            ? 'Recovery key saved and checked.'
            : 'Key setup cancelled.';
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
      if (mounted) _message = completed ? success : 'Action cancelled.';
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
      if (mounted) {
        _message = saved
            ? 'Encrypted backup saved and checked.'
            : backup.privateBackupPrepared
            ? 'Saving cancelled. A prepared backup remains on this phone.'
            : 'Action cancelled.';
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

  String? get progress =>
      widget.services?.actionProgress?.call() ??
      switch (_backup?.phase) {
        ExperimentalUserBackupPhase.choosingTarget =>
          'Choose where to save the encrypted backup.',
        ExperimentalUserBackupPhase.choosingKey =>
          'Choose your saved recovery key.',
        ExperimentalUserBackupPhase.unlocking =>
          'Unlock your wallet to continue.',
        ExperimentalUserBackupPhase.checkingKey =>
          'Checking your recovery key…',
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
        ExperimentalRecoveryCheckPhase.checking => 'Checking your saved key…',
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
        ExperimentalRecoverySetupPhase.saving => 'Saving your recovery key…',
        ExperimentalRecoverySetupPhase.checking => 'Checking the saved key…',
        ExperimentalRecoverySetupPhase.registering => 'Finishing key setup…',
        ExperimentalRecoverySetupPhase.cleanupRequired =>
          'Cleanup needs another try.',
        _ => null,
      };
  @override
  Widget build(BuildContext context) {
    final services = widget.services;
    return PopScope(
      canPop: !busy,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) unawaited(_leave());
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Backup & recovery')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(
                unlocked
                    ? (keys > 0
                          ? 'Recovery key set up'
                          : 'Set up your recovery key')
                    : 'Unlock to manage recovery',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              const Text(
                'Keep your recovery key separate from your encrypted backup. Both are needed on a new phone.',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 24),
              Wrap(
                spacing: 20,
                runSpacing: 16,
                children: [
                  DocSafeIconAction(
                    icon: Icons.key_rounded,
                    label: 'Key',
                    tooltip: 'Save recovery key',
                    onPressed: services == null || busy ? null : _saveKey,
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
                  DocSafeIconAction(
                    icon: Icons.restore_rounded,
                    label: 'Restore',
                    tooltip: 'Restore encrypted backup',
                    onPressed: services?.restoreBackup == null || busy
                        ? null
                        : () => _action(
                            services!.restoreBackup,
                            'Backup restored into a separate wallet.',
                          ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (services == null)
                const Text(
                  'Recovery file access is not enabled in this build.',
                  style: TextStyle(color: muted),
                ),
              if (!unlocked && !busy)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton(
                    onPressed: _unlock,
                    child: const Text('Unlock'),
                  ),
                ),
              if (busy) ...[
                const SizedBox(height: 12),
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
              ],
              if (progress != null)
                Text(progress!, style: const TextStyle(color: muted)),
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(_message!),
                ),
              if (busy)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _cancel,
                    child: Text(cleanupRequired ? 'Retry cleanup' : 'Cancel'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
