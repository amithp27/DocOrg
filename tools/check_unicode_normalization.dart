// Full Unicode17 NFC conformance, not a password/KDF performance measurement.
// Run through resource_job.py with the pinned workspace package configuration.
import 'dart:convert';
import 'dart:io';

import 'package:unorm_dart/unorm_dart.dart' as unicode;

void main(List<String> arguments) {
  if (arguments.length != 1)
    throw ArgumentError('Provide the pinned Unicode17 NormalizationTest file');
  final text = File(arguments.single).readAsStringSync();
  if (!text.contains('NormalizationTest-17.0.0.txt'))
    throw const FormatException('Wrong normalization fixture version');
  var rows = 0, checks = 0;
  final failures = <int>[];
  String decode(String column) => String.fromCharCodes(
    column
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .map((s) => int.parse(s, radix: 16)),
  );
  final lines = const LineSplitter().convert(text);
  for (var index = 0; index < lines.length; index++) {
    final line = lines[index].split('#').first.trim();
    if (line.isEmpty || line.startsWith('@')) continue;
    final columns = line.split(';');
    if (columns.length < 5)
      throw const FormatException('Malformed normalization fixture');
    final values = columns.take(5).map(decode).toList();
    rows++;
    for (var n = 0; n < 5; n++) {
      final expected = n < 3 ? values[1] : values[3];
      checks++;
      if (unicode.nfc(values[n]) != expected && failures.length < 20)
        failures.add(index + 1);
    }
  }
  stdout.writeln(
    jsonEncode({
      'version': '17.0.0',
      'rows': rows,
      'nfc_checks': checks,
      'failed_lines': failures,
    }),
  );
  if (rows < 19000 || failures.isNotEmpty) exitCode = 1;
}
