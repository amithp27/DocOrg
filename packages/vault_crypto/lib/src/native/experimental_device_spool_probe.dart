/// Synthetic-only Android/native experiment. Not a production storage adapter.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import '../../experimental_context.dart';
import '../../experimental_stream_decryption.dart';
import '../../experimental_stream_pipeline.dart';
import 'experimental_ciphertext_spool.dart';

final class _Counter implements ExperimentalPlaintextQuarantine {
  int count = 0;
  bool discarded = false;
  @override
  Future<void> append(Uint8List bytes) async {
    if (bytes.any((value) => value != 0)) throw StateError('Unexpected data');
    count += bytes.length;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    count = 0;
  }
}

/// Writes only generated, encrypted data into a caller-provided test directory.
/// No crash-safe cleanup, atomic publication, or lifecycle locking is implied.
Future<void> runSyntheticDeviceSpoolProbe(Directory parent) async {
  final sodium = await SodiumSumoInit.init();
  final key = sodium.secureRandom(32);
  ExperimentalCiphertextSpool? spool;
  try {
    final context = ExperimentalPayloadContext(
      vaultId: Uint8List(16),
      documentId: Uint8List(16),
      payloadId: Uint8List(16),
    );
    Stream<Uint8List> input() async* {
      final chunk = Uint8List(64 * 1024);
      for (var i = 0; i < 1600; i++) {
        yield chunk;
      }
    }

    spool = await ExperimentalCiphertextSpool.write(
      parent: parent,
      ciphertext: ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: context,
        plaintext: input(),
        checkActive: () {},
      ),
      checkActive: () {},
    );
    if (await spool.length() <= 100 * 1024 * 1024) {
      throw StateError('Synthetic ciphertext incomplete');
    }
    final sink = _Counter();
    await ExperimentalStreamPipeline.decryptToQuarantine(
      sodium: sodium,
      key: key,
      context: context,
      ciphertext: spool.read(),
      quarantine: sink,
      checkActive: () {},
    );
    if (sink.discarded || sink.count != 100 * 1024 * 1024) {
      throw StateError('Synthetic staged roundtrip failed');
    }
  } finally {
    try {
      await spool?.dispose();
    } finally {
      key.dispose();
    }
  }
}
