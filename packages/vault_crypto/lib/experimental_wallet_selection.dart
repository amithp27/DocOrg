/// Portable selection-record candidate, not a journal, publication capability or
/// anti-rollback anchor. Existing 223-byte device enrollments are unchanged.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

enum ExperimentalWalletSelectionKind { create, migrate, restore }

Uint8List _selectionBytes(Uint8List value, int length, {bool zero = false}) {
  if (value.length != length || (!zero && value.every((b) => b == 0))) {
    throw ArgumentError('Selection identity/digest bounds');
  }
  return Uint8List.fromList(value);
}

int _selectionCompare(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length; i++) {
    final order = a[i].compareTo(b[i]);
    if (order != 0) return order;
  }
  return 0;
}

/// Expected binding must come from a successfully authenticated device enrollment
/// after root unwrap. Public hint fields or directory names are never authority.
/// SHA-256 computation over the exact enrollment bytes is caller responsibility;
/// a different hash algorithm must not be substituted for enrollmentSha256.
final class ExperimentalWalletSelectionTarget {
  ExperimentalWalletSelectionTarget({
    required Uint8List locator,
    required Uint8List vaultId,
    required Uint8List storeId,
    required Uint8List enrollmentSha256,
  }) : _locator = _selectionBytes(locator, 16),
       _vault = _selectionBytes(vaultId, 16),
       _store = _selectionBytes(storeId, 16),
       _enrollment = _selectionBytes(enrollmentSha256, 32);
  final Uint8List _locator, _vault, _store, _enrollment;
  Uint8List get locator => Uint8List.fromList(_locator);
  Uint8List get vaultId => Uint8List.fromList(_vault);
  Uint8List get storeId => Uint8List.fromList(_store);
  Uint8List get enrollmentSha256 => Uint8List.fromList(_enrollment);
}

/// Retained source fork/downgrade guard. SHA-256 digests refer to the exact source
/// enrollment record and reviewed head bytes. This data does not authenticate the
/// source or prove those bytes are still current; that check belongs to adoption.
final class ExperimentalWalletSelectionGuard {
  ExperimentalWalletSelectionGuard({
    required Uint8List locator,
    required Uint8List storeId,
    required Uint8List enrollmentSha256,
    required Uint8List reviewedHeadSha256,
  }) : _locator = _selectionBytes(locator, 16),
       _store = _selectionBytes(storeId, 16),
       _enrollment = _selectionBytes(enrollmentSha256, 32),
       _head = _selectionBytes(reviewedHeadSha256, 32);
  final Uint8List _locator, _store, _enrollment, _head;
  Uint8List get locator => Uint8List.fromList(_locator);
  Uint8List get storeId => Uint8List.fromList(_store);
  Uint8List get enrollmentSha256 => Uint8List.fromList(_enrollment);
  Uint8List get reviewedHeadSha256 => Uint8List.fromList(_head);
}

