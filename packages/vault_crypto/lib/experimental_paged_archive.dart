/// Versioned grouped transport for complete paged closures. This codec alone is
/// not a backup or restore proof: authenticate recovery, recompute destination
/// closure and every payload, and require terminal/EOF before publication.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_inventory.dart';
import 'experimental_paged_manifest_cipher.dart';
import 'experimental_recovery_envelope.dart';

String _hex(Uint8List v) =>
    v.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class ExperimentalPagedArchiveEntry {
  ExperimentalPagedArchiveEntry({
    required Uint8List objectId,
    required this.kind,
    required this.ciphertextBytes,
    required Uint8List digest,
  }) : _id = Uint8List.fromList(objectId),
       _digest = Uint8List.fromList(digest) {
    if (_id.length != 16 ||
        _id.every((b) => b == 0) ||
        _digest.length != 32 ||
        kind < 1 ||
        kind > 9 ||
        ciphertextBytes < 1 ||
        ciphertextBytes >
            (kind == 7
                ? ExperimentalBackupInventory.maxObjectBytes
                : kind == 8
                ? ExperimentalRecoveryEnvelope.encodedBytes
                : kind == 9
                ? 65536 + 93
                : ExperimentalPagedManifestCipher.maxCiphertextBytes) ||
        (kind == 8 &&
            ciphertextBytes != ExperimentalRecoveryEnvelope.encodedBytes))
      throw const FormatException('Paged archive entry bounds');
  }
  final Uint8List _id, _digest;
  final int kind, ciphertextBytes;
  Uint8List get objectId => Uint8List.fromList(_id);
  Uint8List get digest => Uint8List.fromList(_digest);
}

final class ExperimentalPagedArchiveObject {
  ExperimentalPagedArchiveObject(this.entry, this.openRead);
  final ExperimentalPagedArchiveEntry entry;
  final Stream<Uint8List> Function() openRead;
}

final class ExperimentalPagedArchiveHeader {
  ExperimentalPagedArchiveHeader._(this._wire);
  final Uint8List _wire;
  Uint8List get vaultId => Uint8List.fromList(_wire.sublist(5, 21));
  Uint8List get envelopeId => Uint8List.fromList(_wire.sublist(21, 37));
  Uint8List get envelope => Uint8List.fromList(_wire.sublist(37, 148));
  Uint8List get head => Uint8List.fromList(_wire.sublist(148, 277));
  int get objectCount => ByteData.sublistView(_wire).getUint32(277, Endian.big);
}

typedef ExperimentalPagedArchiveConsumer = Future<void> Function(
  ExperimentalPagedArchiveEntry,
  Stream<Uint8List>,
);

