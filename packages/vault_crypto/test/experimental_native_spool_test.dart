@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_isolate_admission.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/src/native/experimental_ciphertext_spool.dart';

final class _CountingQuarantine implements ExperimentalPlaintextQuarantine {
  int bytes = 0;
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async {
    if (chunk.any((v) => v != 0))
      throw StateError('Unexpected synthetic content');
    bytes += chunk.length;
  }

  @override
  Future<void> discard() async {
    discarded = true;
    bytes = 0;
  }
}

void main() {
  late SodiumSumo sodium;
  late Directory root;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(
    () async => root = await Directory.systemTemp.createTemp('docsafe-test-'),
  );
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test('synthetic 100 MiB is encrypted to disk then authenticated from bounded chunks', () async {
    final key = sodium.secureRandom(32);
    addTearDown(key.dispose);
    final context = ExperimentalPayloadContext(
      vaultId: Uint8List(16),
      documentId: Uint8List(16),
      payloadId: Uint8List(16),
    );
    Stream<Uint8List> input() async* {
      final chunk = Uint8List(65536);
      for (var i = 0; i < 1600; i++) {
        yield chunk;
      }
    }

    final spool = await ExperimentalCiphertextSpool.write(
      parent: root,
      ciphertext: ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: context,
        plaintext: input(),
        checkActive: () {},
      ),
      checkActive: () {},
    );
    addTearDown(spool.dispose);
    expect(await spool.length(), greaterThan(100 * 1024 * 1024));
    final quarantine = _CountingQuarantine();
    await ExperimentalStreamPipeline.decryptToQuarantine(
      sodium: sodium,
      key: key,
      context: context,
      ciphertext: spool.read(),
      quarantine: quarantine,
      checkActive: () {},
    );
    expect(quarantine.bytes, 100 * 1024 * 1024);
    expect(quarantine.discarded, isFalse);
    await spool.dispose();
    await spool.dispose();
    expect(await root.list().toList(), isEmpty);
    await expectLater(spool.read().toList(), throwsStateError);
  });

  test('source failure and session lock remove temporary ciphertext', () async {
    Stream<Uint8List> broken() async* {
      yield Uint8List(3);
      throw StateError('synthetic failure');
    }

    await expectLater(
      ExperimentalCiphertextSpool.write(
        parent: root,
        ciphertext: broken(),
        checkActive: () {},
      ),
      throwsStateError,
    );
    expect(await root.list().toList(), isEmpty);
    var checks = 0;
    await expectLater(
      ExperimentalCiphertextSpool.write(
        parent: root,
        ciphertext: Stream.value(Uint8List(10)),
        checkActive: () {
          if (++checks > 2) throw StateError('session closed');
        },
      ),
      throwsStateError,
    );
    expect(await root.list().toList(), isEmpty);
    await expectLater(
      ExperimentalCiphertextSpool.write(
        parent: root,
        ciphertext: Stream.value(Uint8List(65554)),
        checkActive: () {},
      ),
      throwsFormatException,
    );
    expect(await root.list().toList(), isEmpty);
  });

  test('failed disposal remains observable to every caller', () async {
    final spool = await ExperimentalCiphertextSpool.write(
      parent: root,
      ciphertext: Stream.value(Uint8List.fromList([1, 2, 3])),
      checkActive: () {},
    );
    final chmod = await Process.run('chmod', ['0500', root.path]);
    expect(chmod.exitCode, 0);
    try {
      await expectLater(spool.dispose(), throwsA(isA<FileSystemException>()));
      await expectLater(spool.dispose(), throwsA(isA<FileSystemException>()));
      await expectLater(spool.read().toList(), throwsStateError);
    } finally {
      final restore = await Process.run('chmod', ['0700', root.path]);
      expect(restore.exitCode, 0);
    }
  }, skip: !(Platform.isMacOS || Platform.isLinux));

  test(
    'lock while a source is paused aborts and cleans the partial spool',
    () async {
      var active = true;
      var sourceClosed = false;
      final paused = Completer<void>();
      final release = Completer<void>();
      Stream<Uint8List> source() async* {
        try {
          yield Uint8List.fromList([1, 2, 3]);
          paused.complete();
          await release.future;
          yield Uint8List.fromList([4, 5, 6]);
        } finally {
          sourceClosed = true;
        }
      }

      final writing = ExperimentalCiphertextSpool.write(
        parent: root,
        ciphertext: source(),
        checkActive: () {
          if (!active) throw StateError('Session closed');
        },
      );
      final failure = expectLater(writing, throwsStateError);
      await paused.future;
      active = false;
      release.complete();
      await failure;
      expect(sourceClosed, isTrue);
      expect(await root.list().toList(), isEmpty);
    },
  );

  test('cancelled spool holds same-isolate admission until cleanup', () async {
    final manager = ExperimentalIsolateAdmission();
    final lease = manager.acquire();
    final paused = Completer<void>(), release = Completer<void>();
    Stream<Uint8List> source() async* {
      yield Uint8List.fromList([1, 2, 3]);
      paused.complete();
      await release.future;
      yield Uint8List.fromList([4, 5, 6]);
    }

    try {
      final writing = ExperimentalCiphertextSpool.write(
        parent: root,
        ciphertext: source(),
        checkActive: () {
          if (!lease.isActive) throw StateError('Cancelled');
        },
      );
      final failed = expectLater(writing, throwsStateError);
      await paused.future;
      lease.cancel();
      expect(manager.acquire, throwsStateError);
      release.complete();
      await failed;
      expect(await root.list().toList(), isEmpty);
    } finally {
      if (!release.isCompleted) release.complete();
      await lease.releaseAfterCleanup(() async {});
    }
    final next = manager.acquire();
    expect(next.isActive, isTrue);
    await next.releaseAfterCleanup(() async {});
  });

  test('disposing during a read prevents subsequent chunks', () async {
    final spool = await ExperimentalCiphertextSpool.write(
      parent: root,
      ciphertext: Stream.fromIterable(
        List.generate(4, (_) => Uint8List(65536)),
      ),
      checkActive: () {},
    );
    var chunks = 0;
    await expectLater(() async {
      await for (final _ in spool.read()) {
        chunks++;
        if (chunks == 1) await spool.dispose();
      }
    }(), throwsStateError);
    expect(chunks, 1);
    expect(await root.list().toList(), isEmpty);
  });

  test(
    'process exit leaves a synthetic spool orphan for explicit cleanup',
    () async {
      final worker = File('test/support/synthetic_spool_crash_worker.dart')
          .absolute;
      final result = await Process.run(Platform.resolvedExecutable, [
        worker.path,
        root.path,
      ]);
      expect(
        result.exitCode,
        73,
        reason: 'Worker must stop after the first write',
      );
      final entries = await root.list(followLinks: false).toList();
      expect(entries, hasLength(1));
      final orphan = entries.single;
      expect(orphan, isA<Directory>());
      expect(
        orphan.uri.pathSegments.where((s) => s.isNotEmpty).last,
        startsWith('docsafe-cipher-proof-'),
      );
      final partial = File('${orphan.path}/ciphertext.bin');
      expect(await partial.length(), 4096);
      await (orphan as Directory).delete(recursive: true);
      expect(await root.list().toList(), isEmpty);
    },
  );
}