/// Immutable candidate data; constructing it is not authentication. Previous
/// record SHA-256 zero denotes genesis, independently of operation kind. Nonzero
/// values are preserved exactly, not treated as an enrollment or wallet digest.
final class ExperimentalWalletSelectionRecord {
  ExperimentalWalletSelectionRecord({
    required Uint8List operationId,
    required Uint8List predecessorSha256,
    required this.target,
    required this.kind,
    required this.createdAtUtc,
    Iterable<ExperimentalWalletSelectionGuard> guards = const [],
  }) : _operation = _selectionBytes(operationId, 16),
       _predecessor = _selectionBytes(predecessorSha256, 32, zero: true),
       guards = List.unmodifiable(
         (guards.take(17).toList()
           ..sort((a, b) => _selectionCompare(a._locator, b._locator))),
       ) {
    if (!createdAtUtc.isUtc ||
        createdAtUtc.microsecondsSinceEpoch < 0 ||
        createdAtUtc.microsecondsSinceEpoch >
            ExperimentalWalletSelection.maximumTimeUs ||
        this.guards.length > ExperimentalWalletSelection.maximumGuards ||
        kind == ExperimentalWalletSelectionKind.create &&
            this.guards.isNotEmpty ||
        kind == ExperimentalWalletSelectionKind.migrate &&
            this.guards.isEmpty) {
      throw ArgumentError('Selection kind/time/guard bounds');
    }
    final locators = <String>{}, stores = <String>{};
    for (final guard in this.guards) {
      // One immutable enrollment/store binding per source; conflicting duplicate
      // review hashes must refuse, never overwrite or silently collapse a guard.
      if (!locators.add(guard._locator.join(',')) ||
          !stores.add(guard._store.join(',')) ||
          _selectionCompare(guard._locator, target._locator) == 0 ||
          _selectionCompare(guard._store, target._store) == 0) {
        throw ArgumentError('Duplicate/target selection guard');
      }
    }
  }
  final Uint8List _operation, _predecessor;
  final ExperimentalWalletSelectionTarget target;
  final ExperimentalWalletSelectionKind kind;
  final DateTime createdAtUtc;
  final List<ExperimentalWalletSelectionGuard> guards;
  Uint8List get operationId => Uint8List.fromList(_operation);
  Uint8List get predecessorSha256 => Uint8List.fromList(_predecessor);
  bool get isGenesis => _predecessor.every((b) => b == 0);
}

/// Key-free routing hint only. Even a structurally valid hint may be forged,
/// replayed or refer to missing data; it grants no selected/current-wallet state.
final class ExperimentalUntrustedWalletSelectionHint {
  ExperimentalUntrustedWalletSelectionHint._(this.target);
  final ExperimentalWalletSelectionTarget target;
}

/// MAC-verified data bound to an independently authenticated target enrollment.
/// It still proves neither current selection nor source guards/freshness/closure.
final class ExperimentalAuthenticatedWalletSelection {
  ExperimentalAuthenticatedWalletSelection._(this.record);
  final ExperimentalWalletSelectionRecord record;

  /// Optional explicit lineage check against independently trusted journal state.
  /// Matching replayed record+predecessor bytes is not anti-rollback protection.
  void requirePredecessor(Uint8List expectedSha256) {
    final expected = _selectionBytes(expectedSha256, 32, zero: true);
    if (_selectionCompare(expected, record._predecessor) != 0) {
      throw const FormatException('Selection predecessor differs');
    }
  }
}

final class ExperimentalUnsupportedWalletSelectionFormat
    extends FormatException {
  const ExperimentalUnsupportedWalletSelectionFormat()
    : super('Unsupported wallet selection record; preserve bytes');
}

/// Only a failed local MAC-key release is retained; never a borrowed root key.
/// No record/result is returned when cleanup fails. Caller must retry close().
final class ExperimentalWalletSelectionCleanupRequired implements Exception {
  ExperimentalWalletSelectionCleanupRequired._(
    this._key,
    this.cause,
    this.cleanupError,
  );
  SecureKey? _key;
  final Object? cause;
  final Object cleanupError;
  void close() {
    final key = _key;
    if (key != null) {
      key.dispose();
      _key = null;
    }
  }

  @override
  String toString() => 'Selection MAC key cleanup requires retry';
}

final class ExperimentalWalletSelection {
  ExperimentalWalletSelection._();
  static const kdfContext =
      'DSSELC01'; // Unique purpose, subkey0, 32-byte MAC key.
  static const maximumGuards = 16;
  static const maximumTimeUs = 9007199254740991; // Exact on VM and JavaScript.
  static const guardBytes = 96;
  static const bodyBytes = 148 + maximumGuards * guardBytes;
  static const encodedBytes = bodyBytes + 32;
  // DSWS, version1, crypto_auth(HMAC-SHA512/256) suite1, selection purpose1.
  static const _domain = [68, 83, 87, 83, 1, 1, 1, 0];

