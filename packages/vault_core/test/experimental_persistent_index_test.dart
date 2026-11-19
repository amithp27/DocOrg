import 'dart:convert';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_persistent_index.dart';

String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
Uint8List wire({
  int status = 0,
  bool more = false,
  List<(String, int, List<int>)> rows = const [],
}) {
  final out = BytesBuilder()..add([68, 83, 73, 82, 1, 2, status, more ? 1 : 0]);
  void n(int value, int size) {
    final d = ByteData(size);
    if (size == 8) {
      final bits = BigInt.from(value), mask = (BigInt.one << 32) - BigInt.one;
      d.setUint32(0, (bits & mask).toInt(), Endian.little);
      d.setUint32(4, ((bits >> 32) & mask).toInt(), Endian.little);
    } else if (size == 4)
      d.setUint32(0, value, Endian.little);
    else
      d.setUint16(0, value, Endian.little);
    out.add(d.buffer.asUint8List());
  }

  n(rows.length, 4);
  for (final row in rows) {
    final id = utf8.encode(row.$1);
    n(id.length, 2);
    out.add(id);
    n(row.$2, 8);
    n(row.$3.length, 4);
    out.add(row.$3);
  }
  return out.takeBytes();
}

ExperimentalIndexEntity record({
  String id = 'doc',
  int time = 42,
  Uint8List? payload,
  List<String> fields = const ['Name'],
  List<ExperimentalIndexLink> links = const [],
}) => ExperimentalIndexEntity(
  kind: ExperimentalIndexEntityKind.document,
  id: id,
  createdUs: time,
  type: 'custom',
  payload: payload ?? Uint8List.fromList([7]),
  fields: fields,
  links: links,
);
void main() {
  test('query and batch match independent Python struct little-endian wire vectors', () {
    // Independently generated with Python struct, not the production Dart writer.
    expect(
      hex(ExperimentalIndexCodec.query(ExperimentalIndexQuery())),
      '4453495801020000000100003200d007ffffffffffffffffffffffffffffffff000000000000000000000000000000000000',
    );
    expect(
      hex(ExperimentalIndexCodec.batch([record()])),
      '445349580101000001000000000300646f632a000000000000000600637573746f6d0100000007010004006e616d650000',
    );
  });
  test('normalization is Dart literal lowercase and preserves opaque original payload', () {
    final original = Uint8List.fromList(
      utf8.encode('Original NAME Malayalam മലയാളം 🧳'),
    );
    final item = record(
      payload: original,
      fields: [
        '  NAME % _ \u005c\u005c 🧳  ',
        'हिन्दी മലയാളം தமிழ் ಕನ್ನಡ অসমীয়া বাংলা ગુજરાતી اردو',
      ],
    );
    original.fillRange(0, original.length, 0);
    final bytes = ExperimentalIndexCodec.batch([item]);
    final contents = utf8.decode(bytes, allowMalformed: true);
    expect(contents, contains('Original NAME'));
    expect(contents, contains('name % _'));
    expect(contents, contains('हिन्दी'));
    expect(ExperimentalIndexQuery(text: '  NAME % _  ').text, 'name % _');
  });
  test('cookie binds exact vault/head/labels and owns its result', () {
    final vault = Uint8List(16)..[0] = 1,
        head = Uint8List(129)..[4] = 2,
        labels = Uint8List(32)..[0] = 4;
    final first = ExperimentalIndexCodec.cookie(
      vaultId: vault,
      head: head,
      labelRevision: labels,
    );
    head[12] = 1;
    final changed = ExperimentalIndexCodec.cookie(
      vaultId: vault,
      head: head,
      labelRevision: labels,
    );
    expect(first.length, 185);
    expect(first, isNot(changed));
    expect(first[24 + 12], 0);
    labels[0] = 5;
    expect(
      ExperimentalIndexCodec.cookie(
        vaultId: vault,
        head: head,
        labelRevision: labels,
      ),
      isNot(changed),
    );
  });
  test(
    'reply is ordered, cursor-bound, paged and owns returned payload bytes',
    () {
      final input = wire(
        more: true,
        rows: [
          ('b', 42, [7, 8]),
          ('a', 42, [9]),
        ],
      );
      final result = ExperimentalIndexCodec.reply(
        input,
        ExperimentalIndexQuery(after: ExperimentalIndexPosition(43, 'z')),
      );
      input.fillRange(0, input.length, 0);
      expect(result.status, 0);
      expect(result.more, true);
      expect(result.rows.map((r) => r.id), ['b', 'a']);
      final bytes = result.rows.first.payload;
      bytes[0] = 0;
      expect(result.rows.first.payload, [7, 8]);
      expect(result.rows.last.createdUs, 42);
      final older = ExperimentalIndexCodec.reply(
        wire(
          rows: [
            ('a', 1, [1]),
            ('b', 1, [2]),
            ('c', 2, [3]),
          ],
        ),
        ExperimentalIndexQuery(newest: false),
      );
      expect(older.rows, hasLength(3));
    },
  );
  for (final query in [
    ExperimentalIndexQuery(),
    ExperimentalIndexQuery(newest: false),
  ]) {
    test(
      'rejects repeated/out-of-order cursor rows newest=${query.newest}',
      () {
        expect(
          () => ExperimentalIndexCodec.reply(
            wire(
              rows: [
                ('a', 42, [7]),
                ('a', 42, [8]),
              ],
            ),
            query,
          ),
          throwsFormatException,
        );
        final rows = query.newest
            ? [
                ('a', 41, [7]),
                ('b', 42, [8]),
              ]
            : [
                ('b', 42, [7]),
                ('a', 41, [8]),
              ];
        expect(
          () => ExperimentalIndexCodec.reply(wire(rows: rows), query),
          throwsFormatException,
        );
      },
    );
  }
  test('all truncated reply boundaries and trailing data are refused', () {
    final good = wire(
      rows: [
        ('doc', 42, [1, 2, 3]),
      ],
    );
    for (var i = 0; i < good.length; i++)
      expect(
        () => ExperimentalIndexCodec.reply(
          Uint8List.sublistView(good, 0, i),
          ExperimentalIndexQuery(),
        ),
        throwsFormatException,
        reason: 'prefix $i',
      );
    expect(
      () => ExperimentalIndexCodec.reply(
        Uint8List.fromList([...good, 1]),
        ExperimentalIndexQuery(),
      ),
      throwsFormatException,
    );
  });
  test('failed results never contain provisional rows/more', () {
    for (var status = 1; status <= 7; status++) {
      expect(
        ExperimentalIndexCodec.reply(
          wire(status: status),
          ExperimentalIndexQuery(),
        ).rows,
        isEmpty,
      );
      expect(
        () => ExperimentalIndexCodec.reply(
          wire(
            status: status,
            rows: [
              ('doc', 42, [1]),
            ],
          ),
          ExperimentalIndexQuery(),
        ),
        throwsFormatException,
      );
      expect(
        () => ExperimentalIndexCodec.reply(
          wire(status: status, more: true),
          ExperimentalIndexQuery(),
        ),
        throwsFormatException,
      );
    }
    expect(
      () => ExperimentalIndexCodec.reply(
        wire(status: 8),
        ExperimentalIndexQuery(),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalIndexCodec.reply(
        wire(more: true),
        ExperimentalIndexQuery(),
      ),
      throwsFormatException,
    );
  });
  test('reply range, row count, identity and payload limits are enforced', () {
    expect(
      () => ExperimentalIndexCodec.reply(
        wire(
          rows: [
            ('doc', 41, [1]),
          ],
        ),
        ExperimentalIndexQuery(fromUs: 42),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalIndexCodec.reply(
        wire(
          rows: [
            ('doc', 42, [1]),
          ],
        ),
        ExperimentalIndexQuery(toUs: 42),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalIndexCodec.reply(
        wire(
          rows: [
            ('doc', 42, [1]),
          ],
        ),
        ExperimentalIndexQuery(after: ExperimentalIndexPosition(42, 'doc')),
      ),
      throwsFormatException,
    );
    expect(
      () => ExperimentalIndexCodec.reply(
        wire(
          rows: [
            ('a', 42, [1]),
            ('b', 41, [2]),
          ],
        ),
        ExperimentalIndexQuery(limit: 1),
      ),
      throwsFormatException,
    );
    for (final row in [
      ('', 42, [1]),
      ('unsafe/id', 42, [1]),
      ('doc', -1, [1]),
      ('doc', experimentalIndexMaxTimeUs + 1, [1]),
      ('doc', 42, <int>[]),
    ])
      expect(
        () => ExperimentalIndexCodec.reply(
          wire(rows: [row]),
          ExperimentalIndexQuery(),
        ),
        throwsFormatException,
      );
  });
  test('rejects invalid Unicode, timestamps and bounded record structures', () {
    for (final field in [
      'bad\u0000text',
      String.fromCharCode(0xd800),
      'x' * 4097,
    ])
      expect(() => record(fields: [field]), throwsArgumentError);
    for (final id in ['', '../escape', '🧳'])
      expect(() => record(id: id), throwsArgumentError);
    for (final time in [-1, experimentalIndexMaxTimeUs + 1])
      expect(() => record(time: time), throwsArgumentError);
    expect(() => record(payload: Uint8List(0)), throwsArgumentError);
    expect(() => record(payload: Uint8List(12289)), throwsArgumentError);
    expect(() => record(fields: List.filled(33, 'x')), throwsArgumentError);
    final link = ExperimentalIndexLink(
      ExperimentalIndexEntityKind.member,
      'self',
    );
    expect(() => record(links: [link, link]), throwsArgumentError);
    expect(
      () => ExperimentalIndexLink(ExperimentalIndexEntityKind.document, 'doc'),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalIndexCodec.batch(List.filled(129, record())),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalIndexCodec.batch(
        List.generate(128, (i) => record(id: 'd$i', payload: Uint8List(12288))),
      ),
      throwsArgumentError,
    );
  });
  test('literal control characters retain portable field/query semantics', () {
    for (final value in ['a\nb', 'a\tb', 'a\u0001b', 'a\u007fb']) {
      final batch = ExperimentalIndexCodec.batch([
        record(fields: [value]),
      ]);
      expect(utf8.decode(batch, allowMalformed: true), contains(value));
      final query = ExperimentalIndexCodec.query(
        ExperimentalIndexQuery(text: value),
      );
      expect(utf8.decode(query, allowMalformed: true), contains(value));
    }
  });
  test('query has finite bounds on both platforms', () {
    for (final limit in [0, 201])
      expect(() => ExperimentalIndexQuery(limit: limit), throwsArgumentError);
    for (final ms in [0, 2001])
      expect(() => ExperimentalIndexQuery(deadlineMs: ms), throwsArgumentError);
    expect(() => ExperimentalIndexQuery(text: 'x' * 1025), throwsArgumentError);
    expect(
      () => ExperimentalIndexQuery(fromUs: 42, toUs: 42),
      throwsArgumentError,
    );
  });
}
