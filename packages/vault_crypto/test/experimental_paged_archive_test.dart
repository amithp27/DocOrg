import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_paged_archive.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/paged_snapshot_fixture.dart';

/// Transport-only byte fixtures. These are not complete encrypted wallets.
void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late SecureKey recovery, inventory;
  late Uint8List envelope, head;
  late ExperimentalPagedWalletSession session;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    fixture = PagedFixture(sodium);
    recovery = sodium.secureRandom(32);
    inventory = sodium.crypto.kdf.deriveFromKey(
      masterKey: fixture.root,
      context: 'DSPINV02',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    envelope = ExperimentalRecoveryEnvelope.wrap(
      sodium: sodium,
      recoveryKey: recovery,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      envelopeId: pagedId(500),
    );
    session = fixture.session();
    head = session
        .buildSnapshot(
          documents: [],
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        )
        .head;
  });
  tearDown(() {
    session.close();
    inventory.dispose();
    recovery.dispose();
    fixture.close();
  });
  List<ExperimentalPagedArchiveObject> objects(int count) {
    final bytes = <Uint8List>[
      envelope,
      for (var i = 1; i < count; i++) Uint8List.fromList([i % 256]),
    ];
    return [
      for (var i = 0; i < count; i++)
        ExperimentalPagedArchiveObject(
          ExperimentalPagedArchiveEntry(
            objectId: pagedId(500 + i),
            kind: i == 0 ? 8 : 7,
            ciphertextBytes: bytes[i].length,
            digest: sodium.crypto.genericHash.call(
              message: bytes[i],
              outLen: 32,
            ),
          ),
          () => Stream.value(bytes[i]),
        ),
    ];
  }

  Stream<Uint8List> write(
    List<ExperimentalPagedArchiveObject> data, {
    void Function()? check,
  }) => ExperimentalPagedArchive.write(
    sodium: sodium,
    inventoryKey: inventory,
    vaultId: pagedId(1),
    envelopeId: pagedId(500),
    envelope: envelope,
    head: head,
    objects: data,
    checkActive: check ?? () {},
  );
  Future<Uint8List> collect(Stream<Uint8List> stream) async {
    final b = BytesBuilder(copy: false);
    await for (final chunk in stream) b.add(chunk);
    return b.takeBytes();
  }

  Stream<Uint8List> chunks(Uint8List wire, {int size = 65536}) async* {
    for (var at = 0; at < wire.length; at += size)
      yield Uint8List.fromList(
        wire.sublist(at, (at + size).clamp(0, wire.length)),
      );
  }

  Future<int> read(
    Uint8List wire, {
    int chunkSize = 65536,
    void Function()? check,
  }) async {
    var consumed = 0;
    await ExperimentalPagedArchive.read(
      sodium: sodium,
      archive: chunks(wire, size: chunkSize),
      bootstrap: (header) async {
        expect(header.head, head);
        return inventory;
      },
      consume: (entry, source) async {
        final bytes = await collect(source);
        expect(bytes.length, entry.ciphertextBytes);
        consumed++;
      },
      checkActive: check ?? () {},
    );
    return consumed;
  }

  for (final count in [1, 511, 512, 513, 1025]) {
    test(
      '$count entries stream through exact authenticated descriptor groups',
      () async {
        final wire = await collect(write(objects(count)));
        expect(await read(wire, chunkSize: count == 513 ? 1 : 65536), count);
        expect(
          () => ExperimentalBackupArchive.inspectHeader(
            Uint8List.sublistView(
              wire,
              0,
              ExperimentalBackupArchive.headerBytes,
            ),
          ),
          throwsFormatException,
        );
      },
    );
  }
  test(
    'wrong inventory key and modified header/group fail authentication',
    () async {
      final wire = await collect(write(objects(513)));
      final wrong = sodium.secureRandom(32);
      try {
        await expectLater(
          ExperimentalPagedArchive.read(
            sodium: sodium,
            archive: chunks(wire),
            bootstrap: (_) async => wrong,
            consume: (_, stream) async {
              await stream.drain<void>();
            },
            checkActive: () {},
          ),
          throwsA(isA<Exception>()),
        );
      } finally {
        wrong.dispose();
      }
      for (final at in [
        160,
        ExperimentalPagedArchive.headerBytes + 4 + 24 + 10,
      ]) {
        final changed = Uint8List.fromList(wire)..[at] ^= 1;
        await expectLater(read(changed), throwsA(isA<Exception>()));
      }
    },
  );
  test(
    'truncation, altered terminal and trailing bytes are rejected',
    () async {
      final wire = await collect(write(objects(3)));
      for (final cut in [0, 100, 281, wire.length - 39, wire.length - 1])
        await expectLater(
          read(Uint8List.sublistView(wire, 0, cut)),
          throwsFormatException,
        );
      final changed = Uint8List.fromList(wire)..[wire.length - 1] ^= 1;
      await expectLater(read(changed), throwsFormatException);
      await expectLater(
        read(Uint8List.fromList([...wire, 0])),
        throwsFormatException,
      );
    },
  );
  test('ciphertext mutation and underconsuming consumer fail', () async {
    final wire = await collect(write(objects(2)));
    final objectAt = 281 + 4 + 24 + 2 * 53 + 16;
    final changed = Uint8List.fromList(wire)..[objectAt + 10] ^= 1;
    await expectLater(read(changed), throwsFormatException);
    await expectLater(
      ExperimentalPagedArchive.read(
        sodium: sodium,
        archive: chunks(wire),
        bootstrap: (_) async => inventory,
        consume: (_, source) async {},
        checkActive: () {},
      ),
      throwsStateError,
    );
  });
  test('duplicate IDs, missing selected envelope and changed source refuse completion', () async {
    final data = objects(2);
    expect(() => write([data.first, data.first]), throwsFormatException);
    expect(() => write([data.last]), throwsFormatException);
    final wrong = ExperimentalPagedArchiveObject(
      data.last.entry,
      () => Stream.value(Uint8List.fromList([9])),
    );
    await expectLater(
      collect(write([data.first, wrong])),
      throwsFormatException,
    );
  });
  test(
    'oversized/reused input buffers and cancellation respect reader boundaries',
    () async {
      final wire = await collect(write(objects(2)));
      var active = true;
      await expectLater(
        read(
          wire,
          check: () {
            if (!active) throw StateError('Revoked');
            active = false;
          },
        ),
        throwsStateError,
      );
      await expectLater(
        ExperimentalPagedArchive.read(
          sodium: sodium,
          archive: Stream.value(Uint8List(65537)),
          bootstrap: (_) async => inventory,
          consume: (_, source) async {
            await source.drain<void>();
          },
          checkActive: () {},
        ),
        throwsFormatException,
      );
      final scratch = Uint8List(17);
      Stream<Uint8List> reused() async* {
        for (var at = 0; at < wire.length; at += 17) {
          final count = (wire.length - at).clamp(0, 17);
          scratch.setRange(0, count, wire.sublist(at, at + count));
          yield Uint8List.sublistView(scratch, 0, count);
        }
      }

      var count = 0;
      await ExperimentalPagedArchive.read(
        sodium: sodium,
        archive: reused(),
        bootstrap: (_) async => inventory,
        consume: (_, source) async {
          await source.drain<void>();
          count++;
        },
        checkActive: () {},
      );
      expect(count, 2);
    },
  );
  test(
    'authenticated descriptor groups cannot be replayed at another ordinal',
    () async {
      final wire = await collect(write(objects(1024)));
      final groupSize = 4 + 24 + 512 * 53 + 16,
          second = 281 + groupSize + 111 + 511;
      final changed = Uint8List.fromList(wire)
        ..setRange(
          second,
          second + groupSize,
          wire.sublist(281, 281 + groupSize),
        );
      await expectLater(read(changed), throwsA(isA<Exception>()));
    },
  );
}
