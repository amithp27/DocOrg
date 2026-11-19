/// Byte preservation for a future migration, NOT a backup or migration proof.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_backup_inventory.dart';
import 'experimental_wallet_catalog.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// A canonical opaque object, including unreferenced/unknown objects. Zero-byte
/// interrupted objects are preserved too; their presence grants no validity.
final class ExperimentalPreservationObject {
  ExperimentalPreservationObject({required Uint8List id, required this.length})
    : _id = Uint8List.fromList(id) {
    if (id.length != 16 ||
        id.every((b) => b == 0) ||
        length < 0 ||
        length > ExperimentalBackupInventory.maxObjectBytes)
      throw ArgumentError('Preservation object bounds');
  }
  final Uint8List _id;
  final int length;
  Uint8List get id => Uint8List.fromList(_id);
}

/// Adapter must enumerate ALL opaque objects under an exact immutable private
/// process lease, never filter by the active catalog or silently skip unknown
/// files. Unsupported filenames/links/directories must refuse migration. Scope
/// identity is a stable opaque lease namespace, not a path or authenticity proof.
abstract interface class ExperimentalPreservationSource {
  Object get storageScope;
  void Function()? get onRevoked;
  set onRevoked(void Function()? callback);
  Stream<ExperimentalPreservationObject> enumerateObjects();
  Stream<Uint8List> readObject(Uint8List id);
  Future<Uint8List?> readHead();
}

/// Borrowed isolated private destination; immutable create and exact readback.
/// No delete, overwrite, head/enrollment publication or external export methods.
/// Even a failed/uncertain creation must retain its bytes for reconciliation.
abstract interface class ExperimentalPreservationTarget {
  Object get storageScope;
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes);
  Stream<Uint8List> readObject(Uint8List id);
}

final class ExperimentalPreservedObject {
  ExperimentalPreservedObject._(this.object, Uint8List digest)
    : _digest = Uint8List.fromList(digest);
  final ExperimentalPreservationObject object;
  final Uint8List _digest;
  Uint8List get digest => Uint8List.fromList(_digest);
}

/// Evidence of exact opaque bytes copied/read back through the supplied ports.
/// It does not authenticate a wallet, establish missing legacy history, prove
/// native enumeration completeness/durability or authorize any publication.
final class ExperimentalPreservationCopyReceipt {
  ExperimentalPreservationCopyReceipt._(
    Uint8List head,
    this.objects,
    this.bytes,
  ) : _head = Uint8List.fromList(head);
  final Uint8List _head;
  Uint8List get sourceHead => Uint8List.fromList(_head);
  final List<ExperimentalPreservedObject> objects;
  final int bytes;
}

