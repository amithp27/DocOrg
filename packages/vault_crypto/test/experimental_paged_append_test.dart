import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_context.dart';
import 'package:vault_crypto/experimental_stream_pipeline.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/paged_snapshot_fixture.dart';
import 'experimental_paged_records_test.dart' show CopyFaultSodium, Sink;

final class Lease implements ExperimentalAppendLease {
  bool live = true;
  @override
  void checkCurrent() {
    if (!live) throw StateError('Generated lease revoked');
  }
}

/// Only a synthetic test adapter; sabotage hooks deliberately violate immutable
/// bytes to test changed-region failure. No actual native lease claim.
final class AppendStore
    implements
        ExperimentalSyntheticCiphertextStore,
        ExperimentalAppendLeaseStore {
  final inner = PagedMemoryStore();
  Lease lease = Lease();
  int headReads = 0;
  final reads = <String, int>{};
  Future<void> Function()? beforeAdmission;
  void Function(Uint8List)? onRead;
  @override
  ExperimentalAppendLease get appendLease => lease;
  @override
  Future<void> requireAppendLease(
    ExperimentalAppendLease exact,
    Uint8List expected,
  ) async {
    await beforeAdmission?.call();
    inner.check();
    lease.checkCurrent();
    final actual = await readHead();
    lease.checkCurrent();
    if (!identical(exact, lease) ||
        actual == null ||
        pagedHex(actual) != pagedHex(expected))
      throw StateError('Generated exact lease/head mismatch');
  }

  @override
  String get fixtureId => 'generated-append-lease';
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? callback) => inner.onRevoked = callback;
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    final text = pagedHex(id);
    reads[text] = (reads[text] ?? 0) + 1;
    onRead?.call(id);
    yield* inner.readObject(id);
  }

  @override
  Future<Uint8List?> readHead() {
    headReads++;
    return inner.readHead();
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      inner.installObject(id, bytes);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) =>
      inner.commitHead(expected, next);
  @override
  Future<void> cancel() async {
    lease.live = false;
    await inner.cancel();
  }

  @override
  Future<void> close() async {
    lease.live = false;
    await inner.close();
  }
}

// Observe only owned temporary buffers and real BLAKE2b outputs. No content key
// or private fact/signature getter is added to the production API.
final class BindingProbeHash implements GenericHash {
  BindingProbeHash(this.inner);
  final GenericHash inner;
  final inputs = <Uint8List>[], outputs = <Uint8List>[];
  int? failAt;
  static final domain = 'DocSafe append payload key v1'.codeUnits;
  @override
  Uint8List call({required Uint8List message, int? outLen, SecureKey? key}) {
    final isBinding =
        message.length == domain.length + 80 &&
        List.generate(
          domain.length,
          (i) => message[i] == domain[i],
        ).every((b) => b);
    if (!isBinding) return inner(message: message, outLen: outLen, key: key);
    inputs.add(message);
    expect(outLen, 32);
    expect(key, isNull);
    if (inputs.length == failAt) throw StateError('Generated binding failure');
    final output = inner(message: message, outLen: outLen, key: key);
    outputs.add(output);
    return output;
  }

  @override
  GenericHashConsumer createConsumer({int? outLen, SecureKey? key}) =>
      inner.createConsumer(outLen: outLen, key: key);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected hash');
}

final class BindingProbeCrypto implements CryptoSumo {
  BindingProbeCrypto(this.inner)
    : genericHash = BindingProbeHash(inner.genericHash);
  final CryptoSumo inner;
  @override
  final BindingProbeHash genericHash;
  @override
  Kdf get kdf => inner.kdf;
  @override
  Aead get aeadXChaCha20Poly1305IETF => inner.aeadXChaCha20Poly1305IETF;
  @override
  SecretStream get secretStream => inner.secretStream;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected crypto');
}

