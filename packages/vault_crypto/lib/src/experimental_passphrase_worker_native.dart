/// Synthetic native-isolate KDF scheduling proof; not for real passwords.
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import '../experimental_passphrase_envelope.dart';

final class ExperimentalPassphraseWorker {
  ExperimentalPassphraseWorker(this._sodium);
  final SodiumSumo _sodium;
  static bool _busy = false;

  /// One job per Dart isolate at a time, shared across worker instances.
  /// This is not a cross-isolate or cross-process scheduler. Caller owns input
  /// and returned secure key. If
  /// [checkActive] throws after the job finishes the result is disposed and
  /// not returned. Running Argon2 is not interruptible through this API.
  /// Password/isolate copying and process-crash cleanup are not guaranteed.
  Future<SecureKey> derive({
    required Uint8List password,
    required Uint8List salt,
    required void Function() checkActive,
  }) async {
    if (_busy) throw StateError('A KDF job is already running');
    if (password.isEmpty ||
        password.length > ExperimentalPassphraseEnvelope.maxPasswordBytes ||
        salt.length != 16) {
      throw ArgumentError('Invalid password or salt length');
    }
    checkActive();
    _busy = true;
    final passwordCopy = Uint8List.fromList(password);
    final saltCopy = Uint8List.fromList(salt);
    SecureKey? result;
    try {
      result = await _sodium.runIsolated<SecureKey>((_, _) {
        try {
          return _sodium.crypto.pwhash.callRaw(
            outLen: 32,
            password: Int8List.view(passwordCopy.buffer),
            salt: saltCopy,
            opsLimit: ExperimentalPassphraseEnvelope.operations,
            memLimit: ExperimentalPassphraseEnvelope.memoryBytes,
            alg: CryptoPwhashAlgorithm.argon2id13,
          );
        } finally {
          passwordCopy.fillRange(0, passwordCopy.length, 0);
        }
      });
      checkActive();
      final accepted = result;
      result = null;
      return accepted;
    } finally {
      result?.dispose();
      passwordCopy.fillRange(0, passwordCopy.length, 0);
      _busy = false;
    }
  }
}
