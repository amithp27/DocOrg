import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/recovery_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_local_repair_input.dart';
import 'package:vault_crypto/experimental_user_restore.dart';

import '../../../packages/vault_crypto/test/experimental_local_repair_test.dart'
    show Fixture;
import '../../../packages/vault_crypto/test/experimental_recovery_check_test.dart'
    show KitSource;
import '../../../packages/vault_crypto/test/experimental_user_restore_test.dart'
    show FreshPort;

void main() {
  late Fixture fixture;
  late FreshPort fresh;
  late KitSource key;
  ExperimentalUserRestore? operation;
  ExperimentalLocalRepairArchiveInput? input;
  String? opened;
  var nativeClosed = false,
      failClose = false,
      cancelKey = false,
      authFocus = false;
  Completer<void>? choiceWait;
  late Completer<void> choiceEntered;
  setUp(() async {
    final (generated, savedKey) = await Fixture.generatedWithKey();
    fixture = generated;
    fresh = FreshPort();
    key = KitSource(savedKey);
    operation = null;
    input = null;
    opened = null;
    nativeClosed = failClose = cancelKey = authFocus = false;
    choiceWait = null;
    choiceEntered = Completer<void>();
  });
  tearDown(() async {
    failClose = false;
    key.failClose = false;
    key.failInterrupt = false;
    if (choiceWait?.isCompleted == false) choiceWait!.complete();
    await operation?.dispose();
    await input?.close();
    fixture.recovery.dispose();
    key.file.fillRange(0, key.file.length, 0);
    fresh.memory.dispose();
  });
  ExperimentalUserRestore create(void Function() changed) =>
      operation = ExperimentalUserRestore(
        lockExistingWallet: () async {},
        chooseKey: () async => cancelKey ? null : key,
        chooseArchive: () async {
          choiceEntered.complete();
          await choiceWait?.future;
          return input = ExperimentalLocalRepairArchiveInput(
            source: fixture.source,
            selection: fixture.selection,
            isCurrent: () => true,
            cancelSource: () async => fixture.source.onRevoked?.call(),
            closeSource: () async {
              if (failClose) throw StateError('Generated release failure');
              fixture.source.onRevoked?.call();
              nativeClosed = true;
            },
          );
        },
        cancelKeySelection: key.interrupt,
        cancelArchiveSelection: () async {
          if (choiceWait?.isCompleted == false) choiceWait!.complete();
          await input?.close();
        },
        waitForForeground: () async {},
        isCurrent: () => true,
        archiveSelectionIsExternal: false,
        prepareArchive: (selected, engine, secret, vault, envelope) =>
            (selected as ExperimentalLocalRepairArchiveInput).prepare(
              sodium: engine,
              recoveryKey: secret,
              vaultId: vault,
              envelopeId: envelope,
            ),
        createFreshPort: () => fresh,
        onChanged: changed,
      );
  Future<void> show(WidgetTester tester, {bool large = false}) async {
    final page = ExperimentalRecoveryPage(
      workflowLocking: true,
      authenticationOwnsFocus: () => authFocus,
      services: ExperimentalRecoveryServices(
        createRepair: create,
        openRestoredWallet: (locator) async => opened = locator,
      ),
    );
    await tester.pumpWidget(
      DocSafeApp(
        home: large
            ? MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: page,
              )
            : page,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> until(WidgetTester tester, bool Function() done) async {
    for (var n = 0; n < 600 && !done(); n++) {
      await tester.pump(const Duration(milliseconds: 1));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 1)),
      );
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
    await tester.pump();
    expect(done(), isTrue);
  }

  Future<void> start(WidgetTester tester, {bool wait = true}) async {
    await tester.runAsync(
      () async => tester.tap(find.byTooltip('Recover files on this phone')),
    );
    if (wait) {
      await until(tester, () => operation != null && !operation!.isBusy);
      await tester.pumpAndSettle();
    }
  }

  Future<void> resume(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'account-free Recover proves local bytes and opens separate wallet only explicitly',
    (tester) async {
      final before = Map.of(fixture.store.files), head = fixture.store.head;
      fresh.onCancel = () => expect(nativeClosed, isTrue);
      await show(tester);
      expect(find.text('Recover'), findsOneWidget);
      expect(find.text('Unlock'), findsNothing);
      expect(find.byTooltip('Continue with Google'), findsNothing);
      await start(tester);
      expect(
        find.text(
          'Wallet recovered separately. Your existing files were kept.',
        ),
        findsOneWidget,
      );
      expect(operation!.phase, ExperimentalUserRestorePhase.complete);
      expect(opened, isNull);
      expect(key.reply, everyElement(0));
      expect(fixture.store.files, before);
      expect(fixture.store.head, head);
      expect(find.textContaining('DOCSAFE-RECOVERY-1:'), findsNothing);
      await tester.tap(find.byTooltip('Open restored wallet'));
      await tester.pumpAndSettle();
      expect(opened, fresh.enrollmentId);
    },
  );
  testWidgets('invalid saved key refuses Recover with no destination or Open', (
    tester,
  ) async {
    key.file[0] ^= 1;
    await show(tester);
    await start(tester);
    expect(
      find.text('Recovery did not finish. Check your saved key.'),
      findsOneWidget,
    );
    expect(fresh.reserved, isFalse);
    expect(opened, isNull);
    expect(find.byTooltip('Open restored wallet'), findsNothing);
  });
  testWidgets('cancelled key selection does not inspect local source', (
    tester,
  ) async {
    cancelKey = true;
    await show(tester);
    await start(tester);
    expect(find.text('Action cancelled.'), findsOneWidget);
    expect(choiceEntered.isCompleted, isFalse);
    expect(fresh.reserved, isFalse);
  });
  testWidgets(
    'failed local release shows cleanup and cannot publish or rerun Recover',
    (tester) async {
      failClose = true;
      await show(tester);
      await start(tester, wait: false);
      await until(
        tester,
        () =>
            operation?.phase == ExperimentalUserRestorePhase.cleanupRequired &&
            find
                .text('Cleanup needs another try. Your files have been kept.')
                .evaluate()
                .isNotEmpty,
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry cleanup'), findsOneWidget);
      expect(fresh.memory.record, isNull);
      expect(find.byTooltip('Open restored wallet'), findsNothing);
      failClose = false;
      await tester.runAsync(() async => tester.tap(find.text('Retry cleanup')));
      await until(
        tester,
        () => find
            .text('Cleanup finished. Keep your original files.')
            .evaluate()
            .isNotEmpty,
      );
      await tester.pump();
      expect(fresh.memory.record, isNull);
      expect(find.byTooltip('Open restored wallet'), findsNothing);
      final action = tester.widget<DocSafeIconAction>(
        find.ancestor(
          of: find.byTooltip('Recover files on this phone'),
          matching: find.byType(DocSafeIconAction),
        ),
      );
      expect(action.onPressed, isNull);
    },
  );
  testWidgets(
    'local acquisition background cancels without system-picker grace',
    (tester) async {
      choiceWait = Completer<void>();
      await show(tester);
      await start(tester, wait: false);
      await until(tester, () => choiceEntered.isCompleted);
      expect(operation!.awaitingExternalSelection, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await until(tester, () => !operation!.isBusy);
      expect(fresh.reserved, isFalse);
      await resume(tester);
      expect(find.text('Action cancelled.'), findsOneWidget);
      expect(find.byTooltip('Open restored wallet'), findsNothing);
    },
  );
  testWidgets(
    'Recover recognizes actual new-root auth focus but hidden wipes it',
    (tester) async {
      fresh.wrapEntered = Completer<void>();
      fresh.wrapReply = Completer<Uint8List>();
      fresh.hideReservation = true;
      authFocus = true;
      await show(tester);
      await start(tester, wait: false);
      await until(tester, () => fresh.wrapEntered!.isCompleted);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(operation!.isBusy, isTrue);
      expect(fresh.received!.any((b) => b != 0), isTrue);
      await tester.runAsync(() async {
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      });
      await until(tester, () => !operation!.isBusy);
      expect(fresh.received, everyElement(0));
      expect(fresh.memory.record, isNull);
      await resume(tester);
      expect(
        find.text(
          'Recovery needs a check. Your existing files have been kept.',
        ),
        findsOneWidget,
      );
      expect(find.byTooltip('Open restored wallet'), findsNothing);
    },
  );
  testWidgets('Recover icon captions fit small screen at 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await show(tester, large: true);
    await tester.scrollUntilVisible(
      find.byTooltip('Recover files on this phone'),
      120,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Recover'), findsOneWidget);
  });
  testWidgets(
    'legacy wallet requests storage update and preserves valid recovery key',
    (tester) async {
      fixture.recovery.dispose();
      key.file.fillRange(0, key.file.length, 0);
      final (generated, savedKey) = await Fixture.generatedWithKey(
        legacy: true,
      );
      fixture = generated;
      key = KitSource(savedKey);
      final before = Map.of(fixture.store.files);
      await show(tester);
      await start(tester);
      expect(
        find.text(
          'This wallet needs a storage update. Keep your original files and recovery key.',
        ),
        findsOneWidget,
      );
      expect(fresh.reserved, isFalse);
      expect(fixture.store.files, before);
      expect(find.byTooltip('Open restored wallet'), findsNothing);
      final action = tester.widget<DocSafeIconAction>(
        find.ancestor(
          of: find.byTooltip('Recover files on this phone'),
          matching: find.byType(DocSafeIconAction),
        ),
      );
      expect(action.onPressed, isNull);
    },
  );
}
