import 'dart:convert';
import 'dart:io';

import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/widgets/document_kind_label.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';

void main() {
  test('all built-in kinds have explicit English catalog entries', () {
    final catalog = jsonDecode(
      File('lib/l10n/catalogs/app_en.arb').readAsStringSync(),
    ) as Map<String, dynamic>;
    final labels = catalog.entries
        .where((e) => !e.key.startsWith('@'))
        .map((e) => e.value)
        .toSet();
    for (final kind in ExperimentalDocumentKind.values) {
      expect(labels, contains(kind.displayLabel), reason: kind.name);
    }
  });

  for (final code in ['en', 'hi', 'ml', 'ta', 'kn', 'as', 'bn', 'gu', 'ur']) {
    testWidgets(
      '$code type labels and queries preserve custom-name collisions',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(code),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                final label = docSafeDocumentKindLabel(
                  context,
                  ExperimentalDocumentKind.passport,
                );
                expect(
                  docSafeDocumentTypeMatches(
                    context,
                    ExperimentalDocumentKind.passport,
                    null,
                    'Pass',
                  ),
                  isTrue,
                );
                expect(
                  docSafeDocumentTypeMatches(
                    context,
                    ExperimentalDocumentKind.passport,
                    null,
                    label,
                  ),
                  isTrue,
                );
                expect(
                  docSafeDocumentTypeMatches(
                    context,
                    ExperimentalDocumentKind.custom,
                    'Passport',
                    'Passport',
                  ),
                  isTrue,
                );
                if (code != 'en') {
                  expect(label, isNot('Passport'));
                  expect(
                    docSafeDocumentTypeMatches(
                      context,
                      ExperimentalDocumentKind.custom,
                      'Passport',
                      label,
                    ),
                    isFalse,
                  );
                }
                for (final kind in ExperimentalDocumentKind.values) {
                  if (code == 'en') {
                    expect(
                      docSafeDocumentKindLabel(context, kind),
                      kind.displayLabel,
                    );
                  }
                }
                return Scaffold(
                  body: Text(
                    docSafeDocumentTypeLabel(
                      context,
                      ExperimentalDocumentKind.custom,
                      'Save • Passport',
                    ),
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Save • Passport'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
