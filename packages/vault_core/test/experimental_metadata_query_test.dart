import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/experimental_metadata_query.dart';
import 'package:vault_core/vault_core.dart';

void main() {
  test(
    'literal query normalization preserves SQL wildcard characters and scripts',
    () {
      expect(
        ExperimentalMetadataQuery(text: r'  Policy_%\  ').text,
        r'policy_%\',
      );
      expect(ExperimentalMetadataQuery(text: '  परिवार  ').text, 'परिवार');
    },
  );
  test('query bounds reject before an adapter can scan', () {
    for (final create in <void Function()>[
      () => ExperimentalMetadataQuery(text: List.filled(257, 'x').join()),
      () => ExperimentalMetadataQuery(limit: 0),
      () => ExperimentalMetadataQuery(limit: 201),
      () => ExperimentalMetadataQuery(scanBudget: 0),
      () => ExperimentalMetadataQuery(scanBudget: 4097),
    ]) {
      expect(create, throwsArgumentError);
    }
  });
  test(
    'shared request matches reference literal search and bounded continuation',
    () {
      final epoch = OperationEpoch(),
          index = ExperimentalMetadataIndex(OperationEpoch());
      final other = ExperimentalMetadataIndex(epoch);
      for (final target in [index, other]) {
        target.setPerson('self', 'Myself');
        for (var i = 0; i < 5; i++) {
          target.upsert(
            ExperimentalMetadataRecord(
              document: ExperimentalDocumentDraft(
                id: '$i',
                name: i.isEven ? r'Policy_%\ परिवार' : 'Policy',
                kind: ExperimentalDocumentKind.insurance,
                personIds: {'self'},
              ),
              createdAtUtc: DateTime.utc(2026),
              typeLabel: 'Insurance',
            ),
          );
        }
      }
      final request = ExperimentalMetadataQuery(
        text: r'_%\',
        personId: 'self',
        kind: ExperimentalDocumentKind.insurance,
        scanBudget: 1,
        limit: 1,
      );
      final ids = <String>[];
      ExperimentalMetadataCursor? cursor;
      do {
        final page = index.searchQuery(request, cursor: cursor);
        expect(page.scanned, lessThanOrEqualTo(1));
        ids.addAll(page.records.map((r) => r.document.id));
        cursor = page.next;
      } while (cursor != null);
      expect(ids, ['4', '2', '0']);
      expect(
        other
            .search(query: r'_%\', personId: 'self')
            .records
            .map((r) => r.document.id),
        ids,
      );
      final stale = other
          .searchQuery(ExperimentalMetadataQuery(limit: 1))
          .next!;
      expect(() => index.searchQuery(request, cursor: stale), throwsStateError);
      epoch.invalidate();
      expect(() => other.searchQuery(request), throwsStateError);
      index.close();
      other.close();
    },
  );
}