  /// Fixed canonical wire: header8, kind1, guard-count1, reserved2, UTC-us8BE,
  /// operation16, predecessorSHA25632, target(locator/vault/store16 each,
  /// enrollmentSHA25632),16 source-guard slots96, MAC32. Unused slots are zero.
  static Uint8List _body(ExperimentalWalletSelectionRecord record) {
    final bytes = Uint8List(bodyBytes)..setRange(0, 8, _domain);
    bytes[8] = record.kind.index + 1;
    bytes[9] = record.guards.length;
    var time = BigInt.from(record.createdAtUtc.microsecondsSinceEpoch);
    for (var i = 19; i >= 12; i--) {
      bytes[i] = (time & BigInt.from(255)).toInt();
      time >>= 8;
    }
    bytes.setRange(20, 36, record._operation);
    bytes.setRange(36, 68, record._predecessor);
    bytes.setRange(68, 84, record.target._locator);
    bytes.setRange(84, 100, record.target._vault);
    bytes.setRange(100, 116, record.target._store);
    bytes.setRange(116, 148, record.target._enrollment);
    for (var i = 0; i < record.guards.length; i++) {
      final at = 148 + i * guardBytes, guard = record.guards[i];
      bytes.setRange(at, at + 16, guard._locator);
      bytes.setRange(at + 16, at + 32, guard._store);
      bytes.setRange(at + 32, at + 64, guard._enrollment);
      bytes.setRange(at + 64, at + 96, guard._head);
    }
    return bytes;
  }

  static ExperimentalWalletSelectionRecord _decode(Uint8List bytes) {
    if (bytes.length != encodedBytes) {
      throw const FormatException('Selection record bounds/EOF');
    }
    if (_selectionCompare(
          Uint8List.sublistView(bytes, 0, 4),
          Uint8List.fromList(_domain.sublist(0, 4)),
        ) !=
        0) {
      throw const FormatException('Selection record domain');
    }
    if (bytes[4] > 1 || bytes[5] > 1 || bytes[6] > 1) {
      throw const ExperimentalUnsupportedWalletSelectionFormat();
    }
    for (var i = 0; i < 8; i++) {
      if (bytes[i] != _domain[i])
        throw const FormatException('Selection record header');
    }
    if (bytes[8] < 1 ||
        bytes[8] > 3 ||
        bytes[9] > maximumGuards ||
        bytes[10] != 0 ||
        bytes[11] != 0) {
      throw const FormatException('Selection kind/count/reserved');
    }
    var time = BigInt.zero;
    for (var i = 12; i < 20; i++) time = (time << 8) | BigInt.from(bytes[i]);
    if (time > BigInt.from(maximumTimeUs)) {
      throw const FormatException('Selection UTC precision bounds');
    }
    final count = bytes[9];
    final guards = <ExperimentalWalletSelectionGuard>[];
    Uint8List take(int start, int length) =>
        Uint8List.sublistView(bytes, start, start + length);
    try {
      for (var i = 0; i < count; i++) {
        final at = 148 + i * guardBytes;
        final guard = ExperimentalWalletSelectionGuard(
          locator: take(at, 16),
          storeId: take(at + 16, 16),
          enrollmentSha256: take(at + 32, 32),
          reviewedHeadSha256: take(at + 64, 32),
        );
        if (guards.isNotEmpty &&
            _selectionCompare(guards.last._locator, guard._locator) >= 0) {
          throw const FormatException('Noncanonical selection guard order');
        }
        guards.add(guard);
      }
      for (var at = 148 + count * guardBytes; at < bodyBytes; at++) {
        if (bytes[at] != 0)
          throw const FormatException('Nonzero unused selection guard slot');
      }
      return ExperimentalWalletSelectionRecord(
        operationId: take(20, 16),
        predecessorSha256: take(36, 32),
        target: ExperimentalWalletSelectionTarget(
          locator: take(68, 16),
          vaultId: take(84, 16),
          storeId: take(100, 16),
          enrollmentSha256: take(116, 32),
        ),
        kind: ExperimentalWalletSelectionKind.values[bytes[8] - 1],
        createdAtUtc: DateTime.fromMicrosecondsSinceEpoch(
          time.toInt(),
          isUtc: true,
        ),
        guards: guards,
      );
    } on ArgumentError {
      throw const FormatException('Selection identity/kind/guard bounds');
    }
  }

