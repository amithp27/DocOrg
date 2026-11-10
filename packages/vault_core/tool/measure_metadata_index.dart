/// Host-only generated metadata. No files, keys, IDs or production capacity claim.
import 'dart:convert';

import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/vault_core.dart';

void main() {
  for (final count in [1000, 10000, 50000]) {
    final index = ExperimentalMetadataIndex(OperationEpoch());
    for (var i = 0; i < 32; i++) {
      index.setPerson('p$i', 'Synthetic member $i');
    }
    final build = Stopwatch()..start();
    for (var i = 0; i < count; i++) {
      index.upsert(
        ExperimentalMetadataRecord(
          document: ExperimentalDocumentDraft(
            id: 'd${i.toString().padLeft(6, '0')}',
            kind: ExperimentalDocumentKind.insurance,
            name: 'Synthetic policy $i',
            personIds: {'p${i % 32}'},
          ),
          createdAtUtc: DateTime.utc(2021).add(Duration(days: i % 1826)),
          typeLabel: 'Insurance',
        ),
      );
    }
    build.stop();
    final metrics = <String, Object>{
      'records': count,
      'build_ms': build.elapsedMilliseconds,
    };
    for (final mode in ['recent', 'person', 'rare', 'no-hit']) {
      final times = <int>[];
      var scanned = 0, hits = 0;
      // Discard ten warm-up searches; timed searches include full continuation.
      for (var run = 0; run < 110; run++) {
        final clock = Stopwatch()..start();
        ExperimentalMetadataCursor? cursor;
        var n = 0, found = 0;
        do {
          final page = index.search(
            query: mode == 'rare'
                ? 'policy 17'
                : mode == 'no-hit'
                ? 'absent'
                : '',
            personId: mode == 'person' ? 'p7' : null,
            cursor: cursor,
          );
          n += page.scanned;
          found += page.records.length;
          cursor = mode == 'rare' || mode == 'no-hit' ? page.next : null;
        } while (cursor != null);
        clock.stop();
        if (run >= 10) times.add(clock.elapsedMicroseconds);
        scanned = n;
        hits = found;
      }
      times.sort();
      metrics[mode] = {
        'p50_us': times[49],
        'p95_us': times[94],
        'scanned': scanned,
        'hits': hits,
      };
    }
    print(jsonEncode(metrics));
    index.close();
  }
}
