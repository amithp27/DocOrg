// Separate development target. Normal main.dart never opens this storage port.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_document_view.dart';
import 'package:vault_core/experimental_document_draft.dart';

import 'dev/experimental_android_ciphertext_store.dart';
import 'dev/experimental_android_root_custody.dart';
import 'dev/experimental_android_document_source.dart';

void main() => runApp(const MaterialApp(home: _Probe()));

class _Probe extends StatefulWidget {
  const _Probe();
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> with WidgetsBindingObserver {
  void Function()? _revokeKeys;
  ExperimentalAndroidRootCustody? _rootCustody;
  Future<void> Function()? _documentRelease;
  Future<void>? _documentReleasing;
  bool _documentCleanupRequired = false;
  // Explicit generated-only destruction probe: native owns this unopened
  // fixture. Do not pre-close it in Dart; the test exercises Activity cleanup.
  ExperimentalAndroidDocumentSource? _detachedSourceFixture;
  Future<void> _releaseDocumentProbe() {
    final pending = _documentReleasing;
    if (pending != null) return pending;
    final release = _documentRelease;
    if (release == null) return Future.value();
    final completion = Completer<void>();
    _documentReleasing = completion.future;
    Future.sync(release).then(
      (_) {
        if (identical(_documentRelease, release)) {
          _documentRelease = null;
          _rootCustody = null;
          _revokeKeys = null;
        }
        _documentReleasing = null;
        if (mounted) {
          setState(() {
            if (_documentCleanupRequired) {
              status = 'Previous document probe released. Existing data kept.';
            }
            _documentCleanupRequired = false;
            busy = false;
          });
        }
        completion.complete();
      },
      onError: (Object error, StackTrace trace) {
        _documentReleasing = null;
        if (mounted) {
          setState(() {
            _documentCleanupRequired = true;
            busy = true;
            status = 'Cleanup required. Retry releasing the previous document probe.';
          });
        }
        completion.completeError(error, trace);
      },
    );
    return completion.future;
  }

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
          if (options?['mode'] == 'source_detach_prepare' ||
              options?['mode'] == 'source_detach_retry') {
            final prepare = options?['mode'] == 'source_detach_prepare';
            try {
              _detachedSourceFixture =
                  await ExperimentalAndroidDocumentSource.generated();
              if (prepare) {
                await ExperimentalAndroidCiphertextStore.report(
                  'READY_SOURCE_DETACH',
                );
                if (mounted) {
                  setState(
                    () => status =
                        'READY: generated source ${_detachedSourceFixture!.sizeHint} bytes held for native destruction cleanup.',
                  );
                }
              } else {
                await _detachedSourceFixture!.close();
                _detachedSourceFixture = null;
                await ExperimentalAndroidCiphertextStore.report(
                  'PASS_SOURCE_DETACH_RETRY',
                );
                if (mounted) {
                  setState(
                    () => status = 'PASS: prior native cleanup joined before a new generated source.',
                  );
                }
              }
            } on PlatformException catch (error) {
              final blocked = !prepare && error.code == 'source_cleanup_failed';
              await ExperimentalAndroidCiphertextStore.report(
                blocked ? 'BLOCKED_SOURCE_DETACH' : 'FAIL_SOURCE_DETACH',
              );
              if (mounted) {
                setState(
                  () => status = blocked
                      ? 'BLOCKED: retained native cleanup prevents new source admission.'
                      : 'FAIL: generated detached cleanup probe unavailable.',
                );
              }
            }
            return;
          }
          if (options?['mode'] == 'source_gate') {
            var rejected = false;
            try {
              final source = await ExperimentalAndroidDocumentSource.select();
              await source?.close();
            } on PlatformException catch (error) {
              rejected = error.code == 'not_admitted';
            }
            await ExperimentalAndroidCiphertextStore.report(
              rejected
                  ? 'PASS_SOURCE_ADMISSION_GATE'
                  : 'FAIL_SOURCE_ADMISSION_GATE',
            );
            if (mounted) {
              setState(
                () => status = rejected
                    ? 'PASS: real file intake remains disabled; no picker opened.'
                    : 'FAIL: source admission gate did not reject.',
              );
            }
            return;
          }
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
          if (options?['mode'] == 'enroll_save' ||
              options?['mode'] == 'enroll_check') {
            await runEnrolledDocument(
              save: options?['mode'] == 'enroll_save',
              locator: options?['enrollment'] as String?,
            );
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
            large:
                options?['mode'] == 'large' || options?['mode'] == 'large250',
            largeMiB: options?['mode'] == 'large250' ? 250 : 100,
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
    unawaited(_releaseDocumentProbe().catchError((Object _) {}));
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
    int largeMiB = 100,
    bool protectedRoot = false,
  }) async {
    if (_documentRelease != null) {
      throw StateError('Previous document probe cleanup required');
    }
    final custody = protectedRoot
        ? ExperimentalAndroidRootCustody(waitForForeground: _waitForForeground)
        : null;
    _rootCustody = custody;
    final watch = Stopwatch()..start();
    final bytes = large ? largeMiB * 1024 * 1024 : 24 * 8192;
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
              : 'PASS: ${custody == null ? "" : "${custody.backing} protected root; "}encrypted save/reopen ${large ? "$largeMiB MiB" : "192 KiB"} in ${watch.elapsedMilliseconds} ms, including verification and cancellation. Synthetic data only.',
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

  Future<void> runEnrolledDocument({
    required bool save,
    required String? locator,
  }) async {
    if (busy || _documentRelease != null) {
      throw StateError('Previous probe still owned');
    }
    final custody = ExperimentalAndroidRootCustody(
      waitForForeground: _waitForForeground,
    );
    ExperimentalEnrolledWalletSession? session;
    _rootCustody = custody;
    _documentRelease = custody.close;
    setState(() {
      busy = true;
      status = 'Generated document flow. Authenticate once.';
    });
    void register(void Function()? revoke) {
      _revokeKeys = revoke;
      if (revoke != null &&
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        revoke();
      }
    }

    try {
      if (locator == null) throw StateError('Exact test enrollment required');
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: custody,
        locator: locator,
        registerKeyRevocation: register,
      );
      _documentRelease = session.close;
      var listing = await session.documents();
      if (save) {
        if (listing.documents.isNotEmpty) {
          throw StateError('Refuse to alter a nonempty test wallet');
        }
        await session.importDocument(
          plaintext: _GeneratedDocumentCheck.source(),
          sourceDisplayName: 'synthetic.bin',
          friendlyName: 'Synthetic local document',
          kind: ExperimentalDocumentKind.custom,
          personIds: {'self'},
          knownPeople: {'self'},
        );
        listing = await session.documents();
      }
      final document = listing.documents.single;
      if (document.name != 'Synthetic local document' ||
          document.payloadIds.length != 1) {
        throw StateError('Unexpected generated document');
      }
      final sink = _GeneratedDocumentCheck();
      final view = await session.stageDocument(
        documentId: document.documentId,
        payloadId: document.payloadIds.single,
        reviewedHead: listing.head,
        createQuarantine: () => sink,
      );
      view.checkActive();
      if (!sink.sealed || sink.seen != _GeneratedDocumentCheck.length) {
        throw StateError('Generated source mismatch');
      }
      await view.close();
      if (!save) {
        await session.deleteDocument(
          documentId: document.documentId,
          reviewedHead: listing.head,
        );
        if ((await session.documents()).documents.isNotEmpty) {
          throw StateError('Logical deletion failed');
        }
      }
      await session.close();
      await ExperimentalAndroidCiphertextStore.report(
        save
            ? 'READY_ENROLLED_DOCUMENT'
            : 'PASS_ENROLLED_DOCUMENT_REOPEN_DELETE',
        plainBytes: _GeneratedDocumentCheck.length,
      );
      if (mounted) {
        setState(
          () => status = save
              ? 'READY: encrypted generated document saved; restart to verify.'
              : 'PASS: reopened, verified and logically deleted generated document.',
        );
      }
    } catch (error) {
      if (error is ExperimentalWalletOpenCleanupRequired) {
        _documentRelease = error.cleanup.close;
      }
      await ExperimentalAndroidCiphertextStore.report('FAIL_ENROLLED_DOCUMENT');
      if (mounted) {
        setState(
          () => status =
              'INCONCLUSIVE: ${error is PlatformException ? error.code : error.runtimeType}. Retained data preserved.',
        );
      }
    } finally {
      try {
        await _releaseDocumentProbe();
      } catch (_) {
        /* Exact release callback retained; no next probe. */
      }
    }
  }

