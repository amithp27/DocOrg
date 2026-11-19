@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_paged_assets_test.dart' as assets show Sink;
import 'support/paged_snapshot_fixture.dart';

const fixtureMarker = 'DOCSAFE_GENERATED_TEST_ONLY_ROOT_V1';

Future<void> privateWrite(File file, List<int> bytes) async {
  // Empty-file creation may inherit umask022. The enclosing owned0700
  // directory prevents access; apply0600 before opening/writing any key bytes.
  await requireOwnedDirectory(file.parent);
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
      FileSystemEntityType.notFound) {
    throw StateError('Refuse existing fixture file');
  }
  await file.create();
  final permissions = await Process.run('/bin/chmod', [
    '600',
    file.absolute.path,
  ]);
  if (permissions.exitCode != 0) {
    throw StateError('Cannot restrict empty fixture file');
  }
  Future<void> requirePrivateFile() async {
    await requireOwnedDirectory(file.parent);
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
            FileSystemEntityType.file ||
        await file.resolveSymbolicLinks() != file.absolute.path ||
        ((await file.stat()).mode & 0x1ff) != 0x180) {
      throw StateError('Exact non-symlink0600 fixture file required');
    }
  }

  await requirePrivateFile();
  final handle = await file.open(mode: FileMode.writeOnly);
  try {
    await requirePrivateFile();
    await handle.writeFrom(bytes);
    await handle.flush();
  } finally {
    await handle.close();
  }
}

Future<void> requireOwnedDirectory(Directory folder) async {
  if (folder.absolute.path != await folder.resolveSymbolicLinks() ||
      await FileSystemEntity.type(folder.path, followLinks: false) !=
          FileSystemEntityType.directory ||
      ((await folder.stat()).mode & 0x1ff) != 0x1c0) {
    throw StateError('Exact non-symlink0700 fixture directory required');
  }
}

Future<void> captureGeneratedFixture(
  Directory folder,
  Uint8List root,
  Uint8List enrollment,
) async {
  await requireOwnedDirectory(folder);
  if (root.length != 32 || enrollment.length != 223) {
    throw StateError('Generated root/enrollment lengths invalid');
  }
  await privateWrite(File('${folder.path}/TEST-ONLY.root'), root);
  await privateWrite(File('${folder.path}/TEST-ONLY.enrollment'), enrollment);
  await privateWrite(
    File('${folder.path}/TEST-ONLY.marker'),
    utf8.encode(
      jsonEncode({'marker': fixtureMarker, 'source': folder.absolute.path}),
    ),
  );
}

Future<void> completeGeneratedFixture(Directory folder, int count) async {
  await requireOwnedDirectory(folder);
  final hashes = <String, String>{};
  for (final name in [
    'TEST-ONLY.root',
    'TEST-ONLY.enrollment',
    'TEST-ONLY.marker',
    'creation-inputs.json',
    'imports.jsonl',
    'plaintext-manifest.json',
    'immutable-manifest.json',
    'store/head.enc',
  ]) {
    hashes[name] =
        (await sha256.bind(File('${folder.path}/$name').openRead()).first)
            .toString();
  }
  await privateWrite(
    File('${folder.path}/creation-complete.json'),
    utf8.encode(
      jsonEncode({
        'marker': fixtureMarker,
        'source': folder.absolute.path,
        'count': count,
        'hashes': hashes,
        'phase': 'creation_complete_before_full_history',
        'combined_gate':
            'UNDETERMINED; diagnostic never overrides original result',
      }),
    ),
  );
}

/// Same direct ciphertext file-read route as NativeStore.readObject/readHead.
/// Deliberately implements only ExperimentalCiphertextSource: no publication,
/// install, cancellation, process, lease or recovery capability exists here.
final class ReadOnlyHistorySource implements ExperimentalCiphertextSource {
  ReadOnlyHistorySource(this.root, {this.sample});
  final Future<void> Function()? sample;
  final Directory root;
  @override
  void Function()? onRevoked;
  int reads = 0, bytes = 0, headReads = 0;
  final counts = <String, int>{};
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final name = pagedHex(id);
    reads++;
    // Bounded by fixture object count, never one entry per read.
    counts[name] = (counts[name] ?? 0) + 1;
    if (reads % 1024 == 0) await sample?.call();
    await for (final chunk in File('${root.path}/$name.enc').openRead()) {
      bytes += chunk.length;
      yield Uint8List.fromList(chunk);
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    headReads++;
    return File('${root.path}/head.enc').readAsBytes();
  }

  Map<String, Object> counters() => {
    'object_reads': reads,
    'read_bytes': bytes,
    'head_reads': headReads,
    'unique_objects': counts.length,
    'repeated_object_reads': reads - counts.length,
    'dart_current_rss': ProcessInfo.currentRss,
    'dart_max_rss': ProcessInfo.maxRss,
  };
}

