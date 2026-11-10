// Separate development target. Normal main.dart never opens this storage port.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'dev/experimental_android_ciphertext_store.dart';
import 'dev/experimental_android_root_custody.dart';

void main() => runApp(const MaterialApp(home: _Probe()));

class _Probe extends StatefulWidget {
  const _Probe();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with WidgetsBindingObserver {
  void Function()? _revokeKeys;
  ExperimentalAndroidRootCustody? _rootCustody;
  Completer<void>? _foregroundReady;
  Future<void> _waitForForeground() async {
    if (!mounted) throw StateError('Probe disposed');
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

  Completer<void>? _backgrounded, _resumed;
  final _initialResumed = Completer<void>();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _initialResumed.complete();
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final options = await ExperimentalAndroidCiphertextStore.probeOptions();
      if (mounted && options?['automatic'] == true) {
        try {
          await _initialResumed.future.timeout(const Duration(seconds: 15));
          if (options?['mode'] == 'repair') {
            final count =
                await ExperimentalAndroidRootCustody.repairSyntheticOrphans();
            await ExperimentalAndroidCiphertextStore.report(
              'PASS_SYNTHETIC_KEY_REPAIR',
            );
            if (mounted) {
              setState(
                () =>
                    status = 'PASS: removed $count orphan synthetic test keys.',
              );
            }
            return;
          }
          if (options?['mode'] == 'enroll_prepare' ||
              options?['mode'] == 'enroll_reopen') {
            await runEnrollment(
              prepare: options?['mode'] == 'enroll_prepare',
              locator: options?['enrollment'] as String?,
            );
            return;
          }
          await run(
            background: options?['mode'] == 'background',
            large: options?['mode'] == 'large',
            protectedRoot: options?['mode'] == 'protected',
          );
        } on TimeoutException {
          await ExperimentalAndroidCiphertextStore.report('FAIL_NOT_RESUMED');
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_initialResumed.isCompleted) {
      _initialResumed.complete();
    }
    if (state == AppLifecycleState.resumed &&
        _foregroundReady?.isCompleted == false) {
      _foregroundReady!.complete();
    }
    // Only the pending system-auth request may own a transient focus loss.
    // No catalog/native lease is active at either root-auth boundary.
    final ownedAuthFocusLoss =
        state == AppLifecycleState.inactive &&
        _rootCustody?.awaitingAuthentication == true;
    if (state != AppLifecycleState.resumed && !ownedAuthFocusLoss) {
      _revokeKeys?.call();
      unawaited(_rootCustody?.cancel().catchError((Object _) {}));
      if (_foregroundReady?.isCompleted == false) {
        _foregroundReady!.completeError(StateError('Probe backgrounded'));
      }
    }
    if (state == AppLifecycleState.paused &&
        _backgrounded != null &&
        !_backgrounded!.isCompleted) {
      _backgrounded!.complete();
    }
    if (state == AppLifecycleState.resumed &&
        _backgrounded?.isCompleted == true &&
        _resumed != null &&
        !_resumed!.isCompleted) {
      _resumed!.complete();
    }
  }

  @override
  void dispose() {
    _revokeKeys?.call();
    unawaited(_rootCustody?.cancel().catchError((Object _) {}));
    if (_foregroundReady?.isCompleted == false) {
      _foregroundReady!.completeError(StateError('Probe disposed'));
    }
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  String status =
      'Generated-data encrypted save/reopen test. No real documents or persisted vault keys.';
  bool busy = false;
  Future<void> run({
    bool background = false,
    bool large = false,
    bool protectedRoot = false,
  }) async {
    final custody = protectedRoot
        ? ExperimentalAndroidRootCustody(waitForForeground: _waitForForeground)
        : null;
    _rootCustody = custody;
    final watch = Stopwatch()..start();
    final bytes = large ? 100 * 1024 * 1024 : 24 * 8192;
    setState(() {
      busy = true;
      status =
          'Writing, verifying, committing and reopening encrypted test data…';
    });
    try {
      await runSyntheticCatalogStoreProbe(
        plaintextBytes: bytes,
        rootCustody: custody,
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
        waitForBackgroundAndResume: !background
            ? null
            : () async {
                _backgrounded = Completer<void>();
                _resumed = Completer<void>();
                if (mounted) {
                  setState(
                    () => status = 'READY: background test. The computer will press Home and return.',
                  );
                }
                await ExperimentalAndroidCiphertextStore.report(
                  'READY_BACKGROUND',
                );
                await _backgrounded!.future;
                await _resumed!.future;
              },
        nativeRejectsStaleCommit: !background
            ? null
            : (store, expected, next) =>
                  (store as ExperimentalAndroidCiphertextStore)
                      .nativeRejectsStaleCommitForProbe(expected, next),
      );
      await custody?.close();
      await ExperimentalAndroidCiphertextStore.report(
        background
            ? 'PASS_BACKGROUND'
            : large
            ? 'PASS_LARGE'
            : protectedRoot
            ? 'PASS_PROTECTED_ROOT'
            : 'PASS_NORMAL',
        elapsedMs: watch.elapsedMilliseconds,
        plainBytes: bytes,
      );
      if (mounted) {
        setState(
          () => status = background
              ? 'PASS: background revoked keys; native stale commit rejected; original encrypted state preserved.'
              : 'PASS: ${custody == null ? "" : "${custody.backing} protected root; "}encrypted save/reopen ${large ? "100 MiB" : "192 KiB"} in ${watch.elapsedMilliseconds} ms, including verification and cancellation. Synthetic data only.',
        );
      }
    } catch (error, trace) {
      debugPrint(
        'Synthetic catalog probe failure: ${error is PlatformException
            ? error.code
            : error is StateError
            ? error.message
            : error.runtimeType}\n$trace',
      );
      await ExperimentalAndroidCiphertextStore.report(
        'FAIL_${error.runtimeType}',
      );
      if (mounted) {
        setState(
          () => status =
              'INCONCLUSIVE: ${error is PlatformException ? error.code : error.runtimeType}. Generated fixture only.',
        );
      }
    } finally {
      try {
        await custody?.close();
      } catch (_) {
        await ExperimentalAndroidCiphertextStore.report('FAIL_ROOT_CLEANUP');
        if (mounted) {
          setState(
            () => status =
                'INCONCLUSIVE: synthetic key cleanup failed; retry required.',
          );
        }
      }
      if (identical(_rootCustody, custody)) _rootCustody = null;
      if (mounted) setState(() => busy = false);
    }
  }

  String? _enrollmentLocator;
  Future<void> runEnrollment({required bool prepare, String? locator}) async {
    final custody = ExperimentalAndroidRootCustody(
      createEnrollment: prepare,
      waitForForeground: _waitForForeground,
    );
    _rootCustody = custody;
    setState(() {
      busy = true;
      status = prepare
          ? 'Preparing generated persistent enrollment. Authenticate once.'
          : 'Reopening generated enrollment. Authenticate once.';
    });
    void register(void Function()? revoke) {
      _revokeKeys = revoke;
      if (revoke != null &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        revoke();
      }
    }

    try {
      if (prepare) {
        _enrollmentLocator = await prepareSyntheticDeviceEnrollment(
          port: custody,
          registerKeyRevocation: register,
        );
        await custody.close();
        await ExperimentalAndroidCiphertextStore.report(
          'READY_ENROLLMENT_${_enrollmentLocator!}',
        );
        if (mounted) {
          setState(
            () => status =
                'READY: generated enrollment saved. Locator: $_enrollmentLocator. No root retained; restart then reopen.',
          );
        }
      } else {
        var selected = locator ?? _enrollmentLocator;
        if (selected == null) {
          final entries =
              await ExperimentalAndroidRootCustody.listEnrollments();
          if (entries?.length != 1) {
            throw StateError(
              'Select an exact enrollment locator; never guess a latest record',
            );
          }
          selected = entries!.single;
        }
        await reopenSyntheticDeviceEnrollment(
          port: custody,
          locator: selected,
          registerKeyRevocation: register,
        );
        await custody.close();
        _enrollmentLocator = selected;
        await ExperimentalAndroidCiphertextStore.report(
          'PASS_ENROLLMENT_REOPEN',
        );
        if (mounted) {
          setState(
            () => status = 'PASS: authenticated the persisted enrollment with a newly recovered root. Generated metadata only.',
          );
        }
      }
    } catch (error) {
      await ExperimentalAndroidCiphertextStore.report('FAIL_ENROLLMENT');
      if (mounted) {
        setState(
          () => status =
              'INCONCLUSIVE: ${error is PlatformException ? error.code : error.runtimeType}. Existing enrollment retained; no replacement key created.',
        );
      }
    } finally {
      try {
        await custody.close();
      } catch (_) {
        if (mounted) {
          setState(
            () => status =
                'INCONCLUSIVE: enrollment release failed; retained for repair.',
          );
        }
      }
      if (identical(_rootCustody, custody)) _rootCustody = null;
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(status),
                const SizedBox(height: 24),
                ElevatedButton(
                  onPressed: busy ? null : () => run(),
                  child: const Text('Start encrypted save/reopen'),
                ),
                ElevatedButton(
                  onPressed: busy ? null : () => runEnrollment(prepare: true),
                  child: const Text('Prepare persistent test enrollment'),
                ),
                ElevatedButton(
                  onPressed: busy ? null : () => runEnrollment(prepare: false),
                  child: const Text('Reopen persistent test enrollment'),
                ),
                ElevatedButton(
                  onPressed: busy ? null : () => run(protectedRoot: true),
                  child: const Text(
                    'Start protected-root save/reopen (2 prompts)',
                  ),
                ),
                ElevatedButton(
                  onPressed: busy ? null : () => run(background: true),
                  child: const Text('Start background test'),
                ),
                ElevatedButton(
                  onPressed: busy ? null : () => run(large: true),
                  child: const Text('Start 100 MiB save/reopen'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
