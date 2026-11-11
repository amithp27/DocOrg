/// Synthetic document-catalog candidate. Not a frozen wallet/backup schema.
/// Represents documents/profile/trip links; does not represent retained history,
/// extracted fields or trusted
/// rollback state. Real document intake remains disabled pending admission.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';

import 'experimental_backup_inventory.dart';
import 'experimental_recovery_registry.dart';
import 'experimental_context.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_pipeline.dart';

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
  Uint8List get payloadId => Uint8List.fromList(_id);
  Uint8List get digest => Uint8List.fromList(_digest);
}

final class ExperimentalCatalogDocument {
  ExperimentalCatalogDocument({
    required Uint8List documentId,
    required this.name,
    required this.kind,
    required this.createdAtUtc,
    required Set<String> personIds,
    required List<ExperimentalCatalogAsset> assets,
  }) : _id = _copyCatalogId(documentId),
       personIds = Set.unmodifiable(personIds),
       assets = List.unmodifiable(assets) {
    if (!_kinds.contains(kind) ||
        name.runes.length > 120 ||
        !_validText(name, 480) ||
        !createdAtUtc.isUtc ||
        createdAtUtc.millisecondsSinceEpoch < 0 ||
        createdAtUtc.millisecondsSinceEpoch > 253402300799999 ||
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

/// Authenticated ancestry only; no payload/content-key or complete health proof.
final class ExperimentalCatalogAncestry {
  ExperimentalCatalogAncestry._(this.tracksHistory, this._parent);
  final bool tracksHistory;
  final Uint8List? _parent;
  Uint8List? get parentHead =>
      _parent == null ? null : Uint8List.fromList(_parent);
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
  final SodiumSumo _sodium;
  final Uint8List _vault;
  final SecureKey _catalogKey, _headKey;
  final Object _owner = Object();
  final List<SecureKey> _openedKeys = [];
  bool _closed = false;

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
    if (_closed) return;
    _closed = true;
    for (final key in _openedKeys) {
      key.dispose();
    }
    _openedKeys.clear();
    _catalogKey.dispose();
    _headKey.dispose();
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
    tripMetadata?.requireReferences(
      people: household?.people.keys.toSet() ?? {'self'},
      documents: {for (final doc in documents) _hex(doc._id)},
    );
    final output = _Writer();
    try {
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
        output.u8(_kinds.indexOf(doc.kind) + 1);
        output.text(doc.name);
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
          recovery != null
              ? 5
              : tracked
              ? 4
              : tripMetadata != null
              ? 3
              : household == null
              ? 1
              : 2,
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
    if (version < 1 || version > 5)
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
      if (version < 4) {
        final opened = openCatalog(head, encoded);
        return ExperimentalCatalogAncestry._(
          tracksHistory(opened),
          parentHead(opened),
        );
      }
      final reader = _Reader(plain);
      final household = reader.u32();
      if (household > ExperimentalPrivateHousehold.maxEncodedBytes)
        throw const FormatException('Private household bounds');
      reader.skip(household);
      final trips = reader.u32();
      if (trips < 1 || trips > ExperimentalPrivateTrips.maxEncodedBytes)
        throw const FormatException('Private trip bounds');
      reader.skip(trips);
      if (version >= 5) {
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
      ExperimentalPrivateHousehold? household;
      ExperimentalPrivateTrips? trips;
      ExperimentalRecoveryRegistry? recovery;
      if (version >= 2) {
        final length = reader.u32();
        if (length > ExperimentalPrivateHousehold.maxEncodedBytes ||
            (version == 2 && length < 1))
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
      if (version >= 3) {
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
      if (version >= 5) {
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
      if (version >= 4) {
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
        final docId = reader.bytes(16), time = reader.u64(), kind = reader.u8();
        if (kind < 1 || kind > _kinds.length)
          throw const FormatException('Unknown document kind');
        if (version < 3 && kind > 12)
          throw const FormatException('Travel type requires new schema');
        final name = reader.text(480), peopleCount = reader.u8();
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
          assets.add(
            ExperimentalCatalogAsset(
              payloadId: id,
              ciphertextBytes: size,
              digest: digest,
              contentKey: key,
            ),
          );
        }
        documents.add(
          ExperimentalCatalogDocument(
            documentId: docId,
            name: name,
            kind: _kinds[kind - 1],
            createdAtUtc: DateTime.fromMillisecondsSinceEpoch(
              time,
              isUtc: true,
            ),
            personIds: people,
            assets: assets,
          ),
        );
      }
      if (!reader.done) throw const FormatException('Trailing catalog fields');
      if (version >= 4 &&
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
        version >= 4,
        parent,
        recovery,
      );
    } on ArgumentError {
      throw const FormatException('Invalid catalog fields');
    } finally {
      for (final key in keys) {
        key.dispose();
      }
      plain.fillRange(0, plain.length, 0);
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

  Future<void> _verifyAssetBytes(
    ExperimentalCatalogDocument doc,
    ExperimentalCatalogAsset asset,
    Stream<Uint8List> Function(Uint8List) readCiphertext,
    _VerificationSink quarantine, {
    required bool keepOnSuccess,
  }) async {
    final hasher = _sodium.crypto.genericHash.createConsumer(outLen: 32);
    var size = 0, closed = false, verified = false;
    Stream<Uint8List> checked() async* {
      await for (final chunk in readCiphertext(asset.payloadId)) {
        checkActive();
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
      checkActive();
    }

    try {
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: _sodium,
        key: asset._key,
        context: ExperimentalPayloadContext(
          vaultId: _vault,
          documentId: doc._id,
          payloadId: asset._id,
        ),
        ciphertext: checked(),
        quarantine: quarantine,
        checkActive: checkActive,
      );
      final digest = await hasher.close();
      closed = true;
      checkActive();
      if (size != asset.ciphertextBytes ||
          !_sodium.memcmp(digest, asset._digest))
        throw const FormatException('Payload differs from catalog');
      verified = true;
    } finally {
      try {
        if (!closed) await hasher.close();
      } finally {
        if (!verified || !keepOnSuccess) await quarantine.discard();
      }
    }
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

  String text(int maximum) {
    final size = u16();
    if (size < 1 || size > maximum) throw const FormatException('Text bounds');
    return utf8.decode(bytes(size), allowMalformed: false);
  }
}
