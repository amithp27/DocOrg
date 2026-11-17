/// Synthetic document-catalog candidate. Not a frozen wallet/backup schema.
/// Represents documents/profile/trip and authenticated predecessor links.
/// Extracted fields and trusted rollback state remain out of scope. Real
/// document intake remains disabled pending admission.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_storage_compatibility.dart';

import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';

import 'experimental_backup_inventory.dart';
import 'experimental_recovery_registry.dart';
import 'experimental_context.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_pipeline.dart';
import 'experimental_stream_framing.dart';

String _hex(Uint8List value) =>
    value.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
bool _validText(String value, int maximum) {
  final bytes = utf8.encode(value);
  return value.trim().isNotEmpty &&
      bytes.length <= maximum &&
      utf8.decode(bytes, allowMalformed: false) == value;
}

Uint8List _copyCatalogId(Uint8List value) {
  if (value.length != 16 || value.every((x) => x == 0))
    throw ArgumentError('Invalid catalog identity');
  return Uint8List.fromList(value);
}

const _kinds = <ExperimentalDocumentKind>[
  ExperimentalDocumentKind.passport,
  ExperimentalDocumentKind.drivingLicence,
  ExperimentalDocumentKind.taxPan,
  ExperimentalDocumentKind.aadhaar,
  ExperimentalDocumentKind.voterId,
  ExperimentalDocumentKind.workOrEducationId,
  ExperimentalDocumentKind.insurance,
  ExperimentalDocumentKind.property,
  ExperimentalDocumentKind.vehicleRegistration,
  ExperimentalDocumentKind.visa,
  ExperimentalDocumentKind.travelDocument,
  ExperimentalDocumentKind.custom,
  ExperimentalDocumentKind.flights,
  ExperimentalDocumentKind.stays,
  ExperimentalDocumentKind.cabsRentals,
]; // Candidate explicit wire order, never enum.index.

final class ExperimentalCatalogAsset {
  ExperimentalCatalogAsset({
    required Uint8List payloadId,
    required this.ciphertextBytes,
    required Uint8List digest,
    required SecureKey contentKey,
    this.fileMetadata,
  }) : _id = _copyCatalogId(payloadId),
       _digest = Uint8List.fromList(digest),
       _key = contentKey {
    if (digest.length != 32 ||
        contentKey.length != 32 ||
        ciphertextBytes < 1 ||
        ciphertextBytes > ExperimentalBackupInventory.maxObjectBytes)
      throw ArgumentError('Invalid catalog asset');
  }
  final Uint8List _id, _digest;
  final SecureKey _key;
  final int ciphertextBytes;
  final ExperimentalDocumentFileMetadata? fileMetadata;
  Uint8List get payloadId => Uint8List.fromList(_id);
  Uint8List get digest => Uint8List.fromList(_digest);
}

final class ExperimentalCatalogDocument {
  ExperimentalCatalogDocument({
    required Uint8List documentId,
    required this.name,
    required this.kind,
    required this.createdAtUtc,
    this.updatedAtUtc,
    required Set<String> personIds,
    required List<ExperimentalCatalogAsset> assets,
    String? customTypeName,
  }) : _id = _copyCatalogId(documentId),
       personIds = Set.unmodifiable(personIds),
       customTypeName = customTypeName == null
           ? null
           : experimentalDocumentTypeName(customTypeName),
       assets = List.unmodifiable(assets) {
    if ((this.customTypeName != null &&
            kind != ExperimentalDocumentKind.custom) ||
        !_kinds.contains(kind) ||
        name.runes.length > 120 ||
        !_validText(name, 480) ||
        !createdAtUtc.isUtc ||
        createdAtUtc.millisecondsSinceEpoch < 0 ||
        createdAtUtc.millisecondsSinceEpoch > 253402300799999 ||
        (updatedAtUtc != null &&
            (!updatedAtUtc!.isUtc ||
                updatedAtUtc!.isBefore(createdAtUtc) ||
                updatedAtUtc!.millisecondsSinceEpoch > 253402300799999)) ||
        personIds.isEmpty ||
        personIds.length > 32 ||
        (kind.isPersonalIdentity && personIds.length != 1) ||
        personIds.any((id) => !_validText(id, 128)) ||
        assets.isEmpty ||
        assets.length > 8)
      throw ArgumentError('Invalid catalog document');
  }
  final Uint8List _id;
  final String name;
  final ExperimentalDocumentKind kind;
  final DateTime createdAtUtc;

  /// Null for records whose last edit time was never captured.
  final DateTime? updatedAtUtc;
  final String? customTypeName;
  final Set<String> personIds;
  final List<ExperimentalCatalogAsset> assets;
  Uint8List get documentId => Uint8List.fromList(_id);
}

final class ExperimentalCatalogHead {
  ExperimentalCatalogHead._(
    this._owner,
    this._snapshot,
    this._catalogId,
    this._length,
    this._digest,
  );
  final Object _owner;
  final Uint8List _snapshot, _catalogId, _digest;
  final int _length;
  Uint8List get catalogId => Uint8List.fromList(_catalogId);
  Uint8List get snapshotId => Uint8List.fromList(_snapshot);
}

final class ExperimentalOpenedCatalog {
  ExperimentalOpenedCatalog._(
    this._owner,
    this._head,
    List<ExperimentalCatalogDocument> documents,
    this._household,
    this._trips,
    this._historyTracked,
    this._parentHead,
    this._recovery,
  ) : _documents = List.unmodifiable(documents);
  final Object _owner;
  final ExperimentalCatalogHead _head;
  final List<ExperimentalCatalogDocument> _documents;
  final ExperimentalPrivateHousehold? _household;
  final ExperimentalPrivateTrips? _trips;
  final bool _historyTracked;
  final Uint8List? _parentHead;
  final ExperimentalRecoveryRegistry? _recovery;
}

/// Scoped to one authenticated catalog and live key session. A native adapter
/// must bind this verification to immutable installed bytes and a commit lease.
final class ExperimentalVerifiedCatalog {
  ExperimentalVerifiedCatalog._(this._owner, this._catalog);
  final Object _owner;
  final ExperimentalOpenedCatalog _catalog;
}

/// A single authenticated asset staged into one exact quarantine. Not a native
/// export grant or a verified full snapshot; the owning session must stay live.
final class ExperimentalVerifiedAsset {
  ExperimentalVerifiedAsset._(
    this._owner,
    this._catalog,
    this._document,
    this._payload,
    this._quarantine,
  );
  final Object _owner;
  final ExperimentalOpenedCatalog _catalog;
  final Uint8List _document, _payload;
  final ExperimentalPlaintextQuarantine _quarantine;
}