  String? _enrollmentLocator;
  Future<void> runEnrollment({required bool prepare, String? locator}) async {
    if (_documentRelease != null) {
      throw StateError('Previous document probe cleanup required');
    }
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
                if (_documentCleanupRequired &&
                    _documentRelease != null &&
                    _documentReleasing == null)
                  ElevatedButton(
                    onPressed: () async {
                      try {
                        await _releaseDocumentProbe();
                      } catch (_) {
                        /* Keep retry. */
                      }
                    },
                    child: const Text('Retry document release'),
                  ),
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

// Generated-pattern verification sink; no renderer or plaintext file/grant.
final class _GeneratedDocumentCheck
    implements ExperimentalPrivateDocumentQuarantine {
  static const length = 196625;
  static Stream<Uint8List> source() async* {
    for (var offset = 0; offset < length; offset += 65536) {
      final count = length - offset < 65536 ? length - offset : 65536;
      yield Uint8List.fromList(List.generate(count, (i) => (offset + i) % 251));
    }
  }

  int seen = 0;
  bool sealed = false, revoked = false;
  @override
  Future<void> append(Uint8List chunk) async {
    if (revoked || sealed) throw StateError('Synthetic sink closed');
    for (final byte in chunk) {
      if (seen >= length || byte != seen % 251) {
        throw StateError('Synthetic bytes changed');
      }
      seen++;
    }
  }

  @override
  Future<void> seal() async {
    if (revoked || seen != length) {
      throw StateError('Synthetic sink incomplete');
    }
    sealed = true;
  }

  @override
  void revoke() {
    revoked = true;
  }

  @override
  Future<void> discard() async {
    revoke();
  }
}
