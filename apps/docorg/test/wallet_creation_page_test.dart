import 'dart:async';

import 'package:docorg/dev/wallet_creation_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_wallet_creation.dart';

import '../../../packages/vault_crypto/test/experimental_wallet_creation_test.dart'
    show CreationPort;

void main() {
  late CreationPort port;
  String? created;
  setUp(() {
    port = CreationPort();
    created = null;
  });
  tearDown(() async {
    port.failClose = false;
    port.failCancel = false;
    port.failStoreClose = false;
    await ExperimentalWalletCreationPage.finishPendingCleanup();
    port.memory.dispose();
  });
  Future<void> open(WidgetTester tester, {bool ownsFocus = false}) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                created = await Navigator.of(context).push<String>(
                  MaterialPageRoute(
                    builder: (_) => ExperimentalWalletCreationPage(
                      create: (changed) => ExperimentalWalletCreation(
                        port: port,
                        onChanged: changed,
                      ),
                      authenticationOwnsFocus: () => ownsFocus,
                    ),
                  ),
                );
              },
              child: const Text('Create'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Create'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('new wallet publishes and returns the exact saved locator', (
    tester,
  ) async {
    await open(tester);
    await tester.pumpAndSettle();
    expect(created, port.enrollmentId);
    expect(created, isNotNull);
    expect(ExperimentalWalletCreationPage.hasPendingCreation, isFalse);
    expect(port.events, contains('publish'));
    expect(tester.takeException(), isNull);
  });
  testWidgets('failed cleanup keeps the exact setup owner until retry', (
    tester,
  ) async {
    port.failClose = true;
    await open(tester);
    await tester.pumpAndSettle();
    expect(ExperimentalWalletCreationPage.hasPendingCreation, isTrue);
    expect(find.byTooltip('Finish wallet setup cleanup'), findsOneWidget);
    port.failClose = false;
    await tester.tap(find.byTooltip('Finish wallet setup cleanup'));
    await tester.pumpAndSettle();
    expect(ExperimentalWalletCreationPage.hasPendingCreation, isFalse);
    expect(find.text('Setup closed. Check saved wallets.'), findsOneWidget);
    expect(created, isNull);
  });
  testWidgets(
    'owned authentication inactive is allowed but background cancels',
    (tester) async {
      port.wrapGate = Completer<void>();
      await open(tester, ownsFocus: true);
      expect(port.wrapEntered.isCompleted, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(port.events, isNot(contains('cancel')));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(port.events, contains('cancel'));
      expect(port.events, isNot(contains('publish')));
      expect(created, isNull);
      expect(ExperimentalWalletCreationPage.hasPendingCreation, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );
}
