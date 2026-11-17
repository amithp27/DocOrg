/// Immutable public envelopes/digests INSIDE root-encrypted catalog metadata.
/// Never contains a plaintext kit/recovery secret; not user backup readiness.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_recovery_envelope.dart';
import 'experimental_password_backup_header.dart';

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
    this._passwordHeader,
  );
  final Uint8List _vault, _id, _envelope, _digest;
  final DateTime createdAtUtc;
  final Uint8List? _passwordHeader;
  Uint8List? get passwordBackupHeader =>
      _passwordHeader == null ? null : Uint8List.fromList(_passwordHeader);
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
    Uint8List? passwordBackupHeader,
  }) {
    if (passwordBackupHeader != null) {
      ExperimentalPasswordBackupHeader.inspect(passwordBackupHeader);
    }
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
      passwordBackupHeader == null
          ? null
          : Uint8List.fromList(passwordBackupHeader),
    );
  }
}

/// Bounded prototype policy, not a permanent product kit/history capacity.
/// Append only. Replacements do not revoke or erase older registrations.
final class ExperimentalRecoveryRegistry {
  ExperimentalRecoveryRegistry({
    required Uint8List vaultId,
    required Iterable<ExperimentalRecoveryRegistration> registrations,
    Uint8List? activePasswordEnvelopeId,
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
    final protected = entries.where((e) => e._passwordHeader != null).toList();
    if (protected.isEmpty) {
      if (activePasswordEnvelopeId != null)
        throw const FormatException('Unexpected active password identity');
      _activePasswordId = null;
    } else {
      final chosen =
          activePasswordEnvelopeId ??
          (protected.length == 1
              ? protected.single.envelopeId
              : throw const FormatException(
                  'Ambiguous active password identity',
                ));
      _activePasswordId = _identity(chosen);
      if (!protected.any((e) => _hex(e._id) == _hex(_activePasswordId!)))
        throw const FormatException('Missing active password registration');
    }
  }
  late final Uint8List? _activePasswordId;
  Uint8List? get activePasswordEnvelopeId =>
      _activePasswordId == null ? null : Uint8List.fromList(_activePasswordId);
  ExperimentalRecoveryRegistration? get activePasswordRegistration =>
      _activePasswordId == null
      ? null
      : entries.singleWhere((e) => _hex(e._id) == _hex(_activePasswordId));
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
  static const maxLegacyEncodedBytes = 22 + maxEntries * _entryBytes;
  static const maxEncodedBytes =
      maxLegacyEncodedBytes +
      16 +
      maxEntries * (2 + ExperimentalPasswordBackupHeader.maxEncodedBytes);
  bool get hasPasswordBackups => entries.any((e) => e._passwordHeader != null);
  final Uint8List _vault;
  final List<ExperimentalRecoveryRegistration> entries;
  Uint8List get vaultId => Uint8List.fromList(_vault);
  ExperimentalRecoveryRegistry add(ExperimentalRecoveryRegistration entry) =>
      ExperimentalRecoveryRegistry(
        vaultId: _vault,
        registrations: [...entries, entry],
        activePasswordEnvelopeId: entry._passwordHeader != null
            ? entry._id
            : _activePasswordId,
      );

  Uint8List encode() {
    final extended = hasPasswordBackups;
    final bytes =
        Uint8List(
            22 +
                (extended ? 16 : 0) +
                entries.length * _entryBytes +
                (extended
                    ? entries.fold<int>(
                        0,
                        (n, e) => n + 2 + (e._passwordHeader?.length ?? 0),
                      )
                    : 0),
          )
          ..setRange(0, 5, _header)
          ..setRange(5, 21, _vault)
          ..[21] = entries.length;
    if (extended) {
      bytes[4] = 2;
      bytes.setRange(22, 38, _activePasswordId!);
    }
    final data = ByteData.sublistView(bytes);
    var at = extended ? 38 : 22;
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
      if (extended) {
        final header = entry._passwordHeader;
        data.setUint16(at, header?.length ?? 0, Endian.big);
        at += 2;
        if (header != null) {
          bytes.setRange(at, at + header.length, header);
          at += header.length;
        }
      }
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
    for (var i = 0; i < 4; i++) {
      if (encoded[i] != _header[i])
        throw const FormatException('Unsupported recovery registry');
    }
    final version = encoded[4];
    if (version != 1 && version != 2)
      throw const FormatException('Unsupported recovery registry');
    final vault = _identity(expectedVaultId), count = encoded[21];
    if (!sodium.memcmp(vault, Uint8List.sublistView(encoded, 5, 21)) ||
        count > maxEntries ||
        (version == 1 && encoded.length != 22 + count * _entryBytes) ||
        (version == 2 && encoded.length < 38 + count * (_entryBytes + 2))) {
      throw const FormatException('Recovery registry context');
    }
    final data = ByteData.sublistView(encoded),
        entries = <ExperimentalRecoveryRegistration>[];
    final activePasswordId = version == 2
        ? Uint8List.sublistView(encoded, 22, 38)
        : null;
    var at = version == 2 ? 38 : 22;
    String? previous;
    for (var i = 0; i < count; i++) {
      if (encoded.length - at < _entryBytes + (version == 2 ? 2 : 0))
        throw const FormatException('Truncated recovery registration');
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
      final digest = Uint8List.sublistView(encoded, at, at + 32);
      at += 32;
      Uint8List? passwordHeader;
      if (version == 2) {
        final length = data.getUint16(at, Endian.big);
        at += 2;
        if (length > ExperimentalPasswordBackupHeader.maxEncodedBytes ||
            length > encoded.length - at)
          throw const FormatException('Recovery password header bounds');
        if (length > 0)
          passwordHeader = Uint8List.sublistView(encoded, at, at + length);
        at += length;
      }
      final entry = ExperimentalRecoveryRegistration.create(
        sodium: sodium,
        vaultId: vault,
        envelopeId: id,
        recoveryEnvelope: envelope,
        createdAtUtc: DateTime.fromMillisecondsSinceEpoch(time, isUtc: true),
        passwordBackupHeader: passwordHeader,
      );
      if (!sodium.memcmp(entry._digest, digest)) {
        throw const FormatException('Recovery envelope digest mismatch');
      }
      entries.add(entry);
    }
    final result = ExperimentalRecoveryRegistry(
      vaultId: vault,
      registrations: entries,
      activePasswordEnvelopeId: activePasswordId,
    );
    if (at != encoded.length || (version == 2 && !result.hasPasswordBackups))
      throw const FormatException('Noncanonical recovery registry');
    return result;
  }
}
