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
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_append_import_test.dart' show LeasedStore;
import 'experimental_paged_history_diagnostic_test.dart' as diagnostic;
import 'experimental_isolated_restore_host_test.dart' show NativeStore;
import 'experimental_paged_assets_test.dart' as assets show Sink;
import 'experimental_paged_native_longevity_test.dart'
    show plaintext, fileHashes, summary;
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';
import 'support/paged_snapshot_fixture.dart';

final class DigestResult implements Sink<Digest> {
  Digest? value;
  @override
  void add(Digest digest) => value = digest;
  @override
  void close() {}
}

/// Actual native file bytes, with explicit test-only continuous lease supplied
/// by LeasedStore. This is NOT Android native lease admission or OS root custody.
final class MeasuredNative implements ExperimentalSyntheticCiphertextStore {
  MeasuredNative(this.inner, this.initialLogicalBytes, this.testOwnedEvidence) {
    final owned = testOwnedEvidence.resolveSymbolicLinksSync();
    if (owned != testOwnedEvidence.absolute.path ||
        inner.root.resolveSymbolicLinksSync() != '$owned/store' ||
        inner.fixtures.resolveSymbolicLinksSync() != '$owned/staging' ||
        inner.root.absolute.path != '$owned/store' ||
        inner.fixtures.absolute.path != '$owned/staging') {
      throw StateError(
        'Native transport cleanup requires exact test-owned paths',
      );
    }
    stagingPath = '$owned/staging';
  }
  final NativeStore inner;
  final int initialLogicalBytes;
  final Directory testOwnedEvidence;
  late final String stagingPath;
  int sidecarsDeleted = 0,
      sidecarBytesDeleted = 0,
      sidecarsRetainedOnCleanupError = 0,
      peakInFlightSidecarBytes = 0;

  Future<void> requireOwnedStaging() async {
    if (await FileSystemEntity.type(
              testOwnedEvidence.path,
              followLinks: false,
            ) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(stagingPath, followLinks: false) !=
            FileSystemEntityType.directory ||
        await FileSystemEntity.type(inner.root.path, followLinks: false) !=
            FileSystemEntityType.directory ||
        await testOwnedEvidence.resolveSymbolicLinks() !=
            testOwnedEvidence.absolute.path ||
        await inner.fixtures.resolveSymbolicLinks() != stagingPath ||
        await inner.root.resolveSymbolicLinks() !=
            '${testOwnedEvidence.absolute.path}/store') {
      throw StateError('Test-owned native/staging directory identity changed');
    }
  }

