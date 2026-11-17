import 'package:docorg/widgets/backup_password_dialog.dart';
import 'package:docorg/widgets/action_card.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/recovery_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_user_backup.dart';
import 'package:vault_crypto/experimental_user_restore.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';
import '../../../packages/vault_crypto/test/experimental_recovery_setup_test.dart'
    show KitDestination;
import '../../../packages/vault_crypto/test/experimental_recovery_check_test.dart'
    show KitSource;
import '../../../packages/vault_crypto/test/experimental_user_backup_test.dart'
    show UserTarget;
import '../../../packages/vault_crypto/test/experimental_archive_export_test.dart'
    show Destination;
import '../../../packages/vault_crypto/test/experimental_archive_handoff_test.dart'
    show ArchiveSource;
import '../../../packages/vault_crypto/test/experimental_user_restore_test.dart'
    show FreshPort;
import '../../../packages/vault_crypto/test/experimental_restore_archive_input_test.dart'
    as restore_input
    show Source;

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late KitDestination destination;
  ExperimentalRecoverySetup? operation;
  ExperimentalRecoveryCheck? check;
  ExperimentalUserBackup? backup;
  ExperimentalUserRestore? restore;
  late FreshPort fresh;
  late restore_input.Source restoreArchive;
  void Function()? restoreProbe;
  bool authOwnsFocus = false;
  String? openedRestored;
  late UserTarget backupTarget;
  late Uint8List archivedHead;
  late Destination privateBackup;
  ArchiveSource? published;
  void Function()? backupProbe;
  KitSource? source;
  setUp(() async {
    memory = MemoryPort();
    destination = KitDestination();
    operation = null;
    check = null;
    backup = null;
    restore = null;
    fresh = FreshPort();
    restoreProbe = null;
    authOwnsFocus = false;
    openedRestored = null;
    backupTarget = UserTarget();
    privateBackup = Destination();
    published = null;
    restoreArchive = restore_input.Source(
      () => Stream.value(Uint8List.fromList(backupTarget.file.bytes)),
    );
    backupProbe = null;
    source = null;
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
  });
  tearDown(() async {
    destination.fail = null;
    source?.failClose = false;
    source?.failInterrupt = false;
    backupTarget.file.failClose = false;
    backupTarget.file.failInterrupt = false;
    published?.failClose = false;
    published?.failInterrupt = false;
    restoreArchive.failClose = false;
    restoreArchive.failInterrupt = false;
    fresh.failClose = false;
    fresh.failCancel = false;
    await restore?.dispose();
    await backup?.dispose();
    await check?.dispose();
    await operation?.dispose();
    await wallet.dispose();
    destination.file?.fillRange(0, destination.file!.length, 0);
    memory.dispose();
    fresh.memory.dispose();
  });
  ExperimentalUserRestore createRestore(
    void Function() changed, {
    bool withoutWallet = false,
    bool modern = false,
    Future<ExperimentalKitSource?> Function()? chooseKey,
  }) => restore = ExperimentalUserRestore(
    archiveFirst: modern,
    lockAfterSelection: modern,
    lockExistingWallet: withoutWallet ? () async {} : wallet.lock,
    chooseKey: chooseKey ?? () async => source,
    chooseArchive: () async => restoreArchive,
    cancelKeySelection: () async {},
    cancelArchiveSelection: () async {},
    waitForForeground: () async {},
    isCurrent: () => true,
    createFreshPort: () => fresh,
    onChanged: () {
      changed();
      restoreProbe?.call();
    },
  );
  Future<void> open(
    WidgetTester tester, {
    bool enabled = true,
    bool modern = false,
    Future<bool> Function()? passwordAction,
    bool checkEnabled = false,
    bool backupEnabled = false,
    bool restoreEnabled = false,
    Future<ExperimentalKitSource?> Function()? restoreChooseKey,
    Future<ExperimentalKitSource?> Function()? chooseKey,
    Future<void> Function()? cancelKey,
  }) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          controller: wallet,
          workflowLocking: true,
          authenticationOwnsFocus: () => authOwnsFocus,
          recoveryServices: enabled
              ? ExperimentalRecoveryServices(
                  passwordBackups: modern,
                  setBackupPassword: passwordAction,
                  createRestore: !restoreEnabled
                      ? null
                      : (changed) => createRestore(
                          changed,
                          chooseKey: restoreChooseKey,
                          modern: modern,
                        ),
                  openRestoredWallet: (locator) async {
                    openedRestored = locator;
                  },
                  createBackup: !backupEnabled
                      ? null
                      : (changed) => backup = ExperimentalUserBackup(
                          wallet: wallet,
                          chooseTarget: () async => backupTarget,
                          chooseKey: chooseKey ?? () async => source,
                          cancelTargetSelection: () async {},
                          cancelKeySelection: cancelKey ?? () async {},
                          waitForForeground: () async {},
                          onChanged: () {
                            changed();
                            backupProbe?.call();
                          },
                          createPrivateDestination:
                              ({
                                required isCurrent,
                                required registerOwner,
                              }) async {
                                registerOwner(privateBackup);
                                return privateBackup;
                              },
                          createPublishedSource:
                              ({
                                required receipt,
                                required isCurrent,
                                required registerOwner,
                              }) async {
                                final owner = published = ArchiveSource(
                                  privateBackup.bytes,
                                );
                                registerOwner(owner);
                                return owner;
                              },
                        ),
                  createCheck: !checkEnabled
                      ? null
                      : (changed) => check = ExperimentalRecoveryCheck(
                          wallet: wallet,
                          chooseSource: chooseKey ?? () async => source,
                          cancelSelection: cancelKey ?? () async {},
                          waitForForeground: () async {},
                          onChanged: changed,
                        ),
                  createSetup: (changed) =>
                      operation = ExperimentalRecoverySetup(
                        wallet: wallet,
                        chooseDestination: () async {
                          expect(wallet.phase, ExperimentalWalletPhase.locked);
                          return destination;
                        },
                        cancelSelection: () async {},
                        waitForForeground: () async {},
                        onChanged: changed,
                      ),
                )
              : null,
        ),
      ),
    );
    await tester.tap(find.byTooltip('User'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Preferences').hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Preferences'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('preference-recovery')).hitTestable(),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const ValueKey('preference-recovery')));
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester, {bool settle = true}) async {
    await tester.tap(find.byTooltip('Save recovery key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save to file'));
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> drainBackup(WidgetTester tester, bool Function() settled) async {
    for (var i = 0; i < 1000 && !settled(); i++) {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    expect(settled(), isTrue, reason: 'Backup must settle');
    await tester.pump();
  }

  Future<void> startBackup(WidgetTester tester, {bool wait = true}) async {
    final terminal = Completer<void>();
    backupProbe = () {
      if ({
            ExperimentalUserBackupPhase.complete,
            ExperimentalUserBackupPhase.cancelled,
            ExperimentalUserBackupPhase.failed,
            ExperimentalUserBackupPhase.reconciliationRequired,
            ExperimentalUserBackupPhase.cleanupRequired,
          }.contains(backup?.phase) &&
          !terminal.isCompleted) {
        terminal.complete();
      }
    };
    // Drain both queues: native IO uses the real loop while the widget-owned
    // wallet and its cancellation futures were created in the fake clock zone.
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Export encrypted backup'));
    });
    if (wait) {
      await drainBackup(tester, () => terminal.isCompleted);
    }
    backupProbe = null;
    if (wait && backup?.isBusy != true) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  Future<void> prepareRestore(WidgetTester tester) async {
    await open(tester, backupEnabled: true, restoreEnabled: true);
    await save(tester);
    source = KitSource(Uint8List.fromList(destination.file!));
    archivedHead = Uint8List.fromList(memory.data!.head!);
    await startBackup(tester);
    source = KitSource(Uint8List.fromList(destination.file!));
  }

  Future<void> startRestore(WidgetTester tester, {bool wait = true}) async {
    final terminal = Completer<void>();
    restoreProbe = () {
      if ({
            ExperimentalUserRestorePhase.complete,
            ExperimentalUserRestorePhase.cancelled,
            ExperimentalUserRestorePhase.failed,
            ExperimentalUserRestorePhase.reconciliationRequired,
            ExperimentalUserRestorePhase.cleanupRequired,
          }.contains(restore?.phase) &&
          !terminal.isCompleted) {
        terminal.complete();
      }
    };
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Restore encrypted backup'));
    });
    if (wait) await drainBackup(tester, () => terminal.isCompleted);
    restoreProbe = null;
    if (wait && restore?.isBusy != true) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
  }

  testWidgets(
    'recovery is reachable without provider login and unavailable capabilities stay disabled',
    (tester) async {
      await open(tester, enabled: false);
      expect(find.text('Backup & recovery'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Key'), findsNothing);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Backup'), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);
      expect(
        tester
            .widget<DocSafeActionCard>(
              find.widgetWithText(DocSafeActionCard, 'Password'),
            )
            .onPressed,
        isNull,
      );
      expect(find.textContaining('not enabled'), findsOneWidget);
    },
  );
  testWidgets(
    'modern recovery cards stay aligned and cancelling password is quiet',
    (tester) async {
      await open(
        tester,
        modern: true,
        passwordAction: () async {
          final value = await showBackupPasswordDialog(
            tester.element(find.byType(ExperimentalRecoveryPage)),
            creating: true,
          );
          value?.dispose();
          return value != null;
        },
      );
      final cards = find.byType(DocSafeActionCard);
      expect(cards, findsNWidgets(3));
      final y = tester.getCenter(cards.at(0)).dy;
      expect(tester.getCenter(cards.at(1)).dy, y);
      expect(tester.getCenter(cards.at(2)).dy, y);
      await tester.tap(find.byTooltip('Set backup password'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Action cancelled.'), findsNothing);
      expect(find.text('Unlock'), findsNothing);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
    },
  );

  testWidgets(
    'modern restore cancellation does not relock the current wallet or add status text',
    (tester) async {
      await open(
        tester,
        modern: true,
        restoreEnabled: true,
        restoreChooseKey: () async => null,
      );
      await startRestore(tester);
      expect(restore!.phase, ExperimentalUserRestorePhase.cancelled);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(find.text('Unlock'), findsNothing);
      expect(find.text('Action cancelled.'), findsNothing);
      expect(fresh.reserved, isFalse);
    },
  );

  testWidgets(
    'key setup uses actual crypto and registration without rendering the secret',
    (tester) async {
      await open(tester);
      await save(tester);
      expect(find.text('Recovery key saved and checked.'), findsOneWidget);
      expect(wallet.reviewedListing!.recovery!.entries, hasLength(1));
      expect(find.textContaining('DOCSAFE-RECOVERY-1:'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(destination.closed, isTrue);
      expect(destination.input!.every((b) => b == 0), isTrue);
    },
  );
  testWidgets(
    'cancelling confirmation does not allocate or change the wallet',
    (tester) async {
      await open(tester);
      final original = wallet.reviewedListing!.head;
      await tester.tap(find.byTooltip('Save recovery key'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(destination.writes, 0);
      expect(operation, isNull);
      expect(wallet.reviewedListing!.head, original);
    },
  );
  testWidgets('corrupt saved key is rejected and old wallet stays intact', (
    tester,
  ) async {
    final original = memory.data!.head;
    destination.fail = 'corrupt';
    await open(tester);
    await save(tester);
    expect(
      find.text(
        'Key setup did not finish. Your existing wallet has been kept.',
      ),
      findsOneWidget,
    );
    expect(memory.data!.head, original);
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(find.text('Recovery key saved and checked.'), findsNothing);
  });
  testWidgets('backgrounding a held key save hides data and cancels owned IO', (
    tester,
  ) async {
    destination.saveStarted = Completer<void>();
    destination.allowSave = Completer<void>();
    await open(tester);
    await save(tester, settle: false);
    await tester.runAsync(() => destination.saveStarted!.future);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(wallet.phase, ExperimentalWalletPhase.locked);
    expect(destination.input!.every((b) => b == 0), isTrue);
    expect(destination.closed, isTrue);
    expect(find.text('Recovery key saved and checked.'), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  });
  testWidgets(
    'failed close retains cleanup with retry and avoids a second write',
    (tester) async {
      destination.fail = 'close';
      await open(tester);
      await save(tester, settle: false);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(find.text('Retry cleanup'), findsOneWidget);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(operation!.isBusy, isTrue);
      destination.fail = null;
      await tester.ensureVisible(find.text('Retry cleanup'));
      await tester.tap(find.text('Retry cleanup'));
      await tester.pumpAndSettle();
      expect(operation!.isBusy, isFalse);
      expect(destination.writes, 1);
      expect(
        find.text('Cleanup finished. Check your saved key.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('recovery actions fit a small phone with 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, enabled: false);
    await tester.scrollUntilVisible(
      find.byTooltip('Restore encrypted backup'),
      100,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Restore'), findsOneWidget);
  });
  testWidgets(
    'saved-key Check uses actual proof without rendering secret or changing wallet',
    (tester) async {
      await open(tester, checkEnabled: true);
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!));
      final head = Uint8List.fromList(memory.data!.head!);
      await tester.tap(find.byTooltip('Check recovery key'));
      await tester.pumpAndSettle();
      expect(find.text('This key opens your wallet.'), findsOneWidget);
      expect(source!.reads, 1);
      expect(source!.closed, isTrue);
      expect(source!.reply, everyElement(0));
      expect(memory.data!.head, head);
      expect(find.textContaining('DOCSAFE-RECOVERY-1:'), findsNothing);
    },
  );
  testWidgets(
    'failed Check close keeps retry available and blocks another action',
    (tester) async {
      await open(tester, checkEnabled: true);
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!))
        ..failClose = true;
      await tester.tap(find.byTooltip('Check recovery key'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(check!.isBusy, isTrue);
      expect(find.text('Retry cleanup'), findsOneWidget);
      expect(find.text('This key opens your wallet.'), findsNothing);
      source!.failClose = false;
      await tester.tap(find.text('Retry cleanup'));
      await tester.pumpAndSettle();
      expect(check!.isBusy, isFalse);
      expect(source!.reads, 1);
      expect(
        find.text('Cleanup finished. Check your saved key.'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'owned Check picker survives pause while locked; background read cancels',
    (tester) async {
      final selected = Completer<ExperimentalKitSource?>();
      await open(
        tester,
        checkEnabled: true,
        chooseKey: () => selected.future,
        cancelKey: () async {
          if (!selected.isCompleted) selected.complete(null);
        },
      );
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!));
      source!.entered = Completer<void>();
      source!.allow = Completer<void>();
      await tester.tap(find.byTooltip('Check recovery key'));
      await tester.pump();
      expect(check!.awaitingExternalSelection, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(check!.awaitingExternalSelection, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      selected.complete(source);
      await tester.pump();
      await tester.runAsync(() => source!.entered!.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(source!.reply, everyElement(0));
      expect(source!.closed, isTrue);
      expect(find.text('This key opens your wallet.'), findsNothing);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'Backup uses actual crypto and verifies selected ciphertext without secret UI',
    (tester) async {
      await open(tester, backupEnabled: true);
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!));
      final head = Uint8List.fromList(memory.data!.head!);
      await startBackup(tester);
      expect(find.text('Encrypted backup saved and checked.'), findsOneWidget);
      expect(backup!.phase, ExperimentalUserBackupPhase.complete);
      expect(backupTarget.file.bytes, privateBackup.bytes);
      expect(published!.closed, isTrue);
      expect(source!.reply, everyElement(0));
      expect(memory.data!.head, isNot(head));
      final receipt = wallet
          .reviewedListing!
          .household!
          .profile
          .preferences!
          .lastVerifiedBackup;
      expect(receipt, isNotNull);
      expect(
        receipt!.archiveDigest,
        backup!.verifiedBackupReceipt!.archiveDigest,
      );
      expect(wallet.reviewedListing!.documents, isEmpty);
      expect(find.textContaining('DOCSAFE-RECOVERY-1:'), findsNothing);
    },
  );
  testWidgets(
    'Backup close failure retains retry without creating another file',
    (tester) async {
      await open(tester, backupEnabled: true);
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!));
      backupTarget.file.failClose = true;
      await startBackup(tester);
      expect(backup!.isBusy, isTrue);
      expect(find.text('Retry cleanup'), findsOneWidget);
      expect(
        find.text('The file was checked. Cleanup needs another try.'),
        findsOneWidget,
      );
      final writes = backupTarget.file.appends;
      backupTarget.file.failClose = false;
      await tester.tap(find.text('Retry cleanup'));
      await drainBackup(tester, () => !backup!.isBusy);
      await tester.pumpAndSettle();
      expect(backup!.isBusy, isFalse);
      expect(backupTarget.file.appends, writes);
      expect(
        find.text('Cleanup finished. Keep the selected backup file.'),
        findsOneWidget,
      );
      expect(find.text('Encrypted backup saved and checked.'), findsNothing);
    },
  );
  testWidgets(
    'changed backup readback retains uncertainty and existing wallet',
    (tester) async {
      await open(tester, backupEnabled: true);
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!));
      backupTarget.file.corrupt = 'changed';
      final head = Uint8List.fromList(memory.data!.head!);
      await startBackup(tester);
      expect(backup!.phase, ExperimentalUserBackupPhase.reconciliationRequired);
      expect(
        find.text(
          'Saving did not finish. Keep the selected file until it is checked.',
        ),
        findsOneWidget,
      );
      expect(memory.data!.head, head);
      expect(find.text('Encrypted backup saved and checked.'), findsNothing);
    },
  );
  testWidgets(
    'owned Backup picker remains locked; background key read cancels',
    (tester) async {
      final selected = Completer<ExperimentalKitSource?>();
      await open(
        tester,
        backupEnabled: true,
        chooseKey: () => selected.future,
        cancelKey: () async {
          if (!selected.isCompleted) selected.complete(null);
        },
      );
      await save(tester);
      source = KitSource(Uint8List.fromList(destination.file!));
      source!.entered = Completer<void>();
      source!.allow = Completer<void>();
      await startBackup(tester, wait: false);
      await drainBackup(
        tester,
        () => backup!.phase == ExperimentalUserBackupPhase.choosingKey,
      );
      expect(backup!.awaitingExternalSelection, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(backup!.awaitingExternalSelection, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      selected.complete(source);
      await drainBackup(tester, () => source!.entered!.isCompleted);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await drainBackup(tester, () => !backup!.isBusy);
      await tester.pumpAndSettle();
      expect(source!.reply, everyElement(0));
      expect(source!.closed, isTrue);
      expect(privateBackup.publications, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(find.text('Encrypted backup saved and checked.'), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'Restore verifies a separate enrollment and opens only on explicit choice',
    (tester) async {
      await prepareRestore(tester);
      final before = Uint8List.fromList(memory.data!.head!);
      await startRestore(tester);
      expect(
        find.text('Backup restored into a separate wallet.'),
        findsOneWidget,
      );
      expect(fresh.memory.data!.head, archivedHead);
      expect(memory.data!.head, before);
      expect(fresh.memory.data!.head, isNot(before));
      expect(source!.reply, everyElement(0));
      expect(openedRestored, isNull);
      expect(find.byTooltip('Open restored wallet'), findsOneWidget);
      await tester.tap(find.byTooltip('Open restored wallet'));
      await tester.pumpAndSettle();
      expect(openedRestored, fresh.memory.enrollmentId);
      expect(find.textContaining('DOCSAFE-RECOVERY-1:'), findsNothing);
    },
  );
  testWidgets(
    'new-device recovery needs no old controller or provider account',
    (tester) async {
      await prepareRestore(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        DocSafeApp(
          home: ExperimentalRecoveryPage(
            workflowLocking: true,
            services: ExperimentalRecoveryServices(
              createRestore: (changed) =>
                  createRestore(changed, withoutWallet: true),
              openRestoredWallet: (locator) async {
                openedRestored = locator;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Save recovery key'), findsNothing);
      expect(find.text('Unlock'), findsNothing);
      expect(find.byTooltip('Continue with Google'), findsNothing);
      expect(find.byTooltip('Restore encrypted backup'), findsOneWidget);
      memory.root?.fillRange(0, memory.root!.length, 0);
      memory.root = null;
      memory.record = null;
      await startRestore(tester);
      expect(
        find.text('Backup restored into a separate wallet.'),
        findsOneWidget,
      );
      expect(fresh.memory.record, isNotNull);
      expect(restore!.phase, ExperimentalUserRestorePhase.complete);
    },
  );
  testWidgets(
    'cancelled Restore key selection does not allocate another wallet',
    (tester) async {
      await open(
        tester,
        restoreEnabled: true,
        restoreChooseKey: () async => null,
      );
      final before = Uint8List.fromList(memory.data!.head!);
      await startRestore(tester);
      expect(find.text('Action cancelled.'), findsNothing);
      expect(fresh.memory.wraps, 0);
      expect(memory.data!.head, before);
      expect(find.byTooltip('Open restored wallet'), findsNothing);
    },
  );
  testWidgets('invalid Restore key cannot show success or Open', (
    tester,
  ) async {
    await prepareRestore(tester);
    source!.file[0] ^= 1;
    final before = Uint8List.fromList(memory.data!.head!);
    await startRestore(tester);
    expect(
      find.text('Restore did not finish. Check your key and backup.'),
      findsOneWidget,
    );
    expect(fresh.memory.wraps, 0);
    expect(memory.data!.head, before);
    expect(find.byTooltip('Open restored wallet'), findsNothing);
  });
  testWidgets(
    'Restore close failure retains retry without another enrollment or Open',
    (tester) async {
      await prepareRestore(tester);
      restoreArchive.failClose = true;
      await startRestore(tester);
      expect(find.text('Retry cleanup'), findsOneWidget);
      expect(
        find.text('Cleanup needs another try. Your files have been kept.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Open restored wallet'), findsNothing);
      expect(fresh.memory.wraps, 1);
      restoreArchive.failClose = false;
      await tester.tap(find.text('Retry cleanup'));
      await drainBackup(tester, () => !restore!.isBusy);
      await tester.pumpAndSettle();
      expect(
        find.text('Cleanup finished. Keep your original files.'),
        findsOneWidget,
      );
      expect(fresh.memory.wraps, 1);
      expect(find.byTooltip('Open restored wallet'), findsNothing);
    },
  );
  testWidgets(
    'new-port authentication owns inactive focus but hidden always cancels Restore',
    (tester) async {
      await prepareRestore(tester);
      fresh.wrapEntered = Completer<void>();
      fresh.wrapReply = Completer<Uint8List>();
      fresh.hideReservation = true;
      authOwnsFocus = true;
      await startRestore(tester, wait: false);
      await drainBackup(tester, () => fresh.wrapEntered!.isCompleted);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(restore!.isBusy, isTrue);
      expect(fresh.received!.any((b) => b != 0), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await drainBackup(tester, () => !restore!.isBusy);
      await tester.pumpAndSettle();
      expect(fresh.received, everyElement(0));
      expect(fresh.memory.record, isNull);
      expect(
        restore!.phase,
        ExperimentalUserRestorePhase.reconciliationRequired,
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(
        find.text('Restore needs a check. Your existing files have been kept.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Open restored wallet'), findsNothing);
    },
  );
  testWidgets('new-device Restore fits small screen with 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      DocSafeApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: ExperimentalRecoveryPage(
            workflowLocking: true,
            services: ExperimentalRecoveryServices(
              createRestore: (changed) =>
                  createRestore(changed, withoutWallet: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Restore your wallet'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
