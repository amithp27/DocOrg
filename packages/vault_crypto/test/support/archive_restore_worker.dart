// Fresh-process synthetic recovery worker. Reads only supplied archive + kit.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'synthetic_archive_fixture.dart';

Future<void> main(List<String> args) async {
  if (args.length != 2) {
    exitCode = 64;
    return;
  }
  try {
    final sodium = await SodiumSumoInit.init();
    final kitFile = File(args[1]);
    if (await kitFile.length() > 4096)
      throw const FormatException('Kit bounds');
    final kit =
        jsonDecode(await kitFile.readAsString()) as Map<String, dynamic>;
    final result = await restoreSyntheticArchive(
      sodium,
      File(args[0]).openRead().map(Uint8List.fromList),
      kit,
    );
    stdout.writeln(
      jsonEncode({
        'name': result.name,
        'digest': result.digest,
        'bytes': result.bytes,
      }),
    );
  } catch (_) {
    stderr.writeln('REJECTED: synthetic archive or kit');
    exitCode = 65;
  }
}