/// One-use prepared source, owned by this exact catalog/key session. This is
/// cryptographic source binding, NOT human consent or native export permission.
/// Close even after successful replay; failed close remains retryable here and
/// in the owning catalog session. No key/source/plaintext getter is exposed.
final class ExperimentalPreparedAssetReplay {
  ExperimentalPreparedAssetReplay._(
    this._owner,
    this._catalog,
    this._document,
    this._payload,
    this._replay,
    this._release,
  );
  final Object _owner;
  final ExperimentalOpenedCatalog _catalog;
  final Uint8List _document, _payload;
  final ExperimentalVerifiedStreamReplay _replay;
  final void Function() _release;
  bool _closed = false, _released = false, _used = false;
  int get plaintextBytes => _replay.plaintextBytes;
  void close() {
    _closed = true;
    if (_released) return;
    _release();
    _released = true;
  }
}

final class ExperimentalCatalogReplayCleanupRequired implements Exception {
  ExperimentalCatalogReplayCleanupRequired(this.cause, this.cleanupError);
  final Object cause, cleanupError;
  @override
  String toString() =>
      'Document preparation failed; retry owning catalog cleanup';
}

/// Authenticated ancestry only; no payload/content-key or complete health proof.
final class ExperimentalCatalogAncestry {
  ExperimentalCatalogAncestry._(this.tracksHistory, this._parent);
  final bool tracksHistory;
  final Uint8List? _parent;
  Uint8List? get parentHead =>
      _parent == null ? null : Uint8List.fromList(_parent);
}

/// Retained-read optimization ONLY. Own one verifier per immutable pinned source
/// cut, close on revocation, never persist/reuse across operations. It returns no
/// publication or plaintext-release proof. Normal verifyAll/verifyAsset are
/// unchanged and always read/decrypt their complete requested bytes.
final class ExperimentalRetainedPayloadVerifier {
  ExperimentalRetainedPayloadVerifier({
    required SodiumSumo sodium,
    required Uint8List vaultId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required void Function() checkActive,
  }) : _sodium = sodium,
       _vault = _copyCatalogId(vaultId),
       _read = readCiphertext,
       _checkScope = checkActive,
       _salt = Uint8List.fromList(sodium.randombytes.buf(32));

  /// Ephemeral proof-only purpose; no serialized format/version change.
  static const proofKdfContext = 'DSRPRF01';
  final SodiumSumo _sodium;
  final Uint8List _vault, _salt;
  final Stream<Uint8List> Function(Uint8List) _read;
  final void Function() _checkScope;
  final _verified = <String>{};
  SecureKey? _temporaryKey;
  bool _revoked = false, _busy = false;
  void _check() {
    if (_revoked) throw StateError('Retained payload verifier closed');
    _checkScope();
    if (_revoked) throw StateError('Retained payload verifier closed');
  }

  void _disposeTemporary() {
    final owned = _temporaryKey;
    owned?.dispose();
    if (identical(owned, _temporaryKey)) _temporaryKey = null;
  }

  String _tag(
    ExperimentalWalletCatalogSession keys,
    ExperimentalCatalogDocument doc,
    ExperimentalCatalogAsset asset,
  ) {
    _check();
    keys.checkActive();
    final context = ExperimentalStreamFraming.bindContext(
      ExperimentalPayloadContext(
        vaultId: _vault,
        documentId: doc._id,
        payloadId: asset._id,
      ).encode(),
    );
    final length = Uint8List(8);
    ByteData.sublistView(length)
      ..setUint32(0, asset.ciphertextBytes ~/ 4294967296, Endian.big)
      ..setUint32(4, asset.ciphertextBytes % 4294967296, Endian.big);
    final message = Uint8List.fromList([
      ...utf8.encode('DocSafe retained proof v1'),
      ..._salt,
      ...context,
      ...length,
      ...asset._digest,
    ]);
    try {
      // No raw content/root bytes enter managed memory. Purpose-separated
      // transient key closes synchronously before any payload IO can await.
      _temporaryKey = _sodium.crypto.kdf.deriveFromKey(
        masterKey: asset._key,
        context: proofKdfContext,
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      _check();
      keys.checkActive();
      final tag = Uint8List.fromList(
        _sodium.crypto.genericHash.call(
          message: message,
          key: _temporaryKey!,
          outLen: 32,
        ),
      );
      try {
        return _hex(tag);
      } finally {
        tag.fillRange(0, tag.length, 0);
      }
    } finally {
      message.fillRange(0, message.length, 0);
      _disposeTemporary();
    }
  }

  Future<void> verifyCatalog(
    ExperimentalWalletCatalogSession keys,
    ExperimentalOpenedCatalog catalog,
  ) async {
    _check();
    keys._own(catalog._owner);
    if (_busy || !_sodium.memcmp(_vault, keys._vault)) {
      throw StateError('Foreign or overlapping retained verification');
    }
    _busy = true;
    try {
      for (final doc in catalog._documents) {
        for (final asset in doc.assets) {
          _check();
          keys._own(catalog._owner);
          final tag = _tag(keys, doc, asset);
          _check();
          keys._own(catalog._owner);
          if (_verified.contains(tag)) continue;
          if (_verified.length >= ExperimentalBackupInventory.maxEntries - 2) {
            throw const FormatException('Retained verification proof limit');
          }
          await keys._verifyAssetBytes(
            doc,
            asset,
            _read,
            _VerificationSink(_RetainedDiscard()),
            keepOnSuccess: false,
            extraCheck: _check,
          );
          _check();
          keys._own(catalog._owner);
          _verified.add(
            tag,
          ); // Only after full stream/final/digest/sink cleanup.
        }
      }
      _check();
      keys._own(catalog._owner);
    } catch (_) {
      // A failed source/proof cannot reuse earlier successes or overwrite a
      // retained transient key whose disposal still needs reconciliation.
      _revoked = true;
      _verified.clear();
      _salt.fillRange(0, _salt.length, 0);
      rethrow;
    } finally {
      _busy = false;
    }
  }

  /// Keep this exact owner/revoker if transient key disposal throws. Access is
  /// already revoked; successful retry only joins cleanup, never re-verifies.
  void close() {
    _revoked = true;
    _verified.clear();
    _salt.fillRange(0, _salt.length, 0);
    _disposeTemporary();
  }
}

final class _RetainedDiscard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List bytes) async {}
  @override
  Future<void> discard() async {}
}

