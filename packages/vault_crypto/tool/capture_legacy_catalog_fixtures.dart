/// Run explicitly before the record extraction. Never accepts paths/real keys.
import 'dart:io';

import 'package:sodium/sodium_sumo.dart';

import '../test/support/legacy_catalog_fixture.dart';

Future<void> main() async {
  final output = File('test/fixtures/legacy_catalog_plaintext.dart');
  if (output.existsSync())
    throw StateError('Fixture already exists; refuse overwrite');
  final sodium = await SodiumSumoInit.init();
  final lines = <String>[
    '// Public synthetic vectors captured from legacy source f969d6a.',
    '// Includes fixed public content-key bytes, never real wallet material.',
    '// Do not regenerate to make a codec regression pass.',
    'const legacyCatalogPlaintextHex = <int, String>{',
  ];
  for (var version = 1; version <= 10; version++) {
    final bytes = legacyCatalogPlaintext(sodium, version);
    try {
      final hex = fixtureHex(bytes);
      lines.add('  $version:');
      for (var at = 0; at < hex.length; at += 96) {
        lines.add("    '${hex.substring(at, (at + 96).clamp(0, hex.length))}'");
      }
      lines[lines.length - 1] += ',';
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }
  lines.add('};');
  await output.parent.create(recursive: true);
  await output.writeAsString('${lines.join('\n')}\n');
  print('Captured 10 public synthetic legacy catalog plaintext fixtures.');
}
