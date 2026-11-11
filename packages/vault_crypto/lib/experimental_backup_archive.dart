/// Bounded synthetic single-part archive transport. Not an admitted backup
/// format, authenticated catalog, snapshot service or durable publisher.
/// Recovery secret is never an archive field. Consumers MUST authenticate the
/// envelope/inventory/catalog, verify exact dependency closure and all payload
/// AEADs, and defer publication until read() accepts the terminal record/EOF.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_inventory.dart';
import 'experimental_recovery_envelope.dart';

final class ExperimentalArchiveObject {
  ExperimentalArchiveObject({required this.entry, required this.openRead});
  final ExperimentalBackupEntry entry;
  final Stream<Uint8List> Function() openRead;
}

/// Public transport identities are untrusted until recovery authentication.
final class ExperimentalArchiveBootstrap {
  ExperimentalArchiveBootstrap._(
    this.vaultId,
    this.snapshotId,
    this.envelopeId,
    this.envelope,
    this.inventory,
  );
  final Uint8List vaultId, snapshotId, envelopeId, envelope, inventory;
}

typedef ExperimentalArchiveConsumer = Future<void> Function(
  ExperimentalBackupEntry entry,
  Stream<Uint8List> ciphertext,
);

/// Public routing hints only. Authentication still requires the complete
/// recovery envelope, inventory, object AEADs, completion record and exact EOF.
final class ExperimentalArchiveHeader {
  ExperimentalArchiveHeader._(
    this._bytes,
    this.inventoryBytes,
    this.objectCount,
  );
  final Uint8List _bytes;
  final int inventoryBytes, objectCount;
  Uint8List get vaultId => Uint8List.fromList(_bytes.sublist(5, 21));
  Uint8List get snapshotId => Uint8List.fromList(_bytes.sublist(21, 37));
  Uint8List get envelopeId => Uint8List.fromList(_bytes.sublist(37, 53));
}

final class ExperimentalBackupArchive {
  ExperimentalBackupArchive._();
  static const maxInputChunk = 65536;
  static const maxInventoryBytes = 65536;
  static const maxAggregateBytes = 8 * 1024 * 1024 * 1024;
  static const headerBytes = 5 + 48 + 4 + 2;
  static const _entryBytes = 16 + 1 + 4 + 32;
  static const _magic = [0x44, 0x53, 0x42, 0x41, 1]; // DSBA candidate v1
  static const _end = [0x44, 0x53, 0x45, 0x4e, 0x44, 1];

  static ExperimentalArchiveHeader inspectHeader(Uint8List bytes) {
    if (bytes.length != headerBytes)
      throw const FormatException('Archive header bounds');
    for (var i = 0; i < _magic.length; i++) {
      if (bytes[i] != _magic[i])
        throw const FormatException('Unsupported archive');
    }
    final view = ByteData.sublistView(bytes),
        inventory = view.getUint32(53, Endian.big),
        count = view.getUint16(57, Endian.big);
    if (inventory < 1 ||
        inventory > maxInventoryBytes ||
        count < 1 ||
        count > ExperimentalBackupInventory.maxEntries - 1)
      throw const FormatException('Archive header bounds');
    return ExperimentalArchiveHeader._(
      Uint8List.fromList(bytes),
      inventory,
      count,
    );
  }

  static String _hex(Uint8List bytes) =>
      bytes.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  static void _identities(
    Uint8List vault,
    Uint8List snapshot,
    Uint8List envelope,
  ) {
    if (vault.length != 16 || snapshot.length != 16 || envelope.length != 16) {
      throw ArgumentError('Invalid archive identities');
    }
  }

  static Uint8List _encodeEntry(ExperimentalBackupEntry entry) {
    final output = Uint8List(_entryBytes);
    output.setRange(0, 16, entry.id);
    output[16] = entry.kind;
    ByteData.sublistView(output).setUint32(17, entry.length, Endian.big);
    output.setRange(21, _entryBytes, entry.digest);
    return output;
  }