final class ExperimentalWalletCatalogSession {
  ExperimentalWalletCatalogSession._(
    this._sodium,
    this._vault,
    this._catalogKey,
    this._headKey,
  );
  static const maxPlaintextBytes = 65536, maxDocuments = 128, maxAssets = 512;
  static const headBytes = 129;
  static const maximumCatalogVersion = 10;
  final SodiumSumo _sodium;
  final Uint8List _vault;
  final SecureKey _catalogKey, _headKey;
  final Object _owner = Object();
  final List<SecureKey> _openedKeys = [];
  final _replayReleases = <void Function()>{};
  bool _preparingReplay = false;
  bool _closed = false;
  bool _catalogDisposed = false, _headDisposed = false;

  /// Borrows root only during derivation. Hardware custody/unlock is external.
  static ExperimentalWalletCatalogSession open({
    required SodiumSumo sodium,
    required SecureKey rootKey,
    required Uint8List vaultId,
  }) {
    final vault = _copyCatalogId(vaultId);
    if (rootKey.length != 32) throw ArgumentError('Invalid root key');
    final catalog = sodium.crypto.kdf.deriveFromKey(
      masterKey: rootKey,
      context: 'DSCATA01',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    try {
      final head = sodium.crypto.kdf.deriveFromKey(
        masterKey: rootKey,
        context: 'DSHEAD01',
        subkeyId: BigInt.zero,
        subkeyLen: 32,
      );
      return ExperimentalWalletCatalogSession._(sodium, vault, catalog, head);
    } catch (_) {
      catalog.dispose();
      rethrow;
    }
  }

  void checkActive() {
    if (_closed) throw StateError('Catalog key session closed');
  }

  void close() {
    _closed = true;
    Object? failure;
    StackTrace? trace;
    void record(Object error, StackTrace stack) {
      failure ??= error;
      trace ??= stack;
    }

    for (final release in _replayReleases.toList()) {
      try {
        release();
        _replayReleases.remove(release);
      } catch (error, stack) {
        record(error, stack);
      }
    }

    final retained = <SecureKey>[];
    for (final key in _openedKeys) {
      try {
        key.dispose();
      } catch (error, stack) {
        retained.add(key);
        record(error, stack);
      }
    }
    _openedKeys
      ..clear()
      ..addAll(retained);
    if (!_catalogDisposed) {
      try {
        _catalogKey.dispose();
        _catalogDisposed = true;
      } catch (error, stack) {
        record(error, stack);
      }
    }
    if (!_headDisposed) {
      try {
        _headKey.dispose();
        _headDisposed = true;
      } catch (error, stack) {
        record(error, stack);
      }
    }
    // Repeated close retries only failed handles. Access stays revoked even if
    // every opaque disposal failed; a successful retry never revives the session.
    if (failure != null) Error.throwWithStackTrace(failure!, trace!);
  }

  void _own(Object owner) {
    checkActive();
    if (!identical(owner, _owner)) throw StateError('Foreign catalog proof');
  }

  static void _unique(
    List<ExperimentalCatalogDocument> documents,
    Uint8List catalogId,
  ) {
    if (documents.length > maxDocuments)
      throw const FormatException('Catalog document limit');
    final docIds = <String>{}, assetIds = <String>{};
    for (final doc in documents) {
      if (!docIds.add(_hex(doc._id)))
        throw const FormatException('Duplicate document');
      for (final asset in doc.assets) {
        if (_hex(asset._id) == _hex(catalogId) ||
            !assetIds.add(_hex(asset._id)) ||
            assetIds.length > maxAssets) {
          throw const FormatException('Duplicate or excessive asset');
        }
      }
    }
  }

  static void _recoveryIdentities(
    ExperimentalRecoveryRegistry? registry,
    List<ExperimentalCatalogDocument> documents,
    Uint8List catalogId,
  ) {
    if (registry == null) return;
    final occupied = <String>{
      _hex(catalogId),
      for (final doc in documents)
        for (final asset in doc.assets) _hex(asset._id),
    };
    if (registry.entries.any(
      (entry) => occupied.contains(_hex(entry.envelopeId)),
    )) {
      throw const FormatException('Recovery/object identity collision');
    }
  }

  /// Inputs contain borrowed content keys; caller retains ownership of those.
  ({Uint8List catalog, Uint8List head}) seal({
    required Uint8List snapshotId,
    required Uint8List catalogId,
    required List<ExperimentalCatalogDocument> documents,
    ExperimentalPrivateHousehold? household,
    ExperimentalPrivateTrips? trips,
    ExperimentalRecoveryRegistry? recovery,
    Uint8List? previousHead,
    bool historyGenesis = false,
  }) {
    checkActive();
    final snapshot = _copyCatalogId(snapshotId),
        objectId = _copyCatalogId(catalogId);
    if (historyGenesis &&
        (previousHead != null ||
            documents.isNotEmpty ||
            household != null ||
            (trips?.trips.isNotEmpty ?? false) ||
            (recovery?.entries.isNotEmpty ?? false))) {
      throw ArgumentError('History genesis must be a new empty wallet');
    }
    final tracked = historyGenesis || previousHead != null;
    if (recovery != null &&
        (!tracked || !_sodium.memcmp(recovery.vaultId, _vault))) {
      throw ArgumentError('Recovery registry requires tracked wallet context');
    }
    final parent = previousHead == null
        ? null
        : Uint8List.fromList(previousHead);
    if (parent != null) {
      final opened = openHead(parent);
      if (_sodium.memcmp(opened.catalogId, objectId) ||
          _sodium.memcmp(opened.snapshotId, snapshot))
        throw ArgumentError('History parent must be a different revision');
    }
    final tripMetadata =
        trips ??
        (tracked ||
                documents.any(
                  (doc) =>
                      doc.kind == ExperimentalDocumentKind.flights ||
                      doc.kind == ExperimentalDocumentKind.stays ||
                      doc.kind == ExperimentalDocumentKind.cabsRentals,
                )
            ? ExperimentalPrivateTrips([])
            : null);
    _unique(documents, objectId);
    _recoveryIdentities(recovery, documents, objectId);
    household?.requireReferences(documents.map((doc) => doc.personIds));
    household?.profile.preferences?.requireDocuments({
      for (final doc in documents) _hex(doc._id): doc.kind,
    });
    tripMetadata?.requireReferences(
      people: household?.people.keys.toSet() ?? {'self'},
      documents: {for (final doc in documents) _hex(doc._id)},
    );
    final baseVersion = recovery != null
        ? 5
        : tracked
        ? 4
        : tripMetadata != null
        ? 3
        : household == null
        ? 1
        : 2;
    final updatedDates = documents.any((doc) => doc.updatedAtUtc != null);
    final passwordBackups = recovery?.hasPasswordBackups ?? false;
    final privatePreferences = household?.profile.preferences != null;
    final contextualReminders =
        household?.profile.preferences?.expiryReminders.any(
          (reminder) => documents.any(
            (doc) =>
                _hex(doc._id) == reminder.documentId &&
                const {
                  ExperimentalDocumentKind.flights,
                  ExperimentalDocumentKind.stays,
                  ExperimentalDocumentKind.cabsRentals,
                  ExperimentalDocumentKind.travelDocument,
                  ExperimentalDocumentKind.property,
                  ExperimentalDocumentKind.custom,
                }.contains(doc.kind),
          ),
        ) ??
        false;
    final planning =
        (tripMetadata?.trips.any((trip) => trip.hasPlanning) ?? false) ||
        contextualReminders;
    final datedLayout =
        updatedDates || privatePreferences || planning || passwordBackups;
    final extended =
        passwordBackups ||
        planning ||
        privatePreferences ||
        updatedDates ||
        documents.any(
          (doc) =>
              doc.customTypeName != null ||
              doc.assets.any((asset) => asset.fileMetadata != null),
        );
    final output = _Writer();
    try {
      if (extended) output.u8(baseVersion);
      if (household != null || tripMetadata != null) {
        final metadata = household?.encode() ?? Uint8List(0);
        try {
          output.u32(metadata.length);
          output.bytes(metadata);
        } finally {
          metadata.fillRange(0, metadata.length, 0);
        }
      }
      if (tripMetadata != null) {
        final metadata = tripMetadata.encode();
        try {
          output.u32(metadata.length);
          output.bytes(metadata);
        } finally {
          metadata.fillRange(0, metadata.length, 0);
        }
      }
      if (recovery != null) {
        final metadata = recovery.encode();
        output.u32(metadata.length);
        output.bytes(metadata);
      }
      if (tracked) {
        output.u8(parent == null ? 0 : 1);
        if (parent != null) output.bytes(parent);
      }
      output.u16(documents.length);
      for (final doc in documents) {
        output.bytes(doc._id);
        output.u64(doc.createdAtUtc.millisecondsSinceEpoch);
        if (datedLayout) {
          output.u8(doc.updatedAtUtc == null ? 0 : 1);
          if (doc.updatedAtUtc != null) {
            output.u64(doc.updatedAtUtc!.millisecondsSinceEpoch);
          }
        }
        output.u8(_kinds.indexOf(doc.kind) + 1);
        output.text(doc.name);
        if (extended) output.text(doc.customTypeName ?? '');
        final people = doc.personIds.toList()..sort();
        output.u8(people.length);
        for (final person in people) {
          output.text(person);
        }
        output.u8(doc.assets.length);
        for (final asset in doc.assets) {
          output.bytes(asset._id);
          output.u32(asset.ciphertextBytes);
          output.bytes(asset._digest);
          asset._key.runUnlockedSync(output.bytes);
          if (extended) {
            final metadata = asset.fileMetadata?.encode() ?? Uint8List(0);
            try {
              output.u32(metadata.length);
              output.bytes(metadata);
            } finally {
              metadata.fillRange(0, metadata.length, 0);
            }
          }
        }
      }
      final plain = output.take();
      try {
        final nonce = _sodium.randombytes.buf(24);
        final header = Uint8List.fromList([
          0x44,
          0x53,
          0x57,
          0x43,
          passwordBackups
              ? 10
              : planning
              ? 9
              : privatePreferences
              ? 8
              : updatedDates
              ? 7
              : extended
              ? 6
              : baseVersion,
          ..._vault,
          ...snapshot,
          ...objectId,
          ...nonce,
        ]);
        final cipher = _sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: plain,
          nonce: nonce,
          key: _catalogKey,
          additionalData: header,
        );
        final catalog = Uint8List.fromList([...header, ...cipher]);
        final digest = _sodium.crypto.genericHash.call(
          message: catalog,
          outLen: 32,
        );
        final headPlain = Uint8List(68)
          ..setRange(0, 16, snapshot)
          ..setRange(16, 32, objectId)
          ..setRange(36, 68, digest);
        ByteData.sublistView(headPlain)
            .setUint32(32, catalog.length, Endian.big);
        try {
          final headNonce = _sodium.randombytes.buf(24);
          final headHeader = Uint8List.fromList([
            0x44,
            0x53,
            0x57,
            0x48,
            1,
            ..._vault,
            ...headNonce,
          ]);
          final head = _sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
            message: headPlain,
            nonce: headNonce,
            key: _headKey,
            additionalData: headHeader,
          );
          return (
            catalog: catalog,
            head: Uint8List.fromList([...headHeader, ...head]),
          );
        } finally {
          headPlain.fillRange(0, headPlain.length, 0);
        }
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    } finally {
      output.clear();
    }
  }