final class ExperimentalPagedArchive {
  ExperimentalPagedArchive._();
  static const headerBytes = 281,
      groupEntries = 512,
      maxObjects = 1000000,
      maxInputChunk = 65536;
  // Explicit bounded transport budget, not a product capacity promise.
  static const maxAggregateBytes = 1024 * 1024 * 1024 * 1024;
  static const _magic = [0x44, 0x53, 0x42, 0x41, 2],
      _end = [0x44, 0x53, 0x45, 0x4e, 0x44, 2];
  static const _entryBytes = 53;
  static Uint8List _u32(int n) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, n, Endian.big);
  static ExperimentalPagedArchiveHeader inspectHeader(Uint8List wire) {
    if (wire.length != headerBytes)
      throw const FormatException('Paged archive header bounds');
    for (var i = 0; i < 5; i++)
      if (wire[i] != _magic[i])
        throw const FormatException('Unsupported paged archive');
    final header = ExperimentalPagedArchiveHeader._(Uint8List.fromList(wire));
    if (header.objectCount < 1 ||
        header.objectCount > maxObjects ||
        header.vaultId.every((b) => b == 0) ||
        header.envelopeId.every((b) => b == 0))
      throw const FormatException('Paged archive identities/count');
    final envelope = ExperimentalRecoveryEnvelope.inspect(header.envelope);
    if (_hex(envelope.vaultId) != _hex(header.vaultId) ||
        _hex(envelope.envelopeId) != _hex(header.envelopeId))
      throw const FormatException('Paged archive envelope context');
    final head = header.head;
    if (head[0] != 0x44 ||
        head[1] != 0x53 ||
        head[2] != 0x57 ||
        head[3] != 0x48 ||
        head[4] != 2)
      throw const FormatException('Paged archive head version');
    return header;
  }

  static Uint8List _encode(ExperimentalPagedArchiveEntry e) =>
      Uint8List(_entryBytes)
        ..[0] = e.kind
        ..setRange(1, 17, e._id)
        ..buffer.asByteData().setUint32(17, e.ciphertextBytes, Endian.big)
        ..setRange(21, 53, e._digest);
  static ExperimentalPagedArchiveEntry _decode(Uint8List bytes) =>
      ExperimentalPagedArchiveEntry(
        kind: bytes[0],
        objectId: Uint8List.fromList(bytes.sublist(1, 17)),
        ciphertextBytes: ByteData.sublistView(bytes).getUint32(17, Endian.big),
        digest: Uint8List.fromList(bytes.sublist(21)),
      );
  static Uint8List _aad(Uint8List header, int group, int size) =>
      Uint8List.fromList([...header, ..._u32(group), ..._u32(size)]);

  /// Caller owns inventoryKey. Freeze bounded routing/list inputs before lazy I/O.
  static Stream<Uint8List> write({
    required SodiumSumo sodium,
    required SecureKey inventoryKey,
    required Uint8List vaultId,
    required Uint8List envelopeId,
    required Uint8List envelope,
    required Uint8List head,
    required List<ExperimentalPagedArchiveObject> objects,
    required void Function() checkActive,
  }) {
    checkActive();
    if (inventoryKey.length != 32 ||
        vaultId.length != 16 ||
        envelopeId.length != 16 ||
        envelope.length != 111 ||
        head.length != 129 ||
        objects.isEmpty ||
        objects.length > maxObjects)
      throw const FormatException('Paged archive write bounds');
    final header = Uint8List.fromList([
      ..._magic,
      ...vaultId,
      ...envelopeId,
      ...envelope,
      ...head,
      ..._u32(objects.length),
    ]);
    inspectHeader(header);
    final selected = List<ExperimentalPagedArchiveObject>.of(objects)
      ..sort((a, b) => _hex(a.entry._id).compareTo(_hex(b.entry._id)));
    String? previous;
    var total = 0, envelopes = 0;
    for (final object in selected) {
      final id = _hex(object.entry._id);
      if (previous != null && previous.compareTo(id) >= 0)
        throw const FormatException('Paged archive duplicate/order');
      previous = id;
      total += object.entry.ciphertextBytes;
      if (total > maxAggregateBytes)
        throw const FormatException('Paged archive aggregate bounds');
      if (id == _hex(envelopeId)) {
        if (object.entry.kind != 8 ||
            object.entry.ciphertextBytes != envelope.length ||
            !sodium.memcmp(
              object.entry._digest,
              sodium.crypto.genericHash.call(message: envelope, outLen: 32),
            ))
          throw const FormatException('Selected recovery descriptor differs');
        envelopes++;
      }
    }
    if (envelopes != 1)
      throw const FormatException('Selected recovery object missing');
    return _write(sodium, inventoryKey, header, selected, checkActive);
  }

  static Stream<Uint8List> _write(
    SodiumSumo sodium,
    SecureKey key,
    Uint8List header,
    List<ExperimentalPagedArchiveObject> objects,
    void Function() check,
  ) async* {
    check();
    yield Uint8List.fromList(header);
    for (
      var at = 0, group = 0;
      at < objects.length;
      at += groupEntries, group++
    ) {
      check();
      final end = (at + groupEntries).clamp(0, objects.length);
      final plain = Uint8List.fromList([
            for (final o in objects.sublist(at, end)) ..._encode(o.entry),
          ]),
          nonce = sodium.randombytes.buf(24);
      final size = plain.length + 16;
      late Uint8List cipher;
      try {
        cipher = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: plain,
          nonce: nonce,
          key: key,
          additionalData: _aad(header, group, size),
        );
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
      check();
      yield Uint8List.fromList([..._u32(size), ...nonce, ...cipher]);
      for (var n = at; n < end; n++) {
        final object = objects[n],
            hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
        var closed = false, seen = 0;
        try {
          await for (final chunk in object.openRead()) {
            check();
            if (chunk.isEmpty ||
                chunk.length > maxInputChunk ||
                seen + chunk.length > object.entry.ciphertextBytes)
              throw const FormatException('Paged archive object stream bounds');
            seen += chunk.length;
            final copy = Uint8List.fromList(chunk);
            hash.add(copy);
            yield copy;
          }
          final digest = await hash.close();
          closed = true;
          check();
          if (seen != object.entry.ciphertextBytes ||
              !sodium.memcmp(digest, object.entry._digest))
            throw const FormatException('Paged archive source differs');
        } finally {
          if (!closed) await hash.close();
        }
      }
    }
    check();
    yield Uint8List.fromList([
      ..._end,
      ...sodium.crypto.genericHash.call(message: header, outLen: 32),
    ]);
    check();
  }

  /// bootstrap authenticates recovery and lends an inventory key; codec never
  /// disposes it. Consumer success is not a complete dependency/restore proof.
  static Future<void> read({
    required SodiumSumo sodium,
    required Stream<Uint8List> archive,
    required Future<SecureKey> Function(ExperimentalPagedArchiveHeader)
    bootstrap,
    required ExperimentalPagedArchiveConsumer consume,
    required void Function() checkActive,
  }) async {
    final reader = _PagedArchiveInput(archive, checkActive);
    try {
      final header = inspectHeader(await reader.exact(headerBytes));
      final key = await bootstrap(header);
      checkActive();
      if (key.length != 32) throw ArgumentError('Paged inventory key bounds');
      String? previous;
      var total = 0, envelopes = 0;
      for (
        var at = 0, group = 0;
        at < header.objectCount;
        at += groupEntries, group++
      ) {
        final count = (header.objectCount - at).clamp(0, groupEntries),
            size = ByteData.sublistView(await reader.exact(4))
                .getUint32(0, Endian.big);
        if (size != count * _entryBytes + 16)
          throw const FormatException('Paged inventory group size');
        final nonce = await reader.exact(24), cipher = await reader.exact(size);
        checkActive();
        final plain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
          cipherText: cipher,
          nonce: nonce,
          key: key,
          additionalData: _aad(header._wire, group, size),
        );
        late List<ExperimentalPagedArchiveEntry> entries;
        try {
          if (plain.length != count * _entryBytes)
            throw const FormatException('Paged inventory plaintext bounds');
          entries = [
            for (var n = 0; n < count; n++)
              _decode(
                Uint8List.sublistView(
                  plain,
                  n * _entryBytes,
                  (n + 1) * _entryBytes,
                ),
              ),
          ];
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
        for (final entry in entries) {
          final id = _hex(entry._id);
          if (previous != null && previous.compareTo(id) >= 0)
            throw const FormatException('Paged archive duplicate/order');
          previous = id;
          total += entry.ciphertextBytes;
          if (total > maxAggregateBytes)
            throw const FormatException('Paged archive aggregate bounds');
          if (id == _hex(header.envelopeId)) {
            if (entry.kind != 8 ||
                entry.ciphertextBytes != 111 ||
                !sodium.memcmp(
                  entry._digest,
                  sodium.crypto.genericHash.call(
                    message: header.envelope,
                    outLen: 32,
                  ),
                ))
              throw const FormatException(
                'Selected recovery descriptor differs',
              );
            envelopes++;
          }
          final hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
          var consumed = 0, closed = false;
          Stream<Uint8List> object() async* {
            while (consumed < entry.ciphertextBytes) {
              final chunk = await reader.part(entry.ciphertextBytes - consumed);
              checkActive();
              consumed += chunk.length;
              hash.add(chunk);
              yield chunk;
            }
          }

          try {
            await consume(entry, object());
            checkActive();
            if (consumed != entry.ciphertextBytes)
              throw StateError('Paged archive object not consumed');
            final digest = await hash.close();
            closed = true;
            checkActive();
            if (!sodium.memcmp(digest, entry._digest))
              throw const FormatException(
                'Paged archive object digest differs',
              );
          } finally {
            if (!closed) await hash.close();
          }
        }
      }
      if (envelopes != 1)
        throw const FormatException('Selected recovery object missing');
      final terminal = await reader.exact(38),
          expected = Uint8List.fromList([
            ..._end,
            ...sodium.crypto.genericHash.call(
              message: header._wire,
              outLen: 32,
            ),
          ]);
      if (!sodium.memcmp(terminal, expected) || await reader.hasBytes())
        throw const FormatException('Paged archive completion/EOF');
      checkActive();
    } finally {
      await reader.close();
    }
  }
}

