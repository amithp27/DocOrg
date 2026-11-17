import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Bundled fallback fonts: no network font loader and no document modification.
/// Bengali covers Assamese too; Arabic includes the Urdu character repertoire.
const docSafeFontFallbacks = [
  'NotoSansDevanagari',
  'NotoSansMalayalam',
  'NotoSansTamil',
  'NotoSansKannada',
  'NotoSansBengali',
  'NotoSansGujarati',
  'NotoSansArabic',
];

bool _licensesRegistered = false;

void registerDocSafeFontLicenses() {
  if (_licensesRegistered) return;
  _licensesRegistered = true;
  LicenseRegistry.addLicense(() async* {
    final unicodeNotice = await rootBundle.loadString(
      'assets/licenses/Unicode-LICENSE.txt',
    );
    yield LicenseEntryWithLineBreaks([
      'unorm_dart Unicode data',
    ], unicodeNotice);
    for (final family in docSafeFontFallbacks) {
      final text = await rootBundle.loadString('assets/fonts/$family-OFL.txt');
      yield LicenseEntryWithLineBreaks([family], text);
    }
  });
}