  ExperimentalCatalogHead openHead(Uint8List encoded) {
    checkActive();
    rejectExperimentalFutureStorageHeader(
      bytes: encoded,
      magic: const [0x44, 0x53, 0x57, 0x48],
      maximumVersion: 1,
      component: ExperimentalStorageComponent.head,
    );
    if (encoded.length != headBytes) throw const FormatException('Head bounds');
    final expected = [0x44, 0x53, 0x57, 0x48, 1, ..._vault];
    for (var i = 0; i < expected.length; i++) {
      if (encoded[i] != expected[i])
        throw const FormatException('Head context');
    }
    final header = Uint8List.sublistView(encoded, 0, 45);
    final plain = _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, 45),
      nonce: Uint8List.sublistView(header, 21),
      key: _headKey,
      additionalData: header,
    );
    try {
      if (plain.length != 68) throw const FormatException('Head body');
      final size = ByteData.sublistView(plain).getUint32(32, Endian.big);
      if (size < 95 || size > maxPlaintextBytes + 93)
        throw const FormatException('Catalog bounds');
      return ExperimentalCatalogHead._(
        _owner,
        _copyCatalogId(Uint8List.sublistView(plain, 0, 16)),
        _copyCatalogId(Uint8List.sublistView(plain, 16, 32)),
        size,
        Uint8List.fromList(plain.sublist(36)),
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  (int, Uint8List) _openCatalogPlain(
    ExperimentalCatalogHead head,
    Uint8List encoded,
  ) {
    _own(head._owner);
    if (encoded.length != head._length ||
        !_sodium.memcmp(
          _sodium.crypto.genericHash.call(message: encoded, outLen: 32),
          head._digest,
        )) {
      throw const FormatException('Catalog differs from head');
    }
    final version = encoded[4];
    rejectExperimentalFutureStorageHeader(
      bytes: encoded,
      magic: const [0x44, 0x53, 0x57, 0x43],
      maximumVersion: maximumCatalogVersion,
      component: ExperimentalStorageComponent.catalog,
    );
    if (version < 1 || version > maximumCatalogVersion)
      throw const FormatException(
        'Unsupported catalog version; preserve wallet',
      );
    final expected = [
      0x44,
      0x53,
      0x57,
      0x43,
      version,
      ..._vault,
      ...head._snapshot,
      ...head._catalogId,
    ];
    for (var i = 0; i < expected.length; i++) {
      if (encoded[i] != expected[i])
        throw const FormatException('Catalog context');
    }
    final header = Uint8List.sublistView(encoded, 0, 77);
    final plain = _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, 77),
      nonce: Uint8List.sublistView(header, 53),
      key: _catalogKey,
      additionalData: header,
    );
    return (version, plain);
  }

  /// Authenticate the exact head/digest/context/AEAD, then inspect bounded
  /// ancestry without unwrapping document content keys. This is not full body
  /// or payload verification. Legacy/genesis semantics still use the full
  /// parser; no format version/primitive/commit proof is added or weakened.
  ExperimentalCatalogAncestry inspectAuthenticatedAncestry(
    ExperimentalCatalogHead head,
    Uint8List encoded,
  ) {
    final (version, plain) = _openCatalogPlain(head, encoded);
    try {
      final reader = _Reader(plain);
      final baseVersion = version >= 6 ? reader.u8() : version;
      if (baseVersion < 1 || baseVersion > 5)
        throw const FormatException('Catalog base version');
      if (baseVersion < 4) {
        final opened = openCatalog(head, encoded);
        return ExperimentalCatalogAncestry._(
          tracksHistory(opened),
          parentHead(opened),
        );
      }
      final household = reader.u32();
      if (household > ExperimentalPrivateHousehold.maxEncodedBytes)
        throw const FormatException('Private household bounds');
      reader.skip(household);
      final trips = reader.u32();
      if (trips < 1 || trips > ExperimentalPrivateTrips.maxEncodedBytes)
        throw const FormatException('Private trip bounds');
      reader.skip(trips);
      if (baseVersion >= 5) {
        final recovery = reader.u32();
        if (recovery < 22 ||
            recovery > ExperimentalRecoveryRegistry.maxEncodedBytes)
          throw const FormatException('Recovery registry bounds');
        reader.skip(recovery);
      }
      final marker = reader.u8();
      if (marker != 0 && marker != 1)
        throw const FormatException('History marker');
      final parent = marker == 1 ? reader.bytes(headBytes) : null;
      if (parent != null) {
        final previous = openHead(parent);
        if (_sodium.memcmp(previous.catalogId, head.catalogId) ||
            _sodium.memcmp(previous.snapshotId, head.snapshotId))
          throw const FormatException('Self-referencing history');
      }
      if (reader.u16() > maxDocuments)
        throw const FormatException('Catalog document limit');
      if (parent == null) {
        // Full genesis validation is cheap: a valid genesis has no documents.
        final opened = openCatalog(head, encoded);
        return ExperimentalCatalogAncestry._(
          tracksHistory(opened),
          parentHead(opened),
        );
      }
      checkActive();
      return ExperimentalCatalogAncestry._(true, parent);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  ExperimentalOpenedCatalog openCatalog(
    ExperimentalCatalogHead head,
    Uint8List encoded,
  ) {
    final (version, plain) = _openCatalogPlain(head, encoded);
    final keys = <SecureKey>[];
    try {
      final reader = _Reader(plain);
      final baseVersion = version >= 6 ? reader.u8() : version;
      if (baseVersion < 1 || baseVersion > 5)
        throw const FormatException('Catalog base version');
      ExperimentalPrivateHousehold? household;
      ExperimentalPrivateTrips? trips;
      ExperimentalRecoveryRegistry? recovery;
      if (baseVersion >= 2) {
        final length = reader.u32();
        if (length > ExperimentalPrivateHousehold.maxEncodedBytes ||
            (baseVersion == 2 && length < 1))
          throw const FormatException('Private household bounds');
        if (length > 0) {
          final metadata = reader.bytes(length);
          try {
            household = ExperimentalPrivateHousehold.decode(metadata);
          } finally {
            metadata.fillRange(0, metadata.length, 0);
          }
        }
      }
      if (baseVersion >= 3) {
        final length = reader.u32();
        if (length < 1 || length > ExperimentalPrivateTrips.maxEncodedBytes)
          throw const FormatException('Private trip bounds');
        final metadata = reader.bytes(length);
        try {
          trips = ExperimentalPrivateTrips.decode(metadata);
        } finally {
          metadata.fillRange(0, metadata.length, 0);
        }
      }
      if (baseVersion >= 5) {
        final length = reader.u32();
        if (length < 22 ||
            length > ExperimentalRecoveryRegistry.maxEncodedBytes) {
          throw const FormatException('Recovery registry bounds');
        }
        recovery = ExperimentalRecoveryRegistry.decode(
          sodium: _sodium,
          encoded: reader.bytes(length),
          expectedVaultId: _vault,
        );
      }
      Uint8List? parent;
      if (baseVersion >= 4) {
        final marker = reader.u8();
        if (marker != 0 && marker != 1)
          throw const FormatException('History marker');
        if (marker == 1) {
          parent = reader.bytes(headBytes);
          final previous = openHead(parent);
          if (_sodium.memcmp(previous.catalogId, head.catalogId) ||
              _sodium.memcmp(previous.snapshotId, head.snapshotId))
            throw const FormatException('Self-referencing history');
        }
      }
      final count = reader.u16();
      if (count > maxDocuments)
        throw const FormatException('Catalog document limit');
      final documents = <ExperimentalCatalogDocument>[];
      for (var i = 0; i < count; i++) {
        final docId = reader.bytes(16), time = reader.u64();
        DateTime? updated;
        if (version >= 7) {
          final marker = reader.u8();
          if (marker != 0 && marker != 1) {
            throw const FormatException('Document update marker');
          }
          if (marker == 1) {
            final value = reader.u64();
            if (value < time || value > 253402300799999) {
              throw const FormatException('Document update bounds');
            }
            updated = DateTime.fromMillisecondsSinceEpoch(value, isUtc: true);
          }
        }
        final kind = reader.u8();
        if (kind < 1 || kind > _kinds.length)
          throw const FormatException('Unknown document kind');
        if (baseVersion < 3 && kind > 12)
          throw const FormatException('Travel type requires new schema');
        final name = reader.text(480);
        final customTypeName = version >= 6 ? reader.optionalText(320) : '';
        if (customTypeName.isNotEmpty &&
            customTypeName != experimentalDocumentTypeName(customTypeName))
          throw const FormatException('Noncanonical custom type');
        final peopleCount = reader.u8();
        if (peopleCount < 1 || peopleCount > 32)
          throw const FormatException('Person limit');
        final people = <String>{};
        for (var p = 0; p < peopleCount; p++) {
          if (!people.add(reader.text(128)))
            throw const FormatException('Duplicate person');
        }
        final assetCount = reader.u8();
        if (assetCount < 1 || assetCount > 8)
          throw const FormatException('Asset limit');
        final assets = <ExperimentalCatalogAsset>[];
        for (var a = 0; a < assetCount; a++) {
          if (keys.length >= maxAssets ||
              _openedKeys.length + keys.length >= maxAssets * 2) {
            throw const FormatException('Catalog key-handle limit');
          }
          final id = reader.bytes(16),
              size = reader.u32(),
              digest = reader.bytes(32),
              secret = reader.bytes(32);
          late SecureKey key;
          try {
            key = _sodium.secureCopy(secret);
            keys.add(key);
          } finally {
            secret.fillRange(0, secret.length, 0);
          }
          ExperimentalDocumentFileMetadata? fileMetadata;
          if (version >= 6) {
            final length = reader.u32();
            if (length > ExperimentalDocumentFileMetadata.maxEncodedBytes)
              throw const FormatException('File metadata bounds');
            if (length > 0) {
              final bytes = reader.bytes(length);
              try {
                fileMetadata = ExperimentalDocumentFileMetadata.decode(bytes);
              } finally {
                bytes.fillRange(0, bytes.length, 0);
              }
            }
          }
          assets.add(
            ExperimentalCatalogAsset(
              payloadId: id,
              ciphertextBytes: size,
              digest: digest,
              contentKey: key,
              fileMetadata: fileMetadata,
            ),
          );
        }
        documents.add(
          ExperimentalCatalogDocument(
            documentId: docId,
            name: name,
            customTypeName: customTypeName.isEmpty ? null : customTypeName,
            kind: _kinds[kind - 1],
            createdAtUtc: DateTime.fromMillisecondsSinceEpoch(
              time,
              isUtc: true,
            ),
            updatedAtUtc: updated,
            personIds: people,
            assets: assets,
          ),
        );
      }
      if (!reader.done) throw const FormatException('Trailing catalog fields');
      if ((recovery?.hasPasswordBackups ?? false) != (version == 10)) {
        throw const FormatException(
          'Password recovery catalog version mismatch',
        );
      }
      if (baseVersion >= 4 &&
          parent == null &&
          (documents.isNotEmpty ||
              household != null ||
              trips!.trips.isNotEmpty ||
              (recovery?.entries.isNotEmpty ?? false)))
        throw const FormatException('History genesis is not empty');
      _unique(documents, head._catalogId);
      _recoveryIdentities(recovery, documents, head._catalogId);
      try {
        household?.requireReferences(documents.map((doc) => doc.personIds));
        household?.profile.preferences?.requireDocuments({
          for (final doc in documents) _hex(doc._id): doc.kind,
        });
        trips?.requireReferences(
          people: household?.people.keys.toSet() ?? {'self'},
          documents: {for (final doc in documents) _hex(doc._id)},
        );
      } on StateError {
        throw const FormatException('Dangling family reference');
      }
      checkActive();
      _openedKeys.addAll(keys);
      keys.clear();
      return ExperimentalOpenedCatalog._(
        _owner,
        head,
        documents,
        household,
        trips,
        baseVersion >= 4,
        parent,
        recovery,
      );
    } on ArgumentError {
      throw const FormatException('Invalid catalog fields');
    } finally {
      Object? failure;
      StackTrace? trace;
      try {
        for (final key in keys) {
          try {
            key.dispose();
          } catch (error, stack) {
            _openedKeys.add(key); // Retain only failed temporary handles.
            failure ??= error;
            trace ??= stack;
          }
        }
        if (failure != null) {
          try {
            close();
          } catch (error, stack) {
            failure = error;
            trace = stack;
          }
          Error.throwWithStackTrace(failure, trace!);
        }
      } finally {
        // Even an opaque disposal error cannot bypass plaintext clearing.
        plain.fillRange(0, plain.length, 0);
      }
    }
  }

  List<ExperimentalCatalogDocument> documents(
    ExperimentalOpenedCatalog catalog,
  ) {
    _own(catalog._owner);
    return catalog._documents;
  }

  ExperimentalPrivateHousehold? household(ExperimentalOpenedCatalog catalog) {
    _own(catalog._owner);
    return catalog._household;
  }

  ExperimentalRecoveryRegistry? recovery(ExperimentalOpenedCatalog catalog) {
    _own(catalog._owner);
    return catalog._recovery;
  }

  ExperimentalPrivateTrips? trips(ExperimentalOpenedCatalog catalog) {
    _own(catalog._owner);
    return catalog._trips;
  }

  bool tracksHistory(ExperimentalOpenedCatalog catalog) {
    _own(catalog._owner);
    return catalog._historyTracked;
  }

  Uint8List? parentHead(ExperimentalOpenedCatalog catalog) {
    _own(catalog._owner);
    final parent = catalog._parentHead;
    return parent == null ? null : Uint8List.fromList(parent);
  }

  Future<ExperimentalVerifiedStreamReplay?> _verifyAssetBytes(
    ExperimentalCatalogDocument doc,
    ExperimentalCatalogAsset asset,
    Stream<Uint8List> Function(Uint8List) readCiphertext,
    _VerificationSink quarantine, {
    required bool keepOnSuccess,
    void Function()? extraCheck,
    void Function(void Function()? revoke)? registerReplay,
  }) async {
    final hasher = _sodium.crypto.genericHash.createConsumer(outLen: 32);
    var size = 0, closed = false, verified = false;
    void check() {
      checkActive();
      extraCheck?.call();
      checkActive();
    }

    Stream<Uint8List> checked() async* {
      await for (final chunk in readCiphertext(asset.payloadId)) {
        check();
        if (chunk.isEmpty ||
            chunk.length > ExperimentalBackupInventory.maxChunkBytes)
          throw const FormatException('Payload chunk bounds');
        size += chunk.length;
        if (size > asset.ciphertextBytes)
          throw const FormatException('Payload too long');
        final copy = Uint8List.fromList(chunk);
        hasher.add(copy);
        yield copy;
      }
      check();
    }

    try {
      ExperimentalVerifiedStreamReplay? replay;
      final context = ExperimentalPayloadContext(
        vaultId: _vault,
        documentId: doc._id,
        payloadId: asset._id,
      );
      if (registerReplay != null) {
        replay = await ExperimentalStreamPipeline.prepareReplay(
          sodium: _sodium,
          key: asset._key,
          context: context,
          ciphertext: checked(),
          checkActive: check,
          registerKeyRevocation: registerReplay,
        );
      } else {
        await ExperimentalStreamPipeline.decryptToQuarantine(
          sodium: _sodium,
          key: asset._key,
          context: context,
          ciphertext: checked(),
          quarantine: quarantine,
          checkActive: check,
        );
      }
      final digest = await hasher.close();
      closed = true;
      check();
      if (size != asset.ciphertextBytes ||
          !_sodium.memcmp(digest, asset._digest))
        throw const FormatException('Payload differs from catalog');
      verified = true;
      return replay;
    } finally {
      try {
        if (!closed) await hasher.close();
      } finally {
        if (!verified || !keepOnSuccess) await quarantine.discard();
      }
    }
  }

  /// Complete crypto AND exact catalog length/digest before returning a source.
  /// Requires exclusive caller lifecycle/source scope; one retained preparation
  /// per catalog session. Fresh OS presence/destination approval are external.
  Future<ExperimentalPreparedAssetReplay> prepareAssetReplay(
    ExperimentalOpenedCatalog catalog, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required void Function() checkCurrent,
  }) async {
    _own(catalog._owner);
    if (_preparingReplay || _replayReleases.isNotEmpty)
      throw StateError('Close the previous document preparation');
    final document = _copyCatalogId(documentId),
        payload = _copyCatalogId(payloadId);
    final docs = catalog._documents.where(
      (doc) => _sodium.memcmp(doc._id, document),
    );
    if (docs.length != 1)
      throw const FormatException('Unknown document source');
    final assets = docs.single.assets.where(
      (asset) => _sodium.memcmp(asset._id, payload),
    );
    if (assets.length != 1)
      throw const FormatException('Unknown document asset');
    _preparingReplay = true;
    void Function()? release;
    void check() {
      _own(catalog._owner);
      checkCurrent();
      _own(catalog._owner);
    }

    void closeOwned() {
      final owned = release;
      if (owned == null) return;
      owned();
      _replayReleases.remove(owned);
    }

    try {
      check();
      final replay = await _verifyAssetBytes(
        docs.single,
        assets.single,
        readCiphertext,
        _VerificationSink(_ReplayDiscard()),
        keepOnSuccess: false,
        extraCheck: check,
        registerReplay: (callback) {
          if (callback == null || release != null)
            throw StateError('Invalid replay ownership registration');
          release = callback;
          _replayReleases.add(
            callback,
          ); // Before any await/reentrant revocation.
          if (_closed) callback();
        },
      );
      check();
      if (replay == null || release == null)
        throw StateError('Replay preparation missing');
      return ExperimentalPreparedAssetReplay._(
        _owner,
        catalog,
        document,
        payload,
        replay,
        closeOwned,
      );
    } catch (error, stack) {
      try {
        closeOwned();
      } catch (cleanup) {
        throw ExperimentalCatalogReplayCleanupRequired(error, cleanup);
      }
      Error.throwWithStackTrace(error, stack);
    } finally {
      _preparingReplay = false;
    }
  }

  /// Non-consuming ownership/selection check before acquiring a destination.
  /// This is not a current-head check, user consent or native export authority.
  void checkPreparedAssetReplay(
    ExperimentalPreparedAssetReplay prepared,
    ExperimentalOpenedCatalog catalog, {
    required Uint8List documentId,
    required Uint8List payloadId,
  }) {
    _own(prepared._owner);
    _own(catalog._owner);
    if (prepared._closed ||
        prepared._used ||
        !identical(prepared._catalog, catalog) ||
        documentId.length != 16 ||
        payloadId.length != 16 ||
        !_sodium.memcmp(prepared._document, documentId) ||
        !_sodium.memcmp(prepared._payload, payloadId)) {
      throw StateError('Foreign, stale or consumed document preparation');
    }
  }

  /// Only matching authenticated frames reach append. Caller owns current-head
  /// checks, consent/fresh presence, native target/readback and joined cleanup.
  /// No source/destination deletion or wallet publication. Close preparation.
  Future<void> replayAsset(
    ExperimentalPreparedAssetReplay prepared,
    ExperimentalOpenedCatalog catalog, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List) readCiphertext,
    required Future<void> Function(Uint8List) append,
    required void Function() checkCurrent,
  }) {
    checkPreparedAssetReplay(
      prepared,
      catalog,
      documentId: documentId,
      payloadId: payloadId,
    );
    prepared._used =
        true; // Before a potentially reentrant current-scope check.
    void check() {
      _own(catalog._owner);
      if (prepared._closed) throw StateError('Document preparation closed');
      checkCurrent();
      _own(catalog._owner);
      if (prepared._closed) throw StateError('Document preparation closed');
    }

    check();
    return ExperimentalStreamPipeline.replayTo(
      prepared: prepared._replay,
      ciphertext: readCiphertext(Uint8List.fromList(prepared._payload)),
      append: append,
      checkActive: check,
    );
  }

  /// Verification owns/discards each sink even on success. Native immutable
  /// bytes/pins must remain stable until publication; this API cannot enforce it.
  Future<ExperimentalVerifiedCatalog> verifyAll(
    ExperimentalOpenedCatalog catalog, {
    required Stream<Uint8List> Function(Uint8List id) readCiphertext,
    required ExperimentalPlaintextQuarantine Function() createQuarantine,
  }) async {
    _own(catalog._owner);
    for (final doc in catalog._documents) {
      for (final asset in doc.assets) {
        _own(catalog._owner);
        await _verifyAssetBytes(
          doc,
          asset,
          readCiphertext,
          _VerificationSink(createQuarantine()),
          keepOnSuccess: false,
        );
      }
    }
    checkActive();
    return ExperimentalVerifiedCatalog._(_owner, catalog);
  }

  /// Stages only the exact selected source. Success retains that private sink;
  /// caller owns lifecycle-safe sealing/revocation/discard. It is never a grant
  /// to expose plaintext without checking the proof and current UI/session.
  Future<ExperimentalVerifiedAsset> verifyAsset(
    ExperimentalOpenedCatalog catalog, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required Stream<Uint8List> Function(Uint8List id) readCiphertext,
    required ExperimentalPlaintextQuarantine Function() createQuarantine,
  }) async {
    _own(catalog._owner);
    final document = _copyCatalogId(documentId),
        payload = _copyCatalogId(payloadId);
    final selected = catalog._documents.where(
      (doc) => _sodium.memcmp(doc._id, document),
    );
    if (selected.isEmpty)
      throw const FormatException('Unknown document source');
    final doc = selected.single,
        assets = selected.single.assets.where(
          (asset) => _sodium.memcmp(asset._id, payload),
        );
    if (assets.isEmpty) throw const FormatException('Unknown document asset');
    final quarantine = _VerificationSink(createQuarantine());
    try {
      await _verifyAssetBytes(
        doc,
        assets.single,
        readCiphertext,
        quarantine,
        keepOnSuccess: true,
      );
      _own(catalog._owner);
      return ExperimentalVerifiedAsset._(
        _owner,
        catalog,
        document,
        payload,
        quarantine.inner,
      );
    } catch (_) {
      await quarantine.discard();
      rethrow;
    }
  }

  void requireVerifiedAsset(
    ExperimentalVerifiedAsset proof,
    ExperimentalOpenedCatalog catalog, {
    required Uint8List documentId,
    required Uint8List payloadId,
    required ExperimentalPlaintextQuarantine quarantine,
  }) {
    _own(proof._owner);
    _own(catalog._owner);
    if (!identical(proof._catalog, catalog) ||
        !identical(proof._quarantine, quarantine) ||
        documentId.length != 16 ||
        payloadId.length != 16 ||
        !_sodium.memcmp(proof._document, documentId) ||
        !_sodium.memcmp(proof._payload, payloadId)) {
      throw StateError('Foreign or stale verified asset');
    }
  }

  /// Rechecks proof/session before handing an encrypted head to an adapter.
  /// Native commit must additionally enforce its own lease/session barrier.
  void requireVerified(
    ExperimentalVerifiedCatalog proof,
    ExperimentalOpenedCatalog catalog,
  ) {
    _own(proof._owner);
    _own(catalog._owner);
    if (!identical(proof._catalog, catalog))
      throw StateError('Foreign verified catalog');
  }

  Uint8List headForCommit(
    ExperimentalVerifiedCatalog proof,
    Uint8List encodedHead,
  ) {
    requireVerified(proof, proof._catalog);
    final copy = Uint8List.fromList(encodedHead),
        expected = proof._catalog._head;
    final candidate = openHead(copy);
    if (candidate._length != expected._length ||
        !_sodium.memcmp(candidate._snapshot, expected._snapshot) ||
        !_sodium.memcmp(candidate._catalogId, expected._catalogId) ||
        !_sodium.memcmp(candidate._digest, expected._digest)) {
      throw const FormatException('Head does not describe verified catalog');
    }
    return copy;
  }
}

