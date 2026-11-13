@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

// Host-only opaque protocol: real coordinator/streams/durability calls and actual
// portable AEAD, no Android channel, real documents, app/provider or power loss.
final class Worker {
  Worker(this.process)
    : lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      ) {
    errors = process.stderr.transform(utf8.decoder).join();
  }
  final Process process;
  final StreamIterator<String> lines;
  final Object scope = Object();
  late final Future<String> errors;
  bool busy = false, ended = false;
  Future<String> line() async {
    if (!await lines.moveNext())
      throw StateError('Native preservation worker ended');
    return lines.current;
  }

  Future<T> exchange<T>(Future<T> Function() action) async {
    if (busy || ended) throw StateError('Fixture worker ownership');
    busy = true;
    try {
      return await action();
    } finally {
      busy = false;
    }
  }

  Future<void> write(String command) async {
    process.stdin.writeln(command);
    await process.stdin.flush();
  }

  Future<String> command(String command) => exchange(() async {
    await write(command);
    final reply = await line();
    if (reply == 'REJECTED')
      throw StateError('Native preservation operation refused');
    return reply;
  });
  Future<List<ExperimentalPreservationObject>> objects() => exchange(() async {
    await write('list');
    final header = (await line()).split(' ');
    if (header.length != 2 || header[0] != 'LIST')
      throw StateError('Native inventory refused');
    final count = int.parse(header[1]);
    if (count < 1 || count > 4096) throw StateError('Native inventory bounds');
    final result = <ExperimentalPreservationObject>[];
    for (var n = 0; n < count; n++) {
      final entry = (await line()).split(' ');
      if (entry.length != 3 ||
          entry[0] != 'ITEM' ||
          !RegExp(r'^[0-9a-f]{32}$').hasMatch(entry[1]))
        throw StateError('Native descriptor bounds');
      result.add(
        ExperimentalPreservationObject(
          id: Uint8List.fromList([
            for (var i = 0; i < 32; i += 2)
              int.parse(entry[1].substring(i, i + 2), radix: 16),
          ]),
          length: int.parse(entry[2]),
        ),
      );
    }
    if (await line() != 'END') throw StateError('Native inventory EOF');
    return result;
  });
  Stream<Uint8List> read(Uint8List id) async* {
    if (await command('open ${hex(id)}') != 'OPEN')
      throw StateError('Native reader');
    var eof = false;
    try {
      while (true) {
        final reply = await command('next');
        if (reply == 'EOF') {
          eof = true;
          return;
        }
        if (!reply.startsWith('DATA ')) throw StateError('Native stream reply');
        final bytes = base64Decode(reply.substring(5));
        if (bytes.isEmpty || bytes.length > 65536)
          throw StateError('Native stream bounds');
        yield bytes;
      }
    } finally {
      if (!eof && await command('close-reader') != 'CLOSED')
        throw StateError('Native reader cleanup');
    }
  }

  Future<void> close() async {
    if (ended) return;
    ended = true;
    try {
      await write('quit');
    } catch (_) {
      /* Already exited crash fixture. */
    }
    try {
      await process.stdin.close();
    } catch (_) {
      /* Broken pipe after crash. */
    }
    final code = await process.exitCode.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        process.kill();
        throw StateError('Owned fixture process did not join');
      },
    );
    await lines.cancel();
    final diagnostic = await errors;
    if (code != 0 && code != 73)
      throw StateError('Native fixture exit $code: $diagnostic');
  }
}

final class NativeSource implements ExperimentalPreservationSource {
  NativeSource(this.worker);
  final Worker worker;
  @override
  Object get storageScope => worker.scope;
  @override
  void Function()? onRevoked;
  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    yield* Stream.fromIterable(await worker.objects());
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) => worker.read(id);
  @override
  Future<Uint8List?> readHead() async {
    final reply = await worker.command('head');
    if (!reply.startsWith('HEAD ')) throw StateError('Native head reply');
    return base64Decode(reply.substring(5));
  }
}

