import 'dart:convert';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/reminder_notifications.dart';
import 'package:docorg/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

String hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late MemoryPort port;
  late ExperimentalWalletController wallet;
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
    await wallet.importDocument(
      plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
      sourceDisplayName: 'Fictional passport',
      kind: ExperimentalDocumentKind.passport,
      personIds: {'self'},
      knownPeople: {'self'},
    );
  });
  tearDown(() async {
    await wallet.dispose();
    port.dispose();
  });
  Future<void> setPreferences(ExperimentalUserPreferences preferences) =>
      wallet.updateHousehold(
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Fictional Owner',
            preferences: preferences,
          ),
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );

  test('notification projection is off by default, minimal, and excludes replaced/disabled sources', () async {
    expect(docSafeNotificationRules(wallet.reviewedListing!), isEmpty);
    final document = wallet.reviewedListing!.documents.single;
    final reminder = DocumentExpiryReminder(
      documentId: hex(document.documentId),
      sourceAssetIds: document.payloadIds.map(hex),
      expiresOn: ReminderDay(2027, 1, 1),
    );
    final preferences = ExperimentalUserPreferences(
      phoneNotificationsRequested: true,
      expiryReminders: [reminder],
      backupReminder: BackupReminderFrequency.weekly,
      remindersEnabledAtUtc: DateTime.utc(2026, 11, 15),
    );
    await setPreferences(preferences);
    final rules = docSafeNotificationRules(wallet.reviewedListing!);
    expect(rules.length, 2);
    expect(
      rules.every(
        (r) => r.keys.toSet().difference({'id', 'first', 'repeat'}).isEmpty,
      ),
      isTrue,
    );
    expect(jsonEncode(rules), isNot(contains('Fictional')));
    expect(rules.last['first'], '2026-12-25');
    await setPreferences(
      preferences.withExpiry(
        DocumentExpiryReminder(
          documentId: reminder.documentId,
          sourceAssetIds: {'f' * 32},
          expiresOn: reminder.expiresOn,
        ),
      ),
    );
    expect(
      docSafeNotificationRules(wallet.reviewedListing!).map((r) => r['id']),
      ['backup'],
    );
    await setPreferences(
      preferences.copyWith(phoneNotificationsRequested: false),
    );
    expect(docSafeNotificationRules(wallet.reviewedListing!), isEmpty);
  });

  for (final granted in [true, false]) {
    testWidgets(
      'first document reminder requests notification permission on Save: $granted',
      (tester) async {
        await setPreferences(ExperimentalUserPreferences());
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(
                DocSafeReminderNotifications.channel,
                null,
              );
        });
        final calls = <MethodCall>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(DocSafeReminderNotifications.channel, (
              call,
            ) async {
              calls.add(call);
              return call.method == 'requestPermission' ? granted : true;
            });
        await tester.pumpWidget(
          DocSafeApp(
            home: ExperimentalEnrolledWalletPage(
              controller: wallet,
              requireSavedProfile: false,
            ),
          ),
        );
        await tester.tap(find.text('Fictional passport'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('documentExpiryReminder')),
        );
        await tester.tap(find.byKey(const ValueKey('documentExpiryReminder')));
        await tester.pumpAndSettle();
        expect(calls.where((c) => c.method == 'requestPermission'), isEmpty);
        await tester.tap(find.byKey(const ValueKey('expiryDate')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        expect(calls.where((c) => c.method == 'requestPermission'), isEmpty);
        await tester.tap(find.byKey(const ValueKey('expirySave')));
        await tester.pumpAndSettle();
        expect(calls.where((c) => c.method == 'requestPermission').length, 1);
        final preferences =
            wallet.reviewedListing!.household!.profile.preferences!;
        expect(preferences.expiryReminders.length, 1);
        expect(preferences.phoneNotificationsRequested, granted);
        if (!granted) {
          expect(
            find.text(
              'Reminder saved in DocSafe. Phone notifications are blocked. Enable them in Preferences.',
            ),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
        debugDefaultTargetPlatformOverride = null;
      },
    );
  }

  testWidgets(
    'document date saves encrypted, survives reopen and appears under home bell',
    (tester) async {
      final document = wallet.reviewedListing!.documents.single;
      final reminder = DocumentExpiryReminder(
        documentId: hex(document.documentId),
        sourceAssetIds: document.payloadIds.map(hex),
        expiresOn: ReminderDay(2027, 1, 1),
      );
      await setPreferences(
        ExperimentalUserPreferences(expiryReminders: [reminder]),
      );
      await tester.pumpWidget(
        DocSafeApp(
          home: ExperimentalEnrolledWalletPage(
            controller: wallet,
            requireSavedProfile: false,
          ),
        ),
      );
      await tester.tap(find.text('Fictional passport'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('documentExpiryReminder')),
      );
      await tester.tap(find.byKey(const ValueKey('documentExpiryReminder')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expirySave')));
      await tester.pumpAndSettle();
      expect(
        wallet
            .reviewedListing!
            .household!
            .profile
            .preferences!
            .expiryReminders
            .single
            .expiresOn,
        reminder.expiresOn,
      );
      await tester.tap(find.byKey(const ValueKey('reminderCenter')));
      await tester.pumpAndSettle();
      expect(find.text('Fictional passport'), findsOneWidget);
      expect(find.text('Expiry reminder'), findsOneWidget);
      await tester.runAsync(() async {
        await wallet.lock();
        await wallet.unlock();
      });
      await tester.pumpAndSettle();
      expect(
        wallet
            .reviewedListing!
            .household!
            .profile
            .preferences!
            .expiryReminders
            .single
            .expiresOn,
        reminder.expiresOn,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
