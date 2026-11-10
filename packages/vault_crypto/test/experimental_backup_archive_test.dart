import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_backup_archive.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';

import 'support/synthetic_archive_fixture.dart';

Stream<Uint8List> fragments(Uint8List bytes, int size) async* {
  for (var i = 0; i < bytes.length; i += size) {
    yield Uint8List.fromList(
      bytes.sublist(i, (i + size).clamp(0, bytes.length)),
    );
  }
}

void main() {
  late SodiumSumo sodium;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  test('250 MiB synthetic archive transport streams without collecting the archive', () async {
    const size = 250 * 1024 * 1024;
    final block = Uint8List(65536);
    Stream<Uint8List> generated() async* {
      for (var i = 0; i < size ~/ block.length; i++) {
        yield block;
      }
    }

    final digest = await sodium.crypto.genericHash.stream(
      messages: generated(),
      outLen: 32,
    );
    final catalog = Uint8List.fromList([1]);
    final entries = [
      ExperimentalBackupEntry(
        id: fixtureId(2),
        kind: 2,
        length: 1,
        digest: sodium.crypto.genericHash.call(message: catalog, outLen: 32),
      ),
      ExperimentalBackupEntry(
        id: fixtureId(3),
        kind: 3,
        length: size,
        digest: digest,
      ),
    ];
    var objects = 0, received = 0;
    final wire = ExperimentalBackupArchive.write(
      sodium: sodium,
      vaultId: fixtureId(10),
      snapshotId: fixtureId(11),
      envelopeId: fixtureId(1),
      envelope: Uint8List(ExperimentalRecoveryEnvelope.encodedBytes),
      inventory: Uint8List(1),
      objects: [
        ExperimentalArchiveObject(
          entry: entries[0],
          openRead: () => Stream.value(catalog),
        ),
        ExperimentalArchiveObject(entry: entries[1], openRead: generated),
      ],
      checkActive: () {},
    );
    await ExperimentalBackupArchive.read(
      archive: wire,
      checkActive: () {},
      bootstrap: (_) async =>
          (ExperimentalBackupEntry entry, Stream<Uint8List> bytes) async {
            objects++;
            Stream<Uint8List> counting() async* {
              await for (final chunk in bytes) {
                received += chunk.length;
                yield chunk;
              }
            }

            final actual = await sodium.crypto.genericHash.stream(
              messages: counting(),
              outLen: 32,
            );
            expect(sodium.memcmp(actual, entry.digest), isTrue);
          },
    );
    expect(objects, 2);
    expect(received, size + 1);
    // Transport/resource proof only: bootstrap/catalog here are placeholders;
    // authenticated recovery is tested separately with the small fixture.
  }, timeout: const Timeout(Duration(minutes: 3)));
  test('archive and separate synthetic kit recover names and bytes with fragmented input', () async {
    final fixture = await createSyntheticArchive(sodium);
    final bytes = Uint8List.fromList(fixture.archive.expand((x) => x).toList());
    for (final size in [17, 65536]) {
      final result = await restoreSyntheticArchive(
        sodium,
        fragments(bytes, size),
        fixture.kit,
      );
      expect(result.name, 'Synthetic family document');
      expect(result.digest, fixture.digest);
      expect(result.bytes, fixture.size);
    }
  });
  test('wrong secret, changed identities, metadata, payload and completion discard restore', () async {
    final fixture = await createSyntheticArchive(sodium);
    final bytes = Uint8List.fromList(fixture.archive.expand((x) => x).toList());
    final offsets = <int>[];
    var offset = 0;
    for (final chunk in fixture.archive) {
      offsets.add(offset);
      offset += chunk.length;
    }
    // Header, recovery, inventory, catalog frame/digest, catalog, payload frame,
    // payload ciphertext and completion; none may be silently accepted.
    final mutations = [
      0,
      5,
      21,
      37,
      offsets[1] + 80,
      offsets[2] + 80,
      offsets[3] + 21,
      offsets[4] + 80,
      offsets[5] + 21,
      offsets[6] + 80,
      bytes.length - 1,
    ];
    for (final index in mutations) {
      final changed = Uint8List.fromList(bytes)..[index] ^= 1;
      var discarded = false;
      await expectLater(
        restoreSyntheticArchive(
          sodium,
          fragments(changed, 4096),
          fixture.kit,
          onDiscard: () => discarded = true,
        ),
        throwsA(anything),
        reason: 'byte $index',
      );
      expect(discarded, isTrue);
    }
    for (final changed in [
      Uint8List.sublistView(bytes, 0, bytes.length - 1),
      Uint8List.sublistView(bytes, 0, offsets[6] + 100),
      Uint8List.fromList([...bytes, 0]),
    ]) {
      var discarded = false;
      await expectLater(
        restoreSyntheticArchive(
          sodium,
          fragments(changed, 65536),
          fixture.kit,
          onDiscard: () => discarded = true,
        ),
        throwsA(anything),
      );
      expect(discarded, isTrue);
    }
    final wrongKit = Map<String, Object>.of(fixture.kit)
      ..['secret'] = List.filled(32, 0);
    await expectLater(
      restoreSyntheticArchive(sodium, fragments(bytes, 65536), wrongKit),
      throwsA(anything),
    );
  });
  test(
    'transport rejects huge fields, duplicate IDs and unconsumed streams',
    () async {
      final fixture = await createSyntheticArchive(sodium);
      final bytes = Uint8List.fromList(
        fixture.archive.expand((x) => x).toList(),
      );
      final huge = Uint8List.fromList(bytes);
      ByteData.sublistView(huge).setUint32(53, 0xffffffff, Endian.big);
      await expectLater(
        ExperimentalBackupArchive.read(
          archive: fragments(huge, 65536),
          bootstrap: (_) async => (_, _) async {},
          checkActive: () {},
        ),
        throwsFormatException,
      );
      await expectLater(
        ExperimentalBackupArchive.read(
          archive: fragments(bytes, 65536),
          bootstrap: (_) async => (_, _) async {},
          checkActive: () {},
        ),
        throwsStateError,
      );
      final chunks = fixture.archive;
      // Replace payload frame ID with the preceding catalog ID.
      final duplicate = chunks.map(Uint8List.fromList).toList();
      duplicate[5].setRange(0, 16, chunks[3], 0);
      await expectLater(
        restoreSyntheticArchive(
          sodium,
          Stream.fromIterable(duplicate),
          fixture.kit,
        ),
        throwsA(anything),
      );
      await expectLater(
        ExperimentalBackupArchive.read(
          archive: Stream.value(Uint8List(65537)),
          bootstrap: (_) async => (_, _) async {},
          checkActive: () {},
        ),
        throwsFormatException,
      );
    },
  );
  test('export checks actual streamed source and never completes after failure or lock', () async {
    final data = Uint8List.fromList([1, 2, 3]);
    final entry = ExperimentalBackupEntry(
      id: fixtureId(2),
      kind: 2,
      length: data.length,
      digest: sodium.crypto.genericHash.call(message: data, outLen: 32),
    );
    var active = true;
    Stream<Uint8List> write(Stream<Uint8List> Function() source) =>
        ExperimentalBackupArchive.write(
          sodium: sodium,
          vaultId: fixtureId(10),
          snapshotId: fixtureId(11),
          envelopeId: fixtureId(1),
          envelope: Uint8List(ExperimentalRecoveryEnvelope.encodedBytes),
          inventory: Uint8List(1),
          objects: [ExperimentalArchiveObject(entry: entry, openRead: source)],
          checkActive: () {
            if (!active) throw StateError('Locked');
          },
        );
    for (final source in [
      () => Stream.value(Uint8List.fromList([1, 2])),
      () => Stream.value(Uint8List.fromList([1, 2, 4])),
      () => Stream<Uint8List>.error(StateError('Source failed')),
    ]) {
      final emitted = <Uint8List>[];
      await expectLater(write(source).forEach(emitted.add), throwsA(anything));
      expect(emitted.any((x) => x.length == 22), isFalse);
    }
    Stream<Uint8List> locking() async* {
      active = false;
      yield data;
    }

    await expectLater(write(locking).drain<void>(), throwsStateError);
  });
}
