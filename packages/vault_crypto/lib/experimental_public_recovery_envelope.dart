/// Verified materialization of PUBLIC wrapped-root bytes for local repair.
/// No plaintext kit/root key is accepted. Store must enforce immutable install.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_recovery_envelope.dart';
import 'experimental_recovery_registry.dart';
import 'experimental_synthetic_store_probe.dart';

Future<Uint8List> materializeExperimentalRecoveryEnvelope({
  required SodiumSumo sodium,
  required ExperimentalSyntheticCiphertextStore store,
  required ExperimentalRecoveryRegistration registration,
  required void Function() checkActive,
  bool install = true,
}) async {
  final id = registration.envelopeId, expected = registration.recoveryEnvelope;
  checkActive();
  if (install) {
    // Exactly one creation attempt. Caller retains attempted ownership on error;
    // reconciliation reads the same identity, never overwrites/retries a write.
    await store.installObject(id, Stream.value(expected));
    checkActive();
  }
  final bytes = BytesBuilder();
  await for (final part in store.readObject(id)) {
    checkActive();
    if (part.isEmpty ||
        part.length > 65536 ||
        bytes.length + part.length >
            ExperimentalRecoveryEnvelope.encodedBytes) {
      throw const FormatException('Public recovery envelope bounds');
    }
    bytes.add(part);
  }
  checkActive();
  final actual = bytes.takeBytes();
  if (actual.length != expected.length ||
      !sodium.memcmp(actual, expected) ||
      !sodium.memcmp(
        sodium.crypto.genericHash.call(message: actual, outLen: 32),
        registration.digest,
      )) {
    throw const FormatException('Public recovery envelope readback mismatch');
  }
  return actual;
}
