import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_stream_framing.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_catalog_original_source.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';

import 'experimental_verified_stream_replay_test.dart' show FaultKey;
import 'experimental_original_document_copy_test.dart' show Target;

final class ReplayFaultSodium implements SodiumSumo {
  ReplayFaultSodium(this.delegate);
  final SodiumSumo delegate;
  final opened = <FaultKey>[], copies = <FaultKey>[];
  bool failCopyClose = true;
  @override
  CryptoSumo get crypto => delegate.crypto;
  @override
  Randombytes get randombytes => delegate.randombytes;
  @override
  bool memcmp(Uint8List left, Uint8List right) => delegate.memcmp(left, right);
  @override
  SecureKey secureCopy(Uint8List data) {
    final original = FaultKey(delegate.secureCopy(data));
    opened.add(original);
    original.createCopy = () {
      final owned = FaultKey(original.delegate.copy())
        ..failClose = failCopyClose;
      copies.add(owned);
      return owned;
    };
    return original;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected test SDK operation');
}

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

  ({Uint8List catalog, Uint8List head}) wrongDigest() {
    final original = document.assets.first, digest = original.digest..[0] ^= 1;
    return session.seal(
      snapshotId: id(20),
      catalogId: id(21),
      documents: [
        ExperimentalCatalogDocument(
          documentId: document.documentId,
          name: document.name,
          kind: document.kind,
          createdAtUtc: document.createdAtUtc,
          personIds: document.personIds,
          assets: [
            ExperimentalCatalogAsset(
              payloadId: original.payloadId,
              ciphertextBytes: original.ciphertextBytes,
              digest: digest,
              contentKey: content,
            ),
          ],
        ),
      ],
    );
  }

