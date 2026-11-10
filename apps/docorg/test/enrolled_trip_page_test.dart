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
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Fictional traveler'),
        ],
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    for (final kind in [
      ExperimentalDocumentKind.passport,
      ExperimentalDocumentKind.stays,
    ]) {
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'generated.bin',
        friendlyName: kind == ExperimentalDocumentKind.passport
            ? 'Fictional Passport'
            : 'Fictional Stay',
        kind: kind,
        personIds: {'self'},
        knownPeople: {'self'},
      );
    }
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      DocSafeApp(home: ExperimentalEnrolledWalletPage(controller: wallet)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create trip'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Trip creates encrypted links, survives relock and exposes traveler IDs without copies',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Fictional Holiday',
      );
      await tester.tap(find.widgetWithText(FilterChip, 'Fictional traveler'));
      final stay = find.widgetWithText(CheckboxListTile, 'Fictional Stay');
      await tester.ensureVisible(stay);
      await tester.pumpAndSettle();
      await tester.tap(stay);
      await tester.pumpAndSettle();
      final save = find.byTooltip('Save trip');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      final trip = wallet.reviewedListing!.trips!.trips.single;
      expect(trip.travelerIds, {'self', 'family'});
      expect(trip.documentIds.length, 1);
      expect(wallet.reviewedListing!.documents.length, 2);
      await wallet.lock();
      await wallet.unlock();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fictional Holiday'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Fictional Stay'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fictional Stay'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.widgetWithText(ExpansionTile, 'Myself'),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.widgetWithText(ExpansionTile, 'Myself'));
      await tester.pumpAndSettle();
      expect(find.text('Fictional Passport'), findsOneWidget);
      expect(wallet.reviewedListing!.documents.length, 2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'trip draft is concealed and cannot revive after lock and a new unlock',
    (tester) async {
      await show(tester);
      await tester.enterText(
        find.byKey(const ValueKey('tripName')),
        'Fictional private draft',
      );
      await wallet.lock();
      await wallet.unlock();
      await tester.pumpAndSettle();
      expect(find.text('Fictional private draft'), findsNothing);
      expect(find.text('Fictional traveler'), findsNothing);
      expect(find.byTooltip('Save trip'), findsNothing);
      expect(
        find.text('Wallet changed or locked. Reopen this trip.'),
        findsOneWidget,
      );
      expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
    },
  );
  testWidgets('Back confirms discard and preserving a draft keeps editing', (
    tester,
  ) async {
    await show(tester);
    await tester.enterText(
      find.byKey(const ValueKey('tripName')),
      'Fictional unfinished trip',
    );
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Fictional unfinished trip'), findsOneWidget);
    await tester.tap(find.byType(BackButton).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tripName')), findsNothing);
    expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
  });
  testWidgets('trip editor fits narrow screens with 200 percent text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: DocSafeApp(
          home: ExperimentalEnrolledWalletPage(controller: wallet),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create trip'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byTooltip('Save trip'),
      300,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 25,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
