/// Fail closed on web and unadmitted platforms; no synchronous UI fallback.
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

final class ExperimentalPassphraseWorker {
  ExperimentalPassphraseWorker(SodiumSumo sodium);
  Future<SecureKey> derive({
    required Uint8List password,
    required Uint8List salt,
    required void Function() checkActive,
  }) async =>
      throw UnsupportedError('A reviewed worker is required on this platform');
}