  test('failed preparation key cleanup stays owned by the catalog through close retry', () async {
    final fault = ReplayFaultSodium(sodium), bad = wrongDigest();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: fault,
      rootKey: root,
      vaultId: id(10),
    );
    try {
      final catalog = keys.openCatalog(keys.openHead(bad.head), bad.catalog);
      await expectLater(
        keys.prepareAssetReplay(
          catalog,
          documentId: id(1),
          payloadId: id(3),
          readCiphertext: read,
          checkCurrent: () {},
        ),
        throwsA(isA<ExperimentalCatalogReplayCleanupRequired>()),
      );
      expect(fault.copies.single.closes, 1);
      await expectLater(
        keys.prepareAssetReplay(
          catalog,
          documentId: id(1),
          payloadId: id(3),
          readCiphertext: (_) =>
              throw StateError('Must not read a replacement'),
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      expect(keys.close, throwsStateError);
      expect(fault.opened.every((key) => key.closes == 1), isTrue);
      fault.copies.single.failClose = false;
      keys.close();
      keys.close();
      expect(fault.copies.single.closes, 3);
      expect(fault.opened.every((key) => key.closes == 1), isTrue);
    } finally {
      for (final copy in fault.copies) {
        copy.failClose = false;
      }
      keys.close();
    }
  });

  test('failed prepared-source close revokes access and prevents replacement until release', () async {
    final fault = ReplayFaultSodium(sodium);
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: fault,
      rootKey: root,
      vaultId: id(10),
    );
    try {
      final catalog = keys.openCatalog(
        keys.openHead(sealed.head),
        sealed.catalog,
      );
      final proof = await keys.prepareAssetReplay(
        catalog,
        documentId: id(1),
        payloadId: id(3),
        readCiphertext: read,
        checkCurrent: () {},
      );
      expect(proof.close, throwsStateError);
      expect(
        () => keys.replayAsset(
          proof,
          catalog,
          documentId: id(1),
          payloadId: id(3),
          readCiphertext: (_) =>
              throw StateError('Must not read after revocation'),
          append: (_) async {},
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      await expectLater(
        keys.prepareAssetReplay(
          catalog,
          documentId: id(1),
          payloadId: id(4),
          readCiphertext: read,
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      fault.copies.single.failClose = false;
      proof.close();
      proof.close();
      expect(fault.copies.single.closes, 2);
      final next = await keys.prepareAssetReplay(
        catalog,
        documentId: id(1),
        payloadId: id(4),
        readCiphertext: read,
        checkCurrent: () {},
      );
      fault.copies.last.failClose = false;
      next.close();
    } finally {
      for (final copy in fault.copies) {
        copy.failClose = false;
      }
      keys.close();
    }
  });

  Future<ExperimentalPreparedAssetReplay> prepareReplay(
    ExperimentalOpenedCatalog catalog, {
    Uint8List? documentId,
    Uint8List? payloadId,
    Stream<Uint8List> Function(Uint8List)? input,
    void Function()? current,
  }) => session.prepareAssetReplay(
    catalog,
    documentId: documentId ?? id(1),
    payloadId: payloadId ?? id(3),
    readCiphertext: input ?? read,
    checkCurrent: current ?? () {},
  );
  Future<void> replay(
    ExperimentalPreparedAssetReplay proof,
    ExperimentalOpenedCatalog catalog,
    List<int> output, {
    Uint8List? documentId,
    Uint8List? payloadId,
    Stream<Uint8List> Function(Uint8List)? input,
    void Function()? current,
  }) => session.replayAsset(
    proof,
    catalog,
    documentId: documentId ?? id(1),
    payloadId: payloadId ?? id(3),
    readCiphertext: input ?? read,
    append: (bytes) async => output.addAll(bytes),
    checkCurrent: current ?? () {},
  );

  test('catalog original source composes with verified external readback', () async {
    final catalog = open();
    final prepared = await prepareReplay(open());
    // A preparation belongs to its exact opened object, even at the same head.
    expect(
      () => ExperimentalCatalogOriginalSource(
        session: session,
        catalog: catalog,
        prepared: prepared,
        documentId: id(1),
        payloadId: id(3),
        readCiphertext: read,
        checkCurrent: () {},
        interruptReads: () async {},
        closeReads: () async {},
      ),
      throwsStateError,
    );
    prepared.close();
    final exact = await session.prepareAssetReplay(
      catalog,
      documentId: id(1),
      payloadId: id(3),
      readCiphertext: read,
      checkCurrent: () {},
    );
    var interrupts = 0, closes = 0;
    final doc = id(1), payload = id(3);
    final source = ExperimentalCatalogOriginalSource(
      session: session,
      catalog: catalog,
      prepared: exact,
      documentId: doc,
      payloadId: payload,
      readCiphertext: read,
      checkCurrent: () {},
      interruptReads: () async {
        interrupts++;
      },
      closeReads: () async {
        closes++;
      },
    );
    doc[15] = 90;
    payload[15] = 91;
    final target = Target();
    final copy = ExperimentalOriginalDocumentCopy(
      sodium: sodium,
      source: source,
      target: target,
      isCurrent: () => true,
    );
    final result = await copy.start();
    expect(result.bytes, 103);
    expect(target.bytes, Uint8List(103));
    expect(interrupts, 1);
    expect(closes, 1);
    expect(() => source.plaintextBytes, throwsStateError);
    final next = await session.prepareAssetReplay(
      catalog,
      documentId: id(1),
      payloadId: id(4),
      readCiphertext: read,
      checkCurrent: () {},
    );
    next.close();
  });

  test('catalog copy retains failed reader lease cleanup after releasing the replay key', () async {
    final catalog = open();
    final prepared = await session.prepareAssetReplay(
      catalog,
      documentId: id(1),
      payloadId: id(3),
      readCiphertext: read,
      checkCurrent: () {},
    );
    var failClose = true, closes = 0, interrupts = 0;
    final source = ExperimentalCatalogOriginalSource(
      session: session,
      catalog: catalog,
      prepared: prepared,
      documentId: id(1),
      payloadId: id(3),
      readCiphertext: read,
      checkCurrent: () {},
      interruptReads: () async {
        interrupts++;
      },
      closeReads: () async {
        closes++;
        if (failClose) throw StateError('Generated lease close');
      },
    );
    final target = Target();
    final copy = ExperimentalOriginalDocumentCopy(
      sodium: sodium,
      source: source,
      target: target,
      isCurrent: () => true,
    );
    await expectLater(
      copy.start(),
      throwsA(
        isA<ExperimentalOriginalCopyFailure>().having(
          (e) => e.cleanupRequired,
          'retained cleanup',
          true,
        ),
      ),
    );
    expect(target.closes, 1);
    expect(closes, 1);
    failClose = false;
    await copy.retryCleanup();
    expect(closes, 2);
    expect(interrupts, 1);
    expect(target.closes, 1);
  });

  test('catalog copy cancellation interrupts held ciphertext and joins the late reader', () async {
    final catalog = open();
    final prepared = await session.prepareAssetReplay(
      catalog,
      documentId: id(1),
      payloadId: id(3),
      readCiphertext: read,
      checkCurrent: () {},
    );
    final entered = Completer<void>(), allow = Completer<void>();
    var closes = 0;
    Stream<Uint8List> held(Uint8List key) async* {
      entered.complete();
      await allow.future;
      yield* read(key);
    }

    final source = ExperimentalCatalogOriginalSource(
      session: session,
      catalog: catalog,
      prepared: prepared,
      documentId: id(1),
      payloadId: id(3),
      readCiphertext: held,
      checkCurrent: () {},
      interruptReads: () async {
        allow.complete();
      },
      closeReads: () async {
        closes++;
      },
    );
    final target = Target();
    final copy = ExperimentalOriginalDocumentCopy(
      sodium: sodium,
      source: source,
      target: target,
      isCurrent: () => true,
    );
    final result = copy.start(),
        rejected = expectLater(copy.start, throwsStateError);
    final failed = expectLater(
      result,
      throwsA(isA<ExperimentalOriginalCopyFailure>()),
    );
    await entered.future;
    await copy.cancel();
    await failed;
    await rejected;
    expect(target.parts, isEmpty);
    expect(closes, 1);
    expect(copy.phase, ExperimentalOriginalCopyPhase.cancelled);
  });

  test(
    'closed catalog source refuses before an external file is opened',
    () async {
      final catalog = open();
      final prepared = await session.prepareAssetReplay(
        catalog,
        documentId: id(1),
        payloadId: id(3),
        readCiphertext: read,
        checkCurrent: () {},
      );
      final source = ExperimentalCatalogOriginalSource(
        session: session,
        catalog: catalog,
        prepared: prepared,
        documentId: id(1),
        payloadId: id(3),
        readCiphertext: read,
        checkCurrent: () {},
        interruptReads: () async {},
        closeReads: () async {},
      );
      await source.close();
      final target = Target();
      final copy = ExperimentalOriginalDocumentCopy(
        sodium: sodium,
        source: source,
        target: target,
        isCurrent: () => true,
      );
      await expectLater(
        copy.start(),
        throwsA(
          isA<ExperimentalOriginalCopyFailure>().having(
            (e) => e.writeAttempted,
            'no open',
            false,
          ),
        ),
      );
      expect(target.opens, 0);
    },
  );

  test('prepared replay binds the exact catalog asset and releases its slot on close', () async {
    final catalog = open(), requested = <String>[];
    Stream<Uint8List> tracked(Uint8List key) {
      requested.add(hex(key));
      return read(key);
    }

    final proof = await prepareReplay(catalog, input: tracked);
    expect(proof.plaintextBytes, 103);
    expect(requested, [hex(id(3))]);
    await expectLater(
      prepareReplay(catalog, payloadId: id(4)),
      throwsStateError,
    );
    final output = <int>[];
    await replay(proof, catalog, output, input: tracked);
    expect(output, List.filled(103, 0));
    expect(requested, [hex(id(3)), hex(id(3))]);
    expect(() => replay(proof, catalog, []), throwsStateError);
    proof.close();
    proof.close();
    final other = await prepareReplay(catalog, payloadId: id(4));
    expect(other.plaintextBytes, 104);
    other.close();
  });

  test('authenticated catalog with wrong stored digest cannot return replay authority', () async {
    final original = document.assets.first, digest = original.digest..[0] ^= 1;
    final bad = session.seal(
      snapshotId: id(20),
      catalogId: id(21),
      documents: [
        ExperimentalCatalogDocument(
          documentId: document.documentId,
          name: document.name,
          kind: document.kind,
          createdAtUtc: document.createdAtUtc,
          personIds: document.personIds,
          assets: [
            ExperimentalCatalogAsset(
              payloadId: original.payloadId,
              ciphertextBytes: original.ciphertextBytes,
              digest: digest,
              contentKey: content,
            ),
          ],
        ),
      ],
    );
    final invalid = session.openCatalog(
      session.openHead(bad.head),
      bad.catalog,
    );
    await expectLater(prepareReplay(invalid), throwsFormatException);
    final valid = await prepareReplay(open());
    valid.close();
  });

  test('unknown replay document or asset refuses before input', () async {
    final catalog = open();
    var reads = 0;
    Stream<Uint8List> tracked(Uint8List key) {
      reads++;
      return read(key);
    }

    await expectLater(
      prepareReplay(catalog, documentId: id(99), input: tracked),
      throwsFormatException,
    );
    await expectLater(
      prepareReplay(catalog, payloadId: id(99), input: tracked),
      throwsFormatException,
    );
    expect(reads, 0);
  });

  test('foreign owner, catalog object or selected IDs cannot consume another proof', () async {
    final catalog = open(),
        proof = await prepareReplay(catalog),
        clone = open();
    final other = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(10),
    );
    final foreign = other.openCatalog(
      other.openHead(sealed.head),
      sealed.catalog,
    );
    var reads = 0;
    Stream<Uint8List> tracked(Uint8List key) {
      reads++;
      return read(key);
    }

    try {
      await expectLater(
        prepareReplay(foreign, input: tracked),
        throwsStateError,
      );
      expect(() => replay(proof, clone, [], input: tracked), throwsStateError);
      expect(
        () => replay(proof, catalog, [], documentId: id(99), input: tracked),
        throwsStateError,
      );
      expect(
        () => replay(proof, catalog, [], payloadId: id(4), input: tracked),
        throwsStateError,
      );
      expect(
        () => other.replayAsset(
          proof,
          foreign,
          documentId: id(1),
          payloadId: id(3),
          readCiphertext: tracked,
          append: (_) async {},
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      expect(reads, 0);
      await replay(
        proof,
        catalog,
        [],
      ); // Rejected foreign attempts did not claim it.
    } finally {
      proof.close();
      other.close();
    }
  });

  test('current-scope refusal before either pass reads no source', () async {
    final catalog = open();
    var reads = 0;
    Stream<Uint8List> tracked(Uint8List key) {
      reads++;
      return read(key);
    }

    void stale() => throw StateError('Controlled stale review');
    await expectLater(
      prepareReplay(catalog, input: tracked, current: stale),
      throwsStateError,
    );
    expect(reads, 0);
    final proof = await prepareReplay(catalog);
    try {
      expect(
        () => replay(proof, catalog, [], input: tracked, current: stale),
        throwsStateError,
      );
      expect(reads, 0);
    } finally {
      proof.close();
    }
  });

  test(
    'catalog close while first read is held revokes the retained replay key',
    () async {
      final catalog = open(),
          entered = Completer<void>(),
          release = Completer<void>();
      Stream<Uint8List> held(Uint8List key) async* {
        entered.complete();
        await release.future;
        yield* read(key);
      }

      final task = prepareReplay(catalog, input: held),
          rejected = expectLater(task, throwsStateError);
      await entered.future;
      session.close();
      release.complete();
      await rejected;
      expect(() => session.documents(catalog), throwsStateError);
    },
  );

  test(
    'catalog close after preparation blocks replay before reading',
    () async {
      final catalog = open(), proof = await prepareReplay(catalog);
      session.close();
      var reads = 0;
      Stream<Uint8List> tracked(Uint8List key) {
        reads++;
        return read(key);
      }

      expect(
        () => replay(proof, catalog, [], input: tracked),
        throwsStateError,
      );
      expect(reads, 0);
      proof.close();
    },
  );

  test('closed preparation revokes an in-flight borrowed append', () async {
    final catalog = open(),
        proof = await prepareReplay(catalog),
        entered = Completer<void>(),
        release = Completer<void>();
    var appends = 0;
    final task = session.replayAsset(
      proof,
      catalog,
      documentId: id(1),
      payloadId: id(3),
      readCiphertext: read,
      append: (_) async {
        appends++;
        entered.complete();
        await release.future;
      },
      checkCurrent: () {},
    );
    final rejected = expectLater(task, throwsStateError);
    await entered.future;
    proof.close();
    release.complete();
    await rejected;
    expect(appends, 1);
  });

  test(
    'changed second-pass ciphertext releases no substituted plaintext',
    () async {
      final catalog = open(),
          proof = await prepareReplay(catalog),
          output = <int>[];
      final frames = await ExperimentalStreamFraming.decode(read(id(3)))
          .toList();
      frames[1][0] ^= 1;
      final changed = await ExperimentalStreamFraming.encode(
        Stream.fromIterable(frames),
      ).toList();
      try {
        await expectLater(
          replay(
            proof,
            catalog,
            output,
            input: (_) => Stream.fromIterable(changed),
          ),
          throwsFormatException,
        );
        expect(output, isEmpty);
      } finally {
        proof.close();
      }
    },
  );

  test('late replay framing corruption may leave an authentic prefix but never completes', () async {
    final catalog = open(),
        proof = await prepareReplay(catalog),
        output = <int>[];
    final changed = objects[hex(id(3))]!.map(Uint8List.fromList).toList();
    changed.last[changed.last.length - 1] ^= 1;
    try {
      await expectLater(
        replay(
          proof,
          catalog,
          output,
          input: (_) => Stream.fromIterable(changed),
        ),
        throwsFormatException,
      );
      expect(output, List.filled(output.length, 0));
      expect(output.length, lessThanOrEqualTo(proof.plaintextBytes));
    } finally {
      proof.close();
    }
  });

  test(
    'overlapping preparation stays blocked until the exact first owner closes',
    () async {
      final catalog = open(),
          entered = Completer<void>(),
          release = Completer<void>();
      Stream<Uint8List> held(Uint8List key) async* {
        entered.complete();
        await release.future;
        yield* read(key);
      }

      final task = prepareReplay(catalog, input: held);
      await entered.future;
      await expectLater(
        prepareReplay(catalog, payloadId: id(4)),
        throwsStateError,
      );
      release.complete();
      final proof = await task;
      await expectLater(prepareReplay(catalog), throwsStateError);
      proof.close();
      final next = await prepareReplay(catalog);
      next.close();
    },
  );

  test(
    'caller-owned replay IDs are frozen before asynchronous reading',
    () async {
      final catalog = open(), document = id(1), payload = id(3);
      final task = prepareReplay(
        catalog,
        documentId: document,
        payloadId: payload,
      );
      document.fillRange(0, document.length, 0);
      payload.fillRange(0, payload.length, 0);
      final proof = await task, output = <int>[];
      try {
        await replay(proof, catalog, output);
        expect(output.length, 103);
      } finally {
        proof.close();
      }
    },
  );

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

  test('authenticated V7 bad update markers, dates, truncation and downgrade refuse without changing the valid catalog', () {
    sealed = session.seal(
      snapshotId: id(11),
      catalogId: id(2),
      documents: [
        ExperimentalCatalogDocument(
          documentId: document.documentId,
          name: document.name,
          kind: document.kind,
          createdAtUtc: document.createdAtUtc,
          updatedAtUtc: DateTime.utc(2027),
          personIds: document.personIds,
          assets: document.assets,
        ),
      ],
    );
    expect(sealed.catalog[4], 7);
    final original = Uint8List.fromList(sealed.catalog);
    const marker = 1 + 2 + 16 + 8; // base byte, count, ID, creation.
    for (final mutate in <Uint8List Function(Uint8List)>[
      (bytes) => Uint8List.fromList(bytes)..[marker] = 2,
      (bytes) => Uint8List.fromList(bytes)..[marker] = 0,
      (bytes) {
        final out = Uint8List.fromList(bytes);
        ByteData.sublistView(out).setUint64(
          marker + 1,
          document.createdAtUtc.millisecondsSinceEpoch - 1,
          Endian.big,
        );
        return out;
      },
      (bytes) {
        final out = Uint8List.fromList(bytes);
        ByteData.sublistView(out)
            .setUint64(marker + 1, 253402300800000, Endian.big);
        return out;
      },
      (bytes) => Uint8List.fromList(bytes.sublist(0, marker + 4)),
      (bytes) => Uint8List.fromList([...bytes, 0]),
    ]) {
      final bad = authenticatedMutation(mutate);
      expect(
        () => session.openCatalog(session.openHead(bad.head), bad.catalog),
        throwsFormatException,
      );
      expect(session.documents(open()).single.updatedAtUtc, DateTime.utc(2027));
    }
    final bad = authenticatedMutation(Uint8List.fromList, catalogVersion: 6);
    expect(
      () => session.openCatalog(session.openHead(bad.head), bad.catalog),
      throwsFormatException,
    );
    expect(sealed.catalog, original);
  });

  test('authenticated V6 malformed facts, base version, downgrade and trailing fields fail closed', () {
    sealed = session.seal(
      snapshotId: id(11),
      catalogId: id(2),
      documents: [
        ExperimentalCatalogDocument(
          documentId: document.documentId,
          name: document.name,
          kind: ExperimentalDocumentKind.custom,
          customTypeName: 'Rental agreement',
          createdAtUtc: document.createdAtUtc,
          personIds: document.personIds,
          assets: [
            for (final asset in document.assets)
              ExperimentalCatalogAsset(
                payloadId: asset.payloadId,
                ciphertextBytes: asset.ciphertextBytes,
                digest: asset.digest,
                contentKey: content,
                fileMetadata: ExperimentalDocumentFileMetadata(
                  sourceName: 'Fictional source.pdf',
                  declaredMediaType: 'application/pdf',
                  importedAtUtc: DateTime.utc(2026),
                ),
              ),
          ],
        ),
      ],
    );
    final before = Uint8List.fromList(sealed.catalog);
    int locate(Uint8List bytes, String value) {
      final needle = utf8.encode(value);
      for (var i = 0; i <= bytes.length - needle.length; i++) {
        if (List.generate(
          needle.length,
          (j) => bytes[i + j] == needle[j],
        ).every((b) => b))
          return i;
      }
      throw StateError('Missing generated fixture marker');
    }

    final mutations = <Uint8List Function(Uint8List)>[
      (bytes) => Uint8List.fromList(bytes)..[0] = 0,
      (bytes) => Uint8List.fromList(bytes)..[0] = 6,
      (bytes) => Uint8List.fromList([...bytes, 0]),
      (bytes) {
        final out = Uint8List.fromList(bytes);
        out[locate(out, 'Fictional source.pdf')] = 0;
        return out;
      },
      (bytes) {
        final out = Uint8List.fromList(bytes);
        ByteData.sublistView(out)
            .setUint32(locate(out, '{"version":1') - 4, 2049, Endian.big);
        return out;
      },
    ];
    for (final mutate in mutations) {
      final malformed = authenticatedMutation(mutate);
      expect(
        () => session.openCatalog(
          session.openHead(malformed.head),
          malformed.catalog,
        ),
        throwsFormatException,
      );
      expect(
        session.documents(open()).single.customTypeName,
        'Rental agreement',
      );
    }
    final downgraded = authenticatedMutation(
      Uint8List.fromList,
      catalogVersion: 1,
    );
    expect(
      () => session.openCatalog(
        session.openHead(downgraded.head),
        downgraded.catalog,
      ),
      throwsFormatException,
    );
    expect(sealed.catalog, before);
  });

  test('authenticated unknown catalog version is refused without rewriting legacy bytes', () {
    final original = Uint8List.fromList(sealed.catalog);
    final future = authenticatedMutation(Uint8List.fromList, catalogVersion: 8);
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
