import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/l10n/generated/app_localizations_en.dart';
import 'package:docorg/l10n/interface_text.dart';
import 'package:docorg/l10n/locale_admission.dart';
import 'package:docorg/widgets/action_card.dart';
import 'package:docorg/widgets/compact_timestamp.dart';
import 'package:docorg/widgets/document_search_toolbar.dart';
import 'package:docorg/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

class _TestTranslations extends AppLocalizationsEn {
  @override
  String get msgSave => 'Translated control';
  @override
  String get msgSaveFamilyMember => 'Translated action description';
  @override
  String get msgCreated => 'Translated creation label';
  @override
  String get msgEveryone => 'Translated everyone';
  @override
  String get msgNewestFirst => 'Translated newest';
  @override
  String get msgFilterByFamilyMember => 'Translated person filter';
  @override
  String get msgFilterDocumentType => 'Translated type filter';
}

class _TestDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _TestDelegate();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'en';
  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture(_TestTranslations());
  @override
  bool shouldReload(_TestDelegate old) => false;
}

void main() {
  testWidgets('filter labels translate but colliding saved names do not', (
    tester,
  ) async {
    final text = TextEditingController();
    addTearDown(text.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          _TestDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
        home: Scaffold(
          body: DocSafeDocumentSearch(
            controller: text,
            onChanged: (_) {},
            newestFirst: true,
            onSortChanged: (_) {},
            people: const {'person': 'Newest first'},
            onPersonChanged: (_) {},
            types: const {'custom': 'Save'},
            onTypeChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Translated newest'), findsOneWidget);
    expect(find.text('Translated everyone'), findsOneWidget);
    await tester.tap(find.byTooltip('Translated person filter'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Newest first'),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Newest first'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Translated type filter'));
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(CheckedPopupMenuItem<String>, 'Save'),
      findsOneWidget,
    );
    expect(find.text('Translated control'), findsNothing);
  });

  testWidgets('record date labels translate without changing saved text', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          _TestDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
        home: Scaffold(
          body: Column(
            children: [
              DocSafeRecordDates(created: DateTime.utc(2026, 11, 15)),
              const Text('Created'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Translated creation label'), findsOneWidget);
    expect(find.text('Created'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('only the nine admitted languages can be selected', () {
    final controller = DocSafeLocaleController();
    const codes = ['en', 'hi', 'ml', 'ta', 'kn', 'as', 'bn', 'gu', 'ur'];
    expect(docSafeReadyLocales.map((locale) => locale.languageCode), codes);
    for (final code in codes) {
      controller.select(code);
      expect(controller.value, Locale(code));
    }
    expect(() => controller.select('xx'), throwsArgumentError);
    expect(controller.value, const Locale('ur'));
    controller.dispose();
  });

  testWidgets('action cards translate their app-owned caption and tooltip', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          _TestDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
        home: Scaffold(
          body: DocSafeActionCard(
            icon: Icons.save_outlined,
            label: 'Save',
            tooltip: 'Save family member',
            onPressed: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Translated control'), findsOneWidget);
    expect(find.byTooltip('Translated action description'), findsOneWidget);
  });
  testWidgets('explicit controls translate and saved names remain unchanged', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          _TestDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
        home: const Scaffold(
          body: Column(
            children: [
              DocSafeText('Save'),
              Text('Save'), // A legitimate saved document/member name.
              Text('PAN 1234 • കുടുംബ യാത്ര'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Translated control'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('PAN 1234 • കുടുംബ യാത്ര'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('action caption and accessible tooltip share interface locale', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          _TestDelegate(),
          ...AppLocalizations.localizationsDelegates,
        ],
        home: Scaffold(
          body: DocSafeIconAction(
            label: 'Save',
            tooltip: 'Save family member',
            icon: Icons.check,
            onPressed: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Translated control'), findsOneWidget);
    expect(find.byTooltip('Translated action description'), findsOneWidget);
  });

  testWidgets('standalone components have a safe English fallback', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: DocSafeText('Cancel'))),
    );
    expect(find.text('Cancel'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test(
    'requested languages have SDK support; unavailable choice is refused',
    () {
      for (final code in [
        'en',
        'hi',
        'ml',
        'ta',
        'kn',
        'as',
        'bn',
        'gu',
        'ur',
      ]) {
        expect(
          GlobalMaterialLocalizations.delegate.isSupported(Locale(code)),
          isTrue,
          reason: code,
        );
        expect(
          GlobalWidgetsLocalizations.delegate.isSupported(Locale(code)),
          isTrue,
          reason: code,
        );
      }
      final controller = DocSafeLocaleController();
      expect(() => controller.select('invalid'), throwsArgumentError);
      expect(controller.value, const Locale('en'));
      controller.dispose();
    },
  );
}
