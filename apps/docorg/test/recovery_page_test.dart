import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/recovery_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_recovery_setup.dart';
import 'package:vault_crypto/experimental_recovery_check.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';
import '../../../packages/vault_crypto/test/experimental_recovery_setup_test.dart'
    show KitDestination;
import '../../../packages/vault_crypto/test/experimental_recovery_check_test.dart'
    show KitSource;

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late KitDestination destination;
  ExperimentalRecoverySetup? operation;
  ExperimentalRecoveryCheck? check;
  KitSource? source;
  setUp(() async {
    memory = MemoryPort();
    destination = KitDestination();
    operation = null;
    check = null;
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
    await check?.dispose();
    await operation?.dispose();
    await wallet.dispose();
    destination.file?.fillRange(0, destination.file!.length, 0);
    memory.dispose();
  });
  Future<void> open(
    WidgetTester tester, {
    bool enabled = true,
    bool checkEnabled = false,
    Future<ExperimentalKitSource?> Function()? chooseKey,
    Future<void> Function()? cancelKey,
  }) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          controller: wallet,
          recoveryServices: enabled
              ? ExperimentalRecoveryServices(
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
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue with Apple'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byTooltip('Backup & recovery').hitTestable(),
      100,
    );
    await tester.tap(find.byTooltip('Backup & recovery').hitTestable());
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

  testWidgets(
    'recovery is reachable without provider login and unavailable capabilities stay disabled',
    (tester) async {
      await open(tester, enabled: false);
      expect(find.text('Backup & recovery'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Key'), findsOneWidget);
      expect(find.text('Backup'), findsOneWidget);
      expect(find.text('Restore'), findsOneWidget);
      expect(
        tester
            .widget<DocSafeIconAction>(
              find.widgetWithText(DocSafeIconAction, 'Key'),
            )
            .onPressed,
        isNull,
      );
      expect(find.textContaining('not enabled'), findsOneWidget);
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
}
