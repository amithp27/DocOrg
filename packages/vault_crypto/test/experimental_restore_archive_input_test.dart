import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_restore_archive_input.dart';

import 'support/catalog_archive_fixture.dart';
import 'experimental_retained_backup_test.dart' show Store;

final class Source implements ExperimentalRestoreArchiveSource {
  Source(this.open);
  final Stream<Uint8List> Function() open;
  int opens = 0, interrupts = 0, closes = 0;
  bool failInterrupt = false, failClose = false;
  Future<void> Function()? stop;
  @override
  Stream<Uint8List> read() {
    opens++;
    return open();
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    if (failInterrupt) throw StateError('Generated interrupt failure');
    await stop?.call();
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Generated close failure');
  }
}

Uint8List header() => Uint8List(ExperimentalBackupArchive.headerBytes)
  ..setRange(0, 5, [0x44, 0x53, 0x42, 0x41, 1])
  ..[20] = 20
  ..[36] = 21
  ..[52] = 1
  ..[56] = 1
  ..[58] = 1;

void main() {
  late Source source;
  ExperimentalRestoreArchiveInput? input;
  var current = true;
  setUp(() {
    current = true;
    input = null;
  });
  tearDown(() async {
    source.failClose = false;
    source.failInterrupt = false;
    await input?.close();
  });
  ExperimentalRestoreArchiveInput owner(Stream<Uint8List> Function() open) {
    source = Source(open);
    return input = ExperimentalRestoreArchiveInput(
      source: source,
      isCurrent: () => current,
    );
  }

  test(
    'public header clones identities and rejects malformed routing hints',
    () {
      source = Source(() => const Stream.empty());
      final bytes = header(),
          hint = ExperimentalBackupArchive.inspectHeader(bytes);
      bytes[20] = 99;
      final vault = hint.vaultId;
      vault[15] = 99;
      expect(hint.vaultId, id(20));
      expect(hint.snapshotId, id(21));
      expect(hint.envelopeId, id(1));
      expect(hint.inventoryBytes, 1);
      expect(hint.objectCount, 1);
      for (final bad in [
        Uint8List(58),
        Uint8List(60),
        header()..[4] = 2,
        header()..[56] = 0,
        header()..[58] = 0,
        header()..[53] = 255,
        header()..[57] = 255,
      ]) {
        expect(
          () => ExperimentalBackupArchive.inspectHeader(bad),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'fragmented prefix is read once and exact original bytes are replayed',
    () async {
      final wire = Uint8List.fromList([...header(), 8, 9]);
      final job = owner(() async* {
        for (final value in wire) yield Uint8List.fromList([value]);
      });
      expect((await job.inspect()).snapshotId, id(21));
      final received = await job.stream().expand((bytes) => bytes).toList();
      expect(received, wire);
      expect(source.opens, 1);
      await job.close();
      expect(job.isClosed, isTrue);
      expect(source.closes, 1);
    },
  );

  test(
    'maximum first frame is bounded and detached from source mutation',
    () async {
      final wire = Uint8List(65536)..setRange(0, 59, header());
      final expected = Uint8List.fromList(wire);
      final job = owner(() => Stream.value(wire));
      await job.inspect();
      wire.fillRange(0, wire.length, 0);
      expect(await job.stream().expand((b) => b).toList(), expected);
    },
  );

  test('inspection and consumption are each single use', () async {
    final job = owner(() => Stream.value(header()));
    expect(job.stream, throwsStateError);
    await job.inspect();
    expect(job.inspect, throwsStateError);
    final stream = job.stream();
    expect(job.stream, throwsStateError);
    await stream.drain<void>();
  });

  test(
    'short header empty frames oversized frames and unknown format reject',
    () async {
      for (final bytes in [
        Uint8List(58),
        Uint8List(0),
        Uint8List(65537),
        header()..[4] = 2,
      ]) {
        final job = owner(() => Stream.value(bytes));
        await expectLater(job.inspect(), throwsFormatException);
        await job.close();
        expect(source.closes, 1);
      }
    },
  );

  test('revocation before IO and after header refuses reads', () async {
    final job = owner(() => Stream.value(header()));
    current = false;
    expect(job.inspect, throwsStateError);
    expect(source.opens, 0);
    current = true;
    await job.inspect();
    current = false;
    expect(job.stream, throwsStateError);
  });

  test('source error is not converted into completed archive', () async {
    final job = owner(() async* {
      yield header();
      throw StateError('Generated read failure');
    });
    await job.inspect();
    await expectLater(job.stream().drain<void>(), throwsStateError);
    await job.close();
    expect(source.closes, 1);
  });

  test('inspection stops before requesting later body frames', () async {
    var bodyReads = 0;
    final job = owner(() async* {
      yield header();
      bodyReads++;
      yield Uint8List.fromList([7]);
    });
    await job.inspect();
    expect(bodyReads, 0);
    await job.stream().drain<void>();
    expect(bodyReads, 1);
  });

  test(
    'held body read is interrupted and cannot release a late frame',
    () async {
      final entered = Completer<void>(), allow = Completer<void>();
      final job = owner(() async* {
        yield header();
        entered.complete();
        await allow.future;
        yield Uint8List.fromList([7]);
      });
      source.stop = () async {
        if (!allow.isCompleted) allow.complete();
      };
      await job.inspect();
      final reading = job.stream().toList();
      final rejected = expectLater(reading, throwsStateError);
      await entered.future;
      await job.close();
      await rejected;
      expect(source.closes, 1);
      expect(job.isClosed, isTrue);
    },
  );

  test(
    'held prefix is interrupted before inspection and iterator are joined',
    () async {
      final entered = Completer<void>(), allow = Completer<void>();
      final job = owner(() async* {
        entered.complete();
        await allow.future;
        yield header();
      });
      source.stop = () async {
        if (!allow.isCompleted) allow.complete();
      };
      final reading = job.inspect();
      final rejected = expectLater(reading, throwsStateError);
      await entered.future;
      await job.close();
      await rejected;
      expect(source.interrupts, 1);
      expect(job.isClosed, isTrue);
    },
  );

  test(
    'failed interrupt retains owner and exact retry joins without reopening',
    () async {
      final job = owner(() => Stream.value(header()));
      await job.inspect();
      source.failInterrupt = true;
      await expectLater(job.close(), throwsStateError);
      expect(job.isClosed, isFalse);
      expect(source.closes, 0);
      source.failInterrupt = false;
      await job.close();
      expect(job.isClosed, isTrue);
      expect(source.opens, 1);
    },
  );

  test(
    'failed close retains cleanup and repeat close is coalesced and retryable',
    () async {
      final job = owner(() => Stream.value(header()));
      await job.inspect();
      source.failClose = true;
      final closing = job.close();
      expect(identical(closing, job.close()), isTrue);
      await expectLater(closing, throwsStateError);
      expect(job.isClosed, isFalse);
      source.failClose = false;
      await job.close();
      await job.close();
      expect(source.closes, 2);
      expect(job.inspect, throwsStateError);
    },
  );

  test(
    'downstream early cancellation retains source until explicit joined close',
    () async {
      final job = owner(() async* {
        yield header();
        yield Uint8List.fromList([7]);
      });
      await job.inspect();
      await job.stream().take(1).drain<void>();
      expect(source.closes, 0);
      await job.close();
      expect(source.closes, 1);
    },
  );

  test(
    'public hints route actual restore but altered hints never authenticate',
    () async {
      final sodium = await SodiumSumoInit.init(), data = await fixture(sodium);
      try {
        for (final corrupt in [false, true]) {
          final frames = data.archive.map(Uint8List.fromList).toList();
          if (corrupt) frames.first[36] ^= 1;
          final job = owner(() => Stream.fromIterable(frames));
          final hint = await job.inspect();
          final destination = Store();
          var creates = 0;
          final restored = restoreExperimentalCatalogArchive(
            sodium: sodium,
            recoveryKey: data.recovery,
            expectedVaultId: hint.vaultId,
            expectedSnapshotId: hint.snapshotId,
            expectedEnvelopeId: hint.envelopeId,
            archive: job.stream(),
            createIsolated: () async {
              creates++;
              return destination;
            },
            cleanupIncomplete: (_) async {},
            checkActive: () {},
          );
          if (corrupt) {
            await expectLater(restored, throwsFormatException);
            expect(creates, 0);
          } else {
            await restored;
            expect(destination.head, data.head);
            expect(creates, 1);
          }
          await job.close();
        }
      } finally {
        data.recovery.dispose();
      }
    },
  );
  test('recovery key can be disposed immediately after unwrap before destination IO', () async {
    final sodium = await SodiumSumoInit.init(),
        data = await fixture(sodium),
        borrowed = data.recovery.copy();
    var consumed = 0, creates = 0;
    try {
      final job = owner(() => Stream.fromIterable(data.archive));
      final hint = await job.inspect();
      await restoreExperimentalCatalogArchive(
        sodium: sodium,
        recoveryKey: borrowed,
        expectedVaultId: hint.vaultId,
        expectedSnapshotId: hint.snapshotId,
        expectedEnvelopeId: hint.envelopeId,
        archive: job.stream(),
        onRecoveryKeyConsumed: () {
          consumed++;
          borrowed.dispose();
        },
        createIsolated: () async {
          creates++;
          // Never dereference freed native memory to test disposal. Successful
          // restore after the real dispose proves no subsequent key read.
          expect(consumed, 1);
          return Store();
        },
        cleanupIncomplete: (_) async {},
        checkActive: () {},
      );
      expect(consumed, 1);
      expect(creates, 1);
    } finally {
      borrowed.dispose();
      data.recovery.dispose();
    }
  });
  test(
    'consumed-key observer failure refuses before any destination creation',
    () async {
      final sodium = await SodiumSumoInit.init(), data = await fixture(sodium);
      var creates = 0;
      try {
        final job = owner(() => Stream.fromIterable(data.archive));
        final hint = await job.inspect();
        await expectLater(
          restoreExperimentalCatalogArchive(
            sodium: sodium,
            recoveryKey: data.recovery,
            expectedVaultId: hint.vaultId,
            expectedSnapshotId: hint.snapshotId,
            expectedEnvelopeId: hint.envelopeId,
            archive: job.stream(),
            onRecoveryKeyConsumed: () =>
                throw StateError('Generated observer failure'),
            createIsolated: () async {
              creates++;
              return Store();
            },
            cleanupIncomplete: (_) async {},
            checkActive: () {},
          ),
          throwsStateError,
        );
        expect(creates, 0);
      } finally {
        data.recovery.dispose();
      }
    },
  );
  test('consumed-key revocation is checked before deriving or creating a destination', () async {
    final sodium = await SodiumSumoInit.init(), data = await fixture(sodium);
    var creates = 0;
    void Function()? revoke;
    try {
      final job = owner(() => Stream.fromIterable(data.archive));
      final hint = await job.inspect();
      await expectLater(
        restoreExperimentalCatalogArchive(
          sodium: sodium,
          recoveryKey: data.recovery,
          expectedVaultId: hint.vaultId,
          expectedSnapshotId: hint.snapshotId,
          expectedEnvelopeId: hint.envelopeId,
          archive: job.stream(),
          onRecoveryKeyConsumed: () => revoke!(),
          registerKeyRevocation: (callback) => revoke = callback,
          createIsolated: () async {
            creates++;
            return Store();
          },
          cleanupIncomplete: (_) async {},
          checkActive: () {},
        ),
        throwsStateError,
      );
      expect(creates, 0);
      expect(revoke, isNull);
    } finally {
      data.recovery.dispose();
    }
  });
}