void main() {
  test(
    'generated fixture capture and readback rejects non-owned path',
    () async {
      final temporary = await Directory.systemTemp.createTemp(
        'docsafe-history-capture-',
      );
      final folder = Directory(await temporary.resolveSymbolicLinks());
      try {
        final root = Uint8List(32)..[0] = 7;
        final enrollment = Uint8List(223)..[0] = 9;
        await captureGeneratedFixture(folder, root, enrollment);
        expect(await File('${folder.path}/TEST-ONLY.root').readAsBytes(), root);
        expect(
          (await File('${folder.path}/TEST-ONLY.root').stat()).mode & 0x1ff,
          0x180,
        );
        expect(
          await File('${folder.path}/TEST-ONLY.enrollment').readAsBytes(),
          enrollment,
        );
        final marker = jsonDecode(
          await File('${folder.path}/TEST-ONLY.marker').readAsString(),
        );
        expect(marker['marker'], fixtureMarker);
        await expectLater(
          captureGeneratedFixture(folder, root, enrollment),
          throwsStateError,
        );
        final link = Link('${folder.path}-link');
        await link.create(folder.path);
        try {
          await expectLater(
            requireOwnedDirectory(Directory(link.path)),
            throwsStateError,
          );
        } finally {
          await link.delete();
        }
        final source = ReadOnlyHistorySource(folder);
        expect(source, isNot(isA<ExperimentalSyntheticCiphertextStore>()));
      } finally {
        await folder.delete(recursive: true);
      }
    },
  );
  test(
    'completed generated history read-only diagnostic',
    () async {
      final folder = Directory(
        Platform.environment['DOCSAFE_HISTORY_FIXTURE']!,
      );
      final output = Directory(Platform.environment['DOCSAFE_HISTORY_OUTPUT']!);
      // Python runner validates marker, exact source, modes, complete receipt,
      // source hashes and ledger before launching. No direct invocation accepted.
      if (Platform.environment['DOCSAFE_HISTORY_VALIDATED'] != fixtureMarker) {
        throw StateError('Use guarded diagnostic runner');
      }
      final receipt = jsonDecode(
        await File('${folder.path}/creation-complete.json').readAsString(),
      ) as Map;
      final ledger = <Map>[];
      await for (final line in File(
        '${folder.path}/imports.jsonl',
      ).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
        ledger.add(jsonDecode(line) as Map);
      }
      final measurement = Stopwatch()..start();
      late ReadOnlyHistorySource source;
      source = ReadOnlyHistorySource(
        Directory('${folder.path}/store'),
        sample: () async {
          await File('${output.path}/read-progress.json').writeAsString(
            jsonEncode({
              'elapsed_us': measurement.elapsedMicroseconds,
              'counters': source.counters(),
            }),
            flush: true,
          );
        },
      );
      final report = <String, Object?>{
        'status': 'RUNNING_MEASUREMENT_ONLY',
        'combined_gate_override': false,
        'instrumentation': 'logical counts; progress fsync every1024 object reads; not an uninstrumented latency baseline',
        'phases': <Object>[],
      };
      Future<void> phase(String name, Stopwatch watch) async {
        (report['phases'] as List).add({
          'phase': name,
          'elapsed_us': watch.elapsedMicroseconds,
          'counters': source.counters(),
        });
        await File('${output.path}/diagnostic.json')
            .writeAsString(jsonEncode(report), flush: true);
      }

      final sodium = await SodiumSumoInit.init();
      final root = await File('${folder.path}/TEST-ONLY.root').readAsBytes();
      final key = sodium.secureCopy(root);
      root.fillRange(0, root.length, 0);
      final keys = ExperimentalPagedWalletSession.open(
        sodium: sodium,
        rootKey: key,
        vaultId: pagedId(1),
        keyBudget: 128,
      );
      key.dispose();
      try {
        final head = (await source.readHead())!;
        final watch = Stopwatch()..start();
        await phase('full_history_started', watch);
        final proof = await keys.verifyTraversal(
          head: head,
          publishedHead: head,
          source: source,
          checkCurrent: () {},
        );
        expect(proof.recordCount, receipt['count']);
        expect(proof.historySnapshots, (receipt['count'] as int) + 1);
        await phase('full_history_complete', watch);
        final directory = await keys.openReadDirectory(
          head: head,
          source: source,
          checkCurrent: () {},
        );
        try {
          final chosen = <int>{0, ledger.length ~/ 2, ledger.length - 1};
          final selected = {
            for (final n in chosen) ledger[n]['document_id']: ledger[n],
          };
          var verified = 0;
          for (var page = 0; page < directory.pageCount; page++) {
            await directory.withRecordPage(page, (records) async {
              for (final doc in records.documents) {
                final oracle = selected[pagedHex(doc.documentId)];
                if (oracle == null) continue;
                final sink = assets.Sink();
                try {
                  final payload = doc.assets.single.payloadId;
                  final proof = await directory.verifyAsset(
                    documentId: doc.documentId,
                    payloadId: payload,
                    createQuarantine: () => sink,
                  );
                  directory.requireVerifiedAsset(
                    proof,
                    documentId: doc.documentId,
                    payloadId: payload,
                    quarantine: sink,
                  );
                  expect(
                    sha256.convert(sink.bytes).toString(),
                    oracle['plaintext_sha256'],
                  );
                  expect(sink.bytes.length, oracle['bytes']);
                  verified++;
                } finally {
                  await sink.discard();
                }
              }
            });
          }
          expect(verified, selected.length);
          report['selected_plaintext_oracles'] = verified;
        } finally {
          directory.close();
        }
        final repeated =
            source.counts.entries.where((e) => e.value > 1).toList()
              ..sort((a, b) => b.value.compareTo(a.value));
        report['most_repeated_objects_top32'] = [
          for (final e in repeated.take(32))
            {'object_id': e.key, 'reads': e.value},
        ];
        report['status'] = 'PASS_DIAGNOSTIC_ONLY';
        await phase('selected_plaintext_complete', watch);
      } finally {
        keys.close();
      }
    },
    skip: Platform.environment['DOCSAFE_HISTORY_FIXTURE'] == null,
    timeout: const Timeout(Duration(seconds: 290)),
  );
}
