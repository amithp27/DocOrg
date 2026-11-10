// Synthetic host-only microbenchmark. Not a device/UI or encrypted-storage benchmark.
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_family_documents.dart';

void main() {
  final index = ExperimentalFamilyDocuments(selfId: 'self');
  for (var person = 0; person < 10; person++) {
    index.addFamilyMember(id: 'person-$person', name: 'Person $person');
  }
  for (var item = 0; item < 1000; item++) {
    index.addDocument(
      ExperimentalDocumentDraft(
        id: 'document-$item',
        kind: ExperimentalDocumentKind.custom,
        name: 'Synthetic document $item',
        personIds: {'person-${item % 10}'},
      ),
    );
  }
  final timings = <int>[];
  var matched = 0;
  for (var iteration = 0; iteration < 120; iteration++) {
    final timer = Stopwatch()..start();
    final results = index.search(
      query: iteration.isEven ? 'document' : 'person 3',
      personId: iteration % 3 == 0 ? 'person-3' : null,
    );
    timer.stop();
    matched += results.length;
    if (iteration >= 20) timings.add(timer.elapsedMicroseconds);
  }
  timings.sort();
  print(
    'Synthetic host search: 1000 items, 100 measured queries, p95=${timings[94]} µs, matches=$matched',
  );
  print(
    'Not a phone, UI, encrypted-index, cold-load or end-to-end performance result.',
  );
}
