/// Immutable public envelopes/digests INSIDE root-encrypted catalog metadata.
/// Never contains a plaintext kit/recovery secret; not user backup readiness.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_recovery_envelope.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
Uint8List _identity(Uint8List id) {
  if (id.length != 16 || id.every((b) => b == 0))
    throw const FormatException('Recovery identity bounds');
  return Uint8List.fromList(id);
}

final class ExperimentalRecoveryRegistration {
  ExperimentalRecoveryRegistration._(
    this._vault,
    this._id,
    this._envelope,
    this._digest,
    this.createdAtUtc,
  );
  final Uint8List _vault, _id, _envelope, _digest;
  final DateTime createdAtUtc;
  Uint8List get vaultId => Uint8List.fromList(_vault);
  Uint8List get envelopeId => Uint8List.fromList(_id);
  Uint8List get recoveryEnvelope => Uint8List.fromList(_envelope);
  Uint8List get digest => Uint8List.fromList(_digest);

  static ExperimentalRecoveryRegistration create({
    required SodiumSumo sodium,
    required Uint8List vaultId,
    required Uint8List envelopeId,
    required Uint8List recoveryEnvelope,
    required DateTime createdAtUtc,
  }) {
    if (recoveryEnvelope.length != ExperimentalRecoveryEnvelope.encodedBytes) {
      throw const FormatException('Recovery envelope bounds');
    }
    final vault = _identity(vaultId),
        id = _identity(envelopeId),
        envelope = Uint8List.fromList(recoveryEnvelope);
    final context = ExperimentalRecoveryEnvelope.inspect(envelope);
    if (!sodium.memcmp(vault, context.vaultId) ||
        !sodium.memcmp(id, context.envelopeId) ||
        !createdAtUtc.isUtc ||
        createdAtUtc.millisecondsSinceEpoch < 0 ||
        createdAtUtc.millisecondsSinceEpoch > 253402300799999) {
      throw const FormatException('Recovery registration context');
    }
    return ExperimentalRecoveryRegistration._(
      vault,
      id,
      envelope,
      sodium.crypto.genericHash.call(message: envelope, outLen: 32),
      createdAtUtc,
    );
  }
}

/// Bounded prototype policy, not a permanent product kit/history capacity.
/// Append only. Replacements do not revoke or erase older registrations.
final class ExperimentalRecoveryRegistry {
  ExperimentalRecoveryRegistry({
    required Uint8List vaultId,
    required Iterable<ExperimentalRecoveryRegistration> registrations,
  }) : _vault = _identity(vaultId),
       entries = _bounded(registrations) {
    if (entries.length > maxEntries)
      throw const FormatException('Recovery registration limit');
    String? previous;
    for (final entry in entries) {
      if (_hex(entry._vault) != _hex(_vault) || previous == _hex(entry._id)) {
        throw const FormatException(
          'Duplicate or foreign recovery registration',
        );
      }
      previous = _hex(entry._id);
    }
  }
  static const maxEntries = 16;
  static List<ExperimentalRecoveryRegistration> _bounded(
    Iterable<ExperimentalRecoveryRegistration> values,
  ) {
    final entries = <ExperimentalRecoveryRegistration>[];
    for (final entry in values) {
      if (entries.length >= maxEntries)
        throw const FormatException('Recovery registration limit');
      entries.add(entry);
    }
    entries.sort((a, b) => _hex(a._id).compareTo(_hex(b._id)));
    return List.unmodifiable(entries);
  }

  static const _header = [0x44, 0x53, 0x52, 0x52, 1];
  static const _entryBytes =
      16 + 8 + ExperimentalRecoveryEnvelope.encodedBytes + 32;
  static const maxEncodedBytes = 22 + maxEntries * _entryBytes;
  final Uint8List _vault;
  final List<ExperimentalRecoveryRegistration> entries;
  Uint8List get vaultId => Uint8List.fromList(_vault);
  ExperimentalRecoveryRegistry add(ExperimentalRecoveryRegistration entry) =>
      ExperimentalRecoveryRegistry(
        vaultId: _vault,
        registrations: [...entries, entry],
      );

  Uint8List encode() {
    final bytes = Uint8List(22 + entries.length * _entryBytes)
      ..setRange(0, 5, _header)
      ..setRange(5, 21, _vault)
      ..[21] = entries.length;
    final data = ByteData.sublistView(bytes);
    var at = 22;
    for (final entry in entries) {
      bytes.setRange(at, at + 16, entry._id);
      at += 16;
      final time = entry.createdAtUtc.millisecondsSinceEpoch;
      data.setUint32(at, time ~/ 4294967296, Endian.big);
      data.setUint32(at + 4, time % 4294967296, Endian.big);
      at += 8;
      bytes.setRange(at, at + entry._envelope.length, entry._envelope);
      at += entry._envelope.length;
      bytes.setRange(at, at + 32, entry._digest);
      at += 32;
    }
    return bytes;
  }

  static ExperimentalRecoveryRegistry decode({
    required SodiumSumo sodium,
    required Uint8List encoded,
    required Uint8List expectedVaultId,
  }) {
    if (encoded.length < 22 || encoded.length > maxEncodedBytes) {
      throw const FormatException('Recovery registry bounds');
    }
    for (var i = 0; i < 5; i++) {
      if (encoded[i] != _header[i])
        throw const FormatException('Unsupported recovery registry');
    }
    final vault = _identity(expectedVaultId), count = encoded[21];
    if (!sodium.memcmp(vault, Uint8List.sublistView(encoded, 5, 21)) ||
        count > maxEntries ||
        encoded.length != 22 + count * _entryBytes) {
      throw const FormatException('Recovery registry context');
    }
    final data = ByteData.sublistView(encoded),
        entries = <ExperimentalRecoveryRegistration>[];
    var at = 22;
    String? previous;
    for (var i = 0; i < count; i++) {
      final id = Uint8List.sublistView(encoded, at, at + 16);
      at += 16;
      final hex = _hex(id);
      if (previous != null && previous.compareTo(hex) >= 0) {
        throw const FormatException('Noncanonical recovery order');
      }
      previous = hex;
      final time =
          data.getUint32(at, Endian.big) * 4294967296 +
          data.getUint32(at + 4, Endian.big);
      at += 8;
      if (time > 253402300799999)
        throw const FormatException('Recovery timestamp bounds');
      final envelope = Uint8List.sublistView(
        encoded,
        at,
        at + ExperimentalRecoveryEnvelope.encodedBytes,
      );
      at += ExperimentalRecoveryEnvelope.encodedBytes;
      final entry = ExperimentalRecoveryRegistration.create(
        sodium: sodium,
        vaultId: vault,
        envelopeId: id,
        recoveryEnvelope: envelope,
        createdAtUtc: DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
      );
      if (!sodium.memcmp(
        entry._digest,
        Uint8List.sublistView(encoded, at, at + 32),
      )) {
        throw const FormatException('Recovery envelope digest mismatch');
      }
      at += 32;
      entries.add(entry);
    }
    return ExperimentalRecoveryRegistry(vaultId: vault, registrations: entries);
  }
}