/// Caller owns both leases and must join/release them before migration proceeds.
/// Source head must already have been reviewed/authenticated by that caller.
/// This component deliberately accepts unknown bytes without decrypting them and
/// never claims a usable new wallet or a complete backup. On any failure, keep
/// originals and partial destination; do not automatically retry into it.
Future<ExperimentalPreservationCopyReceipt>
copyExperimentalPreservationObjects({
  required SodiumSumo sodium,
  required ExperimentalPreservationSource source,
  required ExperimentalPreservationTarget target,
  required Uint8List expectedHead,
  required void Function() checkActive,
  int objectLimit = 4096,
}) async {
  if (objectLimit < 1 || objectLimit > 100000)
    throw ArgumentError('Preservation object budget');
  final maxObjects = objectLimit;
  const maxBytes = 8 * 1024 * 1024 * 1024;
  final head = Uint8List.fromList(expectedHead);
  if (head.length != ExperimentalWalletCatalogSession.headBytes ||
      identical(source, target) ||
      identical(source.storageScope, target.storageScope))
    throw ArgumentError(
      'Preservation requires distinct bounded private stores',
    );
  var active = true;
  final previous = source.onRevoked;
  void check() {
    checkActive();
    if (!active) throw StateError('Preservation copy revoked');
  }

  void revoke() {
    active = false;
    previous?.call();
  }

  Future<void> pin() async {
    check();
    final actual = await source.readHead();
    check();
    if (actual == null || !sodium.memcmp(actual, head))
      throw StateError('Preservation source changed');
  }

  Future<List<ExperimentalPreservationObject>> enumerate() async {
    final entries = <ExperimentalPreservationObject>[], ids = <String>{};
    var total = 0;
    check();
    await for (final entry in source.enumerateObjects()) {
      check();
      if (entries.length >= maxObjects || !ids.add(_hex(entry._id)))
        throw const FormatException(
          'Preservation enumeration bounds/duplicate',
        );
      total += entry.length;
      if (total > maxBytes)
        throw const FormatException('Preservation byte budget');
      entries.add(entry);
    }
    check();
    if (entries.isEmpty) throw const FormatException('Missing source objects');
    entries.sort((a, b) => _hex(a._id).compareTo(_hex(b._id)));
    return entries;
  }

  Future<Uint8List> hashRead(Stream<Uint8List> stream, int expected) async {
    final hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
    var closeAttempted = false, seen = 0;
    try {
      await for (final part in stream) {
        check();
        if (part.isEmpty ||
            part.length > 65536 ||
            seen + part.length > expected)
          throw const FormatException('Preservation readback bounds');
        seen += part.length;
        hash.add(part);
      }
      check();
      if (seen != expected)
        throw const FormatException('Preservation readback EOF');
      closeAttempted = true;
      return await hash.close();
    } finally {
      // Pinned hash consumers finalize/free once, including failed input. No
      // root/content key is allocated or held across these awaits.
      if (!closeAttempted) await hash.close();
    }
  }

  try {
    source.onRevoked = revoke;
    await pin();
    final entries = await enumerate();
    await pin();
    final copied = <ExperimentalPreservedObject>[];
    var total = 0;
    for (final entry in entries) {
      await pin();
      final hash = sodium.crypto.genericHash.createConsumer(outLen: 32);
      var closeAttempted = false, ended = false, seen = 0;
      Stream<Uint8List> copying() async* {
        check();
        await for (final part in source.readObject(entry.id)) {
          check();
          if (part.isEmpty ||
              part.length > 65536 ||
              seen + part.length > entry.length)
            throw const FormatException('Preservation source bounds');
          seen += part.length;
          // Own the frame across the destination await; source buffers may be
          // reused after its yield resumes. No whole-object allocation.
          final owned = Uint8List.fromList(part);
          hash.add(owned);
          yield owned;
          check();
        }
        check();
        if (seen != entry.length)
          throw const FormatException('Preservation source EOF');
        ended = true;
      }

      late Uint8List digest;
      try {
        await target.installObject(entry.id, copying());
        check();
        if (!ended)
          throw StateError('Preservation destination did not join source');
        closeAttempted = true;
        digest = await hash.close();
      } finally {
        if (!closeAttempted) await hash.close();
      }
      check();
      final actual = await hashRead(target.readObject(entry.id), entry.length);
      check();
      if (!sodium.memcmp(digest, actual))
        throw const FormatException('Preservation readback mismatch');
      copied.add(ExperimentalPreservedObject._(entry, digest));
      total += entry.length;
    }
    final after = await enumerate();
    if (after.length != entries.length)
      throw StateError('Preservation namespace changed');
    for (var i = 0; i < entries.length; i++) {
      if (after[i].length != entries[i].length ||
          !sodium.memcmp(after[i]._id, entries[i]._id))
        throw StateError('Preservation namespace changed');
    }
    await pin();
    return ExperimentalPreservationCopyReceipt._(
      head,
      List.unmodifiable(copied),
      total,
    );
  } finally {
    active = false;
    if (identical(source.onRevoked, revoke)) source.onRevoked = previous;
  }
}
