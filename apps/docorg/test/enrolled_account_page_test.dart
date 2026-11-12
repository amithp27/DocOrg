import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/enrolled_account_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/widgets/action_card.dart';
import 'package:vault_core/experimental_account_session.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

// Test fixture only; app builds never receive fabricated provider adapters.
final class FictionalProvider implements ExperimentalAccountAdapter {
  @override
  ExperimentalAccountProvider get provider =>
      ExperimentalAccountProvider.google;
  @override
  Future<ExperimentalAccountIdentity?> signIn() async =>
      ExperimentalAccountIdentity(
        provider: provider,
        subject: 'fictional-test-subject',
      );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  setUp(() async {
    memory = MemoryPort();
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
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> open(WidgetTester tester, {bool configured = true}) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          controller: wallet,
          accountAdapters: configured
              ? {ExperimentalAccountProvider.google: FictionalProvider()}
              : const {},
        ),
      ),
    );
    await tester.tap(find.byTooltip('User'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('Open sign-in options'),
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Open sign-in options'));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Continue with Google'));
    await tester.pumpAndSettle();
  }

  Future<void> visible(
    WidgetTester tester,
    Finder target, {
    double delta = 200,
  }) async {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'account action cards stay adjacent on a phone and wrap at large text',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await open(tester);
      final google = tester.getRect(
        find.widgetWithText(DocSafeActionCard, 'Google'),
      );
      final apple = tester.getRect(
        find.widgetWithText(DocSafeActionCard, 'Apple'),
      );
      expect(google.width, google.height);
      expect(apple.top, google.top);
      expect(apple.left, greaterThan(google.right));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Recovery'), findsOneWidget);
    },
  );
  testWidgets('unconfigured providers cannot expose private profile fields', (
    tester,
  ) async {
    await open(tester, configured: false);
    expect(find.text('Google'), findsOneWidget);
    expect(find.text('Apple'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(
      tester
          .widget<DocSafeActionCard>(
            find.widgetWithText(DocSafeActionCard, 'Google'),
          )
          .onPressed,
      isNull,
    );
  });
  testWidgets('skip login saves local profile without configuring a provider', (
    tester,
  ) async {
    await open(tester, configured: false);
    await tester.tap(find.byKey(const ValueKey('skipLogin')));
    await tester.pumpAndSettle();
    expect(find.text('Local account · stored on this device'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('Full name')),
      'Local fictional user',
    );
    await visible(tester, find.byTooltip('Save encrypted profile'));
    await tester.tap(find.byTooltip('Save encrypted profile'));
    await tester.pumpAndSettle();
    expect(
      wallet.reviewedListing!.household!.profile.officialName,
      'Local fictional user',
    );
    await visible(tester, find.byTooltip('Open sign-in options'));
    await tester.tap(find.byTooltip('Open sign-in options'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(find.byKey(const ValueKey('skipLogin')), findsOneWidget);
    expect(wallet.phase, ExperimentalWalletPhase.ready);
    await wallet.unlock();
    expect(
      wallet.reviewedListing!.household!.profile.officialName,
      'Local fictional user',
    );
  });
  testWidgets(
    'authenticated fixture saves encrypted profile and family without provider-prefill',
    (tester) async {
      await open(tester);
      await signIn(tester);
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('Full name')))
            .controller!
            .text,
        isEmpty,
      );
      await tester.enterText(
        find.byKey(const ValueKey('Full name')),
        'Fictional preferred',
      );
      await tester.enterText(
        find.byKey(const ValueKey('Full name')),
        'Fictional official',
      );
      await visible(tester, find.byTooltip('Save encrypted profile'));
      await tester.tap(find.byTooltip('Save encrypted profile'));
      await tester.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Fictional official',
      );
      await visible(tester, find.byTooltip('Add family member'));
      await tester.tap(find.byTooltip('Add family member'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Fictional relative',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Save family member'));
      await tester.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.members.single.name,
        'Fictional relative',
      );
      expect(wallet.reviewedListing!.household!.profile.address, isNull);
      await wallet.lock();
      await tester.pumpAndSettle();
      expect(find.text('Fictional preferred'), findsNothing);
      expect(find.text('Fictional relative'), findsNothing);
      await tester.tap(find.byTooltip('Unlock private profile'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      expect(
        wallet.reviewedListing!.household!.members.single.name,
        'Fictional relative',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'linked member removal is refused and document bytes stay available',
    (tester) async {
      final household = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Fictional Owner'),
        members: [
          ExperimentalFamilyMember(
            id: 'family',
            name: 'Linked fictional relative',
          ),
        ],
      );
      await wallet.updateHousehold(
        household: household,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'generated.bin',
        kind: ExperimentalDocumentKind.insurance,
        personIds: {'self', 'family'},
        knownPeople: household.personIds,
      );
      await open(tester);
      await signIn(tester);
      await visible(tester, find.byTooltip('Remove family member'));
      await tester.tap(find.byTooltip('Remove family member'));
      await tester.pumpAndSettle();
      expect(wallet.reviewedListing!.household!.members.single.id, 'family');
      expect(wallet.reviewedListing!.documents.length, 1);
      await visible(
        tester,
        find.textContaining('This member has linked documents'),
        delta: -200,
      );
      expect(
        find.textContaining('This member has linked documents'),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'unsaved family sheet is cleared and cannot revive after another unlock',
    (tester) async {
      await open(tester);
      await signIn(tester);
      await tester.enterText(
        find.byKey(const ValueKey('Full name')),
        'Fictional Owner',
      );
      await visible(tester, find.byTooltip('Save encrypted profile'));
      await tester.tap(find.byTooltip('Save encrypted profile'));
      await tester.pumpAndSettle();
      await visible(tester, find.byTooltip('Add family member'));
      await tester.tap(find.byTooltip('Add family member'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Obsolete private draft',
      );
      await wallet.lock();
      await tester.pumpAndSettle();
      await wallet.unlock();
      await tester.pumpAndSettle();
      expect(find.text('Obsolete private draft'), findsNothing);
      expect(find.byTooltip('Save family member'), findsNothing);
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Fictional Owner',
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Back requires consent before discarding unsaved profile changes',
    (tester) async {
      await open(tester);
      await signIn(tester);
      await tester.enterText(
        find.byKey(const ValueKey('Full name')),
        'Unsaved fictional profile',
      );
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved fictional profile'), findsWidgets);
      expect(wallet.reviewedListing!.household, isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('Unsaved fictional profile'), findsNothing);
      expect(wallet.reviewedListing!.household, isNull);
    },
  );
  testWidgets(
    'account revocation conceals profile immediately and retains encrypted data',
    (tester) async {
      final household = ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(
          preferredName: 'Fictional private profile',
        ),
      );
      await wallet.updateHousehold(
        household: household,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      final account = ExperimentalAccountSession();
      await account.signIn(FictionalProvider());
      final revision = ValueNotifier<int>(0);
      wallet.onChanged = () => revision.value++;
      await tester.pumpWidget(
        DocSafeApp(
          home: ExperimentalEnrolledAccountPage(
            wallet: wallet,
            revision: revision,
            account: account,
          ),
        ),
      );
      expect(find.text('Fictional private profile'), findsWidgets);
      account.clearLocalSession();
      await tester.pumpAndSettle();
      expect(find.text('Fictional private profile'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      await wallet.unlock();
      expect(
        wallet.reviewedListing!.household!.profile.preferredName,
        'Fictional private profile',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      wallet.onChanged = null;
      revision.dispose();
    },
  );
}
