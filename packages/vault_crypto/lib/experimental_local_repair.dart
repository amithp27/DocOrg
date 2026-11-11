/// Key-loss repair transport over a pinned READ-ONLY local source. Not a native
/// source/channel/UI admission, migration, rollback anchor or durable backup.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_recovery_envelope.dart';
import 'experimental_retained_backup.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';

/// Native reservation/record/head hints. Syntax and defensive copies only;
/// authenticated below using the kit-recovered root, never the old device key.
final class ExperimentalLocalRepairSelection {
  ExperimentalLocalRepairSelection({
    required Uint8List record,
    required Uint8List vaultId,
    required Uint8List enrollmentId,
    required Uint8List keyId,
    required Uint8List storeId,
    required Uint8List head,
  }) : _record = Uint8List.fromList(record),
       _vault = _id(vaultId),
       _enrollment = _id(enrollmentId),
       _key = _id(keyId),
       _store = _id(storeId),
       _head = Uint8List.fromList(head) {
    if (record.length != ExperimentalDeviceEnrollment.encodedBytes ||
        head.length != ExperimentalWalletCatalogSession.headBytes) {
      throw const FormatException('Local repair selection bounds');
    }
  }
  final Uint8List _record, _vault, _enrollment, _key, _store, _head;
  static Uint8List _id(Uint8List bytes) {
    if (bytes.length != 16 || bytes.every((b) => b == 0)) {
      throw const FormatException('Local repair identity bounds');
    }
    return Uint8List.fromList(bytes);
  }
}

/// Borrowed source remains owned until cleanup joins. Kit key is borrowed until
/// cleanup or onRecoveryKeyConsumed, if supplied; it may be disposed there.
/// No root escapes; cancellation revokes temporary root/derived keys before IO
/// cleanup. Caller must independently interrupt/join source reads on lock, and
/// retain failed native cleanup. No bytes emit until enrollment and full retained
/// history/payloads authenticate. Feed this ciphertext stream into the existing
/// isolated-new-enrollment restore, which re-verifies the streamed bytes/EOF.
/// Never create/adopt/overwrite the old enrollment through this capability.
Stream<Uint8List> writeExperimentalLocalRepairArchive({
  required SodiumSumo sodium,
  required ExperimentalLocalRepairSelection selection,
  required ExperimentalCiphertextSource source,
  required SecureKey recoveryKey,
  required Uint8List kitVaultId,
  required Uint8List envelopeId,
  required void Function(void Function()? revoke) registerKeyRevocation,
  required void Function() checkActive,
  void Function()? onRecoveryKeyConsumed,
}) {
  final vault = ExperimentalLocalRepairSelection._id(kitVaultId),
      envelope = ExperimentalLocalRepairSelection._id(envelopeId);
  if (recoveryKey.length != 32) {
    throw ArgumentError('Local repair recovery key bounds');
  }
  return _write(
    sodium: sodium,
    selection: selection,
    source: source,
    recoveryKey: recoveryKey,
    vault: vault,
    envelopeId: envelope,
    register: registerKeyRevocation,
    checkActive: checkActive,
    onRecoveryKeyConsumed: onRecoveryKeyConsumed,
  );
}

Stream<Uint8List> _write({
  required SodiumSumo sodium,
  required ExperimentalLocalRepairSelection selection,
  required ExperimentalCiphertextSource source,
  required SecureKey recoveryKey,
  required Uint8List vault,
  required Uint8List envelopeId,
  required void Function(void Function()?) register,
  required void Function() checkActive,
  void Function()? onRecoveryKeyConsumed,
}) async* {
  SecureKey? root;
  void Function()? child;
  var active = true;
  final previous = source.onRevoked;
  void revoke() {
    active = false;
    try {
      child?.call();
    } finally {
      final owned = root;
      owned?.dispose();
      if (identical(root, owned)) root = null;
    }
  }

  void nativeRevoke() {
    try {
      revoke();
    } finally {
      previous?.call();
    }
  }

  void check() {
    checkActive();
    if (!active) throw StateError('Local repair revoked');
  }

  try {
    register(revoke);
    source.onRevoked = nativeRevoke;
    check();
    if (!sodium.memcmp(vault, selection._vault)) {
      throw const FormatException('Local repair key belongs to another wallet');
    }
    // Syntax/context inspection is deliberately before any cached-wrapper IO.
    final bootstrap = ExperimentalDeviceEnrollment.inspect(selection._record);
    if (!sodium.memcmp(bootstrap.vaultId, vault) ||
        !sodium.memcmp(bootstrap.enrollmentId, selection._enrollment) ||
        !sodium.memcmp(bootstrap.keyId, selection._key)) {
      throw const FormatException('Local repair reservation mismatch');
    }
    final current = await source.readHead();
    check();
    if (current == null || !sodium.memcmp(current, selection._head)) {
      throw StateError('Local repair head changed');
    }
    final bytes = BytesBuilder();
    await for (final part in source.readObject(envelopeId)) {
      check();
      if (part.isEmpty ||
          part.length > 65536 ||
          bytes.length + part.length >
              ExperimentalRecoveryEnvelope.encodedBytes) {
        throw const FormatException('Local repair wrapper bounds');
      }
      bytes.add(part);
    }
    check();
    final wrapper = bytes.takeBytes();
    root = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: recoveryKey,
      expectedVaultId: vault,
      expectedEnvelopeId: envelopeId,
      encoded: wrapper,
    );
    ExperimentalDeviceEnrollment.open(
      sodium: sodium,
      rootKey: root!,
      encoded: selection._record,
      expectedVaultId: vault,
      expectedEnrollmentId: selection._enrollment,
      expectedKeyId: selection._key,
      expectedStoreId: selection._store,
    );
    check();
    // Possession of a matching independently encrypted wrapper + authenticated
    // enrollment/root/history authorizes this recovery proof. Do not invent a
    // registry entry: a restored selected wrapper may be cached independently.
    await for (final part in writeExperimentalRetainedArchive(
      sodium: sodium,
      rootKey: root!,
      vaultId: vault,
      store: source,
      reviewedHead: selection._head,
      recoveryKey: recoveryKey,
      envelopeId: envelopeId,
      recoveryEnvelope: wrapper,
      registerKeyRevocation: (callback) {
        child = callback;
        if (!active) callback?.call();
      },
      onRecoveryKeyConsumed: onRecoveryKeyConsumed,
    )) {
      check();
      yield part;
      check();
    }
  } finally {
    var released = false;
    try {
      revoke();
      released = true;
    } finally {
      // Retain exact revokers when opaque cleanup throws. The caller must keep
      // the source/registration for reconciliation, never admit replacement.
      if (released) {
        try {
          register(null);
        } finally {
          if (identical(source.onRevoked, nativeRevoke)) {
            source.onRevoked = previous;
          }
        }
      }
    }
  }
}
