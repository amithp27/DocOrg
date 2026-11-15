import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/l10n/locale_admission.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('file and collection counts have explicit zero, one and many forms', () {
    final english = lookupAppLocalizations(const Locale('en'));
    expect(english.documentFileCount(0), '0 files');
    expect(english.documentFileCount(1), '1 file');
    expect(english.documentFileCount(250), '250 files');
    expect(english.encryptedFileCount(0), '0 encrypted files');
    expect(english.encryptedFileCount(1), '1 encrypted file');
    expect(english.encryptedFileCount(2), '2 encrypted files');
    expect(english.tripContentsSummary(1, 1), '1 document · 1 traveler');
    expect(english.tripContentsSummary(0, 2), '0 documents · 2 travelers');
    expect(english.folderContentsSummary(2, 0), '2 documents · 0 members');
  });

  test(
    'Hindi draft is generated and usable in tests but not admitted to users',
    () {
      final hindi = lookupAppLocalizations(const Locale('hi'));
      expect(hindi.msgSave, 'सहेजें');
      expect(hindi.documentFileCount(1), '1 फ़ाइल');
      expect(hindi.documentFileCount(2), '2 फ़ाइलें');
      expect(hindi.encryptedFileCount(0), '0 एन्क्रिप्ट की हुई फ़ाइलें');
      expect(hindi.tripContentsSummary(1, 2), '1 दस्तावेज़ · 2 यात्री');
      expect(docSafeReadyLocales, isNot(contains(const Locale('hi'))));
    },
  );

  test('translated templates preserve saved names and filename characters', () {
    const document = 'Save • കുടുംബം “{name}”';
    const source = 'यात्रा {count, plural, other{x}}.png';
    for (final code in ['en', 'hi', 'ml']) {
      final strings = lookupAppLocalizations(Locale(code));
      final message = strings.replaceDocumentConfirmation(document, source);
      expect(message, contains(document));
      expect(message, contains(source));
      expect(strings.newDocumentType(source), endsWith(source));
    }
  });

  test('Malayalam draft has typed messages without public admission', () {
    final strings = lookupAppLocalizations(const Locale('ml'));
    expect(strings.msgSave, 'സേവ് ചെയ്യുക');
    expect(strings.documentFileCount(1), '1 ഫയൽ');
    expect(strings.documentFileCount(3), '3 ഫയലുകൾ');
    expect(docSafeReadyLocales, isNot(contains(const Locale('ml'))));
  });
}
