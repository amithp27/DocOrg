/// Ephemeral setup only: no durable registration, file saving or ready backup.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_recovery_envelope.dart';
import 'experimental_recovery_kit.dart';
import 'experimental_password_backup_header.dart';
import 'experimental_wallet_catalog.dart';

/// An independent random secret/envelope for ONE reviewed wallet revision.
/// Root is borrowed only during creation and never retained/exposed. Saving the
/// kit explicitly returns plaintext SECRET bytes owned by the caller; keep it
/// separate from archives. Readback/reimport checks are transient prerequisites
/// to a future durable registration, not proof of a saved/recoverable backup.
final class ExperimentalRecoveryKitCandidate {
  ExperimentalRecoveryKitCandidate._(
    this._sodium,
    this._secret,
    this._vault,
    this._identity,
    this._head,
    this._envelope,
  );
  final SodiumSumo _sodium;
  final SecureKey _secret;
  final Uint8List _vault, _identity, _head, _envelope;
  bool _active = true,
      _disposed = false,
      _savedCopyChecked = false,
      _envelopeChecked = false;
  bool get isActive => _active;
  bool get isDisposed => _disposed;
  bool get savedCopyChecked => _active && _savedCopyChecked;
  bool get envelopeReadbackChecked => _active && _envelopeChecked;
  Uint8List? _passwordHeader;
  bool _protecting = false;
  bool get hasPasswordProtection => _active && _passwordHeader != null;
  bool get mayStageEnvelope => savedCopyChecked || hasPasswordProtection;
  bool get mayRegister => mayStageEnvelope && envelopeReadbackChecked;
  Uint8List? get passwordBackupHeader {
    _check();
    return _passwordHeader == null
        ? null
        : Uint8List.fromList(_passwordHeader!);
  }

  /// Proves password protection, not a saved external backup. Registration must
  /// durably publish/read back this ciphertext in authenticated wallet metadata.
  Future<void> protectWithPassword({
    required Uint8List password,
    String hint = '',
    required void Function() checkActive,
  }) async {
    _check();
    if (_protecting) throw StateError('Password protection already running');
    _protecting = true;
    _passwordHeader = null;
    Uint8List? kit, readback;
    void check() {
      _check();
      checkActive();
    }

    try {
      kit = encodeForSave();
      final codec = ExperimentalPasswordBackupHeader(_sodium);
      final encoded = await codec.seal(
        kit: kit,
        password: password,
        hint: hint,
        checkActive: check,
      );
      readback = await codec.open(
        encoded: encoded,
        password: password,
        checkActive: check,
      );
      _requireMatchingKit(readback);
      check();
      _passwordHeader = encoded;
    } finally {
      kit?.fillRange(0, kit.length, 0);
      readback?.fillRange(0, readback.length, 0);
      _protecting = false;
    }
  }

  void _check() {
    if (!_active) throw StateError('Recovery setup closed');
  }

  Uint8List get vaultId {
    _check();
    return Uint8List.fromList(_vault);
  }

  Uint8List get envelopeId {
    _check();
    return Uint8List.fromList(_identity);
  }

  Uint8List get reviewedHead {
    _check();
    return Uint8List.fromList(_head);
  }

  Uint8List get recoveryEnvelope {
    _check();
    return Uint8List.fromList(_envelope);
  }

  static ExperimentalRecoveryKitCandidate create({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
    required Uint8List reviewedHead,
    Set<String> unavailableIdentities = const {},
  }) {
    if (vaultId.length != 16 ||
        vaultId.every((b) => b == 0) ||
        reviewedHead.length != ExperimentalWalletCatalogSession.headBytes ||
        rootKey.length != 32) {
      throw ArgumentError('Recovery setup context bounds');
    }
    final vault = Uint8List.fromList(vaultId),
        head = Uint8List.fromList(reviewedHead),
        identity = sodium.randombytes.buf(16);
    if (identity.every((b) => b == 0) ||
        unavailableIdentities.contains(
          identity.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        ))
      throw StateError('Recovery identity unavailable');
    final secret = sodium.secureRandom(32);
    try {
      final envelope = ExperimentalRecoveryEnvelope.wrap(
        sodium: sodium,
        recoveryKey: secret,
        rootKey: rootKey,
        vaultId: vault,
        envelopeId: identity,
      );
      return ExperimentalRecoveryKitCandidate._(
        sodium,
        secret,
        vault,
        identity,
        head,
        envelope,
      );
    } catch (_) {
      secret.dispose();
      rethrow;
    }
  }

  Uint8List encodeForSave() {
    _check();
    return ExperimentalRecoveryKitCodec.encode(
      sodium: _sodium,
      recoveryKey: _secret,
      vaultId: _vault,
      envelopeId: _identity,
    );
  }

  void checkSavedCopy(Uint8List saved) {
    _check();
    _savedCopyChecked = false;
    _requireMatchingKit(saved);
    _savedCopyChecked = true;
  }

  void _requireMatchingKit(Uint8List saved) {
    _check();
    final material = ExperimentalRecoveryKitCodec.decode(
      sodium: _sodium,
      encoded: saved,
    );
    SecureKey? imported;
    try {
      if (!_sodium.memcmp(material.vaultId, _vault) ||
          !_sodium.memcmp(material.envelopeId, _identity)) {
        throw const FormatException('Recovery kit does not match this setup');
      }
      imported = material.takeSecret();
      if (!_secret.runUnlockedSync(
        (secret) =>
            imported!.runUnlockedSync((copy) => _sodium.memcmp(secret, copy)),
      )) {
        throw const FormatException('Recovery kit does not match this setup');
      }
    } finally {
      imported?.dispose();
      material.dispose();
    }
  }

  void checkEnvelopeReadback(Uint8List encoded) {
    _check();
    _envelopeChecked = false;
    if (encoded.length != _envelope.length ||
        !_sodium.memcmp(encoded, _envelope)) {
      throw const FormatException('Recovery envelope readback mismatch');
    }
    _envelopeChecked = true;
  }

  /// Revocation is synchronous even if external saving/registration later fails.
  void dispose() {
    _active = false;
    _savedCopyChecked = _envelopeChecked = false;
    _passwordHeader = null;
    if (_disposed) return;
    _secret.dispose();
    _disposed = true;
  }

  @override
  String toString() => 'Recovery setup (secret concealed)';
}
