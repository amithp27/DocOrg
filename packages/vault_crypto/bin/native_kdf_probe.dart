// Host-only scheduling proof. Fixed fictional input, no real vault/passphrase.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

Future<void> main() async {
  final sodium = await SodiumSumoInit.init();
  final outerName = Isolate.current.debugName;
  var ticks = 0;
  final timer = Timer.periodic(const Duration(milliseconds: 5), (_) => ticks++);
  final watch = Stopwatch()..start();
  final beforeRss = ProcessInfo.currentRss;
  SecureKey? result;
  try {
    result = await sodium.runIsolated((_, _) {
      if (Isolate.current.debugName == outerName) {
        throw StateError('KDF did not enter a different isolate');
      }
      final password = Uint8List.fromList(
        utf8.encode('fictional-proof-passphrase'),
      );
      try {
        return sodium.crypto.pwhash.callRaw(
          outLen: 32,
          password: Int8List.view(password.buffer),
          salt: Uint8List.fromList(List.generate(16, (i) => i)),
          opsLimit: 3,
          memLimit: 64 * 1024 * 1024,
          alg: CryptoPwhashAlgorithm.argon2id13,
        );
      } finally {
        password.fillRange(0, password.length, 0);
      }
    });
    watch.stop();
    if (ticks == 0 || result!.length != 32) {
      throw StateError('KDF scheduling proof failed');
    }
    stdout.writeln(
      jsonEncode({
        'status': 'PASS',
        'host': 'macOS ARM64',
        'algorithm': 'Argon2id13',
        'opslimit': 3,
        'memlimitBytes': 67108864,
        'elapsedMilliseconds': watch.elapsedMilliseconds,
        'mainIsolateHeartbeatTicks': ticks,
        'rssBefore': beforeRss,
        'rssAfter': ProcessInfo.currentRss,
        'maxRss': ProcessInfo.maxRss,
        'limits': 'Single host sample; not Android/device latency, peak incremental memory, keychain/keystore custody or browser worker evidence.',
      }),
    );
  } finally {
    timer.cancel();
    result?.dispose();
  }
}
