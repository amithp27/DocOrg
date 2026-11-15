import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/reminder_notifications.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

void main() {
  late MemoryPort port;
  late ExperimentalWalletController wallet;
  late List<String> calls;
  var granted = true;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    await wallet.unlock();
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Fictional Owner'),
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    for (final name in ['Fictional first', 'Fictional second']) {
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: name,
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
    }
    calls = [];
    granted = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DocSafeReminderNotifications.channel, (
          call,
        ) async {
          calls.add(call.method);
          return call.method == 'replaceSchedule' || granted;
        });
  });
  tearDown(() async {
    await wallet.dispose();
    port.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DocSafeReminderNotifications.channel, null);
  });
  Future<void> show(WidgetTester t) async {
    await t.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          controller: wallet,
          requireSavedProfile: false,
        ),
      ),
    );
    await t.tap(find.byTooltip('User'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Preferences'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Preferences'));
    await t.pumpAndSettle();
  }

  Future<void> row(WidgetTester t, String key) async {
    final target = find.byKey(ValueKey(key));
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  testWidgets(
    'default sorting and backup interval persist together and apply after reopen',
    (t) async {
      expect(wallet.documents.first.name, 'Fictional second');
      await show(t);
      await row(t, 'preference-sort');
      await t.tap(find.widgetWithText(SimpleDialogOption, 'Oldest first'));
      await t.pumpAndSettle();
      expect(wallet.documents.first.name, 'Fictional first');
      await row(t, 'preference-backup');
      await t.tap(find.widgetWithText(SimpleDialogOption, 'Monthly'));
      await t.pumpAndSettle();
      var preferences = wallet.reviewedListing!.household!.profile.preferences!;
      expect(preferences.sort, PreferredDocumentSort.oldestFirst);
      expect(preferences.backupReminder, BackupReminderFrequency.monthly);
      expect(preferences.remindersEnabledAtUtc, isNotNull);
      expect(preferences.lastVerifiedBackup, isNull);
      await t.runAsync(() async {
        await wallet.lock();
        await wallet.unlock();
      });
      await t.pumpAndSettle();
      preferences = wallet.reviewedListing!.household!.profile.preferences!;
      expect(preferences.backupReminder, BackupReminderFrequency.monthly);
      expect(wallet.documents.first.name, 'Fictional first');
      expect(preferences.phoneNotificationsRequested, isFalse);
    },
  );
  testWidgets('cancel default sort leaves encrypted state unchanged', (
    t,
  ) async {
    await show(t);
    final head = wallet.reviewedListing!.head;
    await row(t, 'preference-sort');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(wallet.reviewedListing!.head, head);
    expect(wallet.documents.first.name, 'Fictional second');
  });
  testWidgets(
    'storage shows saved encrypted sizes without publishing or unlocking; lock conceals data',
    (t) async {
      await show(t);
      var unwraps = 0;
      port.onUnwrap = () => unwraps++;
      final head = wallet.reviewedListing!.head;
      await row(t, 'preference-storage');
      expect(find.text('Saved encrypted files'), findsOneWidget);
      expect(find.text('Fictional first'), findsOneWidget);
      expect(find.text('Fictional second'), findsOneWidget);
      expect(wallet.reviewedListing!.head, head);
      expect(unwraps, 0);
      await t.runAsync(wallet.lock);
      await t.pumpAndSettle();
      expect(find.text('Fictional first'), findsNothing);
      expect(find.text('Fictional second'), findsNothing);
      expect(find.text('Wallet changed'), findsOneWidget);
    },
  );
  for (final allowed in [true, false]) {
    testWidgets(
      'notification preference distinguishes explicit consent and OS permission: $allowed',
      (t) async {
        granted = allowed;
        await show(t);
        expect(calls.where((c) => c == 'requestPermission'), isEmpty);
        await row(t, 'preference-notifications');
        expect(calls.where((c) => c == 'requestPermission').length, 1);
        expect(
          wallet
                  .reviewedListing!
                  .household!
                  .profile
                  .preferences
                  ?.phoneNotificationsRequested ??
              false,
          allowed,
        );
        if (allowed) {
          await row(t, 'preference-notifications');
          expect(
            wallet
                .reviewedListing!
                .household!
                .profile
                .preferences!
                .phoneNotificationsRequested,
            isFalse,
          );
          expect(calls.where((c) => c == 'requestPermission').length, 1);
        }
        expect(t.takeException(), isNull);
      },
    );
  }
}