final class _VerificationSink implements ExperimentalPlaintextQuarantine {
  _VerificationSink(this.inner);
  final ExperimentalPlaintextQuarantine inner;
  Future<void>? _discard;
  @override
  Future<void> append(Uint8List chunk) => inner.append(chunk);
  @override
  Future<void> discard() => _discard ??= Future.sync(inner.discard);
}

final class _ReplayDiscard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List bytes) async {}
  @override
  Future<void> discard() async {}
}

final class _Writer {
  final _bytes = Uint8List(ExperimentalWalletCatalogSession.maxPlaintextBytes);
  int _length = 0;
  void bytes(List<int> value) {
    if (_length + value.length >
        ExperimentalWalletCatalogSession.maxPlaintextBytes)
      throw const FormatException('Catalog byte limit');
    _bytes.setRange(_length, _length + value.length, value);
    _length += value.length;
  }

  void u8(int value) => bytes([value]);
  void u16(int value) {
    final v = ByteData(2)..setUint16(0, value, Endian.big);
    bytes(v.buffer.asUint8List());
  }

  void u32(int value) {
    final v = ByteData(4)..setUint32(0, value, Endian.big);
    bytes(v.buffer.asUint8List());
  }

  void u64(int value) {
    u32(value ~/ 4294967296);
    u32(value % 4294967296);
  }

