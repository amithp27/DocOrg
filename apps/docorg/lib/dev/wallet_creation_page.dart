import '../l10n/interface_text.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_wallet_creation.dart';

import '../main.dart' show DocSafeIconAction, muted;

/// One retained setup owner across navigation. Never replace failed cleanup.
final class _CreationSlot {
  static ExperimentalWalletCreation? owner;
  static final changes = ValueNotifier<int>(0);
  static void changed() => changes.value++;
  static void enter(ExperimentalWalletCreation value) {
    if (owner != null) throw StateError('Finish previous wallet setup');
    owner = value;
    changed();
  }

  static void release(ExperimentalWalletCreation value) {
    if (identical(owner, value) && !value.isBusy) {
      owner = null;
      changed();
    }
  }

  static Future<void> cancel(ExperimentalWalletCreation value) async {
    if (!identical(owner, value)) return;
    await value.cancel();
    release(value);
  }
}

class ExperimentalWalletCreationPage extends StatefulWidget {
  const ExperimentalWalletCreationPage({
    super.key,
    required this.create,
    required this.authenticationOwnsFocus,
  });
  final ExperimentalWalletCreation Function(void Function() changed) create;
  final bool Function() authenticationOwnsFocus;
  static bool get hasPendingCreation => _CreationSlot.owner != null;
  static ValueNotifier<int> get creationChanges => _CreationSlot.changes;
  static Future<void> finishPendingCleanup() async {
    final value = _CreationSlot.owner;
    if (value != null) await _CreationSlot.cancel(value);
  }

  @override
  State<ExperimentalWalletCreationPage> createState() => _CreationState();
}

class _CreationState extends State<ExperimentalWalletCreationPage>
    with WidgetsBindingObserver {
  ExperimentalWalletCreation? _operation;
  String? _guidance;
  bool _starting = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _CreationSlot.owner == null) unawaited(_start());
    });
  }

  Future<void> _start() async {
    if (_starting || _operation != null || _CreationSlot.owner != null) return;
    _starting = true;
    ExperimentalWalletCreation? value;
    try {
      value = widget.create(_CreationSlot.changed);
      _operation = value;
      _CreationSlot.enter(value);
      final locator = await value.create();
      _CreationSlot.release(value);
      if (mounted) Navigator.of(context).pop(locator);
    } catch (_) {
      if (value != null) _CreationSlot.release(value);
      if (mounted) {
        setState(() {
          _guidance = value?.publicationMayHaveCommitted == true
              ? 'Setup may have finished. Check saved wallets before trying again.'
              : 'Wallet setup did not finish. Existing files were kept.';
        });
      }
    } finally {
      _starting = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _finish() async {
    try {
      await ExperimentalWalletCreationPage.finishPendingCleanup();
      if (mounted) {
        setState(() => _guidance = 'Setup closed. Check saved wallets.');
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _guidance =
              'Setup cleanup is still pending. Your files were kept.',
        );
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final value = _operation;
    if (value == null || !value.isBusy || state == AppLifecycleState.resumed) {
      return;
    }
    if (state == AppLifecycleState.inactive &&
        widget.authenticationOwnsFocus()) {
      return;
    }
    unawaited(_cancel(value));
  }

  Future<void> _cancel(ExperimentalWalletCreation value) async {
    try {
      await _CreationSlot.cancel(value);
    } catch (_) {
      /* Exact owner stays retained. */
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final value = _operation;
    if (value != null) unawaited(_cancel(value));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
    valueListenable: _CreationSlot.changes,
    builder: (context, _, child) {
      final value = _operation ?? _CreationSlot.owner;
      final cleanup =
          value?.phase == ExperimentalWalletCreationPhase.cleanupRequired;
      final busy = value?.isBusy == true && !cleanup;
      return Scaffold(
        appBar: AppBar(title: const DocSafeText('Create wallet')),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.lock_outline_rounded, size: 48),
                    const SizedBox(height: 20),
                    DocSafeText(
                      busy
                          ? 'Creating your encrypted wallet…'
                          : 'Your private wallet',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    DocSafeText(
                      _guidance ?? 'Confirm with your phone when asked.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    if (busy) const CircularProgressIndicator(),
                    if (cleanup)
                      DocSafeIconAction(
                        icon: Icons.refresh_rounded,
                        label: 'Finish',
                        tooltip: 'Finish wallet setup cleanup',
                        onPressed: _finish,
                      ),
                    if (!busy && !cleanup)
                      DocSafeIconAction(
                        icon: Icons.lock_outline_rounded,
                        label: 'Check',
                        tooltip: 'Check saved wallets',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    const SizedBox(height: 20),
                    const DocSafeText(
                      'Developer test · fictional files only',
                      style: TextStyle(fontSize: 11, color: muted),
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
