import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/paged_snapshot_fixture.dart';

final class Sink implements ExperimentalPlaintextQuarantine {
  final chunks = <Uint8List>[];
  int discards = 0;
  Uint8List get bytes => Uint8List.fromList(chunks.expand((v) => v).toList());
  @override
  Future<void> append(Uint8List v) async {
    chunks.add(Uint8List.fromList(v));
  }

  @override
  Future<void> discard() async {
    discards++;
    for (final v in chunks) v.fillRange(0, v.length, 0);
    chunks.clear();
  }
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late PagedMemoryStore store;
  late ExperimentalPagedWalletSession keys;
  late ExperimentalOpenedPagedSnapshot snapshot;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    fixture = PagedFixture(sodium);
    store = PagedMemoryStore();
    keys = fixture.session();
    final docs = await fixture.documents(2);
    await fixture.installPayloads(store);
    final candidate = keys.buildSnapshot(
      documents: docs,
      createdAtUtc: DateTime.utc(2026),
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, candidate);
    snapshot = await keys.openSnapshot(head: candidate.head, source: store);
  });
  tearDown(() {
    keys.close();
    fixture.close();
  });
  test(
    'private asset proof binds snapshot, selection and exact quarantine',
    () async {
      final sink = Sink(),
          proof = await keys.verifyAsset(
            snapshot,
            documentId: pagedId(1000),
            payloadId: pagedId(100000),
            readCiphertext: store.readObject,
            createQuarantine: () => sink,
          );
      expect(sink.bytes, [0, 1]);
      keys.requireVerifiedAsset(
        proof,
        snapshot,
        documentId: pagedId(1000),
        payloadId: pagedId(100000),
        quarantine: sink,
      );
      expect(
        () => keys.requireVerifiedAsset(
          proof,
          snapshot,
          documentId: pagedId(1001),
          payloadId: pagedId(100001),
          quarantine: sink,
        ),
        throwsStateError,
      );
      expect(
        () => keys.requireVerifiedAsset(
          proof,
          snapshot,
          documentId: pagedId(1000),
          payloadId: pagedId(100000),
          quarantine: Sink(),
        ),
        throwsStateError,
      );
      snapshot.close();
      expect(
        () => keys.requireVerifiedAsset(
          proof,
          snapshot,
          documentId: pagedId(1000),
          payloadId: pagedId(100000),
          quarantine: sink,
        ),
        throwsStateError,
      );
      await sink.discard();
    },
  );
  test('prepared paged original replays once and permits a fresh preparation after close', () async {
    final prepared = await keys.prepareAssetReplay(
          snapshot,
          documentId: pagedId(1000),
          payloadId: pagedId(100000),
          readCiphertext: store.readObject,
          checkCurrent: () {},
        ),
        output = BytesBuilder();
    expect(prepared.plaintextBytes, 2);
    await keys.replayAsset(
      prepared,
      snapshot,
      documentId: pagedId(1000),
      payloadId: pagedId(100000),
      readCiphertext: store.readObject,
      append: (v) async {
        output.add(v);
      },
      checkCurrent: () {},
    );
    expect(output.toBytes(), [0, 1]);
    expect(
      () => keys.replayAsset(
        prepared,
        snapshot,
        documentId: pagedId(1000),
        payloadId: pagedId(100000),
        readCiphertext: store.readObject,
        append: (_) async {},
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    prepared.close();
    final next = await keys.prepareAssetReplay(
      snapshot,
      documentId: pagedId(1001),
      payloadId: pagedId(100001),
      readCiphertext: store.readObject,
      checkCurrent: () {},
    );
    next.close();
  });
  test(
    'corrupted file is discarded and never issues a private asset proof',
    () async {
      final sink = Sink();
      store.objects[pagedHex(pagedId(100000))]![20] ^= 1;
      await expectLater(
        keys.verifyAsset(
          snapshot,
          documentId: pagedId(1000),
          payloadId: pagedId(100000),
          readCiphertext: store.readObject,
          createQuarantine: () => sink,
        ),
        throwsA(isA<Exception>()),
      );
      expect(sink.discards, 1);
      expect(sink.bytes, isEmpty);
    },
  );
  test(
    'caller buffer mutation cannot relabel a verified asset proof',
    () async {
      final document = pagedId(1000), payload = pagedId(100000), sink = Sink();
      final proof = await keys.verifyAsset(
        snapshot,
        documentId: document,
        payloadId: payload,
        readCiphertext: store.readObject,
        createQuarantine: () {
          document.setAll(0, pagedId(1001));
          payload.setAll(0, pagedId(100001));
          return sink;
        },
      );
      expect(sink.bytes, [0, 1]);
      keys.requireVerifiedAsset(
        proof,
        snapshot,
        documentId: pagedId(1000),
        payloadId: pagedId(100000),
        quarantine: sink,
      );
      expect(
        () => keys.requireVerifiedAsset(
          proof,
          snapshot,
          documentId: document,
          payloadId: payload,
          quarantine: sink,
        ),
        throwsStateError,
      );
      await sink.discard();
    },
  );
  test('closing snapshot invalidates an unconsumed preparation before plaintext output', () async {
    final prepared = await keys.prepareAssetReplay(
      snapshot,
      documentId: pagedId(1000),
      payloadId: pagedId(100000),
      readCiphertext: store.readObject,
      checkCurrent: () {},
    );
    snapshot.close();
    var written = 0;
    expect(
      () => keys.replayAsset(
        prepared,
        snapshot,
        documentId: pagedId(1000),
        payloadId: pagedId(100000),
        readCiphertext: store.readObject,
        append: (v) async {
          written += v.length;
        },
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    expect(written, 0);
    prepared.close();
  });
}
