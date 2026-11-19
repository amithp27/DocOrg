// Full encrypted generated originals in MemoryPort; not native-filesystem,
// UI stress, backup/restore, migration or complete P24/P25 acceptance.
import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';
import 'support/paged_snapshot_fixture.dart' show pagedId;
import 'experimental_enrolled_wallet_session_test.dart' show PrivateSink;

Uint8List original(int i, int years) => Uint8List.fromList(
  utf8.encode(
    'Generated DocSafe original $i for $years-year history. Fictional bytes only.',
  ),
);
void main() {
  for (final years in [5, 10])
    test(
      '10000 encrypted originals spanning $years years: oldest/boundary/random hashes survive reopen',
      () async {
        final memory = MemoryPort(), sodium = await SodiumSumoInit.init();
        await prepareSyntheticDeviceEnrollment(
          port: memory,
          registerKeyRevocation: (_) {},
        );
        final start = DateTime.utc(2026 - years, 1, 1),
            end = DateTime.utc(2026, 1, 1),
            span = end.difference(start).inDays;
        final created = (int i) => start.add(Duration(days: i * span ~/ 9999));
        ExperimentalEnrolledWalletSession? session;
        try {
          await seedPagedEnrollment(
            memory,
            10000,
            createdAtUtcFor: created,
            plaintextFor: (i) => original(i, years),
          );
          final cold = Stopwatch()..start();
          session = await ExperimentalEnrolledWalletSession.unlock(
            port: memory,
            locator: memory.enrollmentId!,
            registerKeyRevocation: (_) {},
          );
          cold.stop();
          final listing = await session.documents(newestFirst: false);
          expect(listing.documents.length, 10000);
          expect(listing.documents.first.createdAtUtc, start);
          expect(listing.documents.last.createdAtUtc, end);
          final selected = <int>{0, 1, 9998, 9999, 1826, 3652};
          var random = 42;
          for (var i = 0; i < 18; i++) {
            random = (random * 1664525 + 1013904223) & 0xffffffff;
            selected.add(random % 10000);
          }
          final times = <int>[];
          for (final i in selected) {
            final sink = PrivateSink(), timer = Stopwatch()..start();
            final view = await session.stageDocument(
              documentId: pagedId(1000 + i),
              payloadId: pagedId(100000 + i),
              reviewedHead: listing.head,
              createQuarantine: () => sink,
            );
            timer.stop();
            times.add(timer.elapsedMicroseconds);
            final wanted = original(i, years), actual = sink.read();
            expect(actual.length, wanted.length);
            expect(
              sodium.crypto.genericHash(message: actual, outLen: 32),
              sodium.crypto.genericHash(message: wanted, outLen: 32),
            );
            expect(listing.documents[i].createdAtUtc, created(i));
            await view.close();
            expect(sink.revoked, isTrue);
            actual.fillRange(0, actual.length, 0);
            wanted.fillRange(0, wanted.length, 0);
          }
          await session.close();
          session = await ExperimentalEnrolledWalletSession.unlock(
            port: memory,
            locator: memory.enrollmentId!,
            registerKeyRevocation: (_) {},
          );
          final sink = PrivateSink(),
              view = await session.stageDocument(
                documentId: pagedId(1000),
                payloadId: pagedId(100000),
                reviewedHead: listing.head,
                createQuarantine: () => sink,
              );
          expect(sink.read(), original(0, years));
          await view.close();
          times.sort();
          print(
            'GENERATED_MEMORY_HISTORY years=$years docs=10000 samples=${times.length} cold_unlock_us=${cold.elapsedMicroseconds} view_p50_us=${times[times.length ~/ 2]} view_p95_us=${times[((times.length - 1) * 95) ~/ 100]}',
          );
        } finally {
          await session?.close();
          memory.dispose();
        }
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
}
