// Controlled generated MemoryStore experiment; not Android/real-photo acceptance.
import 'dart:convert';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import '../test/support/paged_snapshot_fixture.dart';
import '../test/experimental_paged_traversal_memo_test.dart'
    show CountedTraversalSource, installRepeatedHistory;

void main() {
  test(
    'fixed10000 originals sixhistory interleaved traversal experiment',
    () async {
      final sodium = await SodiumSumoInit.init(),
          fixture = PagedFixture(sodium),
          store = PagedMemoryStore();
      var keys = ExperimentalPagedWalletSession.open(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        keyBudget: 128,
      );
      try {
        final head = await installRepeatedHistory(
              fixture,
              store,
              keys,
              10000,
              6,
            ),
            source = CountedTraversalSource(
              store,
              fixture.payloads.keys.toSet(),
            );
        keys.close();
        final samples = <Map<String, Object>>[];
        int? objectCount, roleCount;
        for (var round = -1; round < 5; round++) {
          for (final enabled in round.isEven ? [false, true] : [true, false]) {
            keys = ExperimentalPagedWalletSession.open(
              sodium: sodium,
              rootKey: fixture.root,
              vaultId: pagedId(1),
              keyBudget: 128,
            );
            source.reset();
            final timer = Stopwatch()..start();
            final proof = await keys.verifyTraversal(
              head: head,
              publishedHead: head,
              source: source,
              checkCurrent: () {},
              deduplicatePayloads: enabled,
            );
            timer.stop();
            expect(proof.recordCount, 10000);
            expect(proof.historySnapshots, 6);
            objectCount ??= proof.objects.length;
            roleCount ??= proof.identityRoles.length;
            expect(proof.objects.length, objectCount);
            expect(proof.identityRoles.length, roleCount);
            expect(source.reads, enabled ? 10000 : 60000);
            if (round >= 0)
              samples.add({
                'round': round,
                'deduplicate': enabled,
                'elapsed_us': timer.elapsedMicroseconds,
                'payload_reads': source.reads,
                'payload_bytes': source.bytes,
              });
            keys.close();
          }
        }
        int median(bool enabled) {
          final times =
              samples
                  .where((sample) => sample['deduplicate'] == enabled)
                  .map((sample) => sample['elapsed_us'] as int)
                  .toList()
                ..sort();
          return times[times.length ~/ 2];
        }

        final before = median(false), after = median(true);
        print(
          'TRAVERSAL_EXPERIMENT ' +
              jsonEncode({
                'provider': 'memory',
                'original_bytes': 2,
                'records': 10000,
                'history': 6,
                'key_budget': 128,
                'samples': samples,
                'baseline_median_us': before,
                'candidate_median_us': after,
                'median_ratio': after / before,
                'target_20_percent': after <= before * 0.8,
              }),
        );
      } finally {
        keys.close();
        fixture.close();
      }
    },
    timeout: Timeout(Duration(minutes: 4)),
  );
}
