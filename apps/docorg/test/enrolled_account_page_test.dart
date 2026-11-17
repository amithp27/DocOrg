import 'dart:typed_data';

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

// Local profile tests use generated encrypted store data only.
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
  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: false,
          controller: wallet,
        ),
      ),
    );
    await tester.tap(find.byTooltip('User'));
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

  testWidgets('local profile opens directly without online providers', (
    tester,
  ) async {
    await open(tester);
    expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
    expect(find.text('Google'), findsNothing);
    expect(find.text('Apple'), findsNothing);
    expect(find.byTooltip('Open sign-in options'), findsNothing);
  });
  testWidgets('local profile saves encrypted name and family', (tester) async {
    await open(tester);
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
    await tester.pump(const Duration(milliseconds: 800));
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
  });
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
      await tester.enterText(
        find.byKey(const ValueKey('Full name')),
        'Fictional Owner',
      );
      await tester.pump(const Duration(milliseconds: 800));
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
  testWidgets('Back flushes a valid pending profile change before leaving', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('Full name')),
      'Autosaved fictional profile',
    );
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsNothing);
    expect(
      wallet.reviewedListing!.household!.profile.officialName,
      'Autosaved fictional profile',
    );
    expect(find.byTooltip('User'), findsOneWidget);
  });
}
