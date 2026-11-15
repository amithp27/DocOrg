import 'support/wallet_actions.dart';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/document_metadata_sheet.dart';
import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/main.dart';
import 'package:docorg/dev/profile_photos.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  ExperimentalPrivateHousehold household() => ExperimentalPrivateHousehold(
    profile: ExperimentalPrivateProfile(),
    members: [
      ExperimentalFamilyMember(id: 'family', name: 'Fictional relative'),
    ],
  );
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
    await wallet.updateHousehold(
      household: household(),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          controller: wallet,
        ),
      ),
    );
    await tapWalletAction(tester, 'Add generated document');
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String type) async {
    final menu = find.byKey(const ValueKey('storedDocumentType'));
    final field = find.descendant(of: menu, matching: find.byType(TextField));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.tap(field);
    await tester.tap(find.byTooltip('Search document types'));
    await tester.pumpAndSettle();
    await tester.enterText(field, type);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, type));
    await tester.pumpAndSettle();
  }

  Finder save() => find.byWidgetPredicate(
    (w) => w is DocSafeIconAction && w.tooltip == 'Save generated document',
  );
  testWidgets(
    'locale change updates selected type but keeps unfinished user input',
    (tester) async {
      final locale = ValueNotifier(const Locale('hi'));
      final revision = ValueNotifier(0);
      addTearDown(locale.dispose);
      addTearDown(revision.dispose);
      final sheet = ExperimentalDocumentMetadataSheet(
        wallet: wallet,
        revision: revision,
        action: wallet.beginAction(),
        reviewedHead: wallet.reviewedListing!.head,
        people: wallet.reviewedListing!.household!.people,
      );
      await tester.pumpWidget(
        ValueListenableBuilder<Locale>(
          valueListenable: locale,
          builder: (_, value, _) => MaterialApp(
            locale: value,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: sheet),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final typeField = find.descendant(
        of: find.byKey(const ValueKey('storedDocumentType')),
        matching: find.byType(TextField),
      );
      expect(
        tester.widget<TextField>(typeField).controller!.text,
        'अन्य दस्तावेज़',
      );
      final nameField = find.byKey(const ValueKey('generatedFriendlyName'));
      await tester.enterText(nameField, 'Save • കുടുംബം');
      locale.value = const Locale('en');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(typeField).controller!.text,
        'Custom document',
      );
      expect(
        tester.widget<TextField>(nameField).controller!.text,
        'Save • കുടുംബം',
      );
      await tester.ensureVisible(typeField);
      await tester.tap(find.byTooltip('Search document types'));
      await tester.pumpAndSettle();
      await tester.enterText(typeField, 'My unfinished type');
      locale.value = const Locale('ml');
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(typeField).controller!.text,
        'My unfinished type',
      );
      expect(
        tester.widget<TextField>(nameField).controller!.text,
        'Save • കുടുംബം',
      );
      expect(wallet.documents, isEmpty);
      if (find.byType(MenuItemButton).evaluate().isNotEmpty) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(save());
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(
        find.text('പട്ടികയിൽനിന്ന് രേഖയുടെ തരം തിരഞ്ഞെടുക്കുക.'),
        findsOneWidget,
      );
      expect(wallet.documents, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'Android Back closes the type menu before discarding the document draft',
    (tester) async {
      await show(tester);
      final name = find.byKey(const ValueKey('generatedFriendlyName'));
      await tester.enterText(name, 'Keep this draft');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      final type = find.descendant(
        of: find.byKey(const ValueKey('storedDocumentType')),
        matching: find.byType(TextField),
      );
      await tester.ensureVisible(type);
      await tester.tap(type);
      await tester.pumpAndSettle();
      expect(find.byType(MenuItemButton), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(name, findsOneWidget);
      expect(
        tester.widget<TextField>(name).controller!.text,
        'Keep this draft',
      );
      expect(find.byType(MenuItemButton), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(name, findsNothing);
      expect(wallet.documents, isEmpty);
    },
  );
  testWidgets(
    'searched document type, friendly name and shared family owners persist encrypted',
    (tester) async {
      await show(tester);
      await choose(tester, 'Insurance');
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Fictional shared policy',
      );
      final relative = find.byWidgetPredicate(
        (w) => w is DocSafePerson && w.personId == 'family',
      );
      await tester.ensureVisible(relative);
      await tester.pumpAndSettle();
      await tester.tap(relative);
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pumpAndSettle();
      final document = wallet.documents.single;
      expect(document.kind, ExperimentalDocumentKind.insurance);
      expect(document.name, 'Fictional shared policy');
      expect(document.personIds, {'self', 'family'});
      await wallet.lock();
      await wallet.unlock();
      expect(wallet.documents.single.personIds, {'self', 'family'});
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'new custom type is explicit and persists across relock and type search',
    (tester) async {
      await show(tester);
      final menu = find.byKey(const ValueKey('storedDocumentType'));
      final field = find.descendant(of: menu, matching: find.byType(TextField));
      await tester.tap(find.byTooltip('Search document types'));
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Rental agreement');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Add document type'), findsOneWidget);
      await tester.tap(find.byTooltip('Add document type'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(InputChip, 'Rental agreement'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Our agreement',
      );
      await tester.ensureVisible(save());
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pumpAndSettle();
      await wallet.lock();
      await wallet.unlock();
      expect(wallet.documents.single.customTypeName, 'Rental agreement');
      wallet.setQuery('rental');
      expect(wallet.documents.single.name, 'Our agreement');
      wallet.setQuery('');
      await tester.pumpAndSettle();
      await tapWalletAction(tester, 'Add generated document');
      await tester.pumpAndSettle();
      final nextMenu = find.byKey(const ValueKey('storedDocumentType'));
      await tester.tap(find.byTooltip('Search document types'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: nextMenu, matching: find.byType(TextField)),
        'rental AGREEMENT',
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Add document type'), findsNothing);
      await tester.tap(find.widgetWithText(ActionChip, 'Rental agreement'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(InputChip, 'Rental agreement'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Next agreement',
      );
      await tester.ensureVisible(save());
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(wallet.documents.map((doc) => doc.customTypeName).toSet(), {
        'Rental agreement',
      });
      expect(wallet.documents.length, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'changing a shared type to an ID requires explicit single-owner selection',
    (tester) async {
      await show(tester);
      await choose(tester, 'Insurance');
      final relative = find.byWidgetPredicate(
        (w) => w is DocSafePerson && w.personId == 'family',
      );
      await tester.ensureVisible(relative);
      await tester.pumpAndSettle();
      await tester.tap(relative);
      await choose(tester, 'Passport');
      expect(tester.widget<DocSafeIconAction>(save()).onPressed, isNull);
      await tester.ensureVisible(relative);
      await tester.pumpAndSettle();
      await tester.tap(relative);
      await tester.pumpAndSettle();
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(wallet.documents.single.kind, ExperimentalDocumentKind.passport);
      expect(wallet.documents.single.personIds, {'family'});
    },
  );
  testWidgets(
    'a changed metadata revision conceals the draft and cancels its save',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('generatedFriendlyName')),
        'Fictional stale draft',
      );
      await wallet.updateHousehold(
        household: household(),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Fictional stale draft'), findsNothing);
      expect(find.text('Fictional relative'), findsNothing);
      expect(save(), findsNothing);
      expect(find.text('Draft cancelled'), findsOneWidget);
      expect(wallet.documents, isEmpty);
    },
  );
}
