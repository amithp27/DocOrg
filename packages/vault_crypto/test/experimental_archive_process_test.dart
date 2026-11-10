@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';

import 'support/synthetic_archive_fixture.dart';

void main() {
  test('fresh process recovers synthetic archive with only separate kit and rejects truncation', () async {
    final sodium = await SodiumSumoInit.init();
    final directory = await Directory.systemTemp.createTemp(
      'docsafe-clean-restore-',
    );
    try {
      final fixture = await createSyntheticArchive(sodium);
      final archive = File('${directory.path}/archive.synthetic');
      final kit = File('${directory.path}/kit.synthetic');
      final output = archive.openWrite();
      for (final chunk in fixture.archive) {
        output.add(chunk);
      }
      await output.close();
      await kit.writeAsString(jsonEncode(fixture.kit), flush: true);
      Future<ProcessResult> run() => Process.run(Platform.resolvedExecutable, [
        'run',
        'test/support/archive_restore_worker.dart',
        archive.path,
        kit.path,
      ]);
      final restored = await run().timeout(const Duration(seconds: 30));
      expect(restored.exitCode, 0, reason: '${restored.stderr}');
      final result =
          jsonDecode(restored.stdout as String) as Map<String, dynamic>;
      expect(result, {
        'name': 'Synthetic family document',
        'digest': fixture.digest,
        'bytes': fixture.size,
      });
      final bytes = await archive.readAsBytes();
      await archive.writeAsBytes(
        Uint8List.sublistView(bytes, 0, bytes.length - 1),
        flush: true,
      );
      expect((await run().timeout(const Duration(seconds: 30))).exitCode, 65);
      await archive.writeAsBytes(bytes, flush: true);
      final wrongKit = Map<String, Object>.of(fixture.kit)
        ..['secret'] = List.filled(32, 0);
      await kit.writeAsString(jsonEncode(wrongKit), flush: true);
      expect((await run().timeout(const Duration(seconds: 30))).exitCode, 65);
    } finally {
      await directory.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
