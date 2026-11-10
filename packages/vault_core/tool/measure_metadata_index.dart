/// Host-only generated metadata. No files, keys, IDs or production capacity claim.
import 'dart:convert';

import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/vault_core.dart';

void main(List<String> arguments) {
  final options = <String, int>{};
  for (final argument in arguments) {
    final match = RegExp(r'^--(records|years|people)=([0-9]+)$')
        .firstMatch(argument);
    if (match == null || options.containsKey(match[1]))
      throw ArgumentError(
        'Expected unique --records/--years/--people numeric options',
      );
    options[match[1]!] = int.parse(match[2]!);
  }
  final years = options['years'] ?? 5, people = options['people'] ?? 32;
  final counts = options.containsKey('records')
      ? [options['records']!]
      : [1000, 10000, 50000];
  if (years < 1 ||
      years > 100 ||
      people < 1 ||
      people > 128 ||
      counts.any((n) => n < 1 || n > 100000))
    throw ArgumentError('Bounded synthetic workload required');
  final start = DateTime.utc(2026 - years),
      days = DateTime.utc(2026).difference(DateTime.utc(2026 - years)).inDays;
  for (final count in counts) {
    final index = ExperimentalMetadataIndex(OperationEpoch());
    for (var i = 0; i < people; i++) {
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
            personIds: {'p${i % people}'},
          ),
          createdAtUtc: start.add(Duration(days: i % days)),
          typeLabel: 'Insurance',
        ),
      );
    }
    build.stop();
    final metrics = <String, Object>{
      'scope': 'Generated unlocked metadata ONLY; no files/encryption/UI or product capacity claim',
      'records': count,
      'people': people,
      'history_years': years,
      'build_ms': build.elapsedMilliseconds,
    };
    for (final mode in [
      'recent',
      'oldest',
      'person',
      'rare',
      'random-record',
      'no-hit',
    ]) {
      final times = <int>[];
      var scanned = 0, hits = 0;
      // Discard ten warm-up searches; timed searches include full continuation.
      for (var run = 0; run < 110; run++) {
        final clock = Stopwatch()..start();
        ExperimentalMetadataCursor? cursor;
        var n = 0, found = 0;
        DateTime? previous;
        String? previousId;
        var targetFound = false;
        final target = (run * 997) % count;
        final query = mode == 'rare'
            ? 'policy 17'
            : mode == 'no-hit'
            ? 'absent'
            : mode == 'random-record'
            ? 'policy $target'
            : '';
        do {
          final page = index.search(
            query: query,
            newestFirst: mode != 'oldest',
            personId: mode == 'person' ? 'p${people > 7 ? 7 : 0}' : null,
            cursor: cursor,
          );
          for (final record in page.records) {
            if (mode == 'oldest' && previous != null) {
              final comparison = record.createdAtUtc.compareTo(previous);
              if (comparison < 0 ||
                  comparison == 0 &&
                      record.document.id.compareTo(previousId!) <= 0)
                throw StateError('History UTC/id order mismatch');
            }
            if (mode == 'person' &&
                !record.document.personIds.contains('p${people > 7 ? 7 : 0}'))
              throw StateError('Wrong person result');
            if (record.document.id == 'd${target.toString().padLeft(6, '0')}')
              targetFound = true;
            previous = record.createdAtUtc;
            previousId = record.document.id;
          }
          n += page.scanned;
          found += page.records.length;
          cursor =
              mode == 'rare' ||
                  mode == 'no-hit' ||
                  mode == 'oldest' ||
                  mode == 'random-record'
              ? page.next
              : null;
        } while (cursor != null);
        clock.stop();
        if (mode == 'oldest' && found != count ||
            mode == 'no-hit' && found != 0 ||
            mode == 'random-record' && !targetFound)
          throw StateError('History coverage mismatch');
        if (run >= 10) times.add(clock.elapsedMicroseconds);
        scanned = n;
        hits = found;
      }
      times.sort();
      metrics[mode] = {
        'p50_us': times[49],
        'p95_us': times[94],
        'max_us': times.last,
        'samples': times.length,
        'scanned': scanned,
        'hits': hits,
      };
    }
    print(jsonEncode(metrics));
    index.close();
  }
}
