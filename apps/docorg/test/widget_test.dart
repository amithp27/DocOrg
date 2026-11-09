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
    await tester.scrollUntilVisible(
      find.text('Share'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(
      tester
          .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Share'))
          .onPressed,
      isNull,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add document'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Passport'));
    await tester.pumpAndSettle();
    expect(find.text('File selection is coming soon'), findsOneWidget);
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
}