final class NativeTarget implements ExperimentalPreservationTarget {
  NativeTarget(this.worker);
  final Worker worker;
  @override
  Object get storageScope => worker.scope;
  @override
  Stream<Uint8List> readObject(Uint8List id) => worker.read(id);
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) async {
    if (await worker.command('begin ${hex(id)}') != 'BEGUN')
      throw StateError('Native create');
    var complete = false;
    try {
      await for (final chunk in bytes) {
        if (chunk.isEmpty ||
            chunk.length > 65536 ||
            await worker.command('write ${base64Encode(chunk)}') != 'WRITTEN')
          throw StateError('Native write');
      }
      if (await worker.command('finish') != 'FINISHED')
        throw StateError('Native finish');
      complete = true;
    } finally {
      if (!complete && await worker.command('abort') != 'ABORTED')
        throw StateError('Native abort');
    }
  }
}

final class Discard implements ExperimentalPlaintextQuarantine {
  int seen = 0;
  @override
  Future<void> append(Uint8List bytes) async {
    expect(bytes.every((b) => b == 7), isTrue);
    seen += bytes.length;
  }

  @override
  Future<void> discard() async {}
}

void main() {
  late Directory temporary, classes;
  late String java;
  late SodiumSumo sodium;
  setUpAll(() async {
    final repo = Directory.current.parent.parent;
    final bin = '${repo.path}/.toolchains/jdk-21.0.13+9/Contents/Home/bin';
    java = '$bin/java';
    temporary = await Directory.systemTemp.createTemp(
      'docsafe-preservation-host-',
    );
    classes = await Directory('${temporary.path}/classes').create();
    final compile = await Process.run('$bin/javac', [
      '-Xlint:all',
      '-d',
      classes.path,
      '${repo.path}/apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java',
      '${repo.path}/tools/storage-proof/PreservationCopyWorker.java',
    ]);
    expect(compile.exitCode, 0, reason: '${compile.stderr}');
    sodium = await SodiumSumoInit.init();
  });
  tearDownAll(() async => temporary.delete(recursive: true));
  Future<Worker> open(
    Directory root,
    String role, [
    String stop = 'none',
  ]) async {
    final worker = Worker(
      await Process.start(java, [
        '-Xmx64m',
        '-cp',
        classes.path,
        'PreservationCopyWorker',
        root.path,
        role,
        stop,
      ]),
    );
    try {
      if (await worker.line() != 'READY')
        throw StateError('Native fixture not ready');
      return worker;
    } catch (_) {
      // Startup refusal is expected for a partial/nonfresh namespace. Preserve it.
      try {
        await worker.close();
      } catch (_) {}
      rethrow;
    }
  }

  Future<({Uint8List head, Map<String, Uint8List> files})> seed(
    Directory directory,
    SecureKey root,
    int version,
  ) async {
    final content = sodium.secureRandom(32),
        keys = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
        );
    final files = <String, Uint8List>{};
    try {
      final builder = BytesBuilder();
      Stream<Uint8List> plaintext() async* {
        for (var i = 0; i < 131079; i += 65536) {
          final length = (131079 - i).clamp(0, 65536);
          yield Uint8List(length)..fillRange(0, length, 7);
        }
      }

      await for (final chunk in ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: content,
        context: ExperimentalPayloadContext(
          vaultId: id(1),
          documentId: id(5),
          payloadId: id(6),
        ),
        plaintext: plaintext(),
        checkActive: () {},
      )) {
        builder.add(chunk);
      }
      final payload = builder.takeBytes();
      files[hex(id(6))] = payload;
      Uint8List? parent;
      if (version >= 4) {
        final genesis = keys.seal(
          snapshotId: id(21),
          catalogId: id(20),
          documents: [],
          historyGenesis: true,
        );
        parent = genesis.head;
        files[hex(id(20))] = genesis.catalog;
      }
      final household = version >= 2
          ? ExperimentalPrivateHousehold(
              profile: ExperimentalPrivateProfile(
                preferredName: 'Generated owner',
              ),
              members: [
                ExperimentalFamilyMember(
                  id: 'family',
                  name: 'Generated family',
                  relationship: 'Sibling',
                ),
              ],
            )
          : null;
      final trips = version >= 3
          ? ExperimentalPrivateTrips([
              ExperimentalPrivateTrip(
                id: hex(id(40)),
                name: 'Generated trip',
                createdAtUtc: DateTime.utc(2026, 1, 2),
                updatedAtUtc: DateTime.utc(2026, 2, 3),
                travelerIds: {'self', 'family'},
                documentIds: {hex(id(5))},
              ),
            ])
          : null;
      final sealed = keys.seal(
        snapshotId: id(23),
        catalogId: id(22),
        previousHead: parent,
        household: household,
        trips: trips,
        recovery: version >= 5
            ? ExperimentalRecoveryRegistry(vaultId: id(1), registrations: [])
            : null,
        documents: [
          ExperimentalCatalogDocument(
            documentId: id(5),
            name: 'Generated shared policy',
            kind: version >= 6
                ? ExperimentalDocumentKind.custom
                : ExperimentalDocumentKind.insurance,
            customTypeName: version >= 6 ? 'Shared policy' : null,
            createdAtUtc: DateTime.utc(2026, 1, 1),
            updatedAtUtc: version >= 7 ? DateTime.utc(2026, 2, 3) : null,
            personIds: version >= 2 ? {'self', 'family'} : {'self'},
            assets: [
              ExperimentalCatalogAsset(
                payloadId: id(6),
                ciphertextBytes: payload.length,
                digest: sodium.crypto.genericHash(message: payload, outLen: 32),
                contentKey: content,
                fileMetadata: version >= 6
                    ? ExperimentalDocumentFileMetadata(
                        sourceName: 'Generated policy.pdf',
                        declaredMediaType: 'application/pdf',
                        importedAtUtc: DateTime.utc(2026, 11, 11),
                      )
                    : null,
              ),
            ],
          ),
        ],
      );
      expect(sealed.catalog[4], version);
      files[hex(id(22))] = sealed.catalog;
      files[hex(id(30))] = Uint8List(0);
      files[hex(id(31))] = Uint8List.fromList([
        99,
        88,
        77,
      ]); // Unknown unreferenced bytes.
      for (final entry in files.entries) {
        await File('${directory.path}/${entry.key}.enc')
            .writeAsBytes(entry.value, flush: true);
      }
      await File('${directory.path}/head.enc')
          .writeAsBytes(sealed.head, flush: true);
      return (head: sealed.head, files: files);
    } finally {
      keys.close();
      content.dispose();
    }
  }

  Future<void> verifySelected(
    SecureKey root,
    Uint8List head,
    ExperimentalPreservationTarget target,
    int version,
  ) async {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final selected = keys.openHead(head), bytes = BytesBuilder();
      await for (final chunk in target.readObject(selected.catalogId)) {
        bytes.add(chunk);
      }
      final opened = keys.openCatalog(selected, bytes.takeBytes());
      final doc = keys.documents(opened).single;
      expect(doc.name, 'Generated shared policy');
      if (version >= 6) {
        expect(doc.customTypeName, 'Shared policy');
        expect(
          doc.assets.single.fileMetadata!.sourceName,
          'Generated policy.pdf',
        );
      }
      expect(doc.createdAtUtc, DateTime.utc(2026, 1, 1));
      expect(doc.updatedAtUtc, version >= 7 ? DateTime.utc(2026, 2, 3) : null);
      expect(doc.personIds, version >= 2 ? {'self', 'family'} : {'self'});
      if (version >= 2) {
        expect(
          keys.household(opened)!.profile.preferredName,
          'Generated owner',
        );
        expect(keys.household(opened)!.members.single.name, 'Generated family');
      }
      if (version >= 3)
        expect(keys.trips(opened)!.trips.single.name, 'Generated trip');
      final sinks = <Discard>[];
      await keys.verifyAll(
        opened,
        readCiphertext: target.readObject,
        createQuarantine: () {
          final sink = Discard();
          sinks.add(sink);
          return sink;
        },
      );
      expect(sinks.single.seen, 131079);
    } finally {
      keys.close();
    }
  }

  for (var version = 1; version <= 7; version++) {
    test(
      'schema $version native pinned copy preserves actual ciphertext and metadata without publishing a head',
      () async {
        final sourceDirectory = await Directory(
              '${temporary.path}/source-$version',
            ).create(),
            destination = await Directory('${temporary.path}/target-$version')
                .create();
        final root = sodium.secureRandom(32);
        Worker? sourceWorker, targetWorker;
        try {
          final fixture = await seed(sourceDirectory, root, version);
          sourceWorker = await open(sourceDirectory, 'source');
          targetWorker = await open(destination, 'target');
          final source = NativeSource(sourceWorker),
              target = NativeTarget(targetWorker);
          final receipt = await copyExperimentalPreservationObjects(
            sodium: sodium,
            source: source,
            target: target,
            expectedHead: fixture.head,
            checkActive: () {},
          );
          expect(receipt.objects.length, fixture.files.length);
          expect(
            receipt.bytes,
            fixture.files.values.fold<int>(0, (n, bytes) => n + bytes.length),
          );
          expect(await targetWorker.command('headless'), 'HEADLESS');
          for (final entry in fixture.files.entries) {
            expect(
              await File('${destination.path}/${entry.key}.enc').readAsBytes(),
              entry.value,
            );
            expect(
              await File('${sourceDirectory.path}/${entry.key}.enc')
                  .readAsBytes(),
              entry.value,
            );
          }
          expect(
            await File('${sourceDirectory.path}/head.enc').readAsBytes(),
            fixture.head,
          );
          await verifySelected(root, fixture.head, target, version);
          if (version <= 3) {
            await expectLater(
              verifyExperimentalRetainedHistory(
                sodium: sodium,
                rootKey: root,
                vaultId: id(1),
                head: fixture.head,
                readObject: target.readObject,
                checkActive: () {},
                registerKeyRevocation: (_) {},
              ),
              throwsA(isA<ExperimentalLegacyHistoryUnavailable>()),
            );
          } else {
            final cut = await verifyExperimentalRetainedHistory(
              sodium: sodium,
              rootKey: root,
              vaultId: id(1),
              head: fixture.head,
              readObject: target.readObject,
              checkActive: () {},
              registerKeyRevocation: (_) {},
            );
            expect(cut.snapshots.length, 2);
          }
          expect(await targetWorker.command('headless'), 'HEADLESS');
        } finally {
          try {
            await targetWorker?.close();
          } finally {
            try {
              await sourceWorker?.close();
            } finally {
              root.dispose();
            }
          }
        }
      },
    );
  }
  for (final stop in [
    'object_created',
    'object_chunk',
    'object_synced',
    'object_closed',
    'object_directory_synced',
    'fail-object_chunk',
    'corrupt',
  ]) {
    test(
      'native $stop copy failure preserves original and refuses fresh-target restart over partial bytes',
      () async {
        final sourceDirectory = await Directory(
              '${temporary.path}/source-$stop',
            ).create(),
            destination = await Directory('${temporary.path}/target-$stop')
                .create();
        final root = sodium.secureRandom(32);
        Worker? sourceWorker, targetWorker;
        try {
          final fixture = await seed(sourceDirectory, root, 5);
          sourceWorker = await open(sourceDirectory, 'source');
          targetWorker = await open(destination, 'target', stop);
          final source = NativeSource(sourceWorker),
              target = NativeTarget(targetWorker);
          await expectLater(
            copyExperimentalPreservationObjects(
              sodium: sodium,
              source: source,
              target: target,
              expectedHead: fixture.head,
              checkActive: () {},
            ),
            throwsA(anything),
          );
          expect(source.onRevoked, isNull);
          expect(await File('${destination.path}/head.enc').exists(), isFalse);
          for (final entry in fixture.files.entries) {
            expect(
              await File('${sourceDirectory.path}/${entry.key}.enc')
                  .readAsBytes(),
              entry.value,
            );
          }
          expect(
            await File('${sourceDirectory.path}/head.enc').readAsBytes(),
            fixture.head,
          );
          await targetWorker.close();
          targetWorker = null;
          final partial = <String, Uint8List>{};
          await for (final entry in destination.list()) {
            if (entry.path.endsWith('.enc'))
              partial[entry.path] = await File(entry.path).readAsBytes();
          }
          expect(partial, isNotEmpty);
          await expectLater(open(destination, 'target'), throwsA(anything));
          for (final entry in partial.entries) {
            expect(await File(entry.key).readAsBytes(), entry.value);
          }
          expect(await File('${destination.path}/head.enc').exists(), isFalse);
        } finally {
          try {
            await targetWorker?.close();
          } finally {
            try {
              await sourceWorker?.close();
            } finally {
              root.dispose();
            }
          }
        }
      },
    );
  }
}
