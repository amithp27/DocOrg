import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/vault_core.dart';

ExperimentalMetadataRecord record(
  String id, {
  int day = 1,
  String name = 'Policy',
  Set<String> owners = const {'a'},
  ExperimentalDocumentKind kind = ExperimentalDocumentKind.insurance,
  Iterable<String> aliases = const [],
}) => ExperimentalMetadataRecord(
  document: ExperimentalDocumentDraft(
    id: id,
    kind: kind,
    name: name,
    personIds: owners,
  ),
  createdAtUtc: DateTime.utc(2026, 1, day),
  typeLabel: kind.name,
  typeSearchAliases: aliases,
);

void main() {
  late OperationEpoch epoch;
  late ExperimentalMetadataIndex index;
  setUp(() {
    epoch = OperationEpoch();
    index = ExperimentalMetadataIndex(epoch);
    index.setPerson('a', 'Asha');
    index.setPerson('b', 'Ravi');
  });
  tearDown(() => index.close());
  test(
    'localized aliases keep name/type, ordering and family intersections',
    () {
      final aliases = ['बीमा', 'ഇൻഷുറൻസ്'];
      final shared = record('shared', owners: {'a', 'b'}, aliases: aliases);
      aliases.clear();
      index.upsert(shared);
      index.upsert(record('later', day: 2));
      expect(shared.typeLabel, 'insurance');
      expect(shared.document.name, 'Policy');
      for (final query in ['बीमा', 'ഇൻഷുറൻസ്']) {
        expect(
          index.search(query: query, personId: 'b').records.single.document.id,
          'shared',
        );
        expect(
          index
              .search(query: query, kind: ExperimentalDocumentKind.passport)
              .records,
          isEmpty,
        );
      }
      expect(
        index.search(query: 'insurance').records.map((r) => r.document.id),
        ['later', 'shared'],
      );
      final cursor = index.search(limit: 1).next!;
      index.upsert(record('shared', owners: {'a', 'b'}));
      expect(index.search(query: 'बीमा').records, isEmpty);
      expect(() => index.search(cursor: cursor), throwsStateError);
      expect(() => shared.typeSearchAliases.add('new'), throwsUnsupportedError);
    },
  );

  test('alias count, empty/control text and length are bounded', () {
    for (final aliases in [
      List.filled(9, 'alias'),
      [''],
      ['a\nb'],
      ['x' * 257],
    ]) {
      expect(() => record('bad', aliases: aliases), throwsArgumentError);
    }
    final good = record('good', aliases: List.generate(8, (i) => 'alias $i'));
    index.upsert(good);
    expect(index.search(query: 'alias 7').records.single.document.id, 'good');
    epoch.invalidate();
    expect(() => index.search(query: 'alias'), throwsStateError);
  });
  test('sub-millisecond timestamps sort before the ID tie breaker', () {
    final earlier = record('z');
    final later = ExperimentalMetadataRecord(
      document: record('a').document,
      createdAtUtc: earlier.createdAtUtc.add(const Duration(microseconds: 1)),
      typeLabel: 'Insurance',
    );
    index.upsert(earlier);
    index.upsert(later);
    expect(index.search().records.map((r) => r.document.id), ['a', 'z']);
  });
  test('cursor paging sorts UTC then ID in both directions', () {
    for (final r in [record('b'), record('a'), record('c', day: 2)]) {
      index.upsert(r);
    }
    for (final newest in [true, false]) {
      final ids = <String>[];
      ExperimentalMetadataCursor? cursor;
      do {
        final page = index.search(
          limit: 1,
          newestFirst: newest,
          cursor: cursor,
        );
        ids.addAll(page.records.map((r) => r.document.id));
        cursor = page.next;
      } while (cursor != null);
      expect(ids, newest ? ['c', 'b', 'a'] : ['a', 'b', 'c']);
    }
  });
  test('empty bounded pages continue until a rare match is found', () {
    for (var i = 0; i < 10; i++) {
      index.upsert(record('$i', name: i == 0 ? 'Rare' : 'Other'));
    }
    var page = index.search(query: 'rare', scanBudget: 2);
    expect(page.records, isEmpty);
    expect(page.next, isNotNull);
    var scanned = page.scanned;
    while (page.next != null) {
      page = index.search(query: 'rare', scanBudget: 2, cursor: page.next);
      expect(page.scanned, lessThanOrEqualTo(2));
      scanned += page.scanned;
    }
    expect(scanned, 10);
    expect(page.records.single.document.id, '0');
  });
  test(
    'shared ownership, person rename, type intersections and index updates',
    () {
      index.upsert(record('shared', owners: {'a', 'b'}));
      index.upsert(record('id', kind: ExperimentalDocumentKind.passport));
      expect(index.search(query: 'Ravi').records.single.document.id, 'shared');
      expect(
        index
            .search(personId: 'b', kind: ExperimentalDocumentKind.passport)
            .records,
        isEmpty,
      );
      expect(
        index
            .search(personId: 'a', kind: ExperimentalDocumentKind.insurance)
            .records
            .length,
        1,
      );
      index.setPerson('a', 'Same');
      index.setPerson('b', 'Same');
      expect(index.search(query: 'same').records.length, 2);
      expect(index.search(query: 'Ravi').records, isEmpty);
      expect(() => index.removePerson('b'), throwsStateError);
      index.upsert(record('shared', owners: {'a'}, name: 'Renamed'));
      index.removePerson('b');
      expect(
        index.search(query: 'renamed').records.single.document.id,
        'shared',
      );
      index.remove('shared');
      expect(index.length, 1);
    },
  );
  test(
    'cursor rejects query, filter, direction, session and mutation changes',
    () {
      index.upsert(record('a'));
      index.upsert(record('b'));
      final cursor = index.search(limit: 1).next!;
      expect(() => index.search(query: 'x', cursor: cursor), throwsStateError);
      expect(
        () => index.search(personId: 'a', cursor: cursor),
        throwsStateError,
      );
      expect(
        () => index.search(newestFirst: false, cursor: cursor),
        throwsStateError,
      );
      final other = ExperimentalMetadataIndex(epoch)..setPerson('a', 'Asha');
      expect(() => other.search(cursor: cursor), throwsStateError);
      other.close();
      index.setPerson('a', 'Updated');
      expect(() => index.search(cursor: cursor), throwsStateError);
    },
  );
  test('bounds, immutable creation time, unknown owners and card deferral', () {
    index.upsert(record('a'));
    expect(() => index.upsert(record('a', day: 2)), throwsStateError);
    expect(
      () => index.upsert(record('bad', owners: {'unknown'})),
      throwsStateError,
    );
    expect(
      () => index.upsert(
        record('card', kind: ExperimentalDocumentKind.creditCardPlaceholder),
      ),
      throwsStateError,
    );
    expect(() => index.search(limit: 201), throwsArgumentError);
    expect(() => index.search(scanBudget: 0), throwsArgumentError);
    expect(() => index.search(personId: 'unknown'), throwsStateError);
    expect(index.length, 1);
  });
  test('epoch revocation closes the session and prevents reuse', () {
    index.upsert(record('a'));
    epoch.invalidate();
    expect(() => index.search(), throwsStateError);
    expect(() => index.setPerson('b', 'Ravi'), throwsStateError);
    expect(() => index.length, throwsStateError);
  });
}
