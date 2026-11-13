import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_history_budget.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/document_store_fixture.dart';

Uint8List id(int value) =>
    Uint8List(16)..buffer.asByteData().setUint32(12, value);
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class Sink implements ExperimentalPlaintextQuarantine {
  final bytes = <int>[];
  @override
  Future<void> append(Uint8List part) async => bytes.addAll(part);
  @override
  Future<void> discard() async => bytes.clear();
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late Store store;
  final created = DateTime.utc(2026, 9, 1);
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    root = sodium.secureRandom(32);
    store = Store();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    final content = <SecureKey>[];
    try {
      final genesis = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
        historyGenesis: true,
      );
      store.files[hex(id(3))] = genesis.catalog;
      Future<ExperimentalCatalogAsset> asset(
        int document,
        int payload,
        int value,
      ) async {
        final key = sodium.secureRandom(32);
        content.add(key);
        final bytes = BytesBuilder();
        await for (final part in ExperimentalStreamPipeline.encrypt(
          sodium: sodium,
          key: key,
          context: ExperimentalPayloadContext(
            vaultId: id(1),
            documentId: id(document),
            payloadId: id(payload),
          ),
          plaintext: Stream.value(Uint8List(97)..fillRange(0, 97, value)),
          checkActive: () {},
        )) {
          bytes.add(part);
        }
        final ciphertext = bytes.takeBytes();
        store.files[hex(id(payload))] = ciphertext;
        return ExperimentalCatalogAsset(
          payloadId: id(payload),
          ciphertextBytes: ciphertext.length,
          digest: sodium.crypto.genericHash(message: ciphertext, outLen: 32),
          contentKey: key,
        );
      }

      final docs = [
        ExperimentalCatalogDocument(
          documentId: id(10),
          name: 'Generated shared policy',
          kind: ExperimentalDocumentKind.insurance,
          createdAtUtc: created,
          personIds: {'self', 'family'},
          assets: [await asset(10, 101, 7), await asset(10, 102, 8)],
        ),
        ExperimentalCatalogDocument(
          documentId: id(11),
          name: 'Generated other document',
          kind: ExperimentalDocumentKind.custom,
          createdAtUtc: created,
          personIds: {'self'},
          assets: [await asset(11, 103, 9)],
        ),
      ];
      final initial = keys.seal(
        snapshotId: id(4),
        catalogId: id(5),
        previousHead: genesis.head,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(preferredName: 'Generated name'),
          members: [
            ExperimentalFamilyMember(id: 'family', name: 'Generated member'),
          ],
        ),
        trips: ExperimentalPrivateTrips([
          ExperimentalPrivateTrip(
            id: hex(id(20)),
            name: 'Generated trip',
            createdAtUtc: created,
            updatedAtUtc: created,
            travelerIds: {'self'},
            documentIds: {hex(id(10))},
          ),
        ]),
        documents: docs,
      );
      store.files[hex(id(5))] = initial.catalog;
      store.head = initial.head;
    } finally {
      keys.close();
      for (final key in content) {
        key.dispose();
      }
    }
  });
  tearDown(() => root.dispose());
  Stream<Uint8List> source([int length = 100001]) async* {
    for (var seen = 0; seen < length; seen += 8192) {
      final count = (length - seen).clamp(0, 8192);
      yield Uint8List(count)..fillRange(0, count, 42);
    }
  }

  Future<ExperimentalImportedDocument> replace({
    Uint8List? document,
    Uint8List? payload,
    Uint8List? head,
    Stream<Uint8List>? bytes,
  }) => replaceExperimentalDocumentAsset(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    plaintext: bytes ?? source(),
    documentId: document ?? id(10),
    payloadId: payload ?? id(101),
    reviewedHead: head ?? Uint8List.fromList(store.head!),
    registerKeyRevocation: (_) {},
  );
  Future<void> inspect(
    Uint8List head,
    Future<void> Function(
      ExperimentalWalletCatalogSession,
      ExperimentalOpenedCatalog,
    )
    check,
  ) async {
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final selected = keys.openHead(head);
      await check(
        keys,
        keys.openCatalog(selected, store.files[hex(selected.catalogId)]!),
      );
    } finally {
      keys.close();
    }
  }

  Future<List<int>> read(
    ExperimentalWalletCatalogSession keys,
    ExperimentalOpenedCatalog catalog,
    int document,
    Uint8List payload,
  ) async {
    final sink = Sink();
    await keys.verifyAsset(
      catalog,
      documentId: id(document),
      payloadId: payload,
      readCiphertext: store.readObject,
      createQuarantine: () => sink,
    );
    return sink.bytes;
  }

  test('replaces one file preserving other assets, metadata, trip links and historical original', () async {
    final before = Uint8List.fromList(store.head!);
    final originals = {
      for (final entry in store.files.entries)
        entry.key: Uint8List.fromList(entry.value),
    };
    final result = await replace();
    expect(result.documentId, id(10));
    expect(result.name, 'Generated shared policy');
    expect(result.createdAtUtc, created);
    expect(result.plaintextBytes, 100001);
    for (final entry in originals.entries) {
      expect(store.files[entry.key], entry.value);
    }
    await inspect(store.head!, (keys, catalog) async {
      final docs = keys.documents(catalog);
      expect(docs.length, 2);
      final doc = docs.firstWhere((doc) => hex(doc.documentId) == hex(id(10)));
      expect(doc.name, result.name);
      expect(doc.kind, ExperimentalDocumentKind.insurance);
      expect(doc.personIds, {'self', 'family'});
      expect(doc.createdAtUtc, created);
      expect(doc.updatedAtUtc, isNotNull);
      expect(doc.updatedAtUtc!.isBefore(created), isFalse);
      expect(
        docs.singleWhere((d) => hex(d.documentId) == hex(id(11))).updatedAtUtc,
        isNull,
      );
      expect(doc.assets.length, 2);
      expect(doc.assets[0].payloadId, isNot(id(101)));
      expect(
        await read(keys, catalog, 10, doc.assets[0].payloadId),
        List.filled(100001, 42),
      );
      expect(await read(keys, catalog, 10, id(102)), List.filled(97, 8));
      expect(await read(keys, catalog, 11, id(103)), List.filled(97, 9));
      expect(keys.household(catalog)!.profile.preferredName, 'Generated name');
      expect(keys.trips(catalog)!.trips.single.documentIds, {hex(id(10))});
    });
    await inspect(before, (keys, catalog) async {
      expect(await read(keys, catalog, 10, id(101)), List.filled(97, 7));
    });
  });

  for (final missing in ['document', 'file']) {
    test('unknown $missing refuses before source reading or staging', () async {
      var reads = 0;
      Stream<Uint8List> input() async* {
        reads++;
        yield Uint8List.fromList([1]);
      }

      final head = Uint8List.fromList(store.head!);
      await expectLater(
        replace(
          document: missing == 'document' ? id(90) : id(10),
          payload: missing == 'file' ? id(90) : id(101),
          bytes: input(),
        ),
        throwsStateError,
      );
      expect(reads, 0);
      expect(store.installs, 0);
      expect(store.head, head);
    });
  }

  test(
    'stale review or already replaced file refuses before reading new bytes',
    () async {
      final old = Uint8List.fromList(store.head!);
      await replace();
      final head = Uint8List.fromList(store.head!), installs = store.installs;
      var reads = 0;
      Stream<Uint8List> input() async* {
        reads++;
        yield Uint8List.fromList([1]);
      }

      await expectLater(replace(head: old, bytes: input()), throwsStateError);
      await expectLater(replace(bytes: input()), throwsStateError);
      expect(reads, 0);
      expect(store.installs, installs);
      expect(store.head, head);
    },
  );

  test('invalid context refuses without native IO', () async {
    for (final value in [Uint8List(0), Uint8List(15), Uint8List(16)]) {
      await expectLater(replace(document: value), throwsArgumentError);
      await expectLater(replace(payload: value), throwsArgumentError);
    }
    await expectLater(replace(head: Uint8List(128)), throwsArgumentError);
    expect(store.installs, 0);
    expect(store.reads, isEmpty);
  });

  test(
    'failed source retains committed original and partial encrypted evidence',
    () async {
      final head = Uint8List.fromList(store.head!);
      Stream<Uint8List> broken() async* {
        yield Uint8List.fromList([42]);
        throw StateError('Controlled source failure');
      }

      await expectLater(replace(bytes: broken()), throwsStateError);
      expect(store.head, head);
      expect(store.commits, 0);
      expect(store.installs, 1);
      await inspect(head, (keys, catalog) async {
        expect(await read(keys, catalog, 10, id(101)), List.filled(97, 7));
      });
    },
  );

  test('revocation during staging prevents a head switch', () async {
    final head = Uint8List.fromList(store.head!);
    store.revokeDuringWrite = true;
    await expectLater(replace(), throwsStateError);
    expect(store.head, head);
    expect(store.commits, 0);
  });

  test('lost publication reply preserves new authentic state and reports uncertainty', () async {
    final head = Uint8List.fromList(store.head!);
    store.failAfterCommit = true;
    await expectLater(
      replace(),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    expect(store.head, isNot(head));
    await inspect(store.head!, (keys, catalog) async {
      final doc = keys.documents(catalog).first;
      expect(
        await read(keys, catalog, 10, doc.assets.first.payloadId),
        List.filled(100001, 42),
      );
    });
    await inspect(head, (keys, catalog) async {
      expect(await read(keys, catalog, 10, id(101)), List.filled(97, 7));
    });
  });

  test(
    'replacement keeps the live document count at the catalog bound',
    () async {
      await inspect(store.head!, (keys, catalog) async {
        final docs = [...keys.documents(catalog)], owned = <SecureKey>[];
        try {
          for (
            var i = 0;
            i < ExperimentalWalletCatalogSession.maxDocuments - 2;
            i++
          ) {
            final content = sodium.secureRandom(32);
            owned.add(content);
            final document = id(5000 + i),
                payload = id(6000 + i),
                output = BytesBuilder();
            await for (final part in ExperimentalStreamPipeline.encrypt(
              sodium: sodium,
              key: content,
              context: ExperimentalPayloadContext(
                vaultId: id(1),
                documentId: document,
                payloadId: payload,
              ),
              plaintext: Stream.value(Uint8List.fromList([19])),
              checkActive: () {},
            )) {
              output.add(part);
            }
            final cipher = output.takeBytes();
            store.files[hex(payload)] = cipher;
            docs.add(
              ExperimentalCatalogDocument(
                documentId: document,
                name: 'Generated $i',
                kind: ExperimentalDocumentKind.custom,
                createdAtUtc: created,
                personIds: {'self'},
                assets: [
                  ExperimentalCatalogAsset(
                    payloadId: payload,
                    ciphertextBytes: cipher.length,
                    digest: sodium.crypto.genericHash(
                      message: cipher,
                      outLen: 32,
                    ),
                    contentKey: content,
                  ),
                ],
              ),
            );
          }
          final next = keys.seal(
            snapshotId: id(7000),
            catalogId: id(7001),
            previousHead: store.head,
            documents: docs,
            household: keys.household(catalog),
            trips: keys.trips(catalog),
          );
          store.files[hex(id(7001))] = next.catalog;
          store.head = next.head;
        } finally {
          for (final key in owned) {
            key.dispose();
          }
        }
      });
      await replace(bytes: source(1));
      await inspect(store.head!, (keys, catalog) async {
        expect(
          keys.documents(catalog).length,
          ExperimentalWalletCatalogSession.maxDocuments,
        );
        expect(keys.documents(catalog).first.documentId, id(10));
      });
    },
  );

  test(
    'retained snapshot capacity cannot be bypassed by replacement',
    () async {
      await inspect(store.head!, (keys, catalog) async {
        for (var i = 0; i < 126; i++) {
          final next = keys.seal(
            snapshotId: id(2000 + i),
            catalogId: id(3000 + i),
            previousHead: store.head,
            documents: keys.documents(catalog),
            household: keys.household(catalog),
            trips: keys.trips(catalog),
          );
          store.files[hex(id(3000 + i))] = next.catalog;
          store.head = next.head;
        }
      });
      var reads = 0;
      Stream<Uint8List> input() async* {
        reads++;
        yield Uint8List.fromList([42]);
      }

      final head = Uint8List.fromList(store.head!);
      await expectLater(
        replace(bytes: input()),
        throwsA(isA<ExperimentalHistoryCapacityReached>()),
      );
      expect(reads, 0);
      expect(store.installs, 0);
      expect(store.head, head);
    },
  );
}