  /// Strict structural parsing only; does not derive a key, verify a MAC or
  /// choose a wallet. The returned type cannot be used as authenticated data.
  static ExperimentalUntrustedWalletSelectionHint inspect(Uint8List encoded) {
    final record = _decode(encoded);
    return ExperimentalUntrustedWalletSelectionHint._(record.target);
  }

  static void _withMacKey({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required void Function() checkActive,
    required void Function(SecureKey key) use,
  }) {
    if (rootKey.length != 32) throw ArgumentError('Selection root bounds');
    SecureKey? key;
    Object? failure;
    StackTrace? trace;
    try {
      checkActive();
      if (sodium.crypto.auth.bytes != 32 || sodium.crypto.auth.keyBytes != 32) {
        throw const FormatException('Selection MAC suite unavailable');
      }
      key = sodium.crypto.kdf.deriveFromKey(
        masterKey: rootKey,
        context: kdfContext,
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      checkActive();
      use(key);
      checkActive();
    } catch (error, stack) {
      failure = error;
      trace = stack;
    }
    if (key != null) {
      try {
        key.dispose();
      } catch (error) {
        throw ExperimentalWalletSelectionCleanupRequired._(key, failure, error);
      }
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
  }

  static Uint8List seal({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required ExperimentalWalletSelectionRecord record,
    required void Function() checkActive,
  }) {
    final body = _body(record);
    Uint8List? tag;
    try {
      _withMacKey(
        sodium: sodium,
        rootKey: rootKey,
        checkActive: checkActive,
        use: (key) {
          tag = sodium.crypto.auth(message: body, key: key);
        },
      );
      if (tag!.length != 32) throw const FormatException('Selection MAC size');
      checkActive();
      return Uint8List(encodedBytes)
        ..setRange(0, bodyBytes, body)
        ..setRange(bodyBytes, encodedBytes, tag!);
    } finally {
      body.fillRange(0, body.length, 0);
      tag?.fillRange(0, tag!.length, 0);
    }
  }

  /// Call only AFTER unwrapping the root and authenticating the selected target
  /// enrollment, including computing its exact SHA-256. Never pass inspect()'s
  /// values back as independent expected binding. No current/freshness or native
  /// publication authority is created; use requirePredecessor for a trusted CAS
  /// expectation and separately verify retained source guards/complete closure.
  static ExperimentalAuthenticatedWalletSelection open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List encoded,
    required ExperimentalWalletSelectionTarget expectedTarget,
    required void Function() checkActive,
  }) {
    if (encoded.length != encodedBytes)
      throw const FormatException('Selection record bounds/EOF');
    final snapshot = Uint8List.fromList(encoded);
    try {
      final record = _decode(snapshot);
      _withMacKey(
        sodium: sodium,
        rootKey: rootKey,
        checkActive: checkActive,
        use: (key) {
          if (!sodium.crypto.auth.verify(
            tag: Uint8List.sublistView(snapshot, bodyBytes),
            message: Uint8List.sublistView(snapshot, 0, bodyBytes),
            key: key,
          )) {
            throw const FormatException('Selection MAC authentication failed');
          }
        },
      );
      final actual = record.target;
      if (!sodium.memcmp(actual._locator, expectedTarget._locator) ||
          !sodium.memcmp(actual._vault, expectedTarget._vault) ||
          !sodium.memcmp(actual._store, expectedTarget._store) ||
          !sodium.memcmp(actual._enrollment, expectedTarget._enrollment)) {
        throw const FormatException('Selection authenticated target differs');
      }
      checkActive();
      return ExperimentalAuthenticatedWalletSelection._(record);
    } finally {
      snapshot.fillRange(0, snapshot.length, 0);
    }
  }
}