  /// Streams each pinned immutable source once and hashes the ACTUAL emitted
  /// bytes. No completion record is emitted on error/cancellation/mismatch.
  /// The destination must remain labelled incomplete until finalization succeeds.
  static Stream<Uint8List> write({
    required SodiumSumo sodium,
    required Uint8List vaultId,
    required Uint8List snapshotId,
    required Uint8List envelopeId,
    required Uint8List envelope,
    required Uint8List inventory,
    required List<ExperimentalArchiveObject> objects,
    required void Function() checkActive,
  }) async* {
    checkActive();
    _identities(vaultId, snapshotId, envelopeId);
    if (envelope.length != ExperimentalRecoveryEnvelope.encodedBytes ||
        inventory.isEmpty ||
        inventory.length > maxInventoryBytes ||
        objects.isEmpty ||
        objects.length > ExperimentalBackupInventory.maxEntries - 1) {
      throw const FormatException('Archive bounds');
    }
    final selected = List<ExperimentalArchiveObject>.of(objects)
      ..sort((a, b) => _hex(a.entry.id).compareTo(_hex(b.entry.id)));
    String? previous;
    var catalogs = 0, aggregate = 0;
    for (final object in selected) {
      final current = _hex(object.entry.id);
      if (current == _hex(envelopeId) ||
          previous != null && previous.compareTo(current) >= 0 ||
          object.entry.kind == 1)
        throw const FormatException('Invalid archive objects');
      previous = current;
      if (object.entry.kind == 2) catalogs++;
      aggregate += object.entry.length;
      if (aggregate > maxAggregateBytes)
        throw const FormatException('Archive aggregate limit');
    }
    if (catalogs != 1) throw const FormatException('Archive needs one catalog');
    final header = Uint8List(headerBytes)
      ..setRange(0, 5, _magic)
      ..setRange(5, 21, vaultId)
      ..setRange(21, 37, snapshotId)
      ..setRange(37, 53, envelopeId);
    ByteData.sublistView(header)
      ..setUint32(53, inventory.length, Endian.big)
      ..setUint16(57, selected.length, Endian.big);
    // Snapshot small caller buffers before the first asynchronous yield.
    final bootstrapEnvelope = Uint8List.fromList(envelope);
    final bootstrapInventory = Uint8List.fromList(inventory);
    final snapshot = Uint8List.fromList(snapshotId);
    yield header;
    checkActive();
    yield bootstrapEnvelope;
    checkActive();
    yield bootstrapInventory;
    for (final object in selected) {
      checkActive();
      yield _encodeEntry(object.entry);
      checkActive();
      final hasher = sodium.crypto.genericHash.createConsumer(outLen: 32);
      var closed = false, size = 0;
      try {
        await for (final chunk in object.openRead()) {
          checkActive();
          if (chunk.isEmpty || chunk.length > maxInputChunk) {
            throw const FormatException('Archive source chunk bounds');
          }
          size += chunk.length;
          if (size > object.entry.length)
            throw const FormatException('Archive source too long');
          final copy = Uint8List.fromList(chunk);
          hasher.add(copy);
          yield copy;
        }
        final digest = await hasher.close();
        closed = true;
        checkActive();
        if (size != object.entry.length ||
            !sodium.memcmp(digest, object.entry.digest)) {
          throw const FormatException('Archive source changed or incomplete');
        }
      } finally {
        if (!closed) await hasher.close();
      }
    }
    checkActive();
    yield Uint8List.fromList([..._end, ...snapshot]);
    checkActive();
  }

