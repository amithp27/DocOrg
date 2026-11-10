// Synthetic-only host probe. Buffered copy versus framed encryption/decryption.
// Measures elapsed wall time including local I/O/flush, not CPU %, battery,
// Android latency, production metadata/publication, unlock or OCR overhead.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

final class _FileSink implements ExperimentalPlaintextQuarantine {
  _FileSink(this.file);
  final RandomAccessFile file;
  @override
  Future<void> append(Uint8List chunk) async {
    await file.writeFrom(chunk);
  }

  @override
  Future<void> discard() async {
    await file.truncate(0);
  }
}

double median(List<int> values) {
  final sorted = List<int>.of(values)..sort();
  return sorted[sorted.length ~/ 2] / 1000;
}

Future<void> main() async {
  final sodium = await SodiumSumoInit.init();
  final temporary = await Directory.systemTemp.createTemp(
    'docsafe-public-byte-cost-',
  );
  final key = sodium.secureRandom(32);
  final context = ExperimentalPayloadContext(
    vaultId: Uint8List(16)..[15] = 1,
    documentId: Uint8List(16)..[15] = 2,
    payloadId: Uint8List(16)..[15] = 3,
  );
  final source = File('${temporary.path}/source.synthetic'),
      copied = File('${temporary.path}/copy.synthetic'),
      encrypted = File('${temporary.path}/cipher.synthetic'),
      restored = File('${temporary.path}/restored.synthetic');
  Future<void> generate(int size) async {
    final output = await source.open(mode: FileMode.write);
    final block = Uint8List(65536);
    try {
      for (var left = size; left > 0;) {
        final count = left < block.length ? left : block.length;
        await output.writeFrom(block, 0, count);
        left -= count;
      }
      await output.flush();
    } finally {
      await output.close();
    }
  }

  Future<int> write(File destination, Stream<List<int>> input) async {
    final watch = Stopwatch()..start();
    final output = await destination.open(mode: FileMode.write);
    try {
      await for (final block in input) {
        await output.writeFrom(block);
      }
      await output.flush();
    } finally {
      await output.close();
    }
    return watch.elapsedMicroseconds;
  }

  Future<int> decrypt() async {
    final watch = Stopwatch()..start();
    final output = await restored.open(mode: FileMode.write);
    try {
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: context,
        ciphertext: encrypted.openRead().map(Uint8List.fromList),
        quarantine: _FileSink(output),
        checkActive: () {},
      );
      await output.flush();
    } finally {
      await output.close();
    }
    return watch.elapsedMicroseconds;
  }

  Future<int> encrypt() => write(
    encrypted,
    ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: source.openRead().map(Uint8List.fromList),
      checkActive: () {},
    ),
  );
  try {
    // Warm VM/FFI and I/O paths; startup is outside the timed comparison.
    await generate(1024 * 1024);
    await write(copied, source.openRead());
    await encrypt();
    await decrypt();
    final rows = <Map<String, Object>>[];
    for (final size in [
      10 * 1024,
      1024 * 1024,
      10 * 1024 * 1024,
      100 * 1024 * 1024,
    ]) {
      stderr.writeln(
        'Measuring generated $size-byte file, three serial rounds.',
      );
      await generate(size);
      final copies = <int>[], encryptions = <int>[], decryptions = <int>[];
      for (var round = 0; round < 3; round++) {
        // Alternate copy/encryption order to reduce a fixed ordering bias.
        if (round.isEven) {
          copies.add(await write(copied, source.openRead()));
          encryptions.add(await encrypt());
        } else {
          encryptions.add(await encrypt());
          copies.add(await write(copied, source.openRead()));
        }
        decryptions.add(await decrypt());
      }
      final overhead = 37 + 21 * ((size + 65535) ~/ 65536);
      if (await encrypted.length() != size + overhead ||
          await restored.length() != size ||
          await copied.length() != size) {
        throw StateError('Synthetic byte-count check failed');
      }
      // Byte equality check is outside timed operations; source is all zero.
      await for (final bytes in restored.openRead()) {
        if (bytes.any((x) => x != 0))
          throw StateError('Synthetic content differs');
      }
      rows.add({
        'source_bytes': size,
        'ciphertext_bytes': await encrypted.length(),
        'extra_bytes': overhead,
        'extra_percent': overhead / size * 100,
        'buffered_copy_median_ms': median(copies),
        'encrypt_write_median_ms': median(encryptions),
        'decrypt_write_median_ms': median(decryptions),
      });
    }
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'host_os': Platform.operatingSystem,
        'dart': Platform.version.split(' ').first,
        'rounds': 3,
        'chunk_bytes': 65536,
        'rows': rows,
        'limits':
            'Warm host filesystem, buffered streaming and flush; elapsed time, not CPU/battery or phone/product performance. '
            'Excludes startup, KDF/unlock, metadata, extra verification/publication, image decode/OCR and backup.',
      }),
    );
  } finally {
    key.dispose();
    await temporary.delete(recursive: true);
  }
}