final class _PagedArchiveInput {
  _PagedArchiveInput(Stream<Uint8List> input, this.check)
    : _input = StreamIterator(input);
  final StreamIterator<Uint8List> _input;
  final void Function() check;
  Uint8List _chunk = Uint8List(0);
  int _offset = 0;
  Future<bool> hasBytes() async {
    check();
    if (_offset < _chunk.length) return true;
    if (!await _input.moveNext()) {
      check();
      return false;
    }
    check();
    if (_input.current.isEmpty || _input.current.length > 65536)
      throw const FormatException('Paged archive input chunk bounds');
    _chunk = Uint8List.fromList(_input.current);
    _offset = 0;
    return true;
  }

  Future<Uint8List> part(int max) async {
    if (!await hasBytes())
      throw const FormatException('Truncated paged archive');
    final count = max.clamp(0, _chunk.length - _offset);
    final out = Uint8List.fromList(_chunk.sublist(_offset, _offset + count));
    _offset += count;
    return out;
  }

  Future<Uint8List> exact(int count) async {
    if (count < 1 || count > 65536)
      throw const FormatException('Paged archive field bounds');
    final out = Uint8List(count);
    var at = 0;
    while (at < count) {
      final part = await this.part(count - at);
      out.setRange(at, at + part.length, part);
      at += part.length;
    }
    return out;
  }

  Future<void> close() => _input.cancel();
}
