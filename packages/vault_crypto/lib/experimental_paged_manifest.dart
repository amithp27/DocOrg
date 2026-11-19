/// Generated-only canonical manifest contract for authoritative paging.
/// These bytes MUST be encrypted/authenticated by the owning vault session.
/// Parsing a manifest grants neither publication nor backup-completeness proof.
library;

import 'dart:typed_data';

const _maxRecords = 100000;
const _maxReferences = 512;
const _maxLeafRecords = 128;
const _maxMetadataCiphertext = 65536 + 128;
const _maxTime = 253402300799999;

Uint8List _copyPagedId(Uint8List value) {
  if (value.length != 16 || value.every((v) => v == 0)) {
    throw ArgumentError('Invalid paged identity');
  }
  return Uint8List.fromList(value);
}

Uint8List _fixed(Uint8List value, int length) {
  if (value.length != length) throw ArgumentError('Invalid paged field length');
  return Uint8List.fromList(value);
}

List<ExperimentalPagedReference> _boundedReferences(
  List<ExperimentalPagedReference> values,
) {
  if (values.length > _maxReferences)
    throw ArgumentError('Paged reference limit');
  return List.unmodifiable(values);
}

int _compare(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return a[i].compareTo(b[i]);
  }
  return 0;
}

String _hex(Uint8List a) =>
    a.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

/// Explicit wire values, never enum.index. Metadata has no record-ID range.
enum ExperimentalPagedObjectKind {
  branch(2),
  records(3),
  household(4),
  trips(5),
  recovery(6);

  const ExperimentalPagedObjectKind(this.wire);
  final int wire;
}

final class ExperimentalPagedReference {
  ExperimentalPagedReference({
    required this.kind,
    required Uint8List objectId,
    required this.ciphertextBytes,
    required Uint8List digest,
    required this.recordCount,
    Uint8List? firstRecordId,
    Uint8List? lastRecordId,
  }) : _id = _copyPagedId(objectId),
       _digest = _fixed(digest, 32),
       _first = _fixed(firstRecordId ?? Uint8List(16), 16),
       _last = _fixed(lastRecordId ?? Uint8List(16), 16) {
    if (digest.length != 32 ||
        ciphertextBytes < 1 ||
        ciphertextBytes > _maxMetadataCiphertext ||
        _first.length != 16 ||
        _last.length != 16) {
      throw ArgumentError('Invalid paged reference bounds');
    }
    final ranged =
        kind == ExperimentalPagedObjectKind.branch ||
        kind == ExperimentalPagedObjectKind.records;
    if (ranged) {
      if (recordCount < 1 ||
          recordCount >
              (kind == ExperimentalPagedObjectKind.records
                  ? _maxLeafRecords
                  : _maxLeafRecords * _maxReferences) ||
          _first.every((v) => v == 0) ||
          _last.every((v) => v == 0) ||
          _compare(_first, _last) > 0 ||
          ((recordCount == 1) != (_compare(_first, _last) == 0))) {
        throw ArgumentError('Invalid paged record range');
      }
    } else if (recordCount != 0 ||
        _first.any((v) => v != 0) ||
        _last.any((v) => v != 0)) {
      throw ArgumentError('Metadata cannot claim a document range');
    }
  }
  final ExperimentalPagedObjectKind kind;
  final Uint8List _id, _digest, _first, _last;
  final int ciphertextBytes, recordCount;
  Uint8List get objectId => Uint8List.fromList(_id);
  Uint8List get digest => Uint8List.fromList(_digest);
  Uint8List get firstRecordId => Uint8List.fromList(_first);
  Uint8List get lastRecordId => Uint8List.fromList(_last);
}

