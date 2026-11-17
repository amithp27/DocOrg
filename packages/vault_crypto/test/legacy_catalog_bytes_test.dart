import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';

import 'fixtures/legacy_catalog_plaintext.dart';
import 'support/legacy_catalog_fixture.dart';

void main() {
  late SodiumSumo sodium;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  for (var version = 1; version <= 10; version++) {
    test(
      'legacy V$version plaintext is byte-identical to pre-extraction fixture',
      () {
        final bytes = legacyCatalogPlaintext(sodium, version);
        try {
          expect(fixtureHex(bytes), legacyCatalogPlaintextHex[version]);
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      },
    );
  }
}
