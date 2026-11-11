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
  return _materialize(
    sodium: sodium,
    store: store,
    id: id,
    expected: expected,
    digest: registration.digest,
    checkActive: checkActive,
    install: install,
  );
}

/// Caller MUST already have authenticated this exact outer wrapper with the
/// recovery key AND authenticated inventory. Structural inspection here is not
/// authentication. Cache does not invent a catalog registration or timestamp.
Future<Uint8List> materializeExperimentalSelectedRecoveryEnvelope({
  required SodiumSumo sodium,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List vaultId,
  required Uint8List envelopeId,
  required Uint8List recoveryEnvelope,
  required void Function() checkActive,
}) async {
  if (recoveryEnvelope.length != ExperimentalRecoveryEnvelope.encodedBytes ||
      vaultId.length != 16 ||
      envelopeId.length != 16) {
    throw const FormatException('Selected recovery envelope bounds');
  }
  final expected = Uint8List.fromList(recoveryEnvelope),
      id = Uint8List.fromList(envelopeId),
      context = ExperimentalRecoveryEnvelope.inspect(expected);
  if (vaultId.length != 16 ||
      id.length != 16 ||
      vaultId.every((b) => b == 0) ||
      id.every((b) => b == 0) ||
      !sodium.memcmp(context.vaultId, vaultId) ||
      !sodium.memcmp(context.envelopeId, id)) {
    throw const FormatException('Selected recovery envelope context');
  }
  return _materialize(
    sodium: sodium,
    store: store,
    id: id,
    expected: expected,
    digest: sodium.crypto.genericHash.call(message: expected, outLen: 32),
    checkActive: checkActive,
    install: true,
  );
}

Future<Uint8List> _materialize({
  required SodiumSumo sodium,
  required ExperimentalSyntheticCiphertextStore store,
  required Uint8List id,
  required Uint8List expected,
  required Uint8List digest,
  required void Function() checkActive,
  required bool install,
}) async {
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
        digest,
      )) {
    throw const FormatException('Public recovery envelope readback mismatch');
  }
  return actual;
}
