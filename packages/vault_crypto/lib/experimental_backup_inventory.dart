/// Synthetic-only authenticated backup inventory. Not a production archive.
///
/// The caller must authenticate the selected recovery envelope first and derive
/// an independent inventory key from its root; this proof does neither. Object
/// verification checks ciphertext size/digest, not the payload's own AEAD,
/// dependency graph, filesystem durability or session-safe publication.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_stream_encryption.dart';
import 'experimental_context.dart';
import 'experimental_stream_decryption.dart';
import 'experimental_stream_pipeline.dart';

final class ExperimentalBackupEntry {
  ExperimentalBackupEntry({
    required Uint8List id,
    required this.kind,
    required this.length,
    required Uint8List digest,
  }) : _id = Uint8List.fromList(id),
       _digest = Uint8List.fromList(digest) {
    if (id.length != 16 ||
        digest.length != 32 ||
        kind < 1 ||
        kind > 3 ||
        length < 1 ||
        length > ExperimentalBackupInventory.maxObjectBytes) {
      throw ArgumentError('Invalid inventory entry');
    }
  }
  final Uint8List _id, _digest;
  final int kind, length;
  Uint8List get id => Uint8List.fromList(_id);
  Uint8List get digest => Uint8List.fromList(_digest);
}

/// Ensures failure cleanup is attempted at most once across nested proofs.
final class _TrackedQuarantine implements ExperimentalPlaintextQuarantine {
  _TrackedQuarantine(this._inner);
  final ExperimentalPlaintextQuarantine _inner;
  bool _discardAttempted = false;
  Object? _discardError;
  StackTrace? _discardTrace;
  @override
  Future<void> append(Uint8List chunk) => _inner.append(chunk);
  @override
  Future<void> discard() async {
    if (_discardAttempted) {
      if (_discardError != null) {
        Error.throwWithStackTrace(_discardError!, _discardTrace!);
      }
      return;
    }
    _discardAttempted = true;
    try {
      await _inner.discard();
    } catch (error, trace) {
      _discardError = error;
      _discardTrace = trace;
      rethrow;
    }
  }
}

/// Candidate catalog-reference proof; scoped to one inventory and session.
final class ExperimentalCatalogProof {
  ExperimentalCatalogProof._(this._owner);
  final Object _owner;
}

/// A single irreversible synthetic unlock generation. A new unlock must create
/// a new session; old inventory tokens can never be revived by a later unlock.
final class ExperimentalInventorySession {
  bool _active = true;
  void invalidate() {
    _active = false;
  }

  void _checkActive() {
    if (!_active) throw StateError('Inventory session closed');
  }
}

/// A proof token is scoped to one authenticated inventory instance.
final class ExperimentalVerifiedObject {
  ExperimentalVerifiedObject._(this._owner, this._id);
  final Object _owner;
  final String _id;
}

final class ExperimentalBackupInventory {
  ExperimentalBackupInventory._(
    this._sodium,
    this._entries,
    this._session,
    this._vaultId,
    this._snapshotId,
  );
  final SodiumSumo _sodium;
  final List<ExperimentalBackupEntry> _entries;
  final ExperimentalInventorySession _session;
  final Uint8List _vaultId, _snapshotId;
  final Object _owner = Object();
  static const int maxEntries = 1024;
  static const int maxObjectBytes =
      ExperimentalStreamEncryption.maxFileBytes +
      (ExperimentalStreamEncryption.maxDataFrames + 1) * 21 +
      64;
  static const int maxChunkBytes =
      ExperimentalStreamEncryption.maxChunkBytes + 17;
  static const List<int> _magic = [0x44, 0x53, 0x42, 0x49, 1]; // DSBI v1
  static const int _headerBytes = 5 + 16 * 3 + 24;
  static const int _entryBytes = 16 + 1 + 4 + 32;
  static const int _tagBytes = 16;

  static String _hex(Uint8List bytes) =>
      bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  static void _ids(Uint8List vault, Uint8List snapshot, Uint8List envelope) {
    if (vault.length != 16 || snapshot.length != 16 || envelope.length != 16)
      throw ArgumentError('Invalid identity length');
  }