  /// Sequential callback must fully consume each bounded object stream. A
  /// callback success alone does not establish authenticity. Any exception,
  /// including a missing footer/extra data, requires discarding the entire
  /// staged restore. Closing input is best effort; stalled I/O needs an adapter.
  static Future<void> read({
    required Stream<Uint8List> archive,
    required Future<ExperimentalArchiveConsumer> Function(
      ExperimentalArchiveBootstrap,
    )
    bootstrap,
    required void Function() checkActive,
  }) async {
    final reader = _ArchiveInput(archive, checkActive);
    try {
      final header = inspectHeader(await reader.exact(headerBytes));
      final count = header.objectCount;
      final snapshot = header.snapshotId;
      final envelopeId = header.envelopeId;
      final envelope = await reader.exact(
        ExperimentalRecoveryEnvelope.encodedBytes,
      );
      final inventory = await reader.exact(header.inventoryBytes);
      final consume = await bootstrap(
        ExperimentalArchiveBootstrap._(
          header.vaultId,
          Uint8List.fromList(snapshot),
          Uint8List.fromList(envelopeId),
          envelope,
          inventory,
        ),
      );
      checkActive();
      String? previous;
      var aggregate = 0, catalogs = 0;
      for (var i = 0; i < count; i++) {
        final encoded = await reader.exact(_entryBytes);
        late ExperimentalBackupEntry entry;
        try {
          entry = ExperimentalBackupEntry(
            id: Uint8List.fromList(encoded.sublist(0, 16)),
            kind: encoded[16],
            length: ByteData.sublistView(encoded).getUint32(17, Endian.big),
            digest: Uint8List.fromList(encoded.sublist(21)),
          );
        } on ArgumentError {
          throw const FormatException('Invalid archive entry');
        }
        final id = _hex(entry.id);
        if (entry.kind == 1 ||
            id == _hex(envelopeId) ||
            previous != null && previous.compareTo(id) >= 0) {
          throw const FormatException('Duplicate or unordered archive entries');
        }
        previous = id;
        if (entry.kind == 2) catalogs++;
        aggregate += entry.length;
        if (aggregate > maxAggregateBytes)
          throw const FormatException('Archive aggregate limit');
        var consumed = 0;
        Stream<Uint8List> object() async* {
          while (consumed < entry.length) {
            final chunk = await reader.part(entry.length - consumed);
            consumed += chunk.length;
            yield chunk;
          }
        }

        await consume(entry, object());
        if (consumed != entry.length)
          throw StateError('Archive object was not consumed');
        checkActive();
      }
      if (catalogs != 1)
        throw const FormatException('Archive needs one catalog');
      final terminal = await reader.exact(_end.length + 16);
      for (var i = 0; i < terminal.length; i++) {
        final expected = i < _end.length ? _end[i] : snapshot[i - _end.length];
        if (terminal[i] != expected)
          throw const FormatException('Invalid archive completion');
      }
      if (await reader.hasBytes())
        throw const FormatException('Trailing archive bytes');
      checkActive();
    } finally {
      await reader.close();
    }
  }
}

final class _ArchiveInput {
  _ArchiveInput(Stream<Uint8List> source, this.checkActive)
    : _input = StreamIterator(source);
  final StreamIterator<Uint8List> _input;
  final void Function() checkActive;
  Uint8List _chunk = Uint8List(0);
  int _offset = 0;
  Future<bool> hasBytes() async {
    checkActive();
    if (_offset < _chunk.length) return true;
    if (!await _input.moveNext()) {
      checkActive();
      return false;
    }
    checkActive();
    if (_input.current.isEmpty ||
        _input.current.length > ExperimentalBackupArchive.maxInputChunk) {
      throw const FormatException('Archive input chunk bounds');
    }
    _chunk = Uint8List.fromList(_input.current);
    _offset = 0;
    return true;
  }

  Future<Uint8List> part(int maximum) async {
    if (!await hasBytes()) throw const FormatException('Truncated archive');
    final count = maximum < _chunk.length - _offset
        ? maximum
        : _chunk.length - _offset;
    final output = Uint8List.fromList(_chunk.sublist(_offset, _offset + count));
    _offset += count;
    return output;
  }

  Future<Uint8List> exact(int length) async {
    if (length < 1 || length > ExperimentalBackupArchive.maxInventoryBytes) {
      throw const FormatException('Archive field bounds');
    }
    final output = Uint8List(length);
    var offset = 0;
    while (offset < length) {
      final chunk = await part(length - offset);
      output.setRange(offset, offset + chunk.length, chunk);
      offset += chunk.length;
    }
    return output;
  }

  Future<void> close() => _input.cancel();
}