/// Root names branch pages; a branch names record pages. Hierarchical references
/// keep each manifest bounded without constraining the wallet to one64KiB blob.
/// Counts/ranges remain declarations until the entire closure is authenticated.
final class ExperimentalPagedManifest {
  ExperimentalPagedManifest.root({
    required Uint8List snapshotId,
    required this.createdAtUtc,
    required this.recordCount,
    required List<ExperimentalPagedReference> references,
    Uint8List? parentHead,
  }) : isRoot = true,
       _snapshot = _copyPagedId(snapshotId),
       _parent = parentHead == null ? null : Uint8List.fromList(parentHead),
       references = _boundedReferences(references) {
    _validate();
  }

  ExperimentalPagedManifest.branch({
    required this.recordCount,
    required List<ExperimentalPagedReference> references,
  }) : isRoot = false,
       _snapshot = null,
       _parent = null,
       createdAtUtc = null,
       references = _boundedReferences(references) {
    _validate();
  }

  final bool isRoot;
  final Uint8List? _snapshot, _parent;
  final DateTime? createdAtUtc;
  final int recordCount;
  final List<ExperimentalPagedReference> references;
  Uint8List? get snapshotId =>
      _snapshot == null ? null : Uint8List.fromList(_snapshot);
  Uint8List? get parentHead =>
      _parent == null ? null : Uint8List.fromList(_parent);
  static const referenceBytes = 89;
  static const maxReferences = _maxReferences;
  static const maxRecords = _maxRecords;

  /// Operational iterative traversal budget; legacy snapshot limits stay intact.
  static const maxHistorySnapshots = 100000;

  void _validate() {
    if (recordCount < 0 ||
        recordCount > _maxRecords ||
        references.length > _maxReferences ||
        (!isRoot && (recordCount == 0 || references.isEmpty))) {
      throw ArgumentError('Paged manifest resource bounds');
    }
    if (isRoot &&
        (createdAtUtc == null ||
            !createdAtUtc!.isUtc ||
            createdAtUtc!.millisecondsSinceEpoch < 0 ||
            createdAtUtc!.millisecondsSinceEpoch > _maxTime)) {
      throw ArgumentError('Paged snapshot timestamp bounds');
    }
    final parent = _parent;
    if (parent != null &&
        (parent.length != 129 ||
            parent[0] != 0x44 ||
            parent[1] != 0x53 ||
            parent[2] != 0x57 ||
            parent[3] != 0x48 ||
            (parent[4] != 1 && parent[4] != 2))) {
      throw ArgumentError('Paged parent format; authentication still required');
    }
    final ids = <String>{};
    var count = 0, lastMetadata = 0;
    Uint8List? previousLast;
    for (final ref in references) {
      if (!ids.add(_hex(ref._id)) ||
          (_snapshot != null && _compare(ref._id, _snapshot) == 0)) {
        throw ArgumentError('Duplicate paged identity');
      }
      final ranged =
          ref.kind ==
          (isRoot
              ? ExperimentalPagedObjectKind.branch
              : ExperimentalPagedObjectKind.records);
      if (ranged) {
        if (lastMetadata != 0 ||
            (previousLast != null && _compare(previousLast, ref._first) >= 0)) {
          throw ArgumentError('Unordered or overlapping paged ranges');
        }
        previousLast = ref._last;
        count += ref.recordCount;
      } else {
        if (!isRoot || ref.kind.wire < 4 || ref.kind.wire <= lastMetadata) {
          throw ArgumentError('Invalid paged reference kind/order');
        }
        lastMetadata = ref.kind.wire;
      }
    }
    if (count != recordCount)
      throw ArgumentError('Paged manifest count mismatch');
  }

