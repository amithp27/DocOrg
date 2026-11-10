// Separate development target. Normal main.dart never opens this storage port.
import 'package:flutter/material.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'dev/experimental_android_ciphertext_store.dart';

void main() => runApp(const MaterialApp(home: _Probe()));

class _Probe extends StatefulWidget {
  const _Probe();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with WidgetsBindingObserver {
  void Function()? _revokeKeys;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _revokeKeys?.call();
  }

  @override
  void dispose() {
    _revokeKeys?.call();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String status =
      'Generated-data encrypted save/reopen test. No real documents or persisted vault keys.';
  bool busy = false;
  Future<void> run() async {
    setState(() {
      busy = true;
      status =
          'Writing, verifying, committing and reopening encrypted test data…';
    });
    try {
      await runSyntheticCatalogStoreProbe(
        create: () => ExperimentalAndroidCiphertextStore.open(),
        reopen: (fixture) =>
            ExperimentalAndroidCiphertextStore.open(fixture: fixture),
        cleanup: (fixture) =>
            ExperimentalAndroidCiphertextStore.cleanup(fixture),
        registerKeyRevocation: (revoke) {
          _revokeKeys = revoke;
          if (WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed) {
            revoke?.call();
          }
        },
      );
      if (mounted) {
        setState(
          () => status = 'PASS: encrypted save, catalog commit, key-session reopen, authenticated read and cancellation. Synthetic data only.',
        );
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => status =
              'INCONCLUSIVE: ${error.runtimeType}. Generated fixture only.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(status),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: busy ? null : run,
                child: const Text('Start encrypted save/reopen'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
