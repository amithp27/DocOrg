import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/l10n/generated/app_localizations_en.dart';
import 'package:docorg/l10n/interface_text.dart';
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
