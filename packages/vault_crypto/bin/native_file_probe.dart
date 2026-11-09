// One bounded host memory/latency observation with synthetic bytes only.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:vault_crypto/vault_crypto.dart';

Future<void> main() async {
  final crypto = await VaultCrypto.initialize();
  try {
    final before = ProcessInfo.currentRss;
    final priorPeak = ProcessInfo.maxRss;
    final input = Uint8List(VaultCrypto.maxFileBytes)
      ..fillRange(0, VaultCrypto.maxFileBytes, 42);
    final key = crypto.newKey();
    final context = Uint8List.fromList([0, 255, 128, 2]);
    final watch = Stopwatch()..start();
    final frames = await crypto.encryptComplete(
      input,
      key: key,
      context: context,
    );
    final encryptedMs = watch.elapsedMilliseconds;
    final output = await crypto.decryptComplete(
      frames,
      key: key,
      context: context,
    );
    watch.stop();
    if (output.length != input.length) throw StateError('Byte length mismatch');
    for (var i = 0; i < output.length; i++) {
      if (output[i] != 42) throw StateError('Synthetic byte mismatch');
    }
    stdout.writeln(
      jsonEncode({
        'status': 'PASS',
        'inputBytes': input.length,
        'cipherFrames': frames.length,
        'encryptMilliseconds': encryptedMs,
        'roundtripMilliseconds': watch.elapsedMilliseconds,
        'rssBefore': before,
        'rssAfter': ProcessInfo.currentRss,
        'maxRssBefore': priorPeak,
        'maxRssAfter': ProcessInfo.maxRss,
        'limits': 'Single Mac VM sample. Bounded in-memory proof adapter, not production filesystem streaming. RSS includes runtime/compiler/allocator effects; not Android reference-device or isolated peak-memory acceptance.',
      }),
    );
    input.fillRange(0, input.length, 0);
    output.fillRange(0, output.length, 0);
  } finally {
    crypto.dispose();
  }
}
