import 'package:docorg/main.dart';
import 'package:docorg/widgets/document_search_toolbar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('search keeps family, type, sort, clear and reset reachable', (
    tester,
  ) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    String? person, type;
    var newest = true, query = '';
    await tester.pumpWidget(
      DocSafeApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => DocSafeDocumentSearch(
              controller: text,
              onChanged: (value) => setState(() => query = value),
              people: const {'a': 'Anaya', 'b': 'Asha'},
              personId: person,
              onPersonChanged: (value) => setState(() => person = value),
              types: const {'insurance': 'Insurance'},
              type: type,
              onTypeChanged: (value) => setState(() => type = value),
              newestFirst: newest,
              onSortChanged: (value) => setState(() => newest = value),
            ),
          ),
        ),
      ),
    );
    final search = tester.widget<TextField>(find.byType(TextField));
    expect(search.style!.fontSize, 14);
    expect(search.decoration!.hintStyle!.fontSize, 14);
    expect(search.style!.fontFamily, search.decoration!.hintStyle!.fontFamily);
    await tester.enterText(find.byType(TextField), 'policy');
    expect(query, 'policy');
    await tester.tap(find.byTooltip('Filter by family member'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Anaya'),
    );
    await tester.pumpAndSettle();
    expect(person, 'a');
    await tester.tap(find.byTooltip('Filter document type'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Insurance'),
    );
    await tester.pumpAndSettle();
    expect(type, 'insurance');
    await tester.tap(find.byTooltip('Sort documents'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Oldest first'),
    );
    await tester.pumpAndSettle();
    expect(newest, isFalse);
    await tester.tap(find.byTooltip('Reset filters'));
    await tester.pumpAndSettle();
    expect(person, isNull);
    expect(type, isNull);
    expect(query, 'policy');
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(query, isEmpty);
    expect(text.text, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'filters reflow on a narrow screen with large text and keyboard',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final text = TextEditingController();
      addTearDown(text.dispose);
      String? selected = 'a';
      var selectedByKeyboard = false;
      await tester.pumpWidget(
        DocSafeApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: DocSafeDocumentSearch(
                controller: text,
                onChanged: (_) {},
                people: const {'a': 'A very long fictional family member name'},
                personId: 'a',
                onPersonChanged: (value) {
                  selected = value;
                  selectedByKeyboard = true;
                },
                newestFirst: true,
                onSortChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final filter = find.byTooltip('Filter by family member');
      expect(tester.getSize(filter).height, greaterThanOrEqualTo(48));
      await tester.tap(filter);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selectedByKeyboard, isTrue);
      expect(selected, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
