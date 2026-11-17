import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_paged_manifest.dart';

Uint8List id(int n) {
  final value = Uint8List(16);
  ByteData.sublistView(value).setUint32(12, n, Endian.big);
  return value;
}

ExperimentalPagedReference ref(
  int object,
  int start,
  int end,
  int count, {
  ExperimentalPagedObjectKind kind = ExperimentalPagedObjectKind.records,
}) => ExperimentalPagedReference(
  kind: kind,
  objectId: id(object),
  ciphertextBytes: 100,
  digest: Uint8List(32),
  recordCount: count,
  firstRecordId: kind.wire < 4 ? id(start) : null,
  lastRecordId: kind.wire < 4 ? id(end) : null,
);
ExperimentalPagedManifest root(
  List<ExperimentalPagedReference> refs,
  int count, {
  Uint8List? parent,
  DateTime? time,
}) => ExperimentalPagedManifest.root(
  snapshotId: id(999999),
  createdAtUtc: time ?? DateTime.utc(2026, 11, 17),
  recordCount: count,
  references: refs,
  parentHead: parent,
);
String hex(Uint8List bytes) =>
    bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('branch canonical bytes match independent big-endian fixture', () {
    final bytes = ExperimentalPagedManifest.branch(
      recordCount: 1,
      references: [ref(1, 2, 2, 1)],
    ).encode();
    expect(
      hex(bytes),
      '44535042010000000100010300000000000000000000000000000001000000640000000000000000000000000000000000000000000000000000000000000000000000010000000000000000000000000000000200000000000000000000000000000002',
    );
    expect(ExperimentalPagedManifest.decode(bytes).encode(), bytes);
  });

  test('root supports hierarchical declarations and metadata without flat catalog limit', () {
    final value = root([
      ref(1001, 1, 50000, 50000, kind: ExperimentalPagedObjectKind.branch),
      ref(1002, 50001, 100000, 50000, kind: ExperimentalPagedObjectKind.branch),
      ref(1003, 0, 0, 0, kind: ExperimentalPagedObjectKind.household),
      ref(1004, 0, 0, 0, kind: ExperimentalPagedObjectKind.trips),
      ref(1005, 0, 0, 0, kind: ExperimentalPagedObjectKind.recovery),
    ], 100000);
    final decoded = ExperimentalPagedManifest.decode(value.encode());
    expect(decoded.recordCount, 100000);
    expect(decoded.references.length, 5);
    expect(decoded.encode(), value.encode());
    // Declarations alone do not prove that any referenced object exists.
  });

  test('each branch is bounded, including count and encoded size', () {
    final refs = [
      for (var i = 0; i < 512; i++)
        ref(1000 + i, i * 128 + 1, (i + 1) * 128, 128),
    ];
    final value = ExperimentalPagedManifest.branch(
      recordCount: 65536,
      references: refs,
    );
    expect(value.encode().length, 11 + 512 * 89);
    expect(ExperimentalPagedManifest.decode(value.encode()).recordCount, 65536);
    expect(
      () => ExperimentalPagedManifest.branch(
        recordCount: 65537,
        references: [...refs, ref(9999, 65537, 65537, 1)],
      ),
      throwsArgumentError,
    );
    expect(() => ref(1, 1, 129, 129), throwsArgumentError);
  });

  test(
    'empty root is explicit; empty branch cannot masquerade as stored data',
    () {
      expect(
        ExperimentalPagedManifest.decode(root([], 0).encode()).recordCount,
        0,
      );
      expect(
        () => ExperimentalPagedManifest.branch(recordCount: 0, references: []),
        throwsArgumentError,
      );
    },
  );

  test('reference ownership is immutable and input arrays cannot mutate a manifest', () {
    final identity = id(10), digest = Uint8List(32), first = id(20);
    final entry = ExperimentalPagedReference(
      kind: ExperimentalPagedObjectKind.records,
      objectId: identity,
      ciphertextBytes: 100,
      digest: digest,
      recordCount: 1,
      firstRecordId: first,
      lastRecordId: first,
    );
    final refs = [entry];
    final value = ExperimentalPagedManifest.branch(
      recordCount: 1,
      references: refs,
    );
    final before = value.encode();
    identity[15] = 50;
    digest[0] = 99;
    first[15] = 51;
    refs.clear();
    entry.objectId[0] = 99;
    entry.digest[0] = 99;
    entry.firstRecordId[0] = 99;
    expect(value.encode(), before);
    expect(() => value.references.clear(), throwsUnsupportedError);
  });

  test('parent format is recognized without asserting parent authenticity', () {
    for (final version in [1, 2]) {
      final parent = Uint8List(129)
        ..setRange(0, 5, [0x44, 0x53, 0x57, 0x48, version]);
      final value = root([], 0, parent: parent), before = value.encode();
      parent[0] = 0;
      value.parentHead![0] = 0;
      expect(ExperimentalPagedManifest.decode(before).parentHead!.length, 129);
      expect(value.encode(), before);
    }
    expect(() => root([], 0, parent: Uint8List(129)), throwsArgumentError);
    expect(() => root([], 0, parent: Uint8List(128)), throwsArgumentError);
  });

  test('counts, duplicate identities, overlapping ranges and reference order refuse', () {
    expect(
      () =>
          root([ref(1, 1, 2, 2, kind: ExperimentalPagedObjectKind.branch)], 1),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPagedManifest.branch(
        recordCount: 2,
        references: [ref(1, 1, 1, 1), ref(1, 2, 2, 1)],
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalPagedManifest.branch(
        recordCount: 4,
        references: [ref(1, 1, 3, 2), ref(2, 3, 4, 2)],
      ),
      throwsArgumentError,
    );
    expect(
      () => root([
        ref(1, 0, 0, 0, kind: ExperimentalPagedObjectKind.recovery),
        ref(2, 0, 0, 0, kind: ExperimentalPagedObjectKind.household),
      ], 0),
      throwsArgumentError,
    );
    expect(() => root([ref(1, 1, 1, 1)], 1), throwsArgumentError);
    expect(
      () => root([
        ref(999999, 1, 1, 1, kind: ExperimentalPagedObjectKind.branch),
      ], 1),
      throwsArgumentError,
    );
  });

  test('every truncation and trailing data refuses rather than yielding partial root', () {
    final bytes = root([
      ref(1, 1, 2, 2, kind: ExperimentalPagedObjectKind.branch),
    ], 2).encode();
    for (var n = 0; n < bytes.length; n++) {
      expect(
        () => ExperimentalPagedManifest.decode(
          Uint8List.sublistView(bytes, 0, n),
        ),
        throwsFormatException,
        reason: 'prefix$n',
      );
    }
    expect(
      () => ExperimentalPagedManifest.decode(Uint8List.fromList([...bytes, 0])),
      throwsFormatException,
    );
  });

  test('malformed public fields fail with bounded generic errors', () {
    final bytes = root([
      ref(1, 1, 1, 1, kind: ExperimentalPagedObjectKind.branch),
    ], 1).encode();
    for (final offset in [0, 3, 4, 37]) {
      final changed = Uint8List.fromList(bytes)..[offset] = 255;
      expect(
        () => ExperimentalPagedManifest.decode(changed),
        throwsFormatException,
      );
    }
    final oversized = Uint8List.fromList(bytes);
    ByteData.sublistView(oversized).setUint32(31, 100001, Endian.big);
    expect(
      () => ExperimentalPagedManifest.decode(oversized),
      throwsFormatException,
    );
    expect(
      () => ExperimentalPagedManifest.decode(Uint8List(65536)),
      throwsFormatException,
    );
  });

  test('reference scalar and fixed-width bounds refuse before encoding', () {
    ExperimentalPagedReference entry({
      int size = 100,
      int count = 1,
      Uint8List? digest,
    }) => ExperimentalPagedReference(
      kind: ExperimentalPagedObjectKind.records,
      objectId: id(1),
      ciphertextBytes: size,
      digest: digest ?? Uint8List(32),
      recordCount: count,
      firstRecordId: id(2),
      lastRecordId: id(2),
    );
    expect(entry(size: 1).ciphertextBytes, 1);
    expect(entry(size: 65536 + 128).ciphertextBytes, 65536 + 128);
    for (final size in [0, -1, 65536 + 129]) {
      expect(() => entry(size: size), throwsArgumentError);
    }
    expect(() => entry(digest: Uint8List(31)), throwsArgumentError);
    expect(() => entry(digest: Uint8List(33)), throwsArgumentError);
    expect(() => entry(count: 0), throwsArgumentError);
    expect(() => entry(count: 2), throwsArgumentError);
    expect(
      () => ExperimentalPagedReference(
        kind: ExperimentalPagedObjectKind.household,
        objectId: id(1),
        ciphertextBytes: 100,
        digest: Uint8List(32),
        recordCount: 1,
      ),
      throwsArgumentError,
    );
  });

  test('timestamp extremes use portable exact integers and reject oversized values', () {
    for (final ms in [0, 4294967295, 4294967296, 253402300799999]) {
      final value = root(
        [],
        0,
        time: DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true),
      );
      expect(
        ExperimentalPagedManifest.decode(value.encode())
            .createdAtUtc!
            .millisecondsSinceEpoch,
        ms,
      );
    }
    final malformed = root([], 0).encode();
    ByteData.sublistView(malformed).setUint32(21, 0xffffffff, Endian.big);
    expect(
      () => ExperimentalPagedManifest.decode(malformed),
      throwsFormatException,
    );
  });
}