  Future<void> removeAcknowledgedSidecar(
    String canonicalId,
    String expectedSha,
    int bytes,
  ) async {
    // Only the exact file created by this install is eligible. Never enumerate
    // files for cleanup, touch store/, pending files or unrelated/uncertain bytes.
    await requireOwnedStaging();
    final path = '$stagingPath/$canonicalId.cipher',
        file = File('$stagingPath/$canonicalId.cipher');
    if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.resolveSymbolicLinks() != path) {
      throw StateError(
        'Acknowledged transport sidecar is not a canonical regular file',
      );
    }
    final before = await file.stat();
    if (before.size != bytes ||
        (await sha256.bind(file.openRead()).first).toString() != expectedSha) {
      throw StateError(
        'Acknowledged transport sidecar differs from installed stream; retained',
      );
    }
    final after = await file.stat();
    await requireOwnedStaging();
    if (await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.resolveSymbolicLinks() != path ||
        before.size != after.size ||
        before.modified != after.modified ||
        before.changed != after.changed ||
        before.mode != after.mode) {
      throw StateError(
        'Transport sidecar changed during verification; retained',
      );
    }
    await file.delete();
    sidecarsDeleted++;
    sidecarBytesDeleted += bytes;
  }

  int reads = 0,
      readBytes = 0,
      headReads = 0,
      installs = 0,
      writeBytes = 0,
      commits = 0;
  final immutableSha256 = <String, String>{};
  @override
  String get fixtureId => inner.fixtureId;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? callback) => inner.onRevoked = callback;
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    reads++;
    await for (final chunk in inner.readObject(id)) {
      readBytes += chunk.length;
      yield chunk;
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    headReads++;
    final head = await inner.readHead();
    readBytes += head?.length ?? 0;
    return head;
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) async {
    if (id.length != 16) throw StateError('Noncanonical transport object ID');
    final canonicalId = pagedHex(id);
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(canonicalId))
      throw StateError('Invalid transport ID');
    await requireOwnedStaging();
    final sidecar = '$stagingPath/$canonicalId.cipher';
    if (await FileSystemEntity.type(sidecar, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError(
        'Existing or uncertain transport sidecar retained; refusing replacement',
      );
    }
    var inFlightBytes = 0;
    final result = DigestResult();
    final observed = sha256.startChunkedConversion(result);
    Stream<Uint8List> consume() async* {
      await for (final chunk in bytes) {
        writeBytes += chunk.length;
        inFlightBytes += chunk.length;
        peakInFlightSidecarBytes = max(peakInFlightSidecarBytes, inFlightBytes);
        // Canonical immutable bytes remain forever; only the current transport
        // sidecar overlaps. Reserve32MiB for journals/results/classes/logs/heads.
        // Few seed-copy sidecars remain accounted by the initial-byte allowance.
        if (2 * initialLogicalBytes +
                writeBytes +
                inFlightBytes +
                32 * 1024 * 1024 >
            1024 * 1024 * 1024) {
          throw StateError('Declared1GiB artifact budget reached');
        }
        observed.add(chunk);
        yield chunk;
      }
    }

    try {
      await inner.installObject(id, consume());
    } finally {
      observed.close();
    }
    installs++;
    final installedSha = result.value!.toString();
    immutableSha256['$canonicalId.enc'] = installedSha;
    // NativeStore returns only after an INSTALLED ACK. The Java worker closes
    // its staging InputStream before that ACK, after native file/directory fsync.
    // No finally cleanup: every failed/uncertain install retains its sidecar.
    try {
      await removeAcknowledgedSidecar(canonicalId, installedSha, inFlightBytes);
    } catch (_) {
      sidecarsRetainedOnCleanupError++;
      rethrow;
    }
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    await inner.commitHead(expected, next);
    commits++;
  }

  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() => inner.close();
  Map<String, int> counters() => {
    'object_reads': reads,
    'head_reads': headReads,
    'read_bytes': readBytes,
    'installed_objects': installs,
    'installed_bytes': writeBytes,
    'commits': commits,
    'acked_transport_sidecars_deleted': sidecarsDeleted,
    'acked_transport_bytes_deleted': sidecarBytesDeleted,
    'sidecars_retained_on_cleanup_error': sidecarsRetainedOnCleanupError,
    'peak_inflight_transport_bytes': peakInFlightSidecarBytes,
  };
}

final class NativeEnrollmentTestPort implements ExperimentalEnrollmentRootPort {
  NativeEnrollmentTestPort(
    this.memory,
    this.openNative,
    this.initialBytes,
    this.testOwnedEvidence,
  );
  final MemoryPort memory;
  final Future<NativeStore> Function() openNative;
  final int initialBytes;
  final Directory testOwnedEvidence;
  final stores = <LeasedStore>[];
  final measured = <MeasuredNative>[];
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async {
    if (create) throw StateError('Seed is already created; never recreate');
    final monitor = MeasuredNative(
          await openNative(),
          initialBytes,
          testOwnedEvidence,
        ),
        store = LeasedStore(monitor);
    measured.add(monitor);
    stores.add(store);
    return store;
  }

  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) =>
      memory.wrap(root, vault);
  @override
  Future<Uint8List> unwrap(Uint8List bytes, Uint8List vault) =>
      memory.unwrap(bytes, vault);
  @override
  Future<void> publishEnrollment(Uint8List bytes) =>
      memory.publishEnrollment(bytes);
  @override
  Future<Uint8List> loadEnrollment(String locator) =>
      memory.loadEnrollment(locator);
  @override
  Future<void> cancel() => memory.cancel();
  @override
  Future<void> close() => memory.close();
}

