import 'dart:async';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/android_original_download_services.dart';
import 'package:docorg/dev/original_download_services.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';
import '../../../packages/vault_crypto/test/experimental_user_original_download_test.dart'
    show UserTarget;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  late UserTarget target;
  var picks = 0, unlocks = 0;
  Completer<void>? chooseEntered, allowChoose;
  setUp(() async {
    memory = MemoryPort();
    picks = 0;
    unlocks = 0;
    chooseEntered = null;
    allowChoose = null;
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
    await wallet.importDocument(
      plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
      sourceDisplayName: 'Fictional UI document',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    memory.onUnwrap = () => unlocks++;
    target = UserTarget(wallet);
  });
  tearDown(() async {
    target.data.failClose = false;
    target.data.failInterrupt = false;
    if (allowChoose?.isCompleted == false) allowChoose!.complete();
    await wallet.dispose();
    memory.dispose();
  });
  void resume(WidgetTester tester) {
    if (tester.binding.lifecycleState == AppLifecycleState.paused) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    }
    if (tester.binding.lifecycleState == AppLifecycleState.hidden) {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  void background(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  ExperimentalOriginalDownloadServices services() =>
      ExperimentalOriginalDownloadServices(
        chooseTarget: (hint, register) async {
          expect(wallet.phase, ExperimentalWalletPhase.locked);
          picks++;
          register(target);
          chooseEntered?.complete();
          await allowChoose?.future;
          return target;
        },
        cancelSelection: () async {
          if (allowChoose?.isCompleted == false) allowChoose!.complete();
        },
        waitForForeground: () async {},
      );
  Future<void> show(
    WidgetTester tester, {
    bool admitted = true,
    ExperimentalOriginalDownloadServices? supplied,
  }) async {
    resume(tester);
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          workflowLocking: true,
          key: ObjectKey(wallet),
          controller: wallet,
          originalDownloadServices: admitted ? supplied ?? services() : null,
        ),
      ),
    );
    await tester.tap(find.text('Fictional UI document'));
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Download original document'));
    await tester.pumpAndSettle();
    expect(find.text('Download original?'), findsOneWidget);
    expect(
      find.text(
        'This saves a decrypted copy outside DocSafe. Other apps may be able to read it.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Download'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Download stays disabled without an explicitly supplied target adapter',
    (tester) async {
      await show(tester, admitted: false);
      final button = tester.widget<DocSafeIconAction>(
        find.ancestor(
          of: find.byIcon(Icons.download_outlined),
          matching: find.byType(DocSafeIconAction),
        ),
      );
      expect(button.onPressed, isNull);
      expect(picks, 0);
    },
  );
  testWidgets(
    'declining original-copy warning preserves document details without choosing a file',
    (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Download original document'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(picks, 0);
      expect(unlocks, 0);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(find.text('Fictional UI document'), findsOneWidget);
      expect(find.text('Download original?'), findsNothing);
    },
  );
  testWidgets(
    'confirmed Download uses fresh unlock and returns to locked home after verified copy',
    (tester) async {
      await show(tester);
      await confirm(tester);
      expect(picks, 1);
      expect(unlocks, 1);
      expect(target.data.bytes, [1, 2, 3]);
      expect(target.closed, isTrue);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(find.text('Downloaded'), findsOneWidget);
      expect(find.byTooltip('Unlock wallet'), findsOneWidget);
    },
  );
  testWidgets(
    'concrete Android composition completes the consent-to-channel copy journey',
    (tester) async {
      const channel = MethodChannel('docsafe.test.download.widget.composition');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      final bytes = <int>[];
      var read = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'select') {
          expect(wallet.phase, ExperimentalWalletPhase.locked);
        } else if (call.method == 'authorize') {
          expect(wallet.phase, ExperimentalWalletPhase.ready);
          expect(unlocks, 1);
          final args = call.arguments as Map;
          expect(args['enrollment'], memory.enrollmentId);
          expect(args['store'], memory.storeId);
        } else if (call.method == 'append') {
          bytes.addAll((call.arguments as Map)['bytes'] as Uint8List);
        } else if (call.method == 'read') {
          if (read) return null;
          read = true;
          return Uint8List.fromList(bytes);
        }
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await show(
        tester,
        supplied: ExperimentalAndroidOriginalDownloadServices.create(
          scope: () =>
              (enrollment: memory.enrollmentId!, store: memory.storeId!),
          waitForForeground: () async {},
          channel: channel,
        ),
      );
      await confirm(tester);
      expect(bytes, [1, 2, 3]);
      expect(
        calls,
        containsAllInOrder([
          'select',
          'authorize',
          'begin',
          'append',
          'seal',
          'openRead',
          'read',
          'read',
          'closeRead',
          'interrupt',
          'close',
        ]),
      );
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(find.text('Downloaded'), findsOneWidget);
      expect(
        ExperimentalAndroidOriginalDownloadServices.realDownloadAdmitted,
        false,
      );
    },
  );
  testWidgets(
    'backgrounding during consent closes the exact dialog without opening a target',
    (tester) async {
      await show(tester);
      await tester.tap(find.byTooltip('Download original document'));
      await tester.pumpAndSettle();
      background(tester);
      await tester.pumpAndSettle();
      resume(tester);
      await tester.pumpAndSettle();
      expect(find.text('Download original?'), findsNothing);
      expect(picks, 0);
      expect(target.data.opens, 0);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  testWidgets(
    'owned picker background transition completes while the vault stays locked',
    (tester) async {
      chooseEntered = Completer<void>();
      allowChoose = Completer<void>();
      await show(tester);
      await confirm(tester);
      expect(chooseEntered!.isCompleted, isTrue);
      background(tester);
      await tester.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(target.closed, isFalse);
      resume(tester);
      allowChoose!.complete();
      await tester.pumpAndSettle();
      expect(target.data.bytes, [1, 2, 3]);
      expect(unlocks, 1);
      expect(target.closed, isTrue);
      expect(find.text('Downloaded'), findsOneWidget);
    },
  );
  testWidgets(
    'background during original copy keeps the partial-output warning after cleanup',
    (tester) async {
      target.data.hold = 'append';
      target.data.entered = Completer<void>();
      target.data.allow = Completer<void>();
      await show(tester);
      await confirm(tester);
      expect(target.data.entered!.isCompleted, isTrue);
      background(tester);
      await tester.pumpAndSettle();
      resume(tester);
      await tester.pumpAndSettle();
      expect(target.closed, isTrue);
      expect(target.data.parts, isNotEmpty);
      expect(
        find.text(
          'Download did not finish. A decrypted copy may remain in the selected folder.',
        ),
        findsOneWidget,
      );
      expect(find.text('Downloaded'), findsNothing);
      expect(wallet.phase, ExperimentalWalletPhase.locked);
    },
  );
  testWidgets(
    'failed Download remains owned across home disposal and a replacement home retries it',
    (tester) async {
      target.data.failClose = true;
      await show(tester);
      await confirm(tester);
      final oldWallet = wallet, head = Uint8List.fromList(memory.data!.head!);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      wallet = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => memory,
      );
      await tester.pumpWidget(
        DocSafeApp(
          home: ExperimentalEnrolledWalletPage(
            requireSavedProfile: false,
            workflowLocking: true,
            key: ObjectKey(wallet),
            controller: wallet,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final retry = find.byTooltip('Finish closing Download');
      await tester.ensureVisible(retry);
      target.data.failClose = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(target.closed, isTrue);
      expect(picks, 1);
      expect(memory.data!.head, head);
      expect(find.byTooltip('Finish closing Download'), findsNothing);
      await wallet.unlock();
      await tester.pumpAndSettle();
      expect(wallet.documents.single.name, 'Fictional UI document');
      await oldWallet.dispose();
    },
  );
  testWidgets(
    'failed Download cleanup remains available through the home Retry action',
    (tester) async {
      target.data.failClose = true;
      await show(tester);
      await confirm(tester);
      expect(
        find.text('Finish closing Download before trying again.'),
        findsOneWidget,
      );
      final retry = find.byTooltip('Finish closing Download');
      await tester.ensureVisible(retry);
      target.data.failClose = false;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(target.closed, isTrue);
      expect(picks, 1);
      expect(target.data.opens, 1);
      expect(
        find.text('Finish closing Download before trying again.'),
        findsNothing,
      );
    },
  );
}
