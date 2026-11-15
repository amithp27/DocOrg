import 'package:docorg/widgets/language_picker.dart';
import 'package:docorg/widgets/preferences_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const codes = {'en', 'hi', 'ml', 'ta', 'kn', 'as', 'bn', 'gu', 'ur'};

void main() {
  testWidgets(
    'language popup searches English, autonym, code and common alias',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DocSafeLanguagePicker(
            selectedCode: 'en',
            availableCodes: codes,
          ),
        ),
      );
      expect(tester.testTextInput.isVisible, isFalse);
      final search = find.byKey(const ValueKey('languageSearch'));
      for (final term in {
        ' GUJRATI ': 'gu',
        'অসমীয়া': 'as',
        'ur': 'ur',
        'हिंदी': 'hi',
      }.entries) {
        await tester.enterText(search, term.key);
        await tester.pump();
        expect(find.byType(RadioListTile<String>), findsOneWidget);
        expect(find.byKey(ValueKey('language-${term.value}')), findsOneWidget);
      }
      await tester.enterText(search, 'not-a-language');
      await tester.pump();
      expect(find.text('No languages found'), findsOneWidget);
      await tester.enterText(search, '');
      await tester.pump();
      expect(find.byType(RadioListTile<String>), findsNWidgets(9));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('select returns a code; cancel never changes saved selection', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDocSafeLanguagePicker(
                  context,
                  selectedCode: 'en',
                  availableCodes: codes,
                );
              },
              child: const Text('Choose'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('languageSearch')),
      'Hindi',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('language-hi')));
    await tester.pumpAndSettle();
    expect(result, 'hi');
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isNull);
  });

  testWidgets('an unavailable catalog cannot be selected', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DocSafeLanguagePicker(
          selectedCode: 'en',
          availableCodes: const {'en'},
        ),
      ),
    );
    await tester.enterText(
      find.byKey(const ValueKey('languageSearch')),
      'Urdu',
    );
    await tester.pump();
    final radio = tester.widget<RadioListTile<String>>(
      find.byKey(const ValueKey('language-ur')),
    );
    expect(radio.enabled, isFalse);
    await tester.tap(find.byKey(const ValueKey('language-ur')));
    await tester.pumpAndSettle();
    expect(find.byType(DocSafeLanguagePicker), findsOneWidget);
  });

  testWidgets('Preferences has one clear expandable boundary', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DocSafePreferencesSection(
              children: [
                ListTile(title: Text('Language choice')),
                ListTile(title: Text('Storage details')),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('Language choice'), findsNothing);
    await tester.tap(find.text('Preferences'));
    await tester.pumpAndSettle();
    expect(find.text('Language choice'), findsOneWidget);
    expect(find.text('Storage details'), findsOneWidget);
    await tester.tap(find.text('Preferences'));
    await tester.pumpAndSettle();
    expect(find.text('Language choice'), findsNothing);
  });

  for (final width in [320.0, 390.0, 1280.0]) {
    for (final direction in TextDirection.values) {
      testWidgets(
        'language popup fits $width, $direction, large text and keyboard',
        (tester) async {
          tester.view.physicalSize = Size(width, 480);
          tester.view.devicePixelRatio = 1;
          tester.view.viewInsets = const FakeViewPadding(bottom: 210);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          addTearDown(tester.view.resetViewInsets);
          await tester.pumpWidget(
            MaterialApp(
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(2)),
                child: Directionality(textDirection: direction, child: child!),
              ),
              home: DocSafeLanguagePicker(
                selectedCode: 'en',
                availableCodes: codes,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.byType(Dialog), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