  static void _validateEntries(
    List<ExperimentalBackupEntry> entries,
    Uint8List envelope,
  ) {
    if (entries.length < 2 || entries.length > maxEntries)
      throw const FormatException('Invalid inventory count');
    var recovery = 0, catalogs = 0;
    String? previous;
    for (final entry in entries) {
      final current = _hex(entry._id);
      if (previous != null && previous.compareTo(current) >= 0)
        throw const FormatException('Duplicate or unordered object ID');
      previous = current;
      if (entry.kind == 1) {
        recovery++;
        if (_hex(entry._id) != _hex(envelope))
          throw const FormatException('Wrong recovery envelope');
      }
      if (entry.kind == 2) catalogs++;
    }
    if (recovery != 1 || catalogs != 1)
      throw const FormatException('Missing required inventory objects');
  }

  /// Authenticates a sorted candidate inventory; all fields/IDs are synthetic.
  static Uint8List seal({
    required SodiumSumo sodium,
    required SecureKey inventoryKey,
    required Uint8List vaultId,
    required Uint8List snapshotId,
    required Uint8List envelopeId,
    required List<ExperimentalBackupEntry> entries,
  }) {
    _ids(vaultId, snapshotId, envelopeId);
    if (entries.length < 2 || entries.length > maxEntries) {
      throw const FormatException('Invalid inventory count');
    }
    if (inventoryKey.length != 32) throw ArgumentError('Invalid inventory key');
    final sorted = List<ExperimentalBackupEntry>.of(entries)
      ..sort((a, b) => _hex(a._id).compareTo(_hex(b._id)));
    _validateEntries(sorted, envelopeId);
    final plain = Uint8List(2 + sorted.length * _entryBytes);
    final data = ByteData.sublistView(plain)
      ..setUint16(0, sorted.length, Endian.big);
    var offset = 2;
    for (final entry in sorted) {
      plain.setRange(offset, offset + 16, entry._id);
      offset += 16;
      plain[offset++] = entry.kind;
      data.setUint32(offset, entry.length, Endian.big);
      offset += 4;
      plain.setRange(offset, offset + 32, entry._digest);
      offset += 32;
    }
    final header = Uint8List(_headerBytes);
    header.setRange(0, 5, _magic);
    header.setRange(5, 21, vaultId);
    header.setRange(21, 37, snapshotId);
    header.setRange(37, 53, envelopeId);
    final nonce = sodium.randombytes.buf(24);
    header.setRange(53, _headerBytes, nonce);
    try {
      final cipher = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: nonce,
        key: inventoryKey,
        additionalData: header,
      );
      return Uint8List.fromList([...header, ...cipher]);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Expected identities must be established by trusted recovery state.
  /// The session is irreversibly invalidated on lock and cannot be revived.
  static ExperimentalBackupInventory open({
    required SodiumSumo sodium,
    required SecureKey inventoryKey,
    required Uint8List expectedVaultId,
    required Uint8List expectedSnapshotId,
    required Uint8List expectedEnvelopeId,
    required Uint8List encoded,
    required ExperimentalInventorySession session,
  }) {
    session._checkActive();
    _ids(expectedVaultId, expectedSnapshotId, expectedEnvelopeId);
    if (inventoryKey.length != 32) throw ArgumentError('Invalid inventory key');
    if (encoded.length < _headerBytes + _tagBytes + 2 + 2 * _entryBytes ||
        encoded.length >
            _headerBytes + _tagBytes + 2 + maxEntries * _entryBytes) {
      throw const FormatException('Inventory size out of bounds');
    }
    for (var i = 0; i < _magic.length; i++) {
      if (encoded[i] != _magic[i])
        throw const FormatException('Unsupported inventory');
    }
    if (!sodium.memcmp(
          Uint8List.sublistView(encoded, 5, 21),
          expectedVaultId,
        ) ||
        !sodium.memcmp(
          Uint8List.sublistView(encoded, 21, 37),
          expectedSnapshotId,
        ) ||
        !sodium.memcmp(
          Uint8List.sublistView(encoded, 37, 53),
          expectedEnvelopeId,
        )) {
      throw const FormatException('Inventory identity mismatch');
    }
    final header = Uint8List.sublistView(encoded, 0, _headerBytes);
    final nonce = Uint8List.sublistView(encoded, 53, _headerBytes);
    final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, _headerBytes),
      nonce: nonce,
      key: inventoryKey,
      additionalData: header,
    );
    try {
      if (plain.length < 2) throw const FormatException('Truncated inventory');
      final data = ByteData.sublistView(plain);
      final count = data.getUint16(0, Endian.big);
      if (count < 2 ||
          count > maxEntries ||
          plain.length != 2 + count * _entryBytes)
        throw const FormatException('Invalid inventory count');
      final entries = <ExperimentalBackupEntry>[];
      var offset = 2;
      for (var i = 0; i < count; i++) {
        final id = Uint8List.sublistView(plain, offset, offset + 16);
        offset += 16;
        final kind = plain[offset++];
        final length = data.getUint32(offset, Endian.big);
        offset += 4;
        final digest = Uint8List.sublistView(plain, offset, offset + 32);
        offset += 32;
        try {
          entries.add(
            ExperimentalBackupEntry(
              id: id,
              kind: kind,
              length: length,
              digest: digest,
            ),
          );
        } on ArgumentError {
          throw const FormatException('Invalid inventory entry');
        }
      }
      _validateEntries(entries, expectedEnvelopeId);
      session._checkActive();
      return ExperimentalBackupInventory._(
        sodium,
        List.unmodifiable(entries),
        session,
        Uint8List.fromList(expectedVaultId),
        Uint8List.fromList(expectedSnapshotId),
      );
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Test-only encrypted catalog of payload references, not a product catalog.
  /// Every ID must be supplied by an authenticated higher-level model.
  static Uint8List sealReferenceCatalog({
    required SodiumSumo sodium,
    required SecureKey catalogKey,
    required Uint8List vaultId,
    required Uint8List snapshotId,
    required Uint8List catalogId,
    required List<Uint8List> payloadIds,
  }) {
    _ids(vaultId, snapshotId, catalogId);
    if (catalogKey.length != 32 || payloadIds.length > maxEntries - 2)
      throw ArgumentError('Invalid catalog input');
    final ids = <Uint8List>[];
    for (final id in payloadIds) {
      if (id.length != 16) throw ArgumentError('Invalid payload ID');
      ids.add(Uint8List.fromList(id));
    }
    ids.sort((a, b) => _hex(a).compareTo(_hex(b)));
    for (var i = 1; i < ids.length; i++) {
      if (_hex(ids[i - 1]) == _hex(ids[i]))
        throw const FormatException('Duplicate payload reference');
    }
    final header = Uint8List(_headerBytes);
    header.setRange(0, 5, [0x44, 0x53, 0x43, 0x52, 1]); // DSCR v1
    header.setRange(5, 21, vaultId);
    header.setRange(21, 37, snapshotId);
    header.setRange(37, 53, catalogId);
    final nonce = sodium.randombytes.buf(24);
    header.setRange(53, _headerBytes, nonce);
    final plain = Uint8List(2 + ids.length * 16);
    ByteData.sublistView(plain).setUint16(0, ids.length, Endian.big);
    for (var i = 0; i < ids.length; i++) {
      plain.setRange(2 + i * 16, 18 + i * 16, ids[i]);
    }
    try {
      final encrypted = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: nonce,
        key: catalogKey,
        additionalData: header,
      );
      return Uint8List.fromList([...header, ...encrypted]);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Verifies the actual catalog object digest, authenticates its references,
  /// and requires the exact set of inventory payload IDs. This is a narrow
  /// synthetic closure proof; content keys and full document dependencies are
  /// outside this candidate and bytes still need pinning until publication.
  ExperimentalCatalogProof verifyCatalogClosure({
    required Uint8List catalogId,
    required SecureKey catalogKey,
    required Uint8List encoded,
  }) {
    _session._checkActive();
    if (catalogId.length != 16 || catalogKey.length != 32)
      throw ArgumentError('Invalid catalog identity or key');
    if (encoded.length < _headerBytes + _tagBytes + 2 ||
        encoded.length > _headerBytes + _tagBytes + 2 + (maxEntries - 2) * 16) {
      throw const FormatException('Catalog size out of bounds');
    }
    final selected = _entries.where(
      (entry) => entry.kind == 2 && _hex(entry._id) == _hex(catalogId),
    );
    if (selected.isEmpty)
      throw const FormatException('Catalog not in inventory');
    final entry = selected.single;
    final digest = _sodium.crypto.genericHash.call(
      message: encoded,
      outLen: 32,
    );
    if (encoded.length != entry.length ||
        !_sodium.memcmp(digest, entry._digest))
      throw const FormatException('Catalog differs from inventory');
    final domain = [0x44, 0x53, 0x43, 0x52, 1];
    for (var i = 0; i < domain.length; i++) {
      if (encoded[i] != domain[i])
        throw const FormatException('Unsupported catalog');
    }
    if (!_sodium.memcmp(Uint8List.sublistView(encoded, 5, 21), _vaultId) ||
        !_sodium.memcmp(Uint8List.sublistView(encoded, 21, 37), _snapshotId) ||
        !_sodium.memcmp(Uint8List.sublistView(encoded, 37, 53), catalogId)) {
      throw const FormatException('Catalog identity mismatch');
    }
    final header = Uint8List.sublistView(encoded, 0, _headerBytes);
    final plain = _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(encoded, _headerBytes),
      nonce: Uint8List.sublistView(encoded, 53, _headerBytes),
      key: catalogKey,
      additionalData: header,
    );
    try {
      if (plain.length < 2) throw const FormatException('Truncated catalog');
      final count = ByteData.sublistView(plain).getUint16(0, Endian.big);
      if (count > maxEntries - 2 || plain.length != 2 + count * 16)
        throw const FormatException('Invalid catalog count');
      final actual = <String>[];
      for (var i = 0; i < count; i++) {
        final id = _hex(Uint8List.sublistView(plain, 2 + i * 16, 18 + i * 16));
        if (actual.isNotEmpty && actual.last.compareTo(id) >= 0)
          throw const FormatException('Duplicate or unordered references');
        actual.add(id);
      }
      final expected = _entries
          .where((entry) => entry.kind == 3)
          .map((entry) => _hex(entry._id))
          .toList();
      if (actual.length != expected.length)
        throw const FormatException('Catalog dependency count mismatch');
      for (var i = 0; i < actual.length; i++) {
        if (actual[i] != expected[i])
          throw const FormatException('Catalog dependency mismatch');
      }
      _session._checkActive();
      return ExperimentalCatalogProof._(_owner);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  }

  /// Does not publish files or prove real application catalog closure.
  void requireInventoryAndCatalog(
    Iterable<ExperimentalVerifiedObject> verified,
    ExperimentalCatalogProof catalog,
  ) {
    _session._checkActive();
    if (!identical(catalog._owner, _owner))
      throw const FormatException('Foreign catalog proof');
    requireComplete(verified);
  }

  /// Bind an untrusted transport frame to this authenticated inventory before
  /// interpreting its kind/length/digest. This does not verify object bytes.
  void requireMatchingEntry(ExperimentalBackupEntry candidate) {
    _session._checkActive();
    final matches = _entries.where(
      (entry) => _hex(entry._id) == _hex(candidate._id),
    );
    if (matches.isEmpty)
      throw const FormatException('Unexpected transport object');
    final entry = matches.single;
    if (entry.kind != candidate.kind ||
        entry.length != candidate.length ||
        !_sodium.memcmp(entry._digest, candidate._digest)) {
      throw const FormatException(
        'Transport differs from authenticated inventory',
      );
    }
  }

  /// Compare authenticated catalog asset references against the exact inventory
  /// payload set. Does not verify bytes, AEADs, publication or full wallet schema.
  void requireExactPayloadEntries(
    Iterable<ExperimentalBackupEntry> candidates,
  ) {
    _session._checkActive();
    final seen = <String>{};
    for (final candidate in candidates) {
      if (candidate.kind != 3 ||
          !seen.add(_hex(candidate._id)) ||
          seen.length > maxEntries) {
        throw const FormatException('Duplicate or invalid catalog payload');
      }
      requireMatchingEntry(candidate);
    }
    final expected = _entries.where((entry) => entry.kind == 3);
    if (expected.length != seen.length ||
        expected.any((entry) => !seen.contains(_hex(entry._id)))) {
      throw const FormatException('Catalog payload closure mismatch');
    }
    _session._checkActive();
  }

  /// Hash only the object selected by ID; never buffers the entire object.
  Future<ExperimentalVerifiedObject> verifyObject({
    required Uint8List id,
    required Stream<Uint8List> ciphertext,
  }) async {
    _session._checkActive();
    if (id.length != 16) throw ArgumentError('Invalid object ID');
    final objectId = _hex(id);
    final matches = _entries.where((entry) => _hex(entry._id) == objectId);
    if (matches.isEmpty) throw const FormatException('Unexpected object');
    final entry = matches.single;
    if (entry.kind == 3) {
      throw StateError('Payloads require same-stream authenticated decryption');
    }
    var size = 0;
    Stream<Uint8List> bounded() async* {
      await for (final chunk in ciphertext) {
        _session._checkActive();
        if (chunk.isEmpty || chunk.length > maxChunkBytes)
          throw const FormatException('Invalid object chunk');
        size += chunk.length;
        if (size > entry.length)
          throw const FormatException('Object too large');
        yield Uint8List.fromList(chunk);
      }
      _session._checkActive();
    }

    final digest = await _sodium.crypto.genericHash.stream(
      messages: bounded(),
      outLen: 32,
    );
    _session._checkActive();
    if (size != entry.length || !_sodium.memcmp(digest, entry._digest))
      throw const FormatException('Object missing or corrupted');
    return ExperimentalVerifiedObject._(_owner, objectId);
  }

  /// Verifies the digest and AEAD over the same stream of ciphertext bytes.
  /// On failure staged plaintext is discarded. Successful quarantine must stay
  /// unpublished until all inventory/dependency/session checks are complete.
  /// This proof still cannot guarantee immutable quarantine or atomic publish.
  Future<ExperimentalVerifiedObject> verifyAndDecryptPayload({
    required Uint8List id,
    required SecureKey contentKey,
    required ExperimentalPayloadContext context,
    required Stream<Uint8List> ciphertext,
    required ExperimentalPlaintextQuarantine quarantine,
  }) async {
    _session._checkActive();
    if (id.length != 16) throw ArgumentError('Invalid object ID');
    final objectId = _hex(id);
    final matches = _entries.where((entry) => _hex(entry._id) == objectId);
    if (matches.isEmpty || matches.single.kind != 3)
      throw const FormatException('Unexpected payload');
    final entry = matches.single;
    final hasher = _sodium.crypto.genericHash.createConsumer(outLen: 32);
    final staged = _TrackedQuarantine(quarantine);
    var size = 0;
    var hashClosed = false;
    var accepted = false;
    Stream<Uint8List> checkedInput() async* {
      await for (final chunk in ciphertext) {
        _session._checkActive();
        if (chunk.isEmpty || chunk.length > maxChunkBytes)
          throw const FormatException('Invalid object chunk');
        size += chunk.length;
        if (size > entry.length)
          throw const FormatException('Object too large');
        final snapshot = Uint8List.fromList(chunk);
        hasher.add(snapshot);
        yield snapshot;
      }
      _session._checkActive();
    }

    try {
      if (!_sodium.memcmp(context.vaultId, _vaultId) ||
          !_sodium.memcmp(context.payloadId, id)) {
        throw const FormatException('Payload context differs from inventory');
      }
      await ExperimentalStreamPipeline.decryptToQuarantine(
        sodium: _sodium,
        key: contentKey,
        context: context,
        ciphertext: checkedInput(),
        quarantine: staged,
        checkActive: _session._checkActive,
      );
      final digest = await hasher.close();
      hashClosed = true;
      _session._checkActive();
      if (size != entry.length || !_sodium.memcmp(digest, entry._digest)) {
        throw const FormatException('Payload does not match inventory');
      }
      accepted = true;
      return ExperimentalVerifiedObject._(_owner, objectId);
    } finally {
      try {
        if (!hashClosed) await hasher.close();
      } finally {
        if (!accepted) await staged.discard();
      }
    }
  }

  /// Requires exactly one token per listed object; no object becomes public.
  void requireComplete(Iterable<ExperimentalVerifiedObject> verified) {
    _session._checkActive();
    final seen = <String>{};
    for (final object in verified) {
      _session._checkActive();
      if (!identical(object._owner, _owner) || !seen.add(object._id))
        throw const FormatException('Invalid or duplicate verification');
    }
    if (seen.length != _entries.length)
      throw const FormatException('Incomplete inventory');
    _session._checkActive();
  }
}

/// Synthetic restore staging only. It does not publish or protect files and
/// cannot guarantee cleanup after a crash. Callers must abort on lifecycle
/// changes and provide private, disposable quarantine implementations.
final class ExperimentalRestoreBatch {
  ExperimentalRestoreBatch(this._inventory, this._catalog);
  final ExperimentalBackupInventory _inventory;
  final ExperimentalCatalogProof _catalog;
  final _stages = <_TrackedQuarantine>[];
  final _payloads = <ExperimentalVerifiedObject>[];
  bool _busy = false, _closed = false, _verified = false;
  bool _cancelling = false;
  Completer<void>? _idle;
  Future<void>? _cancellation;
  Object? _cleanupError;
  StackTrace? _cleanupTrace;

  bool get verified => _verified && !_closed && _inventory._session._active;

  void _enter() {
    if (_busy || _closed || _verified || _cancelling)
      throw StateError('Restore batch unavailable');
    _busy = true;
    _idle = Completer<void>();
  }

  void _leave() {
    _busy = false;
    _idle!.complete();
    _idle = null;
  }

  /// Verifies and stages one payload. Any failure aborts the entire batch.
  Future<void> stagePayload({
    required Uint8List id,
    required SecureKey contentKey,
    required ExperimentalPayloadContext context,
    required Stream<Uint8List> ciphertext,
    required ExperimentalPlaintextQuarantine quarantine,
  }) async {
    _enter();
    final stage = _TrackedQuarantine(quarantine);
    _stages.add(stage);
    try {
      _payloads.add(
        await _inventory.verifyAndDecryptPayload(
          id: id,
          contentKey: contentKey,
          context: context,
          ciphertext: ciphertext,
          quarantine: stage,
        ),
      );
    } catch (_) {
      await _discardAll();
      rethrow;
    } finally {
      _leave();
    }
  }

  /// Checks inventory and catalog closure; success is not publication.
  Future<void> finish(Iterable<ExperimentalVerifiedObject> otherObjects) async {
    _enter();
    try {
      _inventory.requireInventoryAndCatalog([
        ...otherObjects,
        ..._payloads,
      ], _catalog);
      _verified = true;
    } catch (_) {
      await _discardAll();
      rethrow;
    } finally {
      _leave();
    }
  }

  Future<void> abort() async {
    if (_busy) throw StateError('Restore operation in progress');
    if (_closed) {
      if (_cleanupError != null) {
        Error.throwWithStackTrace(_cleanupError!, _cleanupTrace!);
      }
      return;
    }
    _busy = true;
    _idle = Completer<void>();
    try {
      await _discardAll();
    } finally {
      _leave();
    }
  }

  /// Invalidates the whole inventory session immediately, then waits for an
  /// in-flight operation to exit before cleanup. A stalled input can stall this
  /// future; this does not interrupt I/O or replace OS lifecycle handling.
  Future<void> cancel() => _cancellation ??= _cancel();

  Future<void> _cancel() async {
    _cancelling = true;
    _inventory._session.invalidate();
    final pending = _idle;
    if (pending != null) await pending.future;
    await abort();
  }

  Future<void> _discardAll() async {
    _closed = true;
    _verified = false;
    Object? firstError;
    StackTrace? firstTrace;
    for (final stage in _stages) {
      try {
        await stage.discard();
      } catch (error, trace) {
        firstError ??= error;
        firstTrace ??= trace;
      }
    }
    if (firstError != null) {
      _cleanupError = firstError;
      _cleanupTrace = firstTrace;
      Error.throwWithStackTrace(firstError, firstTrace!);
    }
  }
}
