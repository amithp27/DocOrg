import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

final class _Counter implements ExperimentalPlaintextQuarantine {
  int bytes = 0;
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async {
    bytes += chunk.length;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    bytes = 0;
  }
}

void main() {
  test('100 MiB from small provider fragments has fixed framing and authenticated recovery', () async {
    final sodium = await SodiumSumoInit.init(), key = sodium.secureRandom(32);
    const size = 100 * 1024 * 1024;
    final context = ExperimentalPayloadContext(
      vaultId: Uint8List(16)..[15] = 1,
      documentId: Uint8List(16)..[15] = 2,
      payloadId: Uint8List(16)..[15] = 3,
    );
    Stream<Uint8List> source() async* {
      final block = Uint8List(8192);
      for (var i = 0; i < size ~/ block.length; i++) {
        yield block;
      }
    }

    var encryptedBytes = 0;
    Stream<Uint8List> wire() async* {
      await for (final chunk in ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: context,
        plaintext: source(),
        checkActive: () {},
      )) {
        encryptedBytes += chunk.length;
        yield chunk;
      }
    }

    final sink = _Counter();
    try {
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: sodium,
        key: key,
        context: context,
        ciphertext: wire(),
        quarantine: sink,
        checkActive: () {},
      );
      expect(sink.bytes, size);
      expect(sink.discarded, isFalse);
      expect(encryptedBytes, size + 37 + 21 * (size ~/ 65536));
    } finally {
      key.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 3)));
}
