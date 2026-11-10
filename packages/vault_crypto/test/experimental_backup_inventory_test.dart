import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';

class _Quarantine implements ExperimentalPlaintextQuarantine {
  _Quarantine({this.onAppend, this.failDiscard = false});
  final void Function()? onAppend;
  final bool failDiscard;
  final bytes = <int>[];
  bool discarded = false;
  @override
  Future<void> append(Uint8List chunk) async {
    bytes.addAll(chunk);
    onAppend?.call();
  }

  @override
  Future<void> discard() async {
    discarded = true;
    if (failDiscard) throw StateError('Synthetic discard failure');
    bytes.clear();
  }
}

Uint8List objectId(int value) => Uint8List(16)..[15] = value;
void main() {
  late SodiumSumo sodium;
  late SecureKey key;
  late Uint8List vault, snapshot, envelope;
  late List<Uint8List> data;
  late List<ExperimentalBackupEntry> entries;
  late ExperimentalInventorySession session;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    session = ExperimentalInventorySession();
    key = sodium.secureRandom(32);
    vault = objectId(10);
    snapshot = objectId(11);
    envelope = objectId(1);
    data = [
      Uint8List.fromList([1, 2]),
      Uint8List.fromList([3, 4, 5]),
      Uint8List.fromList([6, 7, 8, 9]),
    ];
    entries = List.generate(
      3,
      (i) => ExperimentalBackupEntry(
        id: objectId(i + 1),
        kind: i + 1,
        length: data[i].length,
        digest: sodium.crypto.genericHash.call(message: data[i], outLen: 32),
      ),
    );
  });
  tearDown(() => key.dispose());
  Uint8List seal(List<ExperimentalBackupEntry> objects) =>
      ExperimentalBackupInventory.seal(
        sodium: sodium,
        inventoryKey: key,
        vaultId: vault,
        snapshotId: snapshot,
        envelopeId: envelope,
        entries: objects,
      );
  ExperimentalBackupInventory open(Uint8List encoded) =>
      ExperimentalBackupInventory.open(
        sodium: sodium,
        inventoryKey: key,
        expectedVaultId: vault,
        expectedSnapshotId: snapshot,
        expectedEnvelopeId: envelope,
        encoded: encoded,
        session: session,
      );

  test(
    'only complete, authentic and matching object sets are accepted',
    () async {
      final inventory = open(seal(entries.take(2).toList().reversed.toList()));
      final tokens = <ExperimentalVerifiedObject>[];
      for (var i = 0; i < 2; i++) {
        tokens.add(
          await inventory.verifyObject(
            id: objectId(i + 1),
            ciphertext: Stream.value(data[i]),
          ),
        );
      }
      inventory.requireComplete(tokens);
      expect(
        () => inventory.requireComplete(tokens.take(1)),
        throwsFormatException,
      );
      expect(
        () => inventory.requireComplete([...tokens, tokens[0]]),
        throwsFormatException,
      );
      final otherInventory = open(seal(entries.take(2).toList()));
      expect(
        () => otherInventory.requireComplete(tokens),
        throwsFormatException,
      );
      await expectLater(
        inventory.verifyObject(
          id: objectId(99),
          ciphertext: Stream.value(data[0]),
        ),
        throwsFormatException,
      );
      await expectLater(
        inventory.verifyObject(
          id: objectId(1),
          ciphertext: Stream.value(Uint8List.fromList([1, 3])),
        ),
        throwsFormatException,
      );
      await expectLater(
        inventory.verifyObject(
          id: objectId(1),
          ciphertext: Stream.value(Uint8List(1)),
        ),
        throwsFormatException,
      );
      await expectLater(
        inventory.verifyObject(
          id: objectId(1),
          ciphertext: Stream.value(Uint8List(3)),
        ),
        throwsFormatException,
      );
      session.invalidate();
      session = ExperimentalInventorySession(); // A later unlock cannot revive old tokens.
      expect(() => inventory.requireComplete(tokens), throwsStateError);
      await expectLater(
        inventory.verifyObject(
          id: objectId(1),
          ciphertext: Stream.value(data[0]),
        ),
        throwsStateError,
      );
    },
  );

  test('transport entry interpretation must match authenticated inventory', () {
    final inventory = open(seal(entries));
    inventory.requireMatchingEntry(entries[2]);
    for (final candidate in [
      ExperimentalBackupEntry(
        id: entries[2].id,
        kind: 2,
        length: entries[2].length,
        digest: entries[2].digest,
      ),
      ExperimentalBackupEntry(
        id: entries[2].id,
        kind: 3,
        length: entries[2].length + 1,
        digest: entries[2].digest,
      ),
      ExperimentalBackupEntry(
        id: entries[2].id,
        kind: 3,
        length: entries[2].length,
        digest: Uint8List(32),
      ),
      ExperimentalBackupEntry(
        id: objectId(99),
        kind: 3,
        length: 1,
        digest: Uint8List(32),
      ),
    ]) {
      expect(
        () => inventory.requireMatchingEntry(candidate),
        throwsFormatException,
      );
    }
    session.invalidate();
    expect(() => inventory.requireMatchingEntry(entries[2]), throwsStateError);
  });

  test(
    'valid payload ciphertext cannot cross inventory vault or payload identity',
    () async {
      final contentKey = sodium.secureRandom(32);
      addTearDown(contentKey.dispose);
      for (final context in [
        ExperimentalPayloadContext(
          vaultId: objectId(99),
          documentId: objectId(8),
          payloadId: objectId(3),
        ),
        ExperimentalPayloadContext(
          vaultId: vault,
          documentId: objectId(8),
          payloadId: objectId(99),
        ),
      ]) {
        final wire = await ExperimentalStreamPipeline.encrypt(
          sodium: sodium,
          key: contentKey,
          context: context,
          plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
          checkActive: () {},
        ).toList();
        final entry = ExperimentalBackupEntry(
          id: objectId(3),
          kind: 3,
          length: wire.fold(0, (sum, bytes) => sum + bytes.length),
          digest: await sodium.crypto.genericHash.stream(
            messages: Stream.fromIterable(wire),
            outLen: 32,
          ),
        );
        final inventory = open(seal([entries[0], entries[1], entry]));
        final quarantine = _Quarantine();
        await expectLater(
          inventory.verifyAndDecryptPayload(
            id: objectId(3),
            contentKey: contentKey,
            context: context,
            ciphertext: Stream.fromIterable(wire),
            quarantine: quarantine,
          ),
          throwsFormatException,
        );
        expect(quarantine.discarded, isTrue);
        expect(quarantine.bytes, isEmpty);
      }
    },
  );

  test(
    'payload hash and authentication use the same bytes before acceptance',
    () async {
      final contentKey = sodium.secureRandom(32);
      addTearDown(contentKey.dispose);
      final context = ExperimentalPayloadContext(
        vaultId: vault,
        documentId: objectId(8),
        payloadId: objectId(3),
      );
      final payload = Uint8List.fromList(List.generate(70000, (i) => i % 251));
      Stream<Uint8List> source() async* {
        yield Uint8List.fromList(payload.sublist(0, 65536));
        yield Uint8List.fromList(payload.sublist(65536));
      }

      final wire = await ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: contentKey,
        context: context,
        plaintext: source(),
        checkActive: () {},
      ).toList();
      final digest = await sodium.crypto.genericHash.stream(
        messages: Stream.fromIterable(wire),
        outLen: 32,
      );
      final length = wire.fold<int>(0, (n, chunk) => n + chunk.length);
      final payloadEntry = ExperimentalBackupEntry(
        id: objectId(3),
        kind: 3,
        length: length,
        digest: digest,
      );
      final inventory = open(seal([entries[0], entries[1], payloadEntry]));
      await expectLater(
        inventory.verifyObject(
          id: objectId(3),
          ciphertext: Stream.fromIterable(wire),
        ),
        throwsStateError,
      );
      final first = await inventory.verifyObject(
        id: objectId(1),
        ciphertext: Stream.value(data[0]),
      );
      final second = await inventory.verifyObject(
        id: objectId(2),
        ciphertext: Stream.value(data[1]),
      );
      final quarantine = _Quarantine();
      final third = await inventory.verifyAndDecryptPayload(
        id: objectId(3),
        contentKey: contentKey,
        context: context,
        ciphertext: Stream.fromIterable(wire),
        quarantine: quarantine,
      );
      inventory.requireComplete([first, second, third]);
      expect(quarantine.bytes, payload);
      expect(quarantine.discarded, isFalse);
      // A different, valid ciphertext encrypted with the same key and context
      // still cannot replace the inventory-bound bytes.
      final alternative = Uint8List.fromList(payload)..[0] ^= 1;
      Stream<Uint8List> alternativeSource() async* {
        yield Uint8List.fromList(alternative.sublist(0, 65536));
        yield Uint8List.fromList(alternative.sublist(65536));
      }

      final substituted = await ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: contentKey,
        context: context,
        plaintext: alternativeSource(),
        checkActive: () {},
      ).toList();
      expect(substituted.fold<int>(0, (n, chunk) => n + chunk.length), length);
      final substitutedStage = _Quarantine();
      await expectLater(
        inventory.verifyAndDecryptPayload(
          id: objectId(3),
          contentKey: contentKey,
          context: context,
          ciphertext: Stream.fromIterable(substituted),
          quarantine: substitutedStage,
        ),
        throwsFormatException,
      );
      expect(substitutedStage.discarded, isTrue);
      expect(substitutedStage.bytes, isEmpty);
      final badDigest = ExperimentalBackupEntry(
        id: objectId(3),
        kind: 3,
        length: length,
        digest: Uint8List(32),
      );
      final mismatch = open(seal([entries[0], entries[1], badDigest]));
      final mismatchStage = _Quarantine();
      await expectLater(
        mismatch.verifyAndDecryptPayload(
          id: objectId(3),
          contentKey: contentKey,
          context: context,
          ciphertext: Stream.fromIterable(wire),
          quarantine: mismatchStage,
        ),
        throwsFormatException,
      );
      expect(mismatchStage.discarded, isTrue);
      expect(mismatchStage.bytes, isEmpty);
      final alteredWire = wire.map(Uint8List.fromList).toList();
      alteredWire[2][0] ^= 1;
      final corruptStage = _Quarantine();
      await expectLater(
        inventory.verifyAndDecryptPayload(
          id: objectId(3),
          contentKey: contentKey,
          context: context,
          ciphertext: Stream.fromIterable(alteredWire),
          quarantine: corruptStage,
        ),
        throwsA(anything),
      );
      expect(corruptStage.discarded, isTrue);
      expect(corruptStage.bytes, isEmpty);
      final lockedStage = _Quarantine(onAppend: session.invalidate);
      await expectLater(
        inventory.verifyAndDecryptPayload(
          id: objectId(3),
          contentKey: contentKey,
          context: context,
          ciphertext: Stream.fromIterable(wire),
          quarantine: lockedStage,
        ),
        throwsStateError,
      );
      expect(lockedStage.discarded, isTrue);
      expect(lockedStage.bytes, isEmpty);
      session = ExperimentalInventorySession();
      expect(
        () => inventory.requireComplete([first, second, third]),
        throwsStateError,
      );
    },
  );

  test('authenticated catalog references must exactly close over inventory payloads', () async {
    final catalogKey = sodium.secureRandom(32);
    final contentKey = sodium.secureRandom(32);
    final wrongKey = sodium.secureRandom(32);
    addTearDown(catalogKey.dispose);
    addTearDown(contentKey.dispose);
    addTearDown(wrongKey.dispose);
    final catalogId = objectId(2), payloadId = objectId(3);
    final context = ExperimentalPayloadContext(
      vaultId: vault,
      documentId: objectId(8),
      payloadId: payloadId,
    );
    final wire = await ExperimentalStreamPipeline.encrypt(
      sodium: sodium,
      key: contentKey,
      context: context,
      plaintext: Stream.value(Uint8List.fromList([4, 5, 6])),
      checkActive: () {},
    ).toList();
    final payloadHash = await sodium.crypto.genericHash.stream(
      messages: Stream.fromIterable(wire),
      outLen: 32,
    );
    final payloadEntry = ExperimentalBackupEntry(
      id: payloadId,
      kind: 3,
      length: wire.fold<int>(0, (n, chunk) => n + chunk.length),
      digest: payloadHash,
    );
    Uint8List catalog(List<Uint8List> refs, {Uint8List? snapshotOverride}) =>
        ExperimentalBackupInventory.sealReferenceCatalog(
          sodium: sodium,
          catalogKey: catalogKey,
          vaultId: vault,
          snapshotId: snapshotOverride ?? snapshot,
          catalogId: catalogId,
          payloadIds: refs,
        );
    ExperimentalBackupInventory inventoryFor(Uint8List bytes) => open(
      seal([
        entries[0],
        ExperimentalBackupEntry(
          id: catalogId,
          kind: 2,
          length: bytes.length,
          digest: sodium.crypto.genericHash.call(message: bytes, outLen: 32),
        ),
        payloadEntry,
      ]),
    );
    final encoded = catalog([payloadId]);
    final inventory = inventoryFor(encoded);
    final catalogProof = inventory.verifyCatalogClosure(
      catalogId: catalogId,
      catalogKey: catalogKey,
      encoded: encoded,
    );
    final a = await inventory.verifyObject(
      id: envelope,
      ciphertext: Stream.value(data[0]),
    );
    final b = await inventory.verifyObject(
      id: catalogId,
      ciphertext: Stream.value(encoded),
    );
    final dest = _Quarantine();
    final c = await inventory.verifyAndDecryptPayload(
      id: payloadId,
      contentKey: contentKey,
      context: context,
      ciphertext: Stream.fromIterable(wire),
      quarantine: dest,
    );
    inventory.requireInventoryAndCatalog([a, b, c], catalogProof);
    Future<void> stage(
      ExperimentalRestoreBatch batch,
      _Quarantine target, {
      List<Uint8List>? input,
    }) => batch.stagePayload(
      id: payloadId,
      contentKey: contentKey,
      context: context,
      ciphertext: Stream.fromIterable(input ?? wire),
      quarantine: target,
    );

    final successful = ExperimentalRestoreBatch(inventory, catalogProof);
    final successfulStage = _Quarantine();
    await stage(successful, successfulStage);
    await successful.finish([a, b]);
    expect(successful.verified, isTrue);
    await successful.abort();
    expect(successfulStage.discarded, isTrue);
    expect(successful.verified, isFalse);

    final incomplete = ExperimentalRestoreBatch(inventory, catalogProof);
    final incompleteStage = _Quarantine();
    await stage(incomplete, incompleteStage);
    await expectLater(incomplete.finish([a]), throwsFormatException);
    expect(incompleteStage.bytes, isEmpty);
    expect(incompleteStage.discarded, isTrue);

    final interrupted = ExperimentalRestoreBatch(inventory, catalogProof);
    final firstStage = _Quarantine(), failedStage = _Quarantine();
    await stage(interrupted, firstStage);
    await expectLater(
      stage(interrupted, failedStage, input: wire.take(1).toList()),
      throwsA(anything),
    );
    expect(firstStage.discarded, isTrue);
    expect(failedStage.discarded, isTrue);

    final failedCleanup = ExperimentalRestoreBatch(inventory, catalogProof);
    final priorStage = _Quarantine();
    final faultyFailedStage = _Quarantine(failDiscard: true);
    await stage(failedCleanup, priorStage);
    await expectLater(
      stage(failedCleanup, faultyFailedStage, input: wire.take(1).toList()),
      throwsStateError,
    );
    expect(priorStage.discarded, isTrue);
    await expectLater(failedCleanup.abort(), throwsStateError);

    final cleanupFailure = ExperimentalRestoreBatch(inventory, catalogProof);
    final faultyStage = _Quarantine(failDiscard: true);
    final remainingStage = _Quarantine();
    await stage(cleanupFailure, faultyStage);
    await stage(cleanupFailure, remainingStage);
    await expectLater(cleanupFailure.abort(), throwsStateError);

    final concurrent = ExperimentalRestoreBatch(inventory, catalogProof);
    final concurrentStage = _Quarantine();
    final started = Completer<void>(), release = Completer<void>();
    Stream<Uint8List> pausedInput() async* {
      started.complete();
      await release.future;
      yield* Stream.fromIterable(wire);
    }

    final staging = concurrent.stagePayload(
      id: payloadId,
      contentKey: contentKey,
      context: context,
      ciphertext: pausedInput(),
      quarantine: concurrentStage,
    );
    await started.future;
    await expectLater(concurrent.finish([a, b]), throwsStateError);
    await expectLater(concurrent.abort(), throwsStateError);
    release.complete();
    await staging;
    await concurrent.abort();
    expect(concurrentStage.discarded, isTrue);
    expect(faultyStage.discarded, isTrue);
    expect(remainingStage.discarded, isTrue);
    await expectLater(cleanupFailure.abort(), throwsStateError);
    expect(
      () => inventory.requireInventoryAndCatalog([a, b], catalogProof),
      throwsFormatException,
    );
    final other = inventoryFor(encoded);
    expect(
      () => other.requireInventoryAndCatalog([a, b, c], catalogProof),
      throwsFormatException,
    );
    expect(
      () => inventory.verifyCatalogClosure(
        catalogId: catalogId,
        catalogKey: wrongKey,
        encoded: encoded,
      ),
      throwsA(anything),
    );
    final changed = Uint8List.fromList(encoded)..[encoded.length - 1] ^= 1;
    expect(
      () => inventory.verifyCatalogClosure(
        catalogId: catalogId,
        catalogKey: catalogKey,
        encoded: changed,
      ),
      throwsFormatException,
    );
    for (final invalid in [
      catalog([]),
      catalog([payloadId, objectId(4)]),
      catalog([payloadId], snapshotOverride: objectId(99)),
    ]) {
      final badInventory = inventoryFor(invalid);
      expect(
        () => badInventory.verifyCatalogClosure(
          catalogId: catalogId,
          catalogKey: catalogKey,
          encoded: invalid,
        ),
        throwsFormatException,
      );
    }
    expect(() => catalog([payloadId, payloadId]), throwsFormatException);
    final locked = ExperimentalRestoreBatch(inventory, catalogProof);
    final lockedStage = _Quarantine();
    await stage(locked, lockedStage);
    session.invalidate();
    await expectLater(locked.finish([a, b]), throwsStateError);
    expect(lockedStage.discarded, isTrue);
    session = ExperimentalInventorySession();
    expect(
      () => inventory.requireInventoryAndCatalog([a, b, c], catalogProof),
      throwsStateError,
    );
    final cancelInventory = inventoryFor(encoded);
    final cancelProof = cancelInventory.verifyCatalogClosure(
      catalogId: catalogId,
      catalogKey: catalogKey,
      encoded: encoded,
    );
    final cancelling = ExperimentalRestoreBatch(cancelInventory, cancelProof);
    final cancelStage = _Quarantine();
    final cancelStarted = Completer<void>(), cancelRelease = Completer<void>();
    Stream<Uint8List> cancellableInput() async* {
      cancelStarted.complete();
      await cancelRelease.future;
      yield* Stream.fromIterable(wire);
    }

    final inFlight = cancelling.stagePayload(
      id: payloadId,
      contentKey: contentKey,
      context: context,
      ciphertext: cancellableInput(),
      quarantine: cancelStage,
    );
    final rejected = expectLater(inFlight, throwsStateError);
    await cancelStarted.future;
    final cancellation = cancelling.cancel();
    await expectLater(cancelling.finish([]), throwsStateError);
    cancelRelease.complete();
    await rejected;
    await cancellation;
    expect(cancelStage.discarded, isTrue);
    expect(cancelling.verified, isFalse);
  });

  test('lock during object hashing invalidates the in-flight proof', () async {
    final inventory = open(seal(entries));
    Stream<Uint8List> interrupted() async* {
      yield Uint8List.fromList([1]);
      session.invalidate();
      yield Uint8List.fromList([2]);
    }

    await expectLater(
      inventory.verifyObject(id: objectId(1), ciphertext: interrupted()),
      throwsStateError,
    );
    session = ExperimentalInventorySession();
    await expectLater(
      inventory.verifyObject(
        id: objectId(1),
        ciphertext: Stream.value(data[0]),
      ),
      throwsStateError,
    );
  });

  test('tampered inventory and swapped recovery identities fail closed', () {
    expect(
      () => seal(
        List.filled(ExperimentalBackupInventory.maxEntries + 1, entries[0]),
      ),
      throwsFormatException,
    );
    final encoded = seal(entries);
    for (var i = 0; i < encoded.length; i++) {
      final changed = Uint8List.fromList(encoded)..[i] ^= 1;
      expect(() => open(changed), throwsA(anything), reason: 'byte $i');
    }
    expect(
      () => open(Uint8List.sublistView(encoded, 0, encoded.length - 1)),
      throwsA(anything),
    );
    expect(() => open(Uint8List.fromList([...encoded, 0])), throwsA(anything));
    expect(
      () => seal([entries[0], entries[0], entries[1]]),
      throwsFormatException,
    );
    expect(() => seal([entries[1], entries[2]]), throwsFormatException);
    final mismatch = ExperimentalBackupEntry(
      id: objectId(7),
      kind: 1,
      length: 2,
      digest: entries[0].digest,
    );
    expect(() => seal([mismatch, entries[1]]), throwsFormatException);
    expect(
      () => ExperimentalBackupEntry(
        id: Uint8List(15),
        kind: 1,
        length: 1,
        digest: Uint8List(32),
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalBackupEntry(
        id: objectId(1),
        kind: 4,
        length: 1,
        digest: Uint8List(32),
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalBackupEntry(
        id: objectId(1),
        kind: 1,
        length: 0,
        digest: Uint8List(32),
      ),
      throwsArgumentError,
    );
  });
  test('even authenticated malformed inventory structures are rejected', () {
    final valid = seal(entries);
    final header = Uint8List.fromList(Uint8List.sublistView(valid, 0, 77));
    final oldNonce = Uint8List.sublistView(header, 53, 77);
    final original = sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
      cipherText: Uint8List.sublistView(valid, 77),
      nonce: oldNonce,
      key: key,
      additionalData: header,
    );
    Uint8List reseal(void Function(Uint8List) mutate) {
      final plain = Uint8List.fromList(original);
      mutate(plain);
      final candidateHeader = Uint8List.fromList(header);
      final freshNonce = sodium.randombytes.buf(24);
      candidateHeader.setRange(53, 77, freshNonce);
      final encrypted = sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plain,
        nonce: freshNonce,
        key: key,
        additionalData: candidateHeader,
      );
      plain.fillRange(0, plain.length, 0);
      return Uint8List.fromList([...candidateHeader, ...encrypted]);
    }

    final invalidCount = reseal(
      (p) => ByteData.sublistView(p).setUint16(0, 65535, Endian.big),
    );
    final duplicateId = reseal((p) => p.setRange(55, 71, p, 2));
    final invalidKind = reseal((p) => p[18] = 4);
    final zeroLength = reseal(
      (p) => ByteData.sublistView(p).setUint32(19, 0, Endian.big),
    );
    final noEnvelope = reseal((p) => p[18] = 3);
    final twoCatalogs = reseal((p) => p[124] = 2);
    final wrongEnvelope = reseal((p) => p[17] = 7);
    for (final invalid in [
      invalidCount,
      duplicateId,
      invalidKind,
      zeroLength,
      noEnvelope,
      twoCatalogs,
      wrongEnvelope,
    ]) {
      expect(() => open(invalid), throwsFormatException);
    }
    original.fillRange(0, original.length, 0);
  });
}
