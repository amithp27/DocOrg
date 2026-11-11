/// Synthetic-only orchestration. Not an admitted vault or migration format.
///
/// Encryption output must be written to unpublished transactional ciphertext
/// staging and discarded on error. Decryption staging and publication must be
/// private, lifecycle-safe and crash-safe; this proof cannot enforce that.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_context.dart';
import 'experimental_plaintext_chunking.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_encryption.dart';
import 'experimental_stream_framing.dart';

final class ExperimentalStreamPipeline {
  ExperimentalStreamPipeline._();

  /// [context] must originate from the trusted expected vault/document/payload
  /// identity, not be accepted blindly from an untrusted file.
  static Stream<Uint8List> encrypt({
    required SodiumSumo sodium,
    required SecureKey key,
    required ExperimentalPayloadContext context,
    required Stream<Uint8List> plaintext,
    required void Function() checkActive,
  }) async* {
    final aad = ExperimentalStreamFraming.bindContext(context.encode());
    Stream<Uint8List> guardedInput() async* {
      await for (final chunk in plaintext) {
        checkActive();
        yield chunk;
        checkActive();
      }
      checkActive();
    }

    checkActive();
    final frames = ExperimentalStreamEncryption.encrypt(
      sodium: sodium,
      key: key,
      context: aad,
      plaintext: ExperimentalPlaintextChunking.normalize(
        guardedInput(),
        checkActive,
      ),
    );
    await for (final chunk in ExperimentalStreamFraming.encode(frames)) {
      checkActive();
      yield chunk;
      checkActive();
    }
    checkActive();
  }

  static Future<void> decryptToQuarantine({
    required SodiumSumo sodium,
    required SecureKey key,
    required ExperimentalPayloadContext context,
    required Stream<Uint8List> ciphertext,
    required ExperimentalPlaintextQuarantine quarantine,
    required void Function() checkActive,
  }) => ExperimentalStreamDecryption.decryptToQuarantine(
    sodium: sodium,
    key: key,
    context: ExperimentalStreamFraming.bindContext(context.encode()),
    frames: ExperimentalStreamFraming.decode(ciphertext),
    quarantine: quarantine,
    checkActive: checkActive,
  );

  /// Primitive replay only: the key-owning catalog/session still must prove its
  /// exact digest/review and explicitly authorize an external destination.
  static Future<ExperimentalVerifiedStreamReplay> prepareReplay({
    required SodiumSumo sodium,
    required SecureKey key,
    required ExperimentalPayloadContext context,
    required Stream<Uint8List> ciphertext,
    required void Function() checkActive,
    required void Function(void Function()? revoke) registerKeyRevocation,
  }) => ExperimentalVerifiedStreamReplay.prepare(
    sodium: sodium,
    key: key,
    context: ExperimentalStreamFraming.bindContext(context.encode()),
    frames: ExperimentalStreamFraming.decode(ciphertext),
    checkActive: checkActive,
    registerKeyRevocation: registerKeyRevocation,
  );

  static Future<void> replayTo({
    required ExperimentalVerifiedStreamReplay prepared,
    required Stream<Uint8List> ciphertext,
    required Future<void> Function(Uint8List bytes) append,
    required void Function() checkActive,
  }) => prepared.replayTo(
    frames: ExperimentalStreamFraming.decode(ciphertext),
    append: append,
    checkActive: checkActive,
  );
}