void main() {
  test(
    '10000 sequential public enrolled imports persist native complete history',
    () async {
      final evidence = Directory(
            Platform.environment['DOCSAFE_NATIVE_APPEND_EVIDENCE']!,
          ),
          java = Platform.environment['DOCSAFE_NATIVE_APPEND_JAVA']!,
          classes = Platform.environment['DOCSAFE_NATIVE_APPEND_CLASSES']!;
      final sodium = await SodiumSumoInit.init(), memory = MemoryPort();
      final report = <String, Object?>{
        'status': 'RUNNING',
        'completed_imports': 0,
        'milestones': <Object>[],
        'workers': <Object>[],
        'budgets': {
          'total_seconds': 900,
          'test_seconds': 850,
          'import_completion_seconds': 800,
          'import_p95_us': 250000,
          'artifacts_bytes': 1024 * 1024 * 1024,
          'required_initial_host_available_bytes': 2 * 1024 * 1024 * 1024,
        },
        'scope': '10000 sequential public EnrolledSession.importDocument calls; actual JavaCoordinator/fsync/filesystem; TEST root custody and append lease shim',
        'method': {
          'concurrency': 1,
          'JVM_heap_MiB': 96,
          'imports': 10000,
          'reader_key_budget': 128,
          'baseline': 'empty generated head2 native wallet; no comparison candidate or speedup claim',
          'cold': 'first import after new JVM/session/unlock; OS cache uncontrolled',
          'warm': 'imports2..10000 in same live enrolled session; raw samples retained',
          'warmup': 'none excluded; cold reported separately; one workload run',
          'import_timing': 'public importDocument only, including stream encryption/native installs/publication; external hash/JSONL/milestone queries excluded',
          'loop_timing': 'includes generated plaintext/hash/journal/milestone reads as well as imports',
          'lease': 'LeasedStore TEST shim backed by one actual private JavaCoordinator owner; not production native append admission',
          'transport_sidecar_cleanup': 'Only exact fresh test-owned staging/<canonical-id>.cipher after native INSTALLED ACK and regular/non-symlink/path/size/SHA256/stability checks; failures retained. Canonical store, unknown and pending bytes never deleted; initial seed sidecars retained. Cleanup included in public-import timing.',
          'preserved_prior_failure': 'native-append-scale-20261119T090233815679Z remains unchanged; observed1GiB failureat8448 was duplicate retained transport bytes',
          'read_counts': 'logical Dart source reads/bytes plus native file sizes; OS physical I/O not attributed',
        },
        'not_run': [
          'real Keystore/authentication',
          'Android/native production lease transport',
          'Controller/UI/index admission',
          'physical powerloss',
          '5/10year historical usage',
          'comparative benchmark/statistical significance',
        ],
      };
      NativeStore? active;
      ExperimentalEnrolledWalletSession? session;
      var workerNumber = 0;
      final root = await Directory('${evidence.path}/store').create(),
          staging = await Directory('${evidence.path}/staging').create();
      final journal = await File('${evidence.path}/imports.jsonl')
          .open(mode: FileMode.write);
      final manifest = <String, Map<String, Object>>{}, latencies = <int>[];
      final expectedImmutable = <String, String>{};
      NativeEnrollmentTestPort? port;
      Future<NativeStore> open() async {
        if (active != null) {
          if (!active!.closed)
            throw StateError('Would overlap native JVM owners');
          await active!.process.exitCode;
        }
        final stderr = '${evidence.path}/native-${workerNumber++}.stderr.log';
        final process = await Process.start(
          '/bin/sh',
          [
            '-c',
            r'exec "$@" 2>"$DOCSAFE_NATIVE_STDERR"',
            'native-append',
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
          environment: {'DOCSAFE_NATIVE_STDERR': stderr},
        );
        final store = NativeStore(root, staging, process);
        active = store;
        (report['workers'] as List).add({'pid': process.pid, 'stderr': stderr});
        expect(await store.line(), 'READY');
        return store;
      }

      Future<void> joined(NativeStore store) async {
        await store.close();
        final code = await store.process.exitCode;
        expect(code, 0);
        for (final worker in report['workers'] as List) {
          if (worker['pid'] == store.process.pid) {
            worker['exit'] = code;
            worker['joined'] = true;
          }
        }
      }

      Future<int> allocatedBytes() async {
        final measured = await Process.run('/usr/bin/du', [
          '-sk',
          evidence.path,
        ]);
        if (measured.exitCode != 0)
          throw StateError('Unable to measure owned artifact allocation');
        return int.parse(
              '${measured.stdout}'.trim().split(RegExp(r'\s+')).first,
            ) *
            1024;
      }

      try {
        await prepareSyntheticDeviceEnrollment(
          port: memory,
          registerKeyRevocation: (_) {},
        );
        await seedPagedEnrollment(memory, 0);
        await diagnostic.captureGeneratedFixture(
          evidence,
          memory.root!,
          memory.record!,
        );
        final seedHead = Uint8List.fromList(memory.data!.head!);
        expect(seedHead[4], 2);
        await File('${evidence.path}/initial-head.cipher')
            .writeAsBytes(seedHead, flush: true);
        final seed = await open();
        var initialBytes = seedHead.length;
        for (final entry in memory.data!.files.entries) {
          final id = Uint8List.fromList([
            for (var i = 0; i < entry.key.length; i += 2)
              int.parse(entry.key.substring(i, i + 2), radix: 16),
          ]);
          await seed.installObject(id, Stream.value(entry.value));
          initialBytes += entry.value.length;
          expectedImmutable['${entry.key}.enc'] = sha256
              .convert(entry.value)
              .toString();
        }
        await seed.commitHead(null, seedHead);
        await joined(seed);
        report['initial_head_sha256'] = sha256.convert(seedHead).toString();
        report['initial_immutable_files_sha256'] = Map<String, String>.of(
          expectedImmutable,
        );
        final retainedTransportSentinels = <String, String>{};
        for (final entry in {
          'unknown-do-not-delete.cipher': [9, 8, 7],
          'ffffffffffffffffffffffffffffffff.pending': [4, 2],
        }.entries) {
          final file = File('${staging.path}/${entry.key}');
          await file.writeAsBytes(entry.value, flush: true);
          retainedTransportSentinels[entry.key] = sha256
              .convert(entry.value)
              .toString();
        }
        port = NativeEnrollmentTestPort(memory, open, initialBytes, evidence);
        session = await ExperimentalEnrolledWalletSession.unlock(
          port: port,
          locator: memory.enrollmentId!,
          enableAppend: true,
          registerKeyRevocation: (_) {},
        );
        final monitor = port.measured.single, leased = port.stores.single;
        var reviewed = seedHead;
        final loop = Stopwatch()..start();
        for (var i = 0; i < 10000; i++) {
          if (loop.elapsedMilliseconds >= 800000)
            throw StateError('Declared800s import completion deadline reached');
          final bytes = plaintext(i),
              plainSha = sha256.convert(bytes).toString(),
              name = 'Sequential-${i.toString().padLeft(6, '0')}.bin';
          final admissionsBefore = leased.admissions;
          final before = monitor.counters(),
              oldHead = pagedHex(reviewed),
              watch = Stopwatch()..start();
          final imported = await session.importDocument(
            plaintext: Stream.value(bytes),
            sourceDisplayName: name,
            kind: ExperimentalDocumentKind.custom,
            customTypeName: 'Generated append scale',
            personIds: {'self'},
            knownPeople: {'self'},
            reviewedHead: reviewed,
          );
          watch.stop();
          latencies.add(watch.elapsedMicroseconds);
          expect(leased.admissions, greaterThan(admissionsBefore));
          final id = pagedHex(imported.documentId);
          expect(manifest.containsKey(id), isFalse);
          manifest[id] = {
            'index': i,
            'sha256': plainSha,
            'bytes': bytes.length,
            'name': name,
            'created_at_utc': imported.createdAtUtc.toIso8601String(),
          };
          reviewed = Uint8List.fromList((await monitor.readHead())!);
          expect(pagedHex(reviewed), isNot(oldHead));
          final record = {
            'index': i,
            'document_id': id,
            'name': name,
            'plaintext_sha256': plainSha,
            'bytes': bytes.length,
            'import_us': watch.elapsedMicroseconds,
            'reviewed_head_hex': oldHead,
            'committed_head_hex': pagedHex(reviewed),
            'counters_before': before,
            'counters_after': monitor.counters(),
            'lease_admissions': leased.admissions,
            'lease_admissions_this_import':
                leased.admissions - admissionsBefore,
          };
          await journal.writeString('${jsonEncode(record)}\n');
          report['completed_imports'] = i + 1;
          if ((i + 1) % 128 == 0) {
            final allocation = await allocatedBytes();
            report['last_periodic_allocated_bytes'] = allocation;
            expect(allocation, lessThanOrEqualTo(1024 * 1024 * 1024));
          }
          if ([128, 129, 1000, 4096, 10000].contains(i + 1)) {
            await journal.flush();
            final listing = await session.documents(),
                seen = listing.documents
                    .map((d) => pagedHex(d.documentId))
                    .toSet();
            expect(listing.documents, hasLength(i + 1));
            expect(seen, manifest.keys.toSet());
            expect(listing.head, reviewed);
            for (final n in <int>{0, i, (i + 1) ~/ 2}) {
              final query = 'Sequential-${n.toString().padLeft(6, '0')}.bin';
              final found = await session.documents(query: query);
              expect(found.documents, hasLength(1));
              expect(found.documents.single.name, query);
            }
            final disk = await allocatedBytes();
            expect(disk, lessThanOrEqualTo(1024 * 1024 * 1024));
            (report['milestones'] as List).add({
              'imports': i + 1,
              'metadata_count': listing.documents.length,
              'unique_ids': seen.length,
              'loop_elapsed_us': loop.elapsedMicroseconds,
              'allocated_artifact_bytes': disk,
              'logical_native_bytes': initialBytes + monitor.writeBytes,
              'counters': monitor.counters(),
              'lease_admissions': leased.admissions,
              'dart_current_rss': ProcessInfo.currentRss,
              'dart_max_rss': ProcessInfo.maxRss,
            });
            await File('${evidence.path}/progress.json').writeAsString(
              const JsonEncoder.withIndent('  ').convert(report),
              flush: true,
            );
          }
        }
        loop.stop();
        await journal.flush();
        report['import_loop_us'] = loop.elapsedMicroseconds;
        report['loop_imports_per_second'] =
            10000 * 1000000 / loop.elapsedMicroseconds;
        report['imported_plaintext_bytes'] = manifest.values.fold<int>(
          0,
          (sum, row) => sum + (row['bytes'] as int),
        );
        report['public_import_total_us'] = latencies.fold<int>(
          0,
          (sum, value) => sum + value,
        );
        report['all_imports'] = summary(latencies);
        report['cold_first_import_us'] = latencies.first;
        report['steady_imports'] = summary(latencies.sublist(1));
        report['final_import_counters'] = monitor.counters();
        expect(monitor.sidecarsDeleted, monitor.installs);
        expect(monitor.sidecarBytesDeleted, monitor.writeBytes);
        final stagingHashes = await fileHashes(staging);
        final seedSidecars = {
          for (final e in memory.data!.files.entries)
            '${e.key}.cipher': sha256.convert(e.value).toString(),
        };
        expect({
          for (final e in stagingHashes.entries)
            if (e.key.endsWith('.cipher') &&
                e.key != 'unknown-do-not-delete.cipher')
              e.key: e.value,
        }, seedSidecars);
        expect({
          for (final name in retainedTransportSentinels.keys)
            name: stagingHashes[name],
        }, retainedTransportSentinels);
        report['transport_cleanup'] = {
          'acked_sidecars_deleted': monitor.sidecarsDeleted,
          'acked_transport_bytes_deleted': monitor.sidecarBytesDeleted,
          'peak_inflight_sidecar_bytes': monitor.peakInFlightSidecarBytes,
          'retained_seed_sidecars': seedSidecars.length,
          'unknown_pending_sentinels_unchanged': true,
          'canonical_vault_files_deleted': 0,
        };
        report['lease_admissions'] = leased.admissions;
        expectedImmutable.addAll(monitor.immutableSha256);
        expect(leased.admissions, greaterThanOrEqualTo(10000));
        report['final_head_sha256'] = sha256.convert(reviewed).toString();
        await session.close();
        session = null;
        await joined(monitor.inner);
        // Durable creation evidence precedes the potentially expensive history walk.
        await File('${evidence.path}/plaintext-manifest.json')
            .writeAsString(jsonEncode(manifest), flush: true);
        await File('${evidence.path}/immutable-manifest.json')
            .writeAsString(jsonEncode(expectedImmutable), flush: true);
        report['phase'] = 'creation_complete_before_full_history';
        await File('${evidence.path}/progress.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert(report),
          flush: true,
        );
        await diagnostic.completeGeneratedFixture(evidence, 10000);
        final reopened = await open();
        expect(await reopened.readHead(), reviewed);
        final rootKey = sodium.secureCopy(memory.root!);
        final keys = ExperimentalPagedWalletSession.open(
          sodium: sodium,
          rootKey: rootKey,
          vaultId: pagedId(1),
          keyBudget: 128,
        );
        rootKey.dispose();
        try {
          final verify = Stopwatch()..start();
          final proof = await keys.verifyTraversal(
            head: reviewed,
            publishedHead: reviewed,
            source: reopened,
            checkCurrent: () {},
          );
          verify.stop();
          expect(proof.recordCount, 10000);
          expect(proof.historySnapshots, 10001);
          expect(
            proof.objects.where(
              (o) => o.kind == ExperimentalPagedClosureKind.payload,
            ),
            hasLength(10000),
          );
          report['reopened_full_integrity'] = {
            'documents': proof.recordCount,
            'history_snapshots': proof.historySnapshots,
            'closure_objects': proof.objects.length,
            'verification_us': verify.elapsedMicroseconds,
            'key_budget': 128,
          };
          final actual = await fileHashes(root);
          expect({
            for (final name in expectedImmutable.keys) name: actual[name],
          }, expectedImmutable);
          expect(
            (await sha256
                    .bind(
                      File('${evidence.path}/initial-head.cipher').openRead(),
                    )
                    .first)
                .toString(),
            report['initial_head_sha256'],
          );
          report['all_installed_immutable_file_hashes_preserved'] = true;
          report['retained_immutable_files'] = expectedImmutable.length;
          final directory = await keys.openReadDirectory(
            head: reviewed,
            source: reopened,
            checkCurrent: () {},
          );
          try {
            final originals = manifest.keys.toList(),
                random = Random(15867),
                chosen = <int>{0, 127, 128, 999, 4095, 9999};
            while (chosen.length < 128) {
              chosen.add(random.nextInt(10000));
            }
            final byId = <String, Uint8List>{};
            for (var page = 0; page < directory.pageCount; page++) {
              await directory.withRecordPage(page, (records) async {
                for (final doc in records.documents) {
                  final id = pagedHex(doc.documentId);
                  expect(manifest.containsKey(id), isTrue);
                  byId[id] = doc.assets.single.payloadId;
                }
              });
            }
            expect(byId.keys.toSet(), manifest.keys.toSet());
            for (final n in chosen) {
              final id = originals[n],
                  doc = Uint8List.fromList([
                    for (var b = 0; b < id.length; b += 2)
                      int.parse(id.substring(b, b + 2), radix: 16),
                  ]),
                  sink = assets.Sink();
              try {
                final verified = await directory.verifyAsset(
                  documentId: doc,
                  payloadId: byId[id]!,
                  createQuarantine: () => sink,
                );
                directory.requireVerifiedAsset(
                  verified,
                  documentId: doc,
                  payloadId: byId[id]!,
                  quarantine: sink,
                );
                expect(
                  sha256.convert(sink.bytes).toString(),
                  manifest[id]!['sha256'],
                );
                expect(sink.bytes.length, manifest[id]!['bytes']);
              } finally {
                await sink.discard();
              }
            }
            report['selected_plaintext_sha256'] = {
              'count': chosen.length,
              'indices': chosen.toList(),
            };
          } finally {
            directory.close();
          }
        } finally {
          keys.close();
        }
        await joined(reopened);
        await File('${evidence.path}/plaintext-manifest.json')
            .writeAsString(jsonEncode(manifest), flush: true);
        await File('${evidence.path}/immutable-manifest.json')
            .writeAsString(jsonEncode(expectedImmutable), flush: true);
        final disk = await allocatedBytes();
        report['final_artifact_allocated_bytes'] = disk;
        expect(disk, lessThanOrEqualTo(1024 * 1024 * 1024));
        expect(loop.elapsedMilliseconds, lessThan(800000));
        expect(
          (report['all_imports'] as Map)['p95'],
          lessThanOrEqualTo(250000),
        );
        report['status'] = 'PASS_NATIVE_SEQUENTIAL_APPEND_COMPONENT_ONLY';
      } catch (error) {
        report['status'] = 'FAIL';
        report['error'] = error.toString();
        rethrow;
      } finally {
        Object? cleanupFailure;
        try {
          await session?.close();
        } catch (error) {
          cleanupFailure = error;
        }
        if (active != null) {
          try {
            await active!.close();
            await active!.process.exitCode;
          } catch (error) {
            cleanupFailure ??= error;
          }
        }
        if (port != null) {
          for (final measured in port.measured) {
            expectedImmutable.addAll(measured.immutableSha256);
          }
        }
        try {
          await journal.flush();
          await journal.close();
        } catch (error) {
          cleanupFailure ??= error;
        }
        await File('${evidence.path}/plaintext-manifest.json')
            .writeAsString(jsonEncode(manifest), flush: true);
        await File('${evidence.path}/immutable-manifest.json')
            .writeAsString(jsonEncode(expectedImmutable), flush: true);
        if (latencies.isNotEmpty)
          report['completed_import_latency_summary'] = summary(latencies);
        if (port != null)
          report['last_observed_counters'] = port.measured
              .map((m) => m.counters())
              .toList();
        memory.dispose();
        if (cleanupFailure != null) {
          report['status'] = 'FAIL';
          report['cleanup_error'] = cleanupFailure.toString();
        }
        report['last_native_closed'] = active == null || active!.closed;
        await File('${evidence.path}/result.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert(report),
          flush: true,
        );
        if (cleanupFailure != null)
          throw StateError('Sequential append cleanup failed:$cleanupFailure');
        // All canonical source objects/history/head receipts and failed or uncertain
        // transport files remain. Only exact acknowledged transport sidecars
        // were eligible for the checked cleanup above; unknown/pending bytes stay.
      }
    },
    skip: Platform.environment['DOCSAFE_NATIVE_APPEND'] != 'true'
        ? 'Root guarded sequential native append gate only'
        : false,
    timeout: const Timeout(Duration(seconds: 850)),
  );
}
