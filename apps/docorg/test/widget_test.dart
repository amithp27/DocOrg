import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';

void main() {
  testWidgets('general sample documents do not show fabricated ID details', (
    tester,
  ) async {
    const document = SampleDocument(
      'Stays',
      'Sample',
      Icons.hotel_outlined,
      violet,
      kind: ExperimentalDocumentKind.travelDocument,
    );
    await tester.pumpWidget(const MaterialApp(home: DetailPage(doc: document)));
    expect(find.text('DETAILS'), findsNothing);
    expect(find.text('Alex Morgan'), findsNothing);
  });
  testWidgets('language preview marks untranslated choices unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LanguagePreviewPage()));
    final hindi = find
        .ancestor(of: find.text('हिन्दी'), matching: find.byType(ListTile))
        .first;
    expect(tester.widget<ListTile>(hindi).enabled, isFalse);
    final english = find
        .ancestor(of: find.text('English'), matching: find.byType(ListTile))
        .first;
    expect(tester.widget<ListTile>(english).enabled, isTrue);
  });
  testWidgets('picker and trip preview reflow at large text sizes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: AddPage()));
    await tester.tap(find.byTooltip('Show document types'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      MaterialApp(home: TripPreviewPage(trip: samples.last)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  testWidgets('searchable document type supports a new custom type', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AddPage()));
    await tester.enterText(find.byType(TextField), 'Warranty');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add “Warranty”'));
    await tester.pumpAndSettle();
    expect(find.text('Warranty'), findsOneWidget);
    expect(
      find.text('This is a preview. Nothing you enter will be saved.'),
      findsOneWidget,
    );
  });

  testWidgets('home opens named trip preview', (tester) async {
    await tester.pumpWidget(const DocSafeApp());
    await tester.tap(find.byTooltip('Filter by person'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jordan (sample)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'licence');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Create trip'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Family holiday');
    await tester.pump();
    expect(find.text('Family holiday'), findsOneWidget);
    expect(find.text('Preview only · Nothing is saved'), findsOneWidget);
    await tester.tap(find.text('Create trip'));
    await tester.pumpAndSettle();
    expect(find.byType(NewTripPage), findsNothing);
    expect(find.byTooltip('Clear person filter'), findsNothing);
    await tester.tap(find.text('Family holiday'));
    await tester.pumpAndSettle();
    expect(find.byType(TripPreviewPage), findsOneWidget);
    expect(find.textContaining('Created (preview):'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('No documents yet'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(TripPreviewPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('No documents yet'), findsOneWidget);
  });

  testWidgets('trip supports sample travelers and filters cards by type', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: TripPreviewPage(trip: samples.last)),
    );
    await tester.tap(find.widgetWithText(FilterChip, 'Jordan (sample)'));
    await tester.pumpAndSettle();
    expect(find.text('Jordan (sample) · IDs'), findsOneWidget);
    await tester.tap(find.text('Jordan (sample) · IDs'));
    await tester.pumpAndSettle();
    expect(find.text('Aadhar'), findsOneWidget);
    await tester.tap(find.text('Jordan (sample) · IDs'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Flights');
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Flights'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Clear trip type filter'), findsOneWidget);
    expect(find.text('Stays'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      isEmpty,
    );
    await tester.tap(find.byTooltip('Clear trip type filter'));
    await tester.pumpAndSettle();
    expect(find.text('Stays'), findsOneWidget);
  });
  testWidgets('sample wallet opens details and add flow', (tester) async {
    await tester.pumpWidget(const DocSafeApp());
    expect(find.text('DocSafe'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Passport'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Passport'));
    await tester.pumpAndSettle();
    expect(find.text('Alex Morgan'), findsOneWidget);
    expect(find.byTooltip('Copy Name'), findsOneWidget);
    expect(find.text('Share'), findsOneWidget);
    expect(find.byTooltip('Share available after upload'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add document'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show document types'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Passport'));
    await tester.pumpAndSettle();
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Capture'), findsOneWidget);
    expect(find.byTooltip('Select file coming soon'), findsOneWidget);
    expect(find.byTooltip('Capture photo coming soon'), findsOneWidget);
    final select = find.descendant(
      of: find.byTooltip('Select file coming soon'),
      matching: find.byType(InkWell),
    );
    final camera = find.descendant(
      of: find.byTooltip('Capture photo coming soon'),
      matching: find.byType(InkWell),
    );
    expect(tester.widget<InkWell>(select).onTap, isNull);
    expect(tester.widget<InkWell>(camera).onTap, isNull);
    expect(find.text('Friendly name (optional)'), findsOneWidget);
    expect(
      find.text('This is a preview. Nothing you enter will be saved.'),
      findsOneWidget,
    );
  });

  testWidgets('wallet reflows on a small phone at 200% text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const DocSafeApp());
    expect(find.text('DocSafe'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('custom document accepts a name without selecting a template', (
    tester,
  ) async {
    await tester.pumpWidget(const DocSafeApp());
    await tester.tap(find.byTooltip('Add document'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Show document types'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Custom');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Custom document'));
    await tester.pumpAndSettle();
    expect(find.text('Document name'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Insurance policy');
    expect(find.text('Insurance policy'), findsOneWidget);
    expect(find.text('Belongs to'), findsOneWidget);
    final family = find.widgetWithText(FilterChip, 'Jordan (sample)');
    await tester.tap(family);
    await tester.pump();
    expect(tester.widget<FilterChip>(family).selected, isTrue);
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Myself'))
          .selected,
      isTrue,
    );
    expect(find.text('Select'), findsOneWidget);
    expect(find.text('Capture'), findsOneWidget);
    expect(
      find.text('This is a preview. Nothing you enter will be saved.'),
      findsOneWidget,
    );
  });

  testWidgets('travel itinerary opens a folder of sample documents', (
    tester,
  ) async {
    await tester.pumpWidget(const DocSafeApp());
    await tester.scrollUntilVisible(
      find.text('Travel itinerary'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Travel itinerary'));
    await tester.pumpAndSettle();
    expect(find.text('Sample trip · Nothing is saved'), findsOneWidget);
    expect(find.text('VISA'), findsOneWidget);
    expect(find.text('Flights'), findsOneWidget);
    expect(find.byTooltip('Add to trip coming later'), findsOneWidget);
    await tester.tap(find.text('VISA'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Share available after upload'), findsOneWidget);
  });

  testWidgets('identity selects one person while travel can select several', (
    tester,
  ) async {
    await tester.pumpWidget(MaterialApp(home: AddDraftPage(doc: samples[0])));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Jordan (sample)'));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(
            find.widgetWithText(ChoiceChip, 'Jordan (sample)'),
          )
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Myself'))
          .selected,
      isFalse,
    );
    final ticket = additionalDocumentTemplates.firstWhere(
      (doc) => doc.title == 'Travel tickets',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: AddDraftPage(key: const ValueKey('travel'), doc: ticket),
      ),
    );
    await tester.tap(find.widgetWithText(FilterChip, 'Jordan (sample)'));
    await tester.pump();
    expect(
      tester
          .widget<FilterChip>(
            find.widgetWithText(FilterChip, 'Jordan (sample)'),
          )
          .selected,
      isTrue,
    );
    expect(
      tester
          .widget<FilterChip>(find.widgetWithText(FilterChip, 'Myself'))
          .selected,
      isTrue,
    );
  });

  testWidgets('each document template uses the intended person selection', (
    tester,
  ) async {
    const identityTitles = {
      'Passport',
      'Driving licence',
      'PAN',
      'Aadhar',
      'Voter ID',
      'Work or education ID',
      'Visa',
    };
    final templates = [
      customDocument,
      ...samples.where((doc) => !doc.isTrip),
      ...additionalDocumentTemplates.where((doc) => !doc.comingLater),
    ];
    for (final doc in templates) {
      await tester.pumpWidget(
        MaterialApp(
          home: AddDraftPage(key: ValueKey(doc.title), doc: doc),
        ),
      );
      if (identityTitles.contains(doc.title)) {
        expect(find.byType(ChoiceChip), findsNWidgets(2), reason: doc.title);
        expect(find.byType(FilterChip), findsNothing, reason: doc.title);
      } else {
        expect(find.byType(FilterChip), findsNWidgets(2), reason: doc.title);
        expect(find.byType(ChoiceChip), findsNothing, reason: doc.title);
      }
    }
  });

  testWidgets('person filter restricts fictional wallet search results', (
    tester,
  ) async {
    await tester.pumpWidget(const DocSafeApp());
    await tester.tap(find.byTooltip('Filter by person'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Jordan (sample)'));
    await tester.pumpAndSettle();
    expect(find.text('Driving licence'), findsOneWidget);
    expect(find.text('Passport'), findsNothing);
    expect(find.byTooltip('Clear person filter'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'passport');
    await tester.pumpAndSettle();
    expect(find.text('No sample documents found.'), findsOneWidget);
    expect(find.text('Passport'), findsNothing);
    await tester.enterText(find.byType(TextField), '');
    await tester.tap(find.byTooltip('Clear person filter'));
    await tester.pumpAndSettle();
    expect(find.text('Passport'), findsOneWidget);
  });

  testWidgets('search matches a fictional family member name as you type', (
    tester,
  ) async {
    await tester.pumpWidget(const DocSafeApp());
    await tester.enterText(find.byType(TextField), 'jord');
    await tester.pump();
    expect(find.text('Driving licence'), findsOneWidget);
    expect(find.text('Passport'), findsNothing);
    await tester.enterText(find.byType(TextField), 'passport');
    await tester.pump();
    expect(find.text('Passport'), findsOneWidget);
    expect(find.text('Driving licence'), findsNothing);
  });

  testWidgets('wallet and trip preview sort sample entries oldest or newest', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const DocSafeApp());
    expect(
      tester.getTopLeft(find.text('Passport')).dy,
      lessThan(tester.getTopLeft(find.text('Driving licence')).dy),
    );
    await tester.tap(find.byTooltip('Sort documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Driving licence')).dy,
      lessThan(tester.getTopLeft(find.text('Passport')).dy),
    );
    await tester.tap(find.text('Travel itinerary'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sort documents'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Passport')).dy,
      lessThan(tester.getTopLeft(find.text('VISA')).dy),
    );
  });

  testWidgets(
    'document choices include requested types and defer card uploads',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: AddPage()));
      await tester.tap(find.byTooltip('Show document types'));
      await tester.pumpAndSettle();
      for (final title in [
        'PAN',
        'Aadhar',
        'Voter ID',
        'Credit card',
        'Debit card',
        'Work or education ID',
        'Insurance',
        'Property',
        'Vehicle RC',
      ]) {
        await tester.scrollUntilVisible(
          find.text(title),
          40,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text(title), findsOneWidget);
        if (title == 'Credit card' || title == 'Debit card') {
          final tile = find
              .ancestor(of: find.text(title), matching: find.byType(ListTile))
              .first;
          expect(tester.widget<ListTile>(tile).enabled, isFalse);
        }
      }
    },
  );

  testWidgets(
    'user opens disabled provider sign-in without exposing profile fields',
    (tester) async {
      await tester.pumpWidget(const DocSafeApp());
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in'), findsOneWidget);
      expect(find.text('Preferred name'), findsNothing);
      expect(find.byTooltip('Google sign-in coming later'), findsOneWidget);
      expect(find.byTooltip('Apple sign-in coming later'), findsOneWidget);
      for (final provider in ['Google', 'Apple']) {
        final action = find.descendant(
          of: find.byTooltip('$provider sign-in coming later'),
          matching: find.byType(InkWell),
        );
        expect(tester.widget<InkWell>(action).onTap, isNull);
      }
    },
  );
  testWidgets('profile design uses requested fields and keeps cloud disabled', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: ProfilePreviewPage()));
    for (final field in [
      'Preferred name',
      'Official name',
      'Birth date',
      'Address',
    ]) {
      expect(find.text(field), findsOneWidget);
    }
    final cloud = find.byTooltip('Cloud save coming later');
    await tester.ensureVisible(cloud);
    expect(
      tester
          .widget<InkWell>(
            find.descendant(of: cloud, matching: find.byType(InkWell)),
          )
          .onTap,
      isNull,
    );
    expect(find.text('Preview only · Nothing is saved'), findsOneWidget);
  });
  testWidgets('intake choices reflow at 200% text on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MaterialApp(home: AddDraftPage(doc: samples[0])));
    await tester.scrollUntilVisible(
      find.text('Capture'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.takeException(), isNull);
  });
}
