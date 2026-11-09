// Developer-only Android compile/run target, never a document intake route.
// Run with: flutter run -t lib/crypto_probe_main.dart (fictional fixtures only).
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:vault_crypto/vault_crypto.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  var passed = false;
  VaultCrypto? crypto;
  try {
    crypto = await VaultCrypto.initialize();
    final key = crypto.newKey();
    final context = Uint8List.fromList([0, 255, 128, 1]);
    final frames = await crypto.encryptComplete(
      Uint8List.fromList([0, 128, 255]),
      key: key,
      context: context,
    );
    final plain = await crypto.decryptComplete(
      frames,
      key: key,
      context: context,
    );
    if (plain.length != 3 ||
        plain[0] != 0 ||
        plain[1] != 128 ||
        plain[2] != 255) {
      throw StateError('Roundtrip mismatch');
    }
    try {
      await crypto.decryptComplete(
        frames,
        key: key,
        context: Uint8List.fromList([2]),
      );
      throw StateError('Wrong context accepted');
    } on StateError {
      rethrow;
    } on SodiumException {
      passed = true;
    }
    plain.fillRange(0, plain.length, 0);
  } catch (_) {
    // Never print exception payloads/keys/plaintext in this probe.
    passed = false;
  } finally {
    crypto?.dispose();
  }
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text(
            passed
                ? 'Development crypto probe: PASS'
                : 'Development crypto probe: FAIL',
          ),
        ),
      ),
    ),
  );
}
