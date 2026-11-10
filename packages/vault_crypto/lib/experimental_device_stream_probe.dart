/// Synthetic-only device test. This is not a wallet or a production adapter.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_context.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_pipeline.dart';

final class _SyntheticCounter implements ExperimentalPlaintextQuarantine {
  int bytes = 0;
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async {
    if (chunk.any((byte) => byte != 0))
      throw StateError('Unexpected test data');
    bytes += chunk.length;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    bytes = 0;
  }
}

/// Encrypts generated zero bytes and verifies/decrypts the same stream without
/// storing plaintext or ciphertext. Does not measure memory or test storage.
Future<void> runSyntheticDeviceStreamProbe() async {
  final sodium = await SodiumSumoInit.init();
  final key = sodium.secureRandom(32);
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

    final sink = _SyntheticCounter();
    await ExperimentalStreamPipeline.decryptToQuarantine(
      sodium: sodium,
      key: key,
      context: context,
      ciphertext: ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: context,
        plaintext: input(),
        checkActive: () {},
      ),
      quarantine: sink,
      checkActive: () {},
    );
    if (sink.discarded || sink.bytes != 100 * 1024 * 1024) {
      throw StateError('Synthetic streaming roundtrip failed');
    }
  } finally {
    key.dispose();
  }
}
