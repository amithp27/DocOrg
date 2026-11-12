@TestOn('vm')
library;

// Explicit developer workload: real controller/crypto, RAM test custody/store.
// No provider, hardware, filesystem, phone UI or product-scale acceptance claim.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_document_view.dart';

import 'support/enrollment_memory_port.dart';

class _CheckedView implements ExperimentalPrivateDocumentQuarantine {
  int bytes = 0;
  bool sealed = false, revoked = false, discarded = false;
  @override
  Future<void> append(Uint8List part) async {
    expect(revoked, isFalse);
    expect(part.every((value) => value == 7), isTrue);
    bytes += part.length;
  }

  @override
  Future<void> seal() async => sealed = true;
  @override
  void revoke() => revoked = true;
  @override
  Future<void> discard() async => discarded = true;
}

Map<String, Object> _distribution(List<int> values) {
  final sorted = [...values]..sort();
  return {
    'samples': values.length,
    'p50_us': sorted[(sorted.length * .5).ceil() - 1],
    'p95_us': sorted[(sorted.length * .95).ceil() - 1],
    'max_us': sorted.last,
    'raw_us': values,
  };
}

void main() {
  final enabled = Platform.environment['DOCSAFE_SESSION_STRESS'] == '1';
  test(
    'indexed wallet stress preserves encrypted files and fresh unlock scopes',
    () async {
      final reportPath = Platform.environment['DOCSAFE_SESSION_STRESS_REPORT'];
      if (reportPath == null || File(reportPath).existsSync()) {
        throw StateError('Provide a fresh report path');
      }
      final seconds = int.parse(
        Platform.environment['DOCSAFE_SESSION_STRESS_SECONDS'] ?? '0',
      );
      if (seconds < 0 || seconds > 900)
        throw ArgumentError('Bound soak to 15 minutes');
      final memory = MemoryPort();
      ExperimentalWalletController? wallet;
      try {
        await prepareSyntheticDeviceEnrollment(
          port: memory,
          registerKeyRevocation: (_) {},
        );
        wallet = ExperimentalWalletController(
          locator: memory.enrollmentId!,
          createPort: () => memory,
        );
        await wallet.unlock();
        final household = ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(),
          members: [
            for (var i = 1; i < 10; i++)
              ExperimentalFamilyMember(id: 'p$i', name: 'परिवार Member $i'),
          ],
        );
        await wallet.updateHousehold(
          household: household,
          reviewedHead: wallet.reviewedListing!.head,
          action: wallet.beginAction(),
        );
        final imports = <int>[],
            queries = <int>[],
            unlocks = <int>[],
            views = <int>[];
        final rss = <int>[ProcessInfo.currentRss];
        for (var i = 0; i < 100; i++) {
          final clock = Stopwatch()..start();
          await wallet.importDocument(
            plaintext: Stream.value(Uint8List(4096)..fillRange(0, 4096, 7)),
            sourceDisplayName: 'generated.bin',
            friendlyName: 'Generated record ${i.toString().padLeft(3, '0')}',
            kind: ExperimentalDocumentKind.insurance,
            personIds: {i % 10 == 0 ? 'self' : 'p${i % 10}'},
            knownPeople: household.personIds,
          );
          imports.add(clock.elapsedMicroseconds);
        }
        final expected = wallet.reviewedListing!.documents
            .map((doc) => doc.name)
            .toSet();
        final before = wallet.reviewedListing!.head;
        final soak = Stopwatch()..start();
        var cycles = 0, nextReport = 60;
        for (
          var cycle = 0;
          cycle < 500 || soak.elapsed.inSeconds < seconds;
          cycle++
        ) {
          cycles++;
          final clock = Stopwatch()..start();
          wallet.setPersonFilter(cycle.isEven ? null : 'p1');
          wallet.setQuery(cycle.isEven ? 'record' : 'Member 1');
          wallet.setNewestFirst(cycle.isEven);
          final oracle = wallet.reviewedListing!.documents
              .where((doc) => cycle.isEven || doc.personIds.contains('p1'))
              .map((doc) => doc.name)
              .toSet();
          expect(wallet.documents.map((doc) => doc.name).toSet(), oracle);
          queries.add(clock.elapsedMicroseconds);
          if (cycle % 25 == 0) {
            final old = wallet.beginAction();
            await wallet.lock();
            expect(wallet.documents, isEmpty);
            expect(wallet.reviewedListing, isNull);
            final unlock = Stopwatch()..start();
            await wallet.unlock();
            unlocks.add(unlock.elapsedMicroseconds);
            expect(wallet.isCurrentAction(old), isFalse);
            rss.add(ProcessInfo.currentRss);
          }
          if (cycle % 50 == 0) {
            final doc =
                wallet.reviewedListing!.documents[((cycle ~/ 50) * 7) % 100];
            final output = _CheckedView(), viewClock = Stopwatch()..start();
            final lease = await wallet.stagePrivateDocument(
              documentId: doc.documentId,
              payloadId: doc.payloadIds.single,
              reviewedHead: wallet.reviewedListing!.head,
              action: wallet.beginAction(),
              createQuarantine: () => output,
            );
            expect(lease.isActive, isTrue);
            expect(output.bytes, 4096);
            expect(output.sealed, isTrue);
            await lease.close();
            expect(output.revoked && output.discarded, isTrue);
            views.add(viewClock.elapsedMicroseconds);
          }
          if (seconds > 0) {
            if (soak.elapsed.inSeconds >= nextReport) {
              final progress = {
                'status': 'RUNNING_SESSION_COMPONENT_ONLY',
                'cycles': cycles,
                'elapsed_seconds': soak.elapsed.inSeconds,
                'rss_bytes': ProcessInfo.currentRss,
              };
              File('$reportPath.progress')
                  .writeAsStringSync(jsonEncode(progress));
              print(jsonEncode(progress));
              nextReport += 60;
            }
            await Future<void>.delayed(const Duration(milliseconds: 100));
          }
        }
        expect(wallet.reviewedListing!.head, before);
        expect(
          wallet.reviewedListing!.documents.map((doc) => doc.name).toSet(),
          expected,
        );
        // Query budgets are measured for this host fixture, never a phone promise.
        expect(
          (queries.toList()..sort())[(queries.length * .95).ceil() - 1],
          lessThanOrEqualTo(100000),
        );
        await File(reportPath).writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'status': 'PASS_SESSION_COMPONENT_ONLY',
            'files': 100,
            'people': 10,
            'cycles': cycles,
            'elapsed_workload_ms': soak.elapsedMilliseconds,
            'requested_soak_seconds': seconds,
            'scope': 'Actual portable controller/crypto over RAM test custody/store; no Android UI/hardware/filesystem/scale acceptance',
            'dart': Platform.version,
            'os': Platform.operatingSystemVersion,
            'import': _distribution(imports),
            'query_cycle': _distribution(queries),
            'unlock': _distribution(unlocks),
            'verified_view': _distribution(views),
            'sampled_parent_rss_bytes': rss,
            'parent_peak_rss_bytes': ProcessInfo.maxRss,
            'head_unchanged': true,
            'document_names_preserved': true,
            'unmeasured': [
              'native children',
              'thermal/battery',
              'UI frames',
              'true cold cache',
              'disk growth',
              '1000+ encrypted documents',
            ],
          }),
          flush: true,
        );
      } finally {
        await wallet?.dispose();
        memory.dispose();
      }
    },
    skip: enabled ? false : 'Explicit DOCSAFE_SESSION_STRESS=1 required',
    timeout: const Timeout(Duration(minutes: 20)),
  );
}
