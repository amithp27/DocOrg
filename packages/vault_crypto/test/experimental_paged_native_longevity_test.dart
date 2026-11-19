@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_metadata_index.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/vault_core.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_isolated_restore_host_test.dart' show NativeStore;
import 'experimental_paged_assets_test.dart' show Sink;
import 'support/paged_snapshot_fixture.dart';

// Explicit opt-in: host generated data only; no production custody or app admission.
final enabled = Platform.environment['DOCSAFE_NATIVE_LONGEVITY'] == 'true';
const count = 10000;
String person(int i) => i % 10 == 0 ? 'self' : 'family-${i % 10}';
String title(int i) => i == 7777
    ? 'Rare zircon 7777'
    : (i % 113 == 0
          ? 'Shared generated label'
          : '${['Generated', 'Duplicate', 'മലയാളം', '旅行'][i % 4]} ${i ~/ 4}');
DateTime timestamp(int i, int years) {
  final begin = DateTime.utc(2026 - years, 1, 1),
      end = DateTime.utc(2026, 1, 1);
  // Adjacent records tie; fixed endpoints and explicit UTC conversion boundaries.
  if (i == 2)
    return DateTime.parse('${2026 - years}-01-01T05:30:00+05:30').toUtc();
  if (i == 3) return DateTime.parse('${2026 - years}-01-01T00:00:00Z').toUtc();
  return begin.add(
    Duration(
      milliseconds: end.difference(begin).inMilliseconds * (i ~/ 2) ~/ 4999,
    ),
  );
}

Uint8List plaintext(int i) {
  final length = i % 997 == 0 ? 65536 : (i % 101 == 0 ? 64 : 4096);
  final out = Uint8List(length);
  var state = i + 1;
  for (var j = 0; j < length; j++) {
    state = (1664525 * state + 1013904223) & 0xffffffff;
    out[j] = state >> 24;
  }
  // Distinct document identifier in every original, independent of cipher nonce.
  ByteData.sublistView(out).setUint32(0, i, Endian.big);
  return out;
}

Map<String, Object> summary(List<int> samples) {
  final sorted = [...samples]..sort();
  int p(double fraction) => sorted[(sorted.length * fraction).ceil() - 1];
  return {
    'unit': 'microseconds',
    'n': sorted.length,
    'raw': samples,
    'p50': p(.5),
    'p95': p(.95),
    'max': sorted.last,
  };
}

Future<Map<String, String>> fileHashes(Directory root) async {
  final hashes = <String, String>{};
  await for (final file in root.list()) {
    if (file is File)
      hashes[file.uri.pathSegments.last] =
          (await sha256.bind(file.openRead()).first).toString();
  }
  return hashes;
}