final class BindingProbeSodium implements SodiumSumo {
  BindingProbeSodium(this.inner) : crypto = BindingProbeCrypto(inner.crypto);
  final SodiumSumo inner;
  @override
  final BindingProbeCrypto crypto;
  @override
  Randombytes get randombytes => inner.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List bytes) => inner.secureCopy(bytes);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected SDK');
}

ExperimentalCatalogDocument rename(
  ExperimentalCatalogDocument old,
  String name, {
  Set<String>? people,
}) => ExperimentalCatalogDocument(
  documentId: old.documentId,
  name: name,
  kind: old.kind,
  customTypeName: old.customTypeName,
  createdAtUtc: old.createdAtUtc,
  updatedAtUtc: old.updatedAtUtc,
  personIds: people ?? old.personIds,
  assets: old.assets,
);

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late AppendStore store;
  final sessions = <ExperimentalPagedWalletSession>[],
      owners = <ExperimentalPagedAppendOwner>[];
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    fixture = PagedFixture(sodium);
    store = AppendStore();
  });
  tearDown(() {
    for (final owner in owners) owner.close();
    owners.clear();
    for (final session in sessions) session.close();
    sessions.clear();
    fixture.close();
  });
  ExperimentalPagedWalletSession session([SodiumSumo? sdk]) {
    final result = ExperimentalPagedWalletSession.open(
      sodium: sdk ?? sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
      keyBudget: 128,
    );
    sessions.add(result);
    return result;
  }

  Future<ExperimentalPagedSnapshotCandidate> seed(
    ExperimentalPagedWalletSession s,
    int count, {
    ExperimentalPrivateTrips? trips,
    ExperimentalPrivateHousehold? household,
  }) async {
    final docs = await fixture.documents(count);
    final candidate = s.buildSnapshot(
      documents: docs,
      createdAtUtc: DateTime.utc(2026),
      nextObjectId: fixture.nextId,
      trips: trips,
      household: household,
    );
    await fixture.installPayloads(store);
    await fixture.install(store, candidate);
    fixture.releaseInputKeys();
    store.inner.head = candidate.head;
    return candidate;
  }

  Future<ExperimentalPagedAppendOwner> owner(
    ExperimentalPagedWalletSession s,
  ) async {
    final result = await s.seedAppend(
      store: store,
      head: store.inner.head!,
      checkCurrent: () {},
    );
    owners.add(result);
    return result;
  }

  test('fresh import admission reads authoritative head once and refuses stale state', () async {
    final s = session();
    await seed(s, 1);
    final append = await owner(s);
    store.headReads = 0;
    await append.requireImportContext(
      store: store,
      vaultId: pagedId(1),
      head: append.head,
    );
    expect(store.headReads, 1);
    final old = append.head;
    store.inner.head = Uint8List.fromList(old)..[old.length - 1] ^= 1;
    await expectLater(
      append.requireImportContext(store: store, vaultId: pagedId(1), head: old),
      throwsStateError,
    );
    expect(append.isClosed, isTrue);
  });

  test(
    'lease revocation during awaited admission prevents import authority',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s);
      final entered = Completer<void>(), release = Completer<void>();
      store.beforeAdmission = () async {
        entered.complete();
        await release.future;
      };
      final operation = append.requireImportContext(
        store: store,
        vaultId: pagedId(1),
        head: append.head,
      );
      final refused = expectLater(operation, throwsStateError);
      await entered.future;
      store.lease.live = false;
      release.complete();
      await refused;
      expect(append.isClosed, isTrue);
    },
  );

  Future<ExperimentalPagedSnapshotCandidate> change(
    ExperimentalPagedAppendOwner append, {
    int id = 1000,
    String name = 'Changed',
  }) => append.mutate(
    documentId: pagedId(id),
    change: (old) => rename(old!, name),
    updatedAtUtc: DateTime.utc(2026, 11, 19),
    nextObjectId: fixture.nextId,
  );
  Future<void> oracle(
    ExperimentalPagedWalletSession s,
    ExperimentalPagedAppendOwner append,
  ) async {
    final head = append.head,
        proof = await s.verifyTraversal(
          head: head,
          publishedHead: head,
          source: store,
          checkCurrent: () {},
        );
    expect(proof.head, head);
    expect(proof.recordCount, append.recordCount);
    expect(proof.historySnapshots, append.historySnapshots);
    expect(proof.objects.length, append.retainedObjectCount);
    expect(
      proof.objects.fold<int>(0, (sum, object) => sum + object.ciphertextBytes),
      append.retainedCiphertextBytes,
    );
    for (final object in proof.objects) {
      final retained = append.retainedObject(object.objectId)!;
      expect(retained.kind, object.kind);
      expect(retained.ciphertextBytes, object.ciphertextBytes);
      expect(retained.digest, object.digest);
    }
    for (final entry in proof.identityRoles.entries) {
      final id = Uint8List.fromList([
        for (var i = 0; i < 32; i += 2)
          int.parse(entry.key.substring(i, i + 2), radix: 16),
      ]);
      expect(append.identityRole(id), entry.value);
    }
    expect(proof.metadata.household, isNull);
    expect(proof.metadata.trips, isNull);
    expect(proof.metadata.recovery, isNull);
  }

  Future<void> installVerifyPublish(
    ExperimentalPagedAppendOwner append,
    ExperimentalPagedSnapshotCandidate candidate,
  ) async {
    await fixture.install(store, candidate);
    final proof = await append.verify(candidate);
    await append.publish(proof);
  }

  test('small sequential renames and deletion match independent full closure after every append', () async {
    final s = session();
    await seed(s, 5);
    final append = await owner(s);
    final old = {
      for (final e in store.inner.objects.entries)
        e.key: Uint8List.fromList(e.value),
    };
    for (var i = 0; i < 3; i++) {
      await installVerifyPublish(
        append,
        await change(append, name: 'Changed $i'),
      );
      await oracle(s, append);
    }
    final deletion = await append.mutate(
      documentId: pagedId(1000),
      change: (_) => null,
      updatedAtUtc: DateTime.utc(2026, 11, 19),
      nextObjectId: fixture.nextId,
    );
    await installVerifyPublish(append, deletion);
    await oracle(s, append);
    expect(append.recordCount, 4);
    for (final e in old.entries) expect(store.inner.objects[e.key], e.value);
  });
  test('append reads selected payload only; sibling and untouched payloads inherit exact seed facts', () async {
    final s = session(), initial = await seed(s, 257);
    final append = await owner(s),
        directory = await s.openReadDirectory(
          head: initial.head,
          source: store,
          checkCurrent: () {},
        );
    final root = s.openHead(initial.head), knownRoot = pagedHex(root.objectId);
    final manifest = s.openRoot(root, store.inner.objects[knownRoot]!);
    final branchRef = manifest.references.first;
    final branch = s.openBranch(
      branchRef,
      store.inner.objects[pagedHex(branchRef.objectId)]!,
    );
    directory.close();
    store.reads.clear();
    final candidate = await change(append);
    await fixture.install(store, candidate);
    for (final ref in branch.references.skip(1))
      expect(store.reads[pagedHex(ref.objectId)], isNull);
    expect(store.reads[knownRoot], isNull);
    store.reads.clear();
    final newIds = candidate.objects.map((o) => pagedHex(o.objectId)).toSet();
    final proof = await append.verify(candidate);
    await append.publish(proof);
    expect(store.reads[knownRoot], isNull);
    for (final ref in branch.references)
      expect(store.reads[pagedHex(ref.objectId)], isNull);
    expect(store.reads[pagedHex(pagedId(100000))], 1);
    for (var i = 1; i < 257; i++)
      expect(store.reads[pagedHex(pagedId(100000 + i))], isNull);
    // Selected old leaf + branch may be read by construction; verify reads only
    // newly installed pages and the selected record's original payload.
    final expectedPayloads = {pagedHex(pagedId(100000))};
    expect(
      store.reads.keys.every(
        (id) => newIds.contains(id) || expectedPayloads.contains(id),
      ),
      isTrue,
    );
    for (final id in newIds) expect(store.reads[id], 1);
    await oracle(s, append);
  });
  test(
    'insert into empty generation then delete final leaf matches full oracle',
    () async {
      final s = session();
      await seed(s, 0);
      final append = await owner(s),
          incoming = (await fixture.documents(1)).single;
      await fixture.installPayloads(store);
      final candidate = await append.mutate(
        documentId: incoming.documentId,
        change: (_) => incoming,
        allowInsert: true,
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      fixture.releaseInputKeys();
      await installVerifyPublish(append, candidate);
      await oracle(s, append);
      final removed = await append.mutate(
        documentId: incoming.documentId,
        change: (_) => null,
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      await installVerifyPublish(append, removed);
      await oracle(s, append);
      expect(append.recordCount, 0);
    },
  );
  test('new replacement payload authenticates and retains every old payload/history object', () async {
    final s = session();
    await seed(s, 2);
    final append = await owner(s),
        key = sodium.secureRandom(32),
        payload = pagedId(900000);
    try {
      final builder = BytesBuilder();
      await for (final chunk in ExperimentalStreamPipeline.encrypt(
        sodium: sodium,
        key: key,
        context: ExperimentalPayloadContext(
          vaultId: pagedId(1),
          documentId: pagedId(1000),
          payloadId: payload,
        ),
        plaintext: Stream.value(Uint8List.fromList([6, 7, 8])),
        checkActive: () {},
      ))
        builder.add(chunk);
      final wire = builder.takeBytes();
      await store.installObject(payload, Stream.value(wire));
      final candidate = await append.mutate(
        documentId: pagedId(1000),
        change: (old) => ExperimentalCatalogDocument(
          documentId: old!.documentId,
          name: old.name,
          kind: old.kind,
          customTypeName: old.customTypeName,
          createdAtUtc: old.createdAtUtc,
          updatedAtUtc: old.updatedAtUtc,
          personIds: old.personIds,
          assets: [
            ExperimentalCatalogAsset(
              payloadId: payload,
              ciphertextBytes: wire.length,
              digest: sodium.crypto.genericHash(message: wire, outLen: 32),
              contentKey: key,
            ),
          ],
        ),
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      await installVerifyPublish(append, candidate);
      await oracle(s, append);
      expect(
        store.inner.objects.containsKey(pagedHex(pagedId(100000))),
        isTrue,
      );
      expect(append.retainedObject(payload), isNotNull);
    } finally {
      key.dispose();
    }
  });
  test(
    'owner change uses inherited household and preserves exact metadata',
    () async {
      final s = session(),
          household = ExperimentalPrivateHousehold(
            profile: ExperimentalPrivateProfile(officialName: 'Generated'),
            members: [
              ExperimentalFamilyMember(id: 'family', name: 'Fictional'),
            ],
          );
      await seed(s, 1, household: household);
      final append = await owner(s);
      final candidate = await append.mutate(
        documentId: pagedId(1000),
        change: (old) => rename(old!, 'Owned', people: {'family'}),
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      );
      await installVerifyPublish(append, candidate);
      final full = await s.verifyTraversal(
        head: append.head,
        publishedHead: append.head,
        source: store,
        checkCurrent: () {},
      );
      expect(full.metadata.household!.encode(), household.encode());
      expect(full.recordCount, 1);
      final directory = await s.openReadDirectory(
        head: append.head,
        source: store,
        checkCurrent: () {},
      );
      try {
        expect(
          await directory.withDocument(
            pagedId(1000),
            (doc) async => doc.personIds,
          ),
          {'family'},
        );
      } finally {
        directory.close();
      }
    },
  );
  test(
    'unpublished attempted page IDs cannot be reused by a later construction',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s), first = await change(append);
      await expectLater(
        append.mutate(
          documentId: pagedId(1000),
          change: (old) => rename(old!, 'Again'),
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: () => first.objects.first.objectId,
        ),
        throwsFormatException,
      );
      expect(store.inner.commits, 0);
      expect(() => append.head, throwsStateError);
    },
  );
  test('retired document ID cannot be reinserted', () async {
    final s = session();
    await seed(s, 1);
    final append = await owner(s);
    final removed = await append.mutate(
      documentId: pagedId(1000),
      change: (_) => null,
      updatedAtUtc: DateTime.utc(2026),
      nextObjectId: fixture.nextId,
    );
    await installVerifyPublish(append, removed);
    final incoming = (await fixture.documents(1)).single;
    await expectLater(
      append.mutate(
        documentId: incoming.documentId,
        change: (_) => incoming,
        allowInsert: true,
        updatedAtUtc: DateTime.utc(2026),
        nextObjectId: fixture.nextId,
      ),
      throwsFormatException,
    );
    expect(() => append.head, throwsStateError);
  });
  for (final sabotage in [
    'missing-root',
    'tampered-leaf',
    'tampered-selected-payload',
  ])
    test('$sabotage refuses proof and preserves original head', () async {
      final s = session(),
          initial = await seed(s, 3),
          append = await owner(s),
          candidate = await change(append);
      await fixture.install(store, candidate);
      if (sabotage == 'missing-root')
        store.inner.objects.remove(
          pagedHex(s.openHead(candidate.head).objectId),
        );
      if (sabotage == 'tampered-leaf')
        store.inner.objects[pagedHex(candidate.objects.first.objectId)]![0] ^=
            1;
      if (sabotage == 'tampered-selected-payload')
        store.inner.objects[pagedHex(pagedId(100000))]![30] ^= 1;
      await expectLater(append.verify(candidate), throwsA(anything));
      expect(store.inner.head, initial.head);
      expect(store.inner.commits, 0);
      expect(() => append.head, throwsStateError);
    });
  test(
    'selected payload key substitution still requires full authentication',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s), wrong = sodium.secureRandom(32);
      try {
        final candidate = await append.mutate(
          documentId: pagedId(1000),
          change: (old) => ExperimentalCatalogDocument(
            documentId: old!.documentId,
            name: old.name,
            kind: old.kind,
            customTypeName: old.customTypeName,
            createdAtUtc: old.createdAtUtc,
            updatedAtUtc: old.updatedAtUtc,
            personIds: old.personIds,
            assets: [
              ExperimentalCatalogAsset(
                payloadId: old.assets.single.payloadId,
                ciphertextBytes: old.assets.single.ciphertextBytes,
                digest: old.assets.single.digest,
                contentKey: wrong,
              ),
            ],
          ),
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        );
        await fixture.install(store, candidate);
        await expectLater(append.verify(candidate), throwsA(anything));
        expect(store.inner.commits, 0);
      } finally {
        wrong.dispose();
      }
    },
  );
  test('binding input and transient digest buffers are wiped after successful seed and delta', () async {
    final probe = BindingProbeSodium(sodium), s = session(probe);
    await seed(s, 2);
    final append = await owner(s);
    expect(probe.crypto.genericHash.inputs.length, 2);
    await installVerifyPublish(append, await change(append));
    expect(probe.crypto.genericHash.inputs.length, 4);
    for (final input in probe.crypto.genericHash.inputs)
      expect(input.every((b) => b == 0), isTrue);
    for (final output in probe.crypto.genericHash.outputs)
      expect(output.every((b) => b == 0), isTrue);
  });
  test(
    'failed seed binding wipes temporary key input and grants no append owner',
    () async {
      final probe = BindingProbeSodium(sodium), s = session(probe);
      await seed(s, 2);
      probe.crypto.genericHash.failAt = 2;
      await expectLater(owner(s), throwsStateError);
      for (final input in probe.crypto.genericHash.inputs)
        expect(input.every((b) => b == 0), isTrue);
      for (final output in probe.crypto.genericHash.outputs)
        expect(output.every((b) => b == 0), isTrue);
      expect(store.inner.commits, 0);
      probe.crypto.genericHash.failAt = null;
      final append = await owner(s);
      store.reads.clear();
      await installVerifyPublish(append, await change(append));
      expect(store.reads[pagedHex(pagedId(100000))], 1);
      expect(store.reads[pagedHex(pagedId(100001))], isNull);
    },
  );
  test('unchanged sibling key substitution with identical descriptors refuses inheritance', () async {
    final faulty = CopyFaultSodium(sodium), s = session(faulty);
    final initial = await seed(s, 2), append = await owner(s);
    final candidate = await change(append);
    await fixture.install(store, candidate);
    final priorCopies = faulty.keys.length;
    faulty.afterCopy = () {
      if (faulty.keys.length == priorCopies + 2) {
        // The second record is an unselected sibling: IDs/digest/length and
        // source ciphertext remain identical; only its decoded content key differs.
        faulty.keys.last.runUnlockedSync((bytes) {
          bytes[0] ^= 1;
        }, writable: true);
      }
    };
    store.reads.clear();
    await expectLater(append.verify(candidate), throwsFormatException);
    expect(store.inner.head, initial.head);
    expect(store.inner.commits, 0);
    expect(store.reads[pagedHex(pagedId(100001))], isNull);
    expect(() => append.head, throwsStateError);
  });
  test('new insert authenticates its payload and skips unchanged old-leaf siblings', () async {
    final s = session();
    await seed(s, 2);
    final append = await owner(s), incoming = (await fixture.documents(3)).last;
    final payload = incoming.assets.single.payloadId;
    await store.installObject(
      payload,
      Stream.value(fixture.payloads[pagedHex(payload)]!),
    );
    final candidate = await append.mutate(
      documentId: incoming.documentId,
      change: (_) => incoming,
      allowInsert: true,
      updatedAtUtc: DateTime.utc(2026, 11, 19),
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, candidate);
    store.reads.clear();
    final proof = await append.verify(candidate);
    await append.publish(proof);
    expect(store.reads[pagedHex(payload)], 1);
    expect(store.reads[pagedHex(pagedId(100000))], isNull);
    expect(store.reads[pagedHex(pagedId(100001))], isNull);
    await oracle(s, append);
  });
  test(
    'checked publication refreshes facts for the next selected sibling',
    () async {
      final s = session();
      await seed(s, 3);
      final append = await owner(s);
      await installVerifyPublish(append, await change(append));
      final candidate = await change(append, id: 1001);
      await fixture.install(store, candidate);
      store.reads.clear();
      await append.publish(await append.verify(candidate));
      expect(store.reads[pagedHex(pagedId(100000))], isNull);
      expect(store.reads[pagedHex(pagedId(100001))], 1);
      expect(store.reads[pagedHex(pagedId(100002))], isNull);
      await oracle(s, append);
    },
  );
  test('new sibling corruption is detected on View and full traversal rather than neighbor edit', () async {
    final s = session();
    await seed(s, 2);
    final append = await owner(s);
    store.inner.objects[pagedHex(pagedId(100001))]![30] ^= 1;
    store.reads.clear();
    await installVerifyPublish(append, await change(append));
    expect(store.reads[pagedHex(pagedId(100001))], isNull);
    final directory = await s.openReadDirectory(
      head: append.head,
      source: store,
      checkCurrent: () {},
    );
    try {
      await expectLater(
        directory.verifyAsset(
          documentId: pagedId(1001),
          payloadId: pagedId(100001),
          createQuarantine: Sink.new,
        ),
        throwsA(anything),
      );
    } finally {
      directory.close();
    }
    await expectLater(
      s.verifyTraversal(
        head: append.head,
        publishedHead: append.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsA(anything),
    );
  });
  test('reopened seed cannot inherit previously verified but now corrupt sibling media', () async {
    final s = session();
    await seed(s, 2);
    final append = await owner(s);
    append.close();
    store.inner.objects[pagedHex(pagedId(100001))]![30] ^= 1;
    store.reads.clear();
    await expectLater(owner(session()), throwsA(anything));
    expect(store.reads[pagedHex(pagedId(100001))], 1);
    expect(store.inner.commits, 0);
  });
  test('append is not an inherited-media health scan; subsequent full traversal detects corruption', () async {
    final s = session();
    await seed(s, 129);
    final append = await owner(s);
    store.inner.objects[pagedHex(pagedId(100128))]![30] ^= 1;
    await installVerifyPublish(append, await change(append));
    expect(
      store.reads[pagedHex(pagedId(100128))],
      isNotNull,
    ); // Seed read it before simulated later corruption.
    await expectLater(
      s.verifyTraversal(
        head: append.head,
        publishedHead: append.head,
        source: store,
        checkCurrent: () {},
      ),
      throwsA(anything),
    );
  });
  test(
    'synchronous lease revocation at payload boundary refuses proof',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s), candidate = await change(append);
      await fixture.install(store, candidate);
      store.onRead = (id) {
        if (pagedHex(id) == pagedHex(pagedId(100000))) store.lease.live = false;
      };
      await expectLater(append.verify(candidate), throwsStateError);
      expect(store.inner.commits, 0);
      expect(() => append.head, throwsStateError);
    },
  );
  test('changed document with missing owner fails globally', () async {
    final s = session();
    await seed(s, 2);
    final append = await owner(s);
    final candidate = await append.mutate(
      documentId: pagedId(1000),
      change: (old) => rename(old!, 'Wrong owner', people: {'missing'}),
      updatedAtUtc: DateTime.utc(2026),
      nextObjectId: fixture.nextId,
    );
    await fixture.install(store, candidate);
    await expectLater(append.verify(candidate), throwsFormatException);
    expect(store.inner.commits, 0);
  });
  test(
    'linked trip deletion refuses inherited metadata rather than dropping link',
    () async {
      final s = session(),
          trips = ExperimentalPrivateTrips([
            ExperimentalPrivateTrip(
              id: '000000000000000000000000000000aa',
              name: 'Generated',
              createdAtUtc: DateTime.utc(2026),
              updatedAtUtc: DateTime.utc(2026),
              documentIds: {pagedHex(pagedId(1000))},
            ),
          ]);
      await seed(s, 1, trips: trips);
      final append = await owner(s),
          candidate = await append.mutate(
            documentId: pagedId(1000),
            change: (_) => null,
            updatedAtUtc: DateTime.utc(2026),
            nextObjectId: fixture.nextId,
          );
      await fixture.install(store, candidate);
      await expectLater(append.verify(candidate), throwsStateError);
      expect(store.inner.commits, 0);
      expect(() => append.head, throwsStateError);
    },
  );
  test('new lease identity, stale head, cancellation and closed session revoke authority', () async {
    for (final cause in ['lease', 'head', 'cancel', 'session']) {
      final s = session();
      if (store.inner.head == null) await seed(s, 1);
      final append = await owner(s);
      if (cause == 'lease') store.lease = Lease();
      if (cause == 'head') {
        store.inner.head = Uint8List.fromList(store.inner.head!);
        store.inner.head![128] ^= 1;
      }
      if (cause == 'cancel') store.lease.live = false;
      if (cause == 'session') s.close();
      await expectLater(change(append), throwsStateError);
      expect(() => append.head, throwsStateError);
      // Restore synthetic source for the next independent lifecycle case.
      store = AppendStore();
    }
  });
  test('source without lease capability cannot seed', () async {
    final s = session(), initial = await seed(s, 1);
    await expectLater(
      s.seedAppend(store: store.inner, head: initial.head, checkCurrent: () {}),
      throwsStateError,
    );
  });
  test(
    'reseed invalidates previous owner and foreign structural receipts',
    () async {
      final s = session();
      await seed(s, 1);
      final first = await owner(s), candidate = await change(first);
      await fixture.install(store, candidate);
      final next = await owner(s);
      expect(() => first.head, throwsStateError);
      await expectLater(next.verify(candidate), throwsStateError);
    },
  );
  test('arbitrary full candidate has no append structural receipt', () async {
    final s = session(), initial = await seed(s, 1), append = await owner(s);
    await expectLater(append.verify(initial), throwsStateError);
    expect(store.inner.commits, 0);
  });
  test('foreign proof cannot publish', () async {
    final s = session();
    await seed(s, 1);
    final first = await owner(s), candidate = await change(first);
    await fixture.install(store, candidate);
    final proof = await first.verify(candidate), other = await owner(session());
    await expectLater(other.publish(proof), throwsStateError);
    expect(store.inner.commits, 0);
  });
  test(
    'successful proof is consumed and old baseline cannot publish again',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s), candidate = await change(append);
      await fixture.install(store, candidate);
      final proof = await append.verify(candidate);
      await append.publish(proof);
      expect(store.inner.commits, 1);
      await expectLater(append.publish(proof), throwsStateError);
      expect(store.inner.commits, 1);
    },
  );
  test('post-CAS failure invalidates with unknown outcome and retains installed objects', () async {
    final s = session();
    await seed(s, 1);
    final append = await owner(s), candidate = await change(append);
    await fixture.install(store, candidate);
    final proof = await append.verify(candidate),
        before = store.inner.objects.length;
    store.inner.failAfterCommit = true;
    await expectLater(
      append.publish(proof),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    expect(store.inner.head, candidate.head);
    expect(store.inner.objects.length, before);
    expect(() => append.head, throwsStateError);
  });
  test(
    'lease revoked during async admission prevents mutation callback',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s);
      var called = false;
      store.beforeAdmission = () async {
        await Future<void>.value();
        store.lease.live = false;
      };
      await expectLater(
        append.mutate(
          documentId: pagedId(1000),
          change: (old) {
            called = true;
            return old;
          },
          updatedAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
        ),
        throwsStateError,
      );
      expect(called, isFalse);
      expect(store.inner.commits, 0);
    },
  );
  test(
    'competing mutation is rejected while first owns awaited admission',
    () async {
      final s = session();
      await seed(s, 1);
      final append = await owner(s),
          entered = Completer<void>(),
          release = Completer<void>();
      var waiting = true;
      store.beforeAdmission = () async {
        if (waiting) {
          waiting = false;
          entered.complete();
          await release.future;
        }
      };
      final first = change(append);
      await entered.future;
      await expectLater(change(append), throwsStateError);
      release.complete();
      final candidate = await first;
      await installVerifyPublish(append, candidate);
      await oracle(s, append);
    },
  );
  test('failed changed-page key close returns no proof and exact session retains cleanup', () async {
    final ordinary = session();
    await seed(ordinary, 1);
    final faulty = CopyFaultSodium(sodium),
        s = session(faulty),
        append = await owner(s),
        candidate = await change(append);
    await fixture.install(store, candidate);
    faulty.failClose = true;
    await expectLater(
      append.verify(candidate),
      throwsA(isA<ExperimentalPagedRecordCleanupRequired>()),
    );
    expect(store.inner.commits, 0);
    expect(() => append.head, throwsStateError);
    for (final key in faulty.keys) key.failClose = false;
    s.close();
    expect(faulty.keys.every((key) => key.closes > 0), isTrue);
  });
}
