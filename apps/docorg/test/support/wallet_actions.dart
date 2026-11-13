import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Follow the visible home Add menu rather than invoking creation callbacks.
Future<void> tapWalletAction(WidgetTester tester, String tooltip) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Add to wallet'));
  await tester.pumpAndSettle();
  expect(find.byTooltip(tooltip), findsOneWidget);
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}