void main() {
  test(
    'native filesystem generated 10000 originals five and ten year profiles',
    () async {
      final evidence = Directory(
        Platform.environment['DOCSAFE_LONGEVITY_EVIDENCE']!,
      );
      final classes = Platform.environment['DOCSAFE_LONGEVITY_CLASSES']!;
      final java = Platform.environment['DOCSAFE_LONGEVITY_JAVA']!;
      final sodium = await SodiumSumoInit.init(),
          fixture = PagedFixture(await SodiumSumoInit.init());
      final report = <String, Object?>{
        'status': 'RUNNING',
        'count': count,
        'profiles': <Object>[],
        'budgets': {
          'fixture_preparation_seconds': 300,
          'first_usable_ms': 5000,
          'metadata_query_p95_ms': 100,
          'selected_original_p95_ms': 250,
        },
        'scope': 'Generated native filesystem/JavaCoordinator files; portable RAM metadata index; not Android/full app/sequential imports',
        'method': {
          'concurrency': 1,
          'cold': 'fresh JVM and Dart reader/index; OS filesystem cache uncontrolled',
          'warm': 'same JVM after complete cold sweep; new Dart reader/index, warm filesystem caches',
          'warmup': 'none excluded; native worker startup reported separately from post-open first usable metadata',
          'repetitions':
              'one dataset assembly; two measured phases per temporal profile',
          'baseline': 'none; absolute budget observations only, no comparative speed claim',
          'key_budget': 128,
          'live_key_counter':
              'UNMEASURED: no public counter; hard session budget enforced',
          'persisted_index_bytes': 0,
          'index': 'RAM reference index built from authenticated native metadata leaf pages',
          'cpu_io': 'runner time -l process resource log; logical on-disk bytes separately, no hardware I/O attribution',
        },
        'not_run': [
          'full app P24/P25 admission',
          'old-schema migration',
          'native fresh-destination paged backup/restore (separate stage)',
          '10k sequential imports',
          'physical-device latency/power loss',
          'edits/clock changes under live app',
          'date-filter query API (unavailable in reference RAM index)',
        ],
      };
      NativeStore? store;
      ExperimentalPagedWalletSession? session;
      ExperimentalPagedReadDirectory? directory;
      var workerNumber = 0;
      final root = await Directory('${evidence.path}/store').create(),
          staging = await Directory('${evidence.path}/staging').create();
      final unknown = File('${root.path}/unrelated-retain.bin');
      await unknown.writeAsBytes([9, 6, 3, 0], flush: true);
      Future<NativeStore> open() async {
        final stderrPath =
            '${evidence.path}/native-${workerNumber++}.stderr.log';
        final process = await Process.start(
          '/bin/sh',
          [
            '-c',
            r'exec "$@" 2>"$DOCSAFE_NATIVE_STDERR"',
            'native-worker',
            java,
            '-Xmx96m',
            '-XX:ActiveProcessorCount=2',
            '-cp',
            classes,
            'CatalogPublicationWorker',
            root.path,
            staging.path,
            'none',
          ],
          environment: {'DOCSAFE_NATIVE_STDERR': stderrPath},
        );
        final next = NativeStore(root, staging, process);
        store = next; // Register before READY can fail.
        final handles = File('${evidence.path}/native-pids.jsonl');
        await handles.writeAsString(
          '${jsonEncode({'pid': process.pid, 'stderr': stderrPath})}\n',
          mode: FileMode.append,
          flush: true,
        );
        expect(await next.line(), 'READY');
        return next;
      }

      Future<Map<String, Object?>> rss() async {
        final result = await Process.run('/bin/ps', [
          '-o',
          'rss=',
          '-p',
          '${store!.process.pid}',
        ]);
        return {
          'dart_current_bytes': ProcessInfo.currentRss,
          'dart_max_bytes': ProcessInfo.maxRss,
          'native_current_bytes':
              result.exitCode == 0 &&
                  int.tryParse('${result.stdout}'.trim()) != null
              ? int.parse('${result.stdout}'.trim()) * 1024
              : 'UNMEASURED',
          'native_peak_bytes':
              'UNMEASURED: phase sample only; runner group samples separately',
        };
      }

      try {
        store = await open();
        final prep = Stopwatch()..start();
        final manifest = <String, Object>{};
        final base = await fixture.documents(
          count,
          plaintextFor: (i) {
            final bytes = plaintext(i);
            manifest[pagedHex(pagedId(1000 + i))] = {
              'bytes': bytes.length,
              'sha256': sha256.convert(bytes).toString(),
              'person': person(i),
              'name': title(i),
              'five_year_utc': timestamp(i, 5).toIso8601String(),
              'ten_year_utc': timestamp(i, 10).toIso8601String(),
            };
            return bytes;
          },
        );
        await File('${evidence.path}/plaintext-manifest.json')
            .writeAsString(jsonEncode(manifest), flush: true);
        final plaintextBytes = manifest.values.fold<int>(
          0,
          (n, row) => n + ((row as Map)['bytes'] as int),
        );
        expect(plaintextBytes, lessThan(64 * 1024 * 1024));
        report['unique_plaintext_bytes'] = plaintextBytes;
        await fixture.installPayloads(store!);
        fixture.payloads.clear(); // Native files, never RAM originals during measured reads.
        final household = ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(officialName: 'Generated Self'),
          members: [
            for (var i = 1; i < 10; i++)
              ExperimentalFamilyMember(
                id: 'family-$i',
                name: 'Family Member $i',
              ),
          ],
        );
        // Two independently assembled temporal profiles share exact payload originals.
        // This is fixture publication, not an application edit of creation timestamps.
        final candidates = <int, ExperimentalPagedSnapshotCandidate>{};
        for (final years in [5, 10]) {
          final builder = fixture.session();
          try {
            final docs = [
              for (var i = 0; i < count; i++)
                ExperimentalCatalogDocument(
                  documentId: base[i].documentId,
                  name: title(i),
                  kind: base[i].kind,
                  customTypeName: base[i].customTypeName,
                  createdAtUtc: timestamp(i, years),
                  updatedAtUtc: DateTime.utc(2026, 11, 19),
                  personIds: {person(i)},
                  assets: base[i].assets,
                ),
            ];
            final candidate = builder.buildSnapshot(
              documents: docs,
              household: household,
              createdAtUtc: DateTime.utc(2026, 11, 19),
              nextObjectId: fixture.nextId,
              parentHead: candidates[5]?.head,
            );
            await fixture.install(store!, candidate);
            candidates[years] = candidate;
          } finally {
            builder.close();
          }
        }
        fixture.releaseInputKeys();
        base.clear();
        prep.stop();
        report['fixture_preparation_us'] = prep.elapsedMicroseconds;
        expect(prep.elapsedMilliseconds, lessThanOrEqualTo(300000));
        final preserved = await fileHashes(root);
        Uint8List? published;
        for (final years in [5, 10]) {
          session = ExperimentalPagedWalletSession.open(
            sodium: sodium,
            rootKey: fixture.root,
            vaultId: pagedId(1),
            keyBudget: 128,
          );
          final integrity = Stopwatch()..start();
          final proof = await session.verifyTraversal(
            head: candidates[years]!.head,
            publishedHead: published,
            source: store!,
            checkCurrent: () {},
          );
          expect(proof.recordCount, count);
          expect(
            proof.objects.where(
              (o) => o.kind == ExperimentalPagedClosureKind.payload,
            ),
            hasLength(count),
          );
          await session.publishTraversal(
            proof,
            store: store!,
            expectedHead: published,
            checkCurrent: () {},
          );
          published = candidates[years]!.head;
          integrity.stop();
          session.close();
          session = null;
          await store!.close();
          expect(await store!.process.exitCode, 0);
          store = null;
          final restart = Stopwatch()..start();
          store = await open();
          restart.stop();
          final profile = <String, Object?>{
            'years': years,
            'full_integrity_originals': count,
            'full_integrity_us': integrity.elapsedMicroseconds,
            'native_restart_us': restart.elapsedMicroseconds,
            'phases': <Object>[],
          };
          (report['profiles'] as List).add(profile);
          for (final phase in ['cold_process', 'warm']) {
            final first = Stopwatch()..start();
            session = ExperimentalPagedWalletSession.open(
              sodium: sodium,
              rootKey: fixture.root,
              vaultId: pagedId(1),
              keyBudget: 128,
            );
            directory = await session.openReadDirectory(
              head: (await store!.readHead())!,
              source: store!,
              checkCurrent: () {},
            );
            expect(directory.recordCount, count);
            final index = ExperimentalMetadataIndex(OperationEpoch());
            final metadata = await directory.readMetadata();
            for (final entry in metadata.household!.people.entries) {
              index.setPerson(entry.key, entry.value);
            }
            var seen = 0;
            for (var page = 0; page < directory.pageCount; page++) {
              await directory.withRecordPage(page, (records) async {
                expect(records.documents.length, lessThanOrEqualTo(128));
                for (final doc in records.documents) {
                  final i =
                      ByteData.sublistView(doc.documentId)
                          .getUint32(12, Endian.big) -
                      1000;
                  expect(doc.createdAtUtc, timestamp(i, years));
                  expect(doc.personIds, {person(i)});
                  expect(doc.name, title(i));
                  index.upsert(
                    ExperimentalMetadataRecord(
                      document: ExperimentalDocumentDraft(
                        id: pagedHex(doc.documentId),
                        kind: doc.kind,
                        name: doc.name,
                        personIds: doc.personIds,
                      ),
                      createdAtUtc: doc.createdAtUtc,
                      typeLabel: 'Generated proof',
                    ),
                  );
                  seen++;
                }
              });
            }
            expect(seen, count);
            expect(index.search(limit: 50).records, hasLength(50));
            first.stop();
            final phaseResult = <String, Object?>{
              'phase': phase,
              'first_usable_us': first.elapsedMicroseconds,
              'metadata_records_verified': seen,
              'memory': await rss(),
            };
            (profile['phases'] as List).add(phaseResult);
            // Independent reference order, including timestamp ties. Chronological
            // paging is RAM-index paging after all native metadata leaves are read.
            final querySamples = <int>[];
            List<String> query({
              String text = '',
              String? owner,
              bool newest = false,
            }) {
              final result = <String>[];
              ExperimentalMetadataCursor? cursor;
              do {
                final watch = Stopwatch()..start();
                final page = index.search(
                  query: text,
                  personId: owner,
                  newestFirst: newest,
                  limit: 50,
                  scanBudget: 1024,
                  cursor: cursor,
                );
                watch.stop();
                querySamples.add(watch.elapsedMicroseconds);
                expect(page.records.length, lessThanOrEqualTo(50));
                result.addAll(page.records.map((r) => r.document.id));
                cursor = page.next;
              } while (cursor != null);
              return result;
            }

            final order = List.generate(count, (i) => i)
              ..sort((a, b) {
                final t = timestamp(a, years).compareTo(timestamp(b, years));
                return t != 0 ? t : a.compareTo(b);
              });
            List<String> ids(Iterable<int> values) =>
                values.map((i) => pagedHex(pagedId(1000 + i))).toList();
            expect(query(), ids(order));
            expect(query(newest: true), ids(order.reversed));
            for (var owner = 0; owner < 10; owner++) {
              expect(
                query(owner: person(owner)),
                ids(order.where((i) => i % 10 == owner)),
              );
            }
            expect(query(text: 'zircon'), ids([7777]));
            expect(query(text: 'no-hit-xyz'), isEmpty);
            expect(
              query(text: 'Family Member 7'),
              ids(order.where((i) => i % 10 == 7)),
            );
            // Date filters are not provided by this reference API. Verify preserved
            // dates and independent time order; do not manufacture a native date query.
            final random = Random(7219),
                selected = <int>{order.first, order.last, 0, 1, 2, 3, 7777};
            while (selected.length < 128) {
              selected.add(random.nextInt(count));
            }
            final originalSamples = <int>[];
            for (final i in selected) {
              final sink = Sink(), watch = Stopwatch()..start();
              try {
                final verified = await directory.verifyAsset(
                  documentId: pagedId(1000 + i),
                  payloadId: pagedId(100000 + i),
                  createQuarantine: () => sink,
                );
                directory.requireVerifiedAsset(
                  verified,
                  documentId: pagedId(1000 + i),
                  payloadId: pagedId(100000 + i),
                  quarantine: sink,
                );
                final expected = manifest[pagedHex(pagedId(1000 + i))] as Map;
                expect(
                  sha256.convert(sink.bytes).toString(),
                  expected['sha256'],
                );
                expect(sink.bytes.length, expected['bytes']);
              } finally {
                watch.stop();
                originalSamples.add(watch.elapsedMicroseconds);
                await sink.discard();
              }
            }
            phaseResult['selected_original_ids'] = ids(selected);
            phaseResult['selected_originals_sha256_verified'] = selected.length;
            phaseResult['metadata_query'] = summary(querySamples);
            phaseResult['selected_original'] = summary(originalSamples);
            index.close();
            directory.close();
            directory = null;
            session.close();
            session = null;
          }
        }
        final after = await fileHashes(root);
        report['preserved_files_sha256_before'] = preserved;
        report['preserved_files_sha256_after'] = {
          for (final name in preserved.keys) name: after[name],
        };
        for (final entry in preserved.entries) {
          expect(after[entry.key], entry.value);
        }
        expect(await unknown.readAsBytes(), [9, 6, 3, 0]);
        var dataBytes = 0, metadataBytes = 0;
        await for (final file in root.list()) {
          if (file is File) {
            final name = file.uri.pathSegments.last;
            if (RegExp(r'^[0-9a-f]{32}\.enc$').hasMatch(name)) {
              final n = int.parse(name.substring(24, 32), radix: 16);
              if (n >= 100000 && n < 110000) {
                dataBytes += await file.length();
              } else {
                metadataBytes += await file.length();
              }
            }
          }
        }
        report['encrypted_payload_bytes'] = dataBytes;
        report['encrypted_metadata_bytes_both_profiles'] = metadataBytes;
        report['plaintext_manifest_sha256'] =
            (await sha256
                    .bind(
                      File('${evidence.path}/plaintext-manifest.json')
                          .openRead(),
                    )
                    .first)
                .toString();
        // Assert budgets only after raw results have been attached to the report.
        for (final profile in report['profiles'] as List) {
          for (final phase in profile['phases'] as List) {
            expect(phase['first_usable_us'], lessThanOrEqualTo(5000000));
            expect(phase['metadata_query']['p95'], lessThanOrEqualTo(100000));
            expect(
              phase['selected_original']['p95'],
              lessThanOrEqualTo(250000),
            );
          }
        }
        report['status'] = 'PASS_NATIVE_COMPONENT_ONLY';
      } catch (error) {
        report['status'] = 'FAIL';
        report['error'] = error.toString();
        rethrow;
      } finally {
        Object? cleanupFailure;
        try {
          directory?.close();
          session?.close();
        } catch (error) {
          cleanupFailure = error;
        }
        try {
          await store?.close();
          if (store != null) expect(await store!.process.exitCode, 0);
          report['native_worker_closed'] = true;
        } catch (error) {
          cleanupFailure ??= error;
          report['native_worker_closed'] = false;
        }
        try {
          fixture.close();
        } catch (error) {
          cleanupFailure ??= error;
        }
        if (cleanupFailure != null) {
          report['status'] = 'FAIL';
          report['cleanup_error'] = cleanupFailure.toString();
        }
        await File('${evidence.path}/result.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert(report),
          flush: true,
        );
        if (cleanupFailure != null)
          throw StateError('Native longevity cleanup failed: $cleanupFailure');
        // Preserve all generated ciphertext/staging/unknown files for investigation.
      }
    },
    skip: !enabled ? 'Root-owned native longevity gate only' : false,
    timeout: const Timeout(Duration(seconds: 850)),
  );
}
