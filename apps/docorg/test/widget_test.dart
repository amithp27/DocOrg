import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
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
    await tester.tap(find.text('Custom document'));
    await tester.pumpAndSettle();
    expect(find.text('Document name'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Insurance policy');
    expect(find.text('Insurance policy'), findsOneWidget);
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
    expect(find.text('Visa'), findsOneWidget);
    expect(find.text('Flight tickets'), findsOneWidget);
    expect(find.byTooltip('Add to trip coming later'), findsOneWidget);
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Share available after upload'), findsOneWidget);
  });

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