  void text(String value) {
    final data = utf8.encode(value);
    u16(data.length);
    bytes(data);
  }

  Uint8List take() => Uint8List.fromList(_bytes.sublist(0, _length));
  void clear() {
    _bytes.fillRange(0, _bytes.length, 0);
    _length = 0;
  }
}

final class _Reader {
  _Reader(this.data);
  final Uint8List data;
  int offset = 0;
  bool get done => offset == data.length;
  void skip(int size) {
    if (size < 0 || size > data.length - offset)
      throw const FormatException('Truncated catalog');
    offset += size;
  }

  Uint8List bytes(int size) {
    if (size < 0 || size > data.length - offset)
      throw const FormatException('Truncated catalog');
    final value = Uint8List.fromList(data.sublist(offset, offset + size));
    offset += size;
    return value;
  }

  int u8() => bytes(1)[0];
  int u16() => ByteData.sublistView(bytes(2)).getUint16(0, Endian.big);
  int u32() => ByteData.sublistView(bytes(4)).getUint32(0, Endian.big);
  int u64() {
    final high = u32(), low = u32();
    if (high > 253402300799999 ~/ 4294967296)
      throw const FormatException('Timestamp bounds');
    final value = high * 4294967296 + low;
    if (value > 253402300799999)
      throw const FormatException('Timestamp bounds');
    return value;
  }

  String optionalText(int maximum) {
    final size = u16();
    if (size > maximum) throw const FormatException('Optional text bounds');
    return utf8.decode(bytes(size), allowMalformed: false);
  }

  String text(int maximum) {
    final size = u16();
    if (size < 1 || size > maximum) throw const FormatException('Text bounds');
    return utf8.decode(bytes(size), allowMalformed: false);
  }
}