  Uint8List encode() {
    final length =
        (isRoot ? 37 + (_parent?.length ?? 0) : 11) +
        references.length * referenceBytes;
    final bytes = Uint8List(length);
    final data = ByteData.sublistView(bytes);
    var at = 0;
    void put(Uint8List value) {
      bytes.setRange(at, at + value.length, value);
      at += value.length;
    }

    void u8(int v) {
      bytes[at++] = v;
    }

    void u16(int v) {
      data.setUint16(at, v, Endian.big);
      at += 2;
    }

    void u32(int v) {
      data.setUint32(at, v, Endian.big);
      at += 4;
    }

    put(
      Uint8List.fromList(
        isRoot ? [0x44, 0x53, 0x50, 0x4d, 1] : [0x44, 0x53, 0x50, 0x42, 1],
      ),
    );
    if (isRoot) {
      put(_snapshot!);
      final ms = createdAtUtc!.millisecondsSinceEpoch;
      u32(ms ~/ 4294967296);
      u32(ms % 4294967296);
      u16(_parent?.length ?? 0);
      if (_parent != null) put(_parent);
    }
    u32(recordCount);
    u16(references.length);
    for (final ref in references) {
      u8(ref.kind.wire);
      put(ref._id);
      u32(ref.ciphertextBytes);
      put(ref._digest);
      u32(ref.recordCount);
      put(ref._first);
      put(ref._last);
    }
    return bytes;
  }

  static ExperimentalPagedManifest decode(Uint8List encoded) {
    if (encoded.length < 11 ||
        encoded.length > 37 + 129 + _maxReferences * referenceBytes) {
      throw const FormatException('Paged manifest bounds');
    }
    final input = Uint8List.fromList(encoded);
    final data = ByteData.sublistView(input);
    var at = 0;
    Uint8List take(int length) {
      if (length < 0 || at + length > input.length)
        throw const FormatException('Truncated paged manifest');
      final value = Uint8List.fromList(input.sublist(at, at + length));
      at += length;
      return value;
    }

    void need(int n) {
      if (at + n > input.length)
        throw const FormatException('Truncated paged manifest');
    }

    int u8() {
      need(1);
      return input[at++];
    }

    int u16() {
      need(2);
      final value = data.getUint16(at, Endian.big);
      at += 2;
      return value;
    }

    int u32() {
      need(4);
      final value = data.getUint32(at, Endian.big);
      at += 4;
      return value;
    }

    try {
      if (u8() != 0x44 || u8() != 0x53 || u8() != 0x50)
        throw const FormatException('Paged manifest magic');
      final type = u8();
      if ((type != 0x4d && type != 0x42) || u8() != 1)
        throw const FormatException('Paged manifest version');
      final root = type == 0x4d;
      Uint8List? snapshot, parent;
      DateTime? time;
      if (root) {
        snapshot = take(16);
        final high = u32(), low = u32();
        if (high > _maxTime ~/ 4294967296)
          throw const FormatException('Paged timestamp bounds');
        final ms = high * 4294967296 + low;
        if (ms > _maxTime)
          throw const FormatException('Paged timestamp bounds');
        time = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
        final length = u16();
        if (length != 0 && length != 129)
          throw const FormatException('Paged parent bounds');
        if (length != 0) parent = take(length);
      }
      final count = u32(), size = u16();
      if (size > _maxReferences || at + size * referenceBytes != input.length)
        throw const FormatException('Paged reference bounds');
      final refs = <ExperimentalPagedReference>[];
      for (var i = 0; i < size; i++) {
        final wire = u8();
        final kind = ExperimentalPagedObjectKind.values.where(
          (k) => k.wire == wire,
        );
        if (kind.isEmpty) throw const FormatException('Paged reference kind');
        refs.add(
          ExperimentalPagedReference(
            kind: kind.single,
            objectId: take(16),
            ciphertextBytes: u32(),
            digest: take(32),
            recordCount: u32(),
            firstRecordId: take(16),
            lastRecordId: take(16),
          ),
        );
      }
      return root
          ? ExperimentalPagedManifest.root(
              snapshotId: snapshot!,
              createdAtUtc: time!,
              recordCount: count,
              references: refs,
              parentHead: parent,
            )
          : ExperimentalPagedManifest.branch(
              recordCount: count,
              references: refs,
            );
    } on ArgumentError {
      throw const FormatException('Invalid paged manifest fields');
    }
  }
}
