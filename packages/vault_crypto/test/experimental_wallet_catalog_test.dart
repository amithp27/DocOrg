import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List value) =>
    value.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

final class Sink implements ExperimentalPlaintextQuarantine {
  Sink({this.onAppend, this.failDiscard = false});
  final void Function()? onAppend;
  final bool failDiscard;
  int seen = 0, discards = 0;
  @override
  Future<void> append(Uint8List chunk) async {
    seen += chunk.length;
    onAppend?.call();
  }

  @override
  Future<void> discard() async {
    discards++;
    if (failDiscard) throw StateError('Cleanup failed');
  }
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root, content;
  late ExperimentalWalletCatalogSession session;
  late Map<String, List<Uint8List>> objects;
  late ExperimentalCatalogDocument document;
  late ({Uint8List catalog, Uint8List head}) sealed;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    root = sodium.secureRandom(32);
    content = sodium.secureRandom(32);
    session = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(10),
    );
    objects = {};
    final assets = <ExperimentalCatalogAsset>[];
    for (final number in [3, 4]) {
      final wire = await ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: content,
        context: ExperimentalPayloadContext(
          vaultId: id(10),
          documentId: id(1),
          payloadId: id(number),
        ),
        plaintext: Stream.value(Uint8List(100 + number)),
        checkActive: () {},
      ).toList();
      objects[hex(id(number))] = wire;
      assets.add(
        ExperimentalCatalogAsset(
          payloadId: id(number),
          ciphertextBytes: wire.fold(0, (n, x) => n + x.length),
          digest: await sodium.crypto.genericHash.stream(
            messages: Stream.fromIterable(wire),
            outLen: 32,
          ),
          contentKey: content,
        ),
      );
    }
    document = ExperimentalCatalogDocument(
      documentId: id(1),
      name: 'Family policy',
      kind: ExperimentalDocumentKind.insurance,
      createdAtUtc: DateTime.utc(2026, 11, 10, 4, 30),
      personIds: {'self', 'family-2'},
      assets: assets,
    );
    sealed = session.seal(
      snapshotId: id(11),
      catalogId: id(2),
      documents: [document],
    );
  });
  tearDown(() {
    session.close();
    content.dispose();
    root.dispose();
  });
  ExperimentalOpenedCatalog open() =>
      session.openCatalog(session.openHead(sealed.head), sealed.catalog);
  Stream<Uint8List> read(Uint8List key) =>
      Stream.fromIterable(objects[hex(key)]!);

  ({Uint8List catalog, Uint8List head}) authenticatedMutation(
    Uint8List Function(Uint8List) mutate, {
    int? catalogVersion,
  }) {
    final catalogKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'DSCATA01',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    final headKey = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: 'DSHEAD01',
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    Uint8List? original, changed, headPlain;
    try {
      final header = Uint8List.fromList(sealed.catalog.sublist(0, 77));
      original = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: Uint8List.sublistView(sealed.catalog, 77),
        nonce: Uint8List.sublistView(header, 53),
        key: catalogKey,
        additionalData: header,
      );
      changed = mutate(original);
      if (catalogVersion != null) header[4] = catalogVersion;
      final nonce = sodium.randombytes.buf(24);
      header.setRange(53, 77, nonce);
      final catalog = Uint8List.fromList([
        ...header,
        ...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: changed,
          nonce: nonce,
          key: catalogKey,
          additionalData: header,
        ),
      ]);
      final headHeader = Uint8List.fromList(sealed.head.sublist(0, 45));
      headPlain = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: Uint8List.sublistView(sealed.head, 45),
        nonce: Uint8List.sublistView(headHeader, 21),
        key: headKey,
        additionalData: headHeader,
      );
      ByteData.sublistView(headPlain).setUint32(32, catalog.length, Endian.big);
      headPlain.setRange(
        36,
        68,
        sodium.crypto.genericHash.call(message: catalog, outLen: 32),
      );
      final headNonce = sodium.randombytes.buf(24);
      headHeader.setRange(21, 45, headNonce);
      final head = Uint8List.fromList([
        ...headHeader,
        ...sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
          message: headPlain,
          nonce: headNonce,
          key: headKey,
          additionalData: headHeader,
        ),
      ]);
      return (catalog: catalog, head: head);
    } finally {
      original?.fillRange(0, original.length, 0);
      changed?.fillRange(0, changed.length, 0);
      headPlain?.fillRange(0, headPlain.length, 0);
      catalogKey.dispose();
      headKey.dispose();
    }
  }

  test('authenticated unknown catalog version is refused without rewriting legacy bytes', () {
    final original = Uint8List.fromList(sealed.catalog);
    final future = authenticatedMutation(Uint8List.fromList, catalogVersion: 4);
    expect(
      () => session.openCatalog(session.openHead(future.head), future.catalog),
      throwsFormatException,
    );
    expect(sealed.catalog, original);
    expect(session.documents(open()).length, 1);
  });
  test(
    'V2 household schema is authenticated and cannot silently downgrade to V1',
    () {
      sealed = session.seal(
        snapshotId: id(11),
        catalogId: id(2),
        documents: [document],
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
          members: [
            ExperimentalFamilyMember(id: 'family-2', name: 'Fictional family'),
          ],
        ),
      );
      expect(sealed.catalog[4], 2);
      expect(session.household(open())!.members.single.id, 'family-2');
      final mismatch = authenticatedMutation(
        Uint8List.fromList,
        catalogVersion: 1,
      );
      expect(
        () => session.openCatalog(
          session.openHead(mismatch.head),
          mismatch.catalog,
        ),
        throwsA(anything),
      );
      final unsupported = authenticatedMutation((plain) {
        final copy = Uint8List.fromList(plain);
        // Canonical household starts after its bounded u32 byte length.
        expect(copy.sublist(4, 10), [123, 34, 118, 34, 58, 49]);
        copy[9] = 50;
        return copy;
      });
      expect(
        () => session.openCatalog(
          session.openHead(unsupported.head),
          unsupported.catalog,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'selected asset proof binds exact catalog, source and private quarantine',
    () async {
      final catalog = open(), sink = Sink();
      final reads = <String>[];
      final proof = await session.verifyAsset(
        catalog,
        documentId: id(1),
        payloadId: id(3),
        readCiphertext: (key) {
          reads.add(hex(key));
          return read(key);
        },
        createQuarantine: () => sink,
      );
      expect(reads, [hex(id(3))]);
      expect(sink.seen, 103);
      expect(sink.discards, 0);
      session.requireVerifiedAsset(
        proof,
        catalog,
        documentId: id(1),
        payloadId: id(3),
        quarantine: sink,
      );
      expect(
        () => session.requireVerifiedAsset(
          proof,
          catalog,
          documentId: id(1),
          payloadId: id(4),
          quarantine: sink,
        ),
        throwsStateError,
      );
      expect(
        () => session.requireVerifiedAsset(
          proof,
          catalog,
          documentId: id(1),
          payloadId: id(3),
          quarantine: Sink(),
        ),
        throwsStateError,
      );
      expect(
        () => session.requireVerifiedAsset(
          proof,
          open(),
          documentId: id(1),
          payloadId: id(3),
          quarantine: sink,
        ),
        throwsStateError,
      );
      session.close();
      expect(
        () => session.requireVerifiedAsset(
          proof,
          catalog,
          documentId: id(1),
          payloadId: id(3),
          quarantine: sink,
        ),
        throwsStateError,
      );
      await sink.discard();
    },
  );
  test(
    'selected asset corruption and lock discard quarantine exactly once',
    () async {
      final catalog = open();
      final corrupt = Sink();
      Stream<Uint8List> changed(Uint8List key) async* {
        final bytes = Uint8List.fromList(
          objects[hex(key)]!.expand((b) => b).toList(),
        );
        bytes[bytes.length - 1] ^= 1;
        yield bytes;
      }

      await expectLater(
        session.verifyAsset(
          catalog,
          documentId: id(1),
          payloadId: id(3),
          readCiphertext: changed,
          createQuarantine: () => corrupt,
        ),
        throwsA(anything),
      );
      expect(corrupt.discards, 1);
      final locked = Sink(onAppend: () => session.close());
      await expectLater(
        session.verifyAsset(
          catalog,
          documentId: id(1),
          payloadId: id(3),
          readCiphertext: read,
          createQuarantine: () => locked,
        ),
        throwsA(anything),
      );
      expect(locked.discards, 1);
    },
  );
  test('authenticated malformed catalog fields reject bounds duplicates UTF8 and trailing data', () {
    for (final mutate in <Uint8List Function(Uint8List)>[
      (p) => Uint8List.fromList(p)
        ..[0] = 255
        ..[1] = 255,
      (p) => Uint8List.fromList(p)..fillRange(18, 26, 255),
      (p) => Uint8List.fromList(p)..[26] = 0,
      (p) => Uint8List.fromList(p)..[29] = 255,
      (p) => Uint8List.fromList([...p, 0]),
      (p) {
        final people = 29 + ByteData.sublistView(p).getUint16(27, Endian.big);
        final firstSize = ByteData.sublistView(p)
            .getUint16(people + 1, Endian.big);
        final second = people + 3 + firstSize;
        final secondSize = ByteData.sublistView(p)
            .getUint16(second, Endian.big);
        return Uint8List.fromList([
          ...p.sublist(0, second),
          ...p.sublist(people + 1, second),
          ...p.sublist(second + 2 + secondSize),
        ]);
      },
    ]) {
      final candidate = authenticatedMutation(mutate);
      expect(
        () => session.openCatalog(
          session.openHead(candidate.head),
          candidate.catalog,
        ),
        throwsFormatException,
      );
    }
  });

  test(
    'oversized serialization fails and borrowed source key remains usable',
    () {
      final people = {for (var i = 0; i < 32; i++) '$i${'p' * 120}'};
      final large = [
        for (var i = 0; i < 20; i++)
          ExperimentalCatalogDocument(
            documentId: id(20 + i),
            name: 'Synthetic policy',
            kind: ExperimentalDocumentKind.insurance,
            createdAtUtc: DateTime.utc(2026),
            personIds: people,
            assets: [
              ExperimentalCatalogAsset(
                payloadId: id(150 + i),
                ciphertextBytes: 1,
                digest: Uint8List(32),
                contentKey: content,
              ),
            ],
          ),
      ];
      expect(
        () => session.seal(
          snapshotId: id(11),
          catalogId: id(2),
          documents: large,
        ),
        throwsFormatException,
      );
      expect(content.runUnlockedSync((bytes) => bytes.length), 32);
      expect(
        () => ExperimentalCatalogDocument(
          documentId: id(1),
          name: '\uD800',
          kind: ExperimentalDocumentKind.custom,
          createdAtUtc: DateTime.utc(2026),
          personIds: {'self'},
          assets: document.assets,
        ),
        throwsArgumentError,
      );
    },
  );

  test('encrypted catalog reopens names owners UTC dates and multiple assets with session-owned keys', () async {
    session.close();
    session = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(10),
    );
    final catalog = open(), documents = session.documents(catalog);
    expect(documents.single.name, 'Family policy');
    expect(documents.single.personIds, {'self', 'family-2'});
    expect(documents.single.createdAtUtc, document.createdAtUtc);
    expect(documents.single.assets.length, 2);
    final sinks = <Sink>[];
    final proof = await session.verifyAll(
      catalog,
      readCiphertext: read,
      createQuarantine: () {
        final s = Sink();
        sinks.add(s);
        return s;
      },
    );
    expect(sinks.map((s) => s.seen), [103, 104]);
    expect(sinks.every((s) => s.discards == 1), isTrue);
    expect(session.headForCommit(proof, sealed.head), sealed.head);
    final changed = session.seal(
      snapshotId: id(12),
      catalogId: id(5),
      documents: [document],
    );
    expect(
      () => session.headForCommit(proof, changed.head),
      throwsFormatException,
    );
    session.close();
    expect(() => session.headForCommit(proof, sealed.head), throwsStateError);
    expect(() => session.documents(catalog), throwsStateError);
  });
  test('head and catalog reject every changed byte wrong vault key and foreign session', () {
    for (var i = 0; i < sealed.head.length; i++) {
      final changed = Uint8List.fromList(sealed.head)..[i] ^= 1;
      expect(
        () => session.openHead(changed),
        throwsA(anything),
        reason: 'head byte $i',
      );
    }
    final head = session.openHead(sealed.head);
    for (var i = 0; i < sealed.catalog.length; i++) {
      final changed = Uint8List.fromList(sealed.catalog)..[i] ^= 1;
      expect(
        () => session.openCatalog(head, changed),
        throwsA(anything),
        reason: 'catalog byte $i',
      );
    }
    final other = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(99),
    );
    try {
      expect(() => other.openHead(sealed.head), throwsFormatException);
      expect(() => other.openCatalog(head, sealed.catalog), throwsStateError);
    } finally {
      other.close();
    }
    final wrong = sodium.secureRandom(32),
        wrongSession = ExperimentalWalletCatalogSession.open(
          sodium: sodium,
          rootKey: wrong,
          vaultId: id(10),
        );
    try {
      expect(() => wrongSession.openHead(sealed.head), throwsA(anything));
    } finally {
      wrongSession.close();
      wrong.dispose();
    }
    expect(() => session.openHead(Uint8List(1)), throwsFormatException);
    final substitute = session.seal(
      snapshotId: id(11),
      catalogId: id(2),
      documents: [document],
    );
    expect(
      () => session.openCatalog(head, substitute.catalog),
      throwsFormatException,
    );
  });
  test('missing corrupt and valid substituted payloads cannot authorize publication', () async {
    final catalog = open();
    for (final mode in ['missing', 'corrupt', 'valid-substitute']) {
      List<Uint8List>? replacement;
      if (mode == 'corrupt') {
        replacement = objects[hex(id(3))]!.map(Uint8List.fromList).toList();
        replacement.last.last ^= 1;
      }
      if (mode == 'valid-substitute')
        replacement = await ExperimentalStreamPipeline.encrypt(
          sodium: sodium,
          key: content,
          context: ExperimentalPayloadContext(
            vaultId: id(10),
            documentId: id(1),
            payloadId: id(3),
          ),
          plaintext: Stream.value(Uint8List(103)),
          checkActive: () {},
        ).toList();
      final sinks = <Sink>[];
      await expectLater(
        session.verifyAll(
          catalog,
          readCiphertext: (key) {
            if (hex(key) == hex(id(3)))
              return replacement == null
                  ? Stream.error(StateError('Missing'))
                  : Stream.fromIterable(replacement);
            return read(key);
          },
          createQuarantine: () {
            final s = Sink();
            sinks.add(s);
            return s;
          },
        ),
        throwsA(anything),
        reason: mode,
      );
      expect(sinks.length, 1);
      expect(sinks.single.discards, 1);
    }
  });
  test('lock and failed cleanup reject verification without reviving old catalog tokens', () async {
    final catalog = open(), sink = Sink(onAppend: () => session.close());
    await expectLater(
      session.verifyAll(
        catalog,
        readCiphertext: read,
        createQuarantine: () => sink,
      ),
      throwsA(anything),
    );
    expect(sink.discards, 1);
    session = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(10),
    );
    expect(() => session.documents(catalog), throwsStateError);
    final fresh = open(), failed = Sink(failDiscard: true);
    await expectLater(
      session.verifyAll(
        fresh,
        readCiphertext: read,
        createQuarantine: () => failed,
      ),
      throwsStateError,
    );
    expect(failed.discards, 1);
  });
  test('document policy and duplicate source references are enforced before catalog sealing', () {
    expect(
      () => ExperimentalCatalogDocument(
        documentId: id(1),
        name: 'Passport',
        kind: ExperimentalDocumentKind.passport,
        createdAtUtc: DateTime.utc(2026),
        personIds: {'self', 'family'},
        assets: document.assets,
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalCatalogDocument(
        documentId: id(1),
        name: 'Card',
        kind: ExperimentalDocumentKind.creditCardPlaceholder,
        createdAtUtc: DateTime.utc(2026),
        personIds: {'self'},
        assets: document.assets,
      ),
      throwsArgumentError,
    );
    expect(
      () => session.seal(
        snapshotId: id(11),
        catalogId: id(2),
        documents: [document, document],
      ),
      throwsFormatException,
    );
    final duplicate = ExperimentalCatalogDocument(
      documentId: id(6),
      name: 'Other',
      kind: ExperimentalDocumentKind.custom,
      createdAtUtc: DateTime.utc(2026),
      personIds: {'self'},
      assets: document.assets,
    );
    expect(
      () => session.seal(
        snapshotId: id(11),
        catalogId: id(2),
        documents: [document, duplicate],
      ),
      throwsFormatException,
    );
    expect(
      () => session.seal(
        snapshotId: id(11),
        catalogId: id(3),
        documents: [document],
      ),
      throwsFormatException,
    );
    final empty = session.seal(
      snapshotId: id(11),
      catalogId: id(2),
      documents: [],
    );
    expect(
      session.documents(
        session.openCatalog(session.openHead(empty.head), empty.catalog),
      ),
      isEmpty,
    );
  });
}
