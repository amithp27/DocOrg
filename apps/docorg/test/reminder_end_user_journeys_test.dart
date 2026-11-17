import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/reminder_notifications.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';
import 'support/wallet_actions.dart';

void main() {
  late MemoryPort port;
  late ExperimentalWalletController wallet;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          DocSafeReminderNotifications.channel,
          (_) async => true,
        );
    wallet = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    await wallet.unlock();
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Fictional Owner'),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Fictional Family'),
        ],
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
  });
  tearDown(() async {
    await wallet.dispose();
    port.dispose();
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(DocSafeReminderNotifications.channel, null);
  });
  Future<void> launch(WidgetTester t) => t.pumpWidget(
    DocSafeApp(
      home: ExperimentalEnrolledWalletPage(
        controller: wallet,
        requireSavedProfile: false,
      ),
    ),
  );
  Future<void> visible(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
  }

  Future<void> type(WidgetTester t, String label) async {
    final field = find.descendant(
      of: find.byKey(const ValueKey('storedDocumentType')),
      matching: find.byType(TextField),
    );
    await t.tap(find.byTooltip('Search document types'));
    await t.pumpAndSettle();
    await t.enterText(field, label);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(MenuItemButton, label));
    await t.pumpAndSettle();
  }

  Future<void> begin(WidgetTester t, String label) async {
    await launch(t);
    await tapWalletAction(t, 'Add generated document');
    await type(t, label);
    await t.enterText(
      find.byKey(const ValueKey('generatedFriendlyName')),
      'Fictional new document',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
  }

  Future<void> date(
    WidgetTester t, {
    bool enabled = true,
    bool cancel = false,
  }) async {
    final field = find.byKey(const ValueKey('documentReminderDraft'));
    await visible(t, field);
    await t.tap(field);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('expiryDate')));
    await t.pumpAndSettle();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    if (!enabled) {
      await t.tap(find.byKey(const ValueKey('expiryRemove')));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      return;
    }
    await t.tap(
      cancel ? find.text('Cancel') : find.byKey(const ValueKey('expirySave')),
    );
    await t.pumpAndSettle();
  }

  Future<void> saveNew(WidgetTester t) async {
    final save = find.byTooltip('Save generated document');
    await visible(t, save);
    await t.tap(save);
    await t.pumpAndSettle();
    expect(wallet.phase, ExperimentalWalletPhase.ready);
    expect(wallet.reviewedListing!.documents.length, 1);
  }

  Future<void> seed(WidgetTester t) async {
    await wallet.importDocument(
      plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
      sourceDisplayName: 'Fictional policy',
      kind: ExperimentalDocumentKind.insurance,
      personIds: {'self'},
      knownPeople: {'self', 'family'},
      reminder: DocumentReminderDraft(date: ReminderDay(2027, 12, 31)),
    );
    await launch(t);
    await t.tap(find.text('Fictional policy'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Edit document name'));
    await t.pumpAndSettle();
  }

  List<DocumentExpiryReminder> reminders() =>
      wallet.reviewedListing!.household!.profile.preferences?.expiryReminders ??
      [];

  testWidgets(
    'ownership validation is beside members and never marks a valid name invalid',
    (t) async {
      await seed(t);
      final self = find.text('Fictional Owner');
      await visible(t, self);
      await t.tap(self);
      await t.pumpAndSettle();
      final save = find.byTooltip('Save document changes');
      await visible(t, save);
      await t.tap(save);
      await t.pumpAndSettle();
      final field = t.widget<TextField>(
        find.byKey(const ValueKey('editDocumentName')),
      );
      expect(field.decoration!.errorText, isNull);
      expect(find.text('Choose who this document belongs to.'), findsOneWidget);
      expect(wallet.reviewedListing!.documents.single.personIds, {'self'});
    },
  );

  testWidgets('U01 licence owner adds expiry while creating the document', (
    t,
  ) async {
    await begin(t, 'Driving licence');
    expect(find.text('Expiry reminder'), findsOneWidget);
    await date(t);
    await saveNew(t);
    expect(reminders().length, 1);
    expect(reminders().single.sourceAssetIds.length, 1);
  });
  testWidgets(
    'U02 insurance owner sees renewal terminology and saves renewal date',
    (t) async {
      await begin(t, 'Insurance');
      expect(find.text('Renewal reminder'), findsOneWidget);
      expect(find.text('Expiry reminder'), findsNothing);
      await date(t);
      await saveNew(t);
      expect(reminders().length, 1);
      await t.tap(find.text('Fictional new document'));
      await t.pumpAndSettle();
      expect(find.text('Renewal reminder'), findsOneWidget);
    },
  );
  testWidgets(
    'U03 passport owner skips optional reminder without blocking file save',
    (t) async {
      await begin(t, 'Passport');
      await saveNew(t);
      expect(reminders(), isEmpty);
    },
  );
  testWidgets('U04 PAN owner never sees an expiry prompt', (t) async {
    await begin(t, 'PAN');
    expect(find.byKey(const ValueKey('documentReminderDraft')), findsNothing);
    await saveNew(t);
    expect(reminders(), isEmpty);
  });
  testWidgets(
    'U05 visa owner cancels only the date draft and keeps their document',
    (t) async {
      await begin(t, 'VISA');
      await date(t, cancel: true);
      await saveNew(t);
      expect(reminders(), isEmpty);
    },
  );
  testWidgets(
    'U06 vehicle owner clears the optional date and creates no reminder',
    (t) async {
      await begin(t, 'Vehicle RC');
      expect(find.text('Renewal reminder'), findsOneWidget);
      await date(t, enabled: false);
      await saveNew(t);
      expect(reminders(), isEmpty);
      expect(docSafeNotificationRules(wallet.reviewedListing!), isEmpty);
    },
  );
  testWidgets(
    'U07 family policy owner edits name, tagged members and date together',
    (t) async {
      await seed(t);
      await t.enterText(
        find.byKey(const ValueKey('editDocumentName')),
        'Fictional family policy',
      );
      await visible(t, find.text('Fictional Family'));
      await t.tap(find.text('Fictional Family'));
      await t.pumpAndSettle();
      await date(t);
      final save = find.byTooltip('Save document changes');
      await visible(t, save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(
        wallet.reviewedListing!.documents.single.name,
        'Fictional family policy',
      );
      expect(wallet.reviewedListing!.documents.single.personIds, {
        'self',
        'family',
      });
      expect(reminders().length, 1);
    },
  );
  testWidgets(
    'U08 policy owner removes reminder through Edit without deleting the file',
    (t) async {
      await seed(t);
      await visible(t, find.byKey(const ValueKey('documentReminderDraft')));
      await t.tap(find.byKey(const ValueKey('documentReminderDraft')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('expiryRemove')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('expirySave')));
      await t.pumpAndSettle();
      final save = find.byTooltip('Save document changes');
      await visible(t, save);
      await t.tap(save);
      await t.pumpAndSettle();
      expect(reminders(), isEmpty);
      expect(wallet.reviewedListing!.documents.length, 1);
    },
  );
  testWidgets(
    'U09 licence draft survives referring to another app before Save',
    (t) async {
      await begin(t, 'Driving licence');
      await date(t);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
        await t.pump();
      }
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(
        find.byKey(const ValueKey('generatedFriendlyName')),
        findsOneWidget,
      );
      await saveNew(t);
      expect(reminders().length, 1);
    },
  );
  testWidgets(
    'U10 first-time owner declines phone permission but keeps file and reminder',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DocSafeReminderNotifications.channel, (
            call,
          ) async {
            calls.add(call.method);
            return call.method != 'requestPermission';
          });
      await begin(t, 'Driving licence');
      await date(t);
      expect(calls.where((c) => c == 'requestPermission'), isEmpty);
      await saveNew(t);
      expect(calls.where((c) => c == 'requestPermission').length, 1);
      expect(reminders().length, 1);
      expect(
        wallet
            .reviewedListing!
            .household!
            .profile
            .preferences!
            .phoneNotificationsRequested,
        isFalse,
      );
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
