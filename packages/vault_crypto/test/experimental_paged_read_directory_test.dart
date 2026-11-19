import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_paged_assets_test.dart' show Sink;
import 'experimental_paged_records_test.dart' show CopyFaultSodium;
import 'experimental_paged_wallet_read_test.dart' show ReadStore;
import 'support/paged_snapshot_fixture.dart';

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late ReadStore store;
  late ExperimentalPagedWalletSession reader;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    fixture = PagedFixture(sodium);
    store = ReadStore(PagedMemoryStore());
    final docs = await fixture.documents(129), builder = fixture.session();
    try {
      final candidate = builder.buildSnapshot(
        documents: docs,
        createdAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      await fixture.installPayloads(store);
      await fixture.install(store, candidate);
      // Test-only source fixture, not a publication/adoption proof.
      await store.commitHead(null, candidate.head);
    } finally {
      builder.close();
    }
    reader = ExperimentalPagedWalletSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
  });
  tearDown(() {
    reader.close();
    fixture.close();
  });
  Future<ExperimentalPagedReadDirectory> open() => reader.openReadDirectory(
    head: store.inner.head!,
    source: store,
    checkCurrent: () {},
  );

  test('prepared directory Download uses one leaf and one-use bound replay', () async {
    final directory = await open(), other = await open();
    store.readIds.clear();
    final prepared = await directory.prepareAssetReplay(
      documentId: pagedId(1128),
      payloadId: pagedId(100128),
    );
    expect(prepared.plaintextBytes, 2);
    expect(store.readIds.where(fixture.payloads.containsKey), [
      pagedHex(pagedId(100128)),
    ]);
    expect(
      () => other.checkPreparedAssetReplay(
        prepared,
        documentId: pagedId(1128),
        payloadId: pagedId(100128),
      ),
      throwsStateError,
    );
    // The borrowed record page was released: another128-key page can be opened.
    await directory.withRecordPage(0, (page) async {
      expect(page.documents, hasLength(128));
    });
    final bytes = BytesBuilder();
    await directory.replayAsset(
      prepared,
      documentId: pagedId(1128),
      payloadId: pagedId(100128),
      readCiphertext: store.readObject,
      append: (chunk) async {
        bytes.add(chunk);
      },
      checkCurrent: () {},
    );
    expect(bytes.toBytes(), [128, 129]);
    expect(
      () => directory.checkPreparedAssetReplay(
        prepared,
        documentId: pagedId(1128),
        payloadId: pagedId(100128),
      ),
      throwsStateError,
    );
    prepared.close();
    directory.close();
    other.close();
  });
  test('closing directory revokes its prepared Download and permits fresh preparation', () async {
    final directory = await open();
    final prepared = await directory.prepareAssetReplay(
      documentId: pagedId(1000),
      payloadId: pagedId(100000),
    );
    directory.close();
    await expectLater(
      directory.replayAsset(
        prepared,
        documentId: pagedId(1000),
        payloadId: pagedId(100000),
        readCiphertext: store.readObject,
        append: (_) async {
          fail('closed source output');
        },
        checkCurrent: () {},
      ),
      throwsStateError,
    );
    final next = await open();
    (await next.prepareAssetReplay(
      documentId: pagedId(1000),
      payloadId: pagedId(100000),
    )).close();
    next.close();
  });
  test(
    'changed head and tampered second-pass original refuse prepared Download',
    () async {
      final directory = await open();
      final prepared = await directory.prepareAssetReplay(
        documentId: pagedId(1000),
        payloadId: pagedId(100000),
      );
      store.inner.objects[pagedHex(pagedId(100000))]![30] ^= 1;
      await expectLater(
        directory.replayAsset(
          prepared,
          documentId: pagedId(1000),
          payloadId: pagedId(100000),
          readCiphertext: store.readObject,
          append: (_) async {
            fail('tampered output');
          },
          checkCurrent: () {},
        ),
        throwsFormatException,
      );
      prepared.close();
      directory.close();
      final next = await open();
      final clean = await next.prepareAssetReplay(
        documentId: pagedId(1128),
        payloadId: pagedId(100128),
      );
      store.inner.head![128] ^= 1;
      await expectLater(
        next.replayAsset(
          clean,
          documentId: pagedId(1128),
          payloadId: pagedId(100128),
          readCiphertext: store.readObject,
          append: (_) async {
            fail('changed head output');
          },
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      clean.close();
      next.close();
    },
  );
  test('selected original uses one page and binds exact IDs, directory and quarantine', () async {
    final directory = await open(),
        sink = Sink(),
        document = pagedId(1000),
        payload = pagedId(100000);
    final expectedDocument = Uint8List.fromList(document),
        expectedPayload = Uint8List.fromList(payload);
    final proof = await directory.verifyAsset(
      documentId: document,
      payloadId: payload,
      createQuarantine: () {
        document[15] ^= 1;
        payload[15] ^= 1;
        return sink;
      },
    );
    expect(sink.bytes, [0, 1]);
    directory.requireVerifiedAsset(
      proof,
      documentId: expectedDocument,
      payloadId: expectedPayload,
      quarantine: sink,
    );
    expect(
      () => directory.requireVerifiedAsset(
        proof,
        documentId: document,
        payloadId: payload,
        quarantine: sink,
      ),
      throwsStateError,
    );
    expect(
      () => directory.requireVerifiedAsset(
        proof,
        documentId: expectedDocument,
        payloadId: expectedPayload,
        quarantine: Sink(),
      ),
      throwsStateError,
    );
    directory.close();
    expect(
      () => directory.requireVerifiedAsset(
        proof,
        documentId: expectedDocument,
        payloadId: expectedPayload,
        quarantine: sink,
      ),
      throwsStateError,
    );
  });
  test(
    'head changes while decrypting selected original discard staged bytes',
    () async {
      final directory = await open(),
          sink = Sink(),
          old = Uint8List.fromList(store.inner.head!);
      store.beforeRead = () async {
        if (store.readIds.last == pagedHex(pagedId(100000)))
          store.inner.head = Uint8List.fromList(old)..[20] ^= 1;
      };
      await expectLater(
        directory.verifyAsset(
          documentId: pagedId(1000),
          payloadId: pagedId(100000),
          createQuarantine: () => sink,
        ),
        throwsStateError,
      );
      expect(sink.bytes, isEmpty);
      expect(sink.discards, 1);
      store.inner.head = old;
      directory.close();
    },
  );
  test('missing selected document never allocates plaintext staging', () async {
    final directory = await open();
    var calls = 0;
    await expectLater(
      directory.verifyAsset(
        documentId: pagedId(9999),
        payloadId: pagedId(100000),
        createQuarantine: () {
          calls++;
          return Sink();
        },
      ),
      throwsFormatException,
    );
    expect(calls, 0);
    directory.close();
  });
  test('directory reads no record pages or payloads, then leases all 129 records within 128-key budget', () async {
    final directory = await open(), initialReads = store.readIds.toSet();
    expect(directory.recordCount, 129);
    expect(directory.pageCount, greaterThan(1));
    expect(store.readIds.length, lessThan(directory.pageCount + 2));
    final names = <String>[];
    for (var i = 0; i < directory.pageCount; i++) {
      names.addAll(
        await directory.withRecordPage(
          i,
          (page) async => page.documents.map((d) => d.name).toList(),
        ),
      );
    }
    expect(names, List.generate(129, (i) => 'Generated $i'));
    expect(
      store.readIds.toSet().length,
      initialReads.length + directory.pageCount,
    );
    expect(
      store.readIds.toSet().intersection(fixture.payloads.keys.toSet()),
      isEmpty,
    );
    directory.close();
    expect(() => directory.recordCount, throwsStateError);
  });
  test(
    'eager snapshot exceeds the same key budget and lazy reads do not',
    () async {
      await expectLater(
        reader.openSnapshot(head: store.inner.head!, source: store),
        throwsFormatException,
      );
      final directory = await open();
      for (var i = 0; i < directory.pageCount; i++) {
        expect(
          await directory.withRecordPage(i, (p) async => p.documents.length),
          greaterThan(0),
        );
      }
      directory.close();
    },
  );
  test(
    'one lease only; callback objects are revoked before next page',
    () async {
      final directory = await open(),
          entered = Completer<void>(),
          release = Completer<void>();
      late ExperimentalOpenedPagedRecords borrowed;
      final pending = directory.withRecordPage(0, (p) async {
        borrowed = p;
        entered.complete();
        await release.future;
        return p.documents.length;
      });
      await entered.future;
      await expectLater(
        directory.withRecordPage(1, (_) async => 1),
        throwsStateError,
      );
      release.complete();
      await pending;
      expect(() => borrowed.documents, throwsStateError);
      expect(
        await directory.withRecordPage(1, (p) async => p.documents.length),
        greaterThan(0),
      );
      directory.close();
    },
  );
  test(
    'head change during callback prevents returning even copied DTO results',
    () async {
      final directory = await open(),
          original = Uint8List.fromList(store.inner.head!);
      await expectLater(
        directory.withRecordPage(0, (p) async {
          final result = p.documents.map((d) => d.name).toList();
          store.inner.head = Uint8List.fromList(original)..[20] ^= 1;
          return result;
        }),
        throwsStateError,
      );
      store.inner.head = original;
      expect(
        await directory.withRecordPage(0, (p) async => p.documents.length),
        greaterThan(0),
      );
      directory.close();
    },
  );
  test(
    'close during pending read prevents acquiring keys or invoking callback',
    () async {
      final directory = await open(),
          entered = Completer<void>(),
          release = Completer<void>();
      var invoked = false;
      store.beforeRead = () async {
        entered.complete();
        await release.future;
      };
      final pending = directory.withRecordPage(0, (_) async {
        invoked = true;
        return 1;
      });
      final assertion = expectLater(pending, throwsStateError);
      await entered.future;
      directory.close();
      release.complete();
      await assertion;
      expect(invoked, isFalse);
    },
  );
  test(
    'callback failure releases the lease and later reads remain usable',
    () async {
      final directory = await open();
      ExperimentalOpenedPagedRecords? borrowed;
      await expectLater(
        directory.withRecordPage(0, (page) async {
          borrowed = page;
          throw StateError('Generated reader failure');
        }),
        throwsStateError,
      );
      expect(() => borrowed!.documents, throwsStateError);
      expect(
        await directory.withRecordPage(0, (p) async => p.documents.length),
        greaterThan(0),
      );
      directory.close();
    },
  );
  test('head replaced during page loading never reaches callback', () async {
    var invoked = false;
    final directory = await open(),
        original = Uint8List.fromList(store.inner.head!);
    store.beforeRead = () async {
      store.inner.head = Uint8List.fromList(original)..[20] ^= 1;
    };
    await expectLater(
      directory.withRecordPage(0, (_) async {
        invoked = true;
        return 1;
      }),
      throwsStateError,
    );
    expect(invoked, isFalse);
    expect(store.inner.head, isNot(original));
    store.inner.head = original;
    store.beforeRead = null;
    directory.close();
  });
  test(
    'failed page key disposal closes directory and retains exact session retry',
    () async {
      final fault = CopyFaultSodium(sodium)..failClose = true;
      final session = ExperimentalPagedWalletSession.open(
        sodium: fault,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        keyBudget: 128,
      );
      final directory = await session.openReadDirectory(
        head: store.inner.head!,
        source: store,
        checkCurrent: () {},
      );
      ExperimentalPagedRecordCleanupRequired? held;
      try {
        await directory.withRecordPage(0, (p) async => p.documents.length);
        fail('Expected retained disposal owner');
      } on ExperimentalPagedRecordCleanupRequired catch (error) {
        held = error;
      }
      try {
        expect(held, isNotNull);
        expect(() => directory.pageCount, throwsStateError);
        for (final key in fault.keys) key.failClose = false;
        held.retryClose();
        expect(fault.keys.every((k) => k.closes > 0), isTrue);
      } finally {
        for (final key in fault.keys) key.failClose = false;
        session.close();
        directory.close();
      }
    },
  );
  test(
    'session lock rejects a directory and invalid page indices do no IO',
    () async {
      final directory = await open(), count = store.readIds.length;
      await expectLater(
        directory.withRecordPage(-1, (_) async => 1),
        throwsRangeError,
      );
      await expectLater(
        directory.withRecordPage(directory.pageCount, (_) async => 1),
        throwsRangeError,
      );
      expect(store.readIds.length, count);
      reader.close();
      await expectLater(
        directory.withRecordPage(0, (_) async => 1),
        throwsStateError,
      );
      directory.close();
    },
  );
}
