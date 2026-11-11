import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_enrollment_restore.dart';
import 'package:vault_crypto/experimental_local_repair.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_retained_history.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/document_store_fixture.dart';
import 'support/enrollment_memory_port.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class FailOnceKey implements SecureKey {
  FailOnceKey(this.inner);
  final SecureKey inner;
  int attempts = 0;
  bool disposed = false;
  @override
  int get length => 32;
  void check() {
    if (disposed) throw StateError('Disposed generated key');
  }

  @override
  T runUnlockedSync<T>(SecureCallbackFn<T> callback, {bool writable = false}) {
    check();
    return inner.runUnlockedSync(callback, writable: writable);
  }

  @override
  FutureOr<T> runUnlockedAsync<T>(
    SecureCallbackFn<FutureOr<T>> callback, {
    bool writable = false,
  }) {
    check();
    return inner.runUnlockedAsync(callback, writable: writable);
  }

  @override
  Uint8List extractBytes() {
    check();
    return inner.extractBytes();
  }

  @override
  SecureKey copy() {
    check();
    return inner.copy();
  }

  @override
  void dispose() {
    if (disposed) return;
    if (++attempts == 1) throw StateError('Generated opaque cleanup failure');
    inner.dispose();
    disposed = true;
  }
}

final class FaultSodium implements SodiumSumo {
  FaultSodium(this.inner);
  final SodiumSumo inner;
  FailOnceKey? owned;
  @override
  CryptoSumo get crypto => inner.crypto;
  @override
  Randombytes get randombytes => inner.randombytes;
  @override
  SecureKey secureRandom(int length) => inner.secureRandom(length);
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List bytes) {
    final key = inner.secureCopy(bytes);
    if (owned == null) return owned = FailOnceKey(key);
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('Unexpected generated crypto adapter method');
}

/// Only the read contract is implemented; no mutation/root custody capability.
final class ReadOnly implements ExperimentalCiphertextSource {
  ReadOnly(this.store);
  final Store store;
  Stream<Uint8List> Function(Uint8List)? read;
  Future<Uint8List?> Function()? head;
  bool revokeOnBind = false;
  void Function()? callback;
  @override
  void Function()? get onRevoked => callback;
  @override
  set onRevoked(void Function()? value) {
    callback = value;
    if (value != null && revokeOnBind) value();
  }

  @override
  Stream<Uint8List> readObject(Uint8List value) =>
      (read ?? store.readObject)(value);
  @override
  Future<Uint8List?> readHead() => (head ?? store.readHead)();
}

final class Fixture {
  static Future<(Fixture, Uint8List)> generatedWithKey({
    bool legacy = false,
  }) async {
    final sodium = await SodiumSumoInit.init(), fixture = Fixture();
    await fixture.build(sodium, legacy: legacy, registered: !legacy);
    try {
      return (
        fixture,
        ExperimentalRecoveryKitCodec.encode(
          sodium: sodium,
          recoveryKey: fixture.recovery,
          vaultId: id(1),
          envelopeId: id(9),
        ),
      );
    } catch (_) {
      fixture.recovery.dispose();
      rethrow;
    }
  }

  final store = Store();
  late ReadOnly source;
  late SecureKey recovery;
  late Uint8List record, head, snapshot, deletedPayload, currentPayload;
  late ExperimentalLocalRepairSelection selection;
  Future<void> build(
    SodiumSumo sodium, {
    bool legacy = false,
    bool registered = true,
  }) async {
    final root = sodium.secureRandom(32);
    recovery = sodium.secureRandom(32);
    try {
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        final genesis = keys.seal(
          snapshotId: id(11),
          catalogId: id(10),
          documents: [],
          historyGenesis: !legacy,
        );
        store.head = genesis.head;
        store.files[hex(id(10))] = genesis.catalog;
      } finally {
        keys.close();
      }
      await updateExperimentalPrivateHousehold(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: store.head!,
        registerKeyRevocation: (_) {},
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(preferredName: 'Generated owner'),
          members: [
            ExperimentalFamilyMember(id: 'family', name: 'Generated relative'),
          ],
        ),
      );
      final documents = <Uint8List>[];
      for (var n = 0; n < 2; n++) {
        final result = await importExperimentalDocument(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: store,
          plaintext: Stream.value(Uint8List.fromList([7, 8, n])),
          sourceDisplayName: 'Generated$n.bin',
          kind: ExperimentalDocumentKind.insurance,
          personIds: {'self', 'family'},
          knownPeople: {'self', 'family'},
          registerKeyRevocation: (_) {},
        );
        documents.add(result.documentId);
      }
      final listing = await readExperimentalWalletDocuments(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        registerKeyRevocation: (_) {},
      );
      deletedPayload = listing.documents
          .firstWhere((d) => hex(d.documentId) == hex(documents.first))
          .payloadIds
          .single;
      currentPayload = listing.documents
          .firstWhere((d) => hex(d.documentId) == hex(documents.last))
          .payloadIds
          .single;
      await putExperimentalPrivateTrip(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: store.head!,
        registerKeyRevocation: (_) {},
        trip: ExperimentalPrivateTrip(
          id: hex(id(12)),
          name: 'Generated trip',
          createdAtUtc: DateTime.utc(2026),
          updatedAtUtc: DateTime.utc(2026),
          travelerIds: {'self', 'family'},
          documentIds: {hex(documents.last)},
        ),
      );
      await deleteExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        documentId: documents.first,
        expectedHead: store.head!,
        registerKeyRevocation: (_) {},
      );
      final wrapper = ExperimentalRecoveryEnvelope.wrap(
        sodium: sodium,
        recoveryKey: recovery,
        rootKey: root,
        vaultId: id(1),
        envelopeId: id(9),
      );
      store.files[hex(id(9))] = wrapper;
      if (registered)
        await registerExperimentalRecoveryEnvelope(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: store,
          expectedHead: store.head!,
          registerKeyRevocation: (_) {},
          registration: ExperimentalRecoveryRegistration.create(
            sodium: sodium,
            vaultId: id(1),
            envelopeId: id(9),
            recoveryEnvelope: wrapper,
            createdAtUtc: DateTime.utc(2026),
          ),
        );
      final deviceWrapper = Uint8List(100)
        ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
        ..setRange(8, 24, id(1))
        ..setRange(24, 40, id(3));
      record = ExperimentalDeviceEnrollment.seal(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        enrollmentId: id(2),
        keyId: id(3),
        storeId: id(4),
        wrappedRoot: deviceWrapper,
        createdAtUtc: DateTime.utc(2026),
      );
      head = Uint8List.fromList(store.head!);
      final finalKeys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        snapshot = finalKeys.openHead(head).snapshotId;
      } finally {
        finalKeys.close();
      }
      selection = select();
      source = ReadOnly(store);
    } finally {
      root.dispose();
    }
    // No surviving original root or old device key/port is available to repair.
  }

  ExperimentalLocalRepairSelection select({
    Uint8List? selectedRecord,
    Uint8List? selectedStore,
  }) => ExperimentalLocalRepairSelection(
    record: selectedRecord ?? record,
    vaultId: id(1),
    enrollmentId: id(2),
    keyId: id(3),
    storeId: selectedStore ?? id(4),
    head: head,
  );
}

void main() {
  late SodiumSumo sodium;
  late Fixture fixture;
  void Function()? revoke;
  var current = true, emitted = 0;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    fixture = Fixture();
    await fixture.build(sodium);
    revoke = null;
    current = true;
    emitted = 0;
  });
  tearDown(() => fixture.recovery.dispose());
  Stream<Uint8List> stream({
    SecureKey? key,
    Uint8List? vault,
    Uint8List? envelope,
    ExperimentalLocalRepairSelection? selection,
    void Function(void Function()?)? registration,
  }) =>
      writeExperimentalLocalRepairArchive(
        sodium: sodium,
        selection: selection ?? fixture.selection,
        source: fixture.source,
        recoveryKey: key ?? fixture.recovery,
        kitVaultId: vault ?? id(1),
        envelopeId: envelope ?? id(9),
        registerKeyRevocation: registration ?? (value) => revoke = value,
        checkActive: () {
          if (!current) throw StateError('Generated revocation');
        },
      ).map((part) {
        emitted++;
        return part;
      });
  Future<void> refused(Stream<Uint8List> value) async {
    await expectLater(value.toList(), throwsA(anything));
    expect(emitted, 0);
    expect(revoke, isNull);
  }

  test('kit and readonly local bytes restore separate enrollment after original root loss', () async {
    final files = Map.of(fixture.store.files),
        head = Uint8List.fromList(fixture.store.head!),
        port = MemoryPort();
    final installs = fixture.store.installs, commits = fixture.store.commits;
    try {
      final result = await restoreExperimentalDeviceEnrollment(
        sodium: sodium,
        port: port,
        recoveryKey: fixture.recovery,
        expectedVaultId: id(1),
        expectedSnapshotId: fixture.snapshot,
        expectedEnvelopeId: id(9),
        archive: stream(),
        registerKeyRevocation: (_) {},
      );
      expect(result, port.enrollmentId);
      expect(port.wraps, 1);
      expect(port.record, isNotNull);
      final destination = await port.openStore(create: false),
          root = sodium.secureCopy(port.root!);
      try {
        final cut = await verifyExperimentalRetainedHistory(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          head: (await destination.readHead())!,
          readObject: destination.readObject,
          checkActive: () {},
          registerKeyRevocation: (_) {},
        );
        expect(cut.snapshots, hasLength(7));
        expect(cut.payloads, hasLength(2));
        expect(
          await destination
              .readObject(fixture.deletedPayload)
              .expand((p) => p)
              .toList(),
          files[hex(fixture.deletedPayload)],
        );
        final listing = await readExperimentalWalletDocuments(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          store: destination,
          registerKeyRevocation: (_) {},
        );
        expect(listing.documents, hasLength(1));
        expect(listing.household!.profile.preferredName, 'Generated owner');
        expect(listing.household!.members.single.name, 'Generated relative');
        expect(listing.trips!.trips.single.name, 'Generated trip');
      } finally {
        root.dispose();
        await destination.close();
      }
      expect(fixture.store.files, files);
      expect(fixture.store.head, head);
      expect(fixture.store.installs, installs);
      expect(fixture.store.commits, commits);
      expect(revoke, isNull);
    } finally {
      port.dispose();
    }
  });
  test('wrong independent key refuses before any archive bytes and does not consume borrowed key', () async {
    final wrong = sodium.secureRandom(32);
    try {
      await refused(stream(key: wrong));
      expect(wrong.runUnlockedSync((bytes) => bytes.length), 32);
    } finally {
      wrong.dispose();
    }
  });
  test('foreign kit vault refuses before source object reads', () async {
    fixture.store.reads.clear();
    await refused(stream(vault: id(99)));
    expect(fixture.store.reads, isEmpty);
  });
  test(
    'changed enrollment authentication refuses before archive output',
    () async {
      final changed = Uint8List.fromList(fixture.record)..[222] ^= 1;
      await refused(stream(selection: fixture.select(selectedRecord: changed)));
    },
  );
  test(
    'reservation store mismatch refuses despite valid original record',
    () async {
      await refused(stream(selection: fixture.select(selectedStore: id(99))));
    },
  );
  test('unsupported enrollment refuses before wrapper reads and preserves original', () async {
    fixture.store.reads.clear();
    final changed = Uint8List.fromList(fixture.record)..[4] = 99;
    await refused(stream(selection: fixture.select(selectedRecord: changed)));
    expect(fixture.store.reads, isEmpty);
  });
  test('missing cached wrapper refuses without source mutation', () async {
    fixture.store.files.remove(hex(id(9)));
    final before = Map.of(fixture.store.files);
    await refused(stream());
    expect(fixture.store.files, before);
  });
  test('altered or substituted wrapper refuses', () async {
    fixture.store.files[hex(id(9))] = Uint8List.fromList(
      fixture.store.files[hex(id(9))]!,
    )..[110] ^= 1;
    await refused(stream());
  });
  test('wrapper input refuses empty oversized and trailing frames', () async {
    for (final parts in [
      [Uint8List(0)],
      [Uint8List(65537)],
      [fixture.store.files[hex(id(9))]!, Uint8List(1)],
    ]) {
      fixture.source.read = (_) => Stream.fromIterable(parts);
      await refused(stream());
    }
  });
  test('stale selected head refuses before cached wrapper IO', () async {
    fixture.store.head = Uint8List.fromList(fixture.head)..[10] ^= 1;
    fixture.store.reads.clear();
    await refused(stream());
    expect(fixture.store.reads, isEmpty);
  });
  test(
    'missing retained parent refuses with no active-only fallback',
    () async {
      fixture.store.files.remove(hex(id(10)));
      await refused(stream());
    },
  );
  test(
    'current payload corruption refuses before first archive byte',
    () async {
      final value = fixture.store.files[hex(fixture.currentPayload)]!;
      fixture.store.files[hex(fixture.currentPayload)] = Uint8List.fromList(
        value,
      )..[value.length - 1] ^= 1;
      await refused(stream());
    },
  );
  test(
    'deleted historical payload corruption also refuses before output',
    () async {
      final value = fixture.store.files[hex(fixture.deletedPayload)]!;
      fixture.store.files[hex(fixture.deletedPayload)] = Uint8List.fromList(
        value,
      )..[value.length - 1] ^= 1;
      await refused(stream());
    },
  );
  test(
    'legacy ancestry refuses complete transport without rewriting original',
    () async {
      fixture.recovery.dispose();
      fixture = Fixture();
      await fixture.build(sodium, legacy: true, registered: false);
      final before = Map.of(fixture.store.files);
      await refused(stream());
      expect(fixture.store.files, before);
    },
  );
  test(
    'revocation during held wrapper read rejects late bytes and unregisters',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      fixture.source.read = (_) async* {
        entered.complete();
        await release.future;
        yield fixture.store.files[hex(id(9))]!;
      };
      final future = refused(stream());
      await entered.future;
      revoke!();
      release.complete();
      await future;
    },
  );
  test(
    'native revocation chains previous owner and restores its callback',
    () async {
      var notified = 0;
      void previous() => notified++;
      fixture.source.onRevoked = previous;
      fixture.source.read = (_) async* {
        fixture.source.onRevoked!();
        yield fixture.store.files[hex(id(9))]!;
      };
      await refused(stream());
      expect(notified, 1);
      expect(fixture.source.onRevoked, same(previous));
    },
  );
  test(
    'revocation at public ciphertext boundary emits no late second frame',
    () async {
      final future = stream().map((part) {
        if (emitted == 1) revoke!();
        return part;
      }).toList();
      await expectLater(future, throwsA(anything));
      expect(emitted, 1);
      expect(revoke, isNull);
    },
  );
  test(
    'caller identities and selection bytes freeze before lazy stream',
    () async {
      final vault = id(1),
          envelope = id(9),
          record = Uint8List.fromList(fixture.record),
          head = Uint8List.fromList(fixture.head);
      final selected = ExperimentalLocalRepairSelection(
            record: record,
            vaultId: vault,
            enrollmentId: id(2),
            keyId: id(3),
            storeId: id(4),
            head: head,
          ),
          value = stream(vault: vault, envelope: envelope, selection: selected);
      vault.fillRange(0, 16, 0);
      envelope.fillRange(0, 16, 0);
      record.fillRange(0, record.length, 0);
      head.fillRange(0, head.length, 0);
      expect(await value.toList(), isNotEmpty);
    },
  );
  test(
    'selected cached wrapper can recover without inventing a registration',
    () async {
      fixture.recovery.dispose();
      fixture = Fixture();
      await fixture.build(sodium, registered: false);
      final before = Map.of(fixture.store.files);
      final commits = fixture.store.commits;
      expect(await stream().toList(), isNotEmpty);
      expect(fixture.store.files, before);
      expect(fixture.store.commits, commits);
    },
  );
  test(
    'late wrapper source error refuses despite exact bytes already received',
    () async {
      fixture.source.read = (_) async* {
        yield fixture.store.files[hex(id(9))]!;
        throw StateError('Generated late read failure');
      };
      await refused(stream());
    },
  );
  test(
    'head changing before retained transport refuses no partial archive',
    () async {
      var calls = 0;
      fixture.source.head = () async {
        calls++;
        return calls == 1 ? fixture.head : Uint8List(129);
      };
      await refused(stream());
    },
  );
  test('synchronous native revocation while binding emits no bytes', () async {
    fixture.source.revokeOnBind = true;
    await refused(stream());
  });
  test('consumed borrowed key can close before retained IO and transport completes', () async {
    // Guard rejects post-disposal access before native memory can be touched.
    final borrowed = FailOnceKey(fixture.recovery.copy())..attempts = 1;
    try {
      final parts = await writeExperimentalLocalRepairArchive(
        sodium: sodium,
        selection: fixture.selection,
        source: fixture.source,
        recoveryKey: borrowed,
        kitVaultId: id(1),
        envelopeId: id(9),
        registerKeyRevocation: (callback) => revoke = callback,
        checkActive: () {},
        onRecoveryKeyConsumed: borrowed.dispose,
      ).toList();
      expect(parts, isNotEmpty);
      expect(borrowed.disposed, isTrue);
      expect(revoke, isNull);
    } finally {
      if (!borrowed.disposed) borrowed.dispose();
    }
  });
  test(
    'key-consumed callback failure refuses before retained reads or output',
    () async {
      fixture.store.reads.clear();
      await refused(
        writeExperimentalLocalRepairArchive(
          sodium: sodium,
          selection: fixture.selection,
          source: fixture.source,
          recoveryKey: fixture.recovery,
          kitVaultId: id(1),
          envelopeId: id(9),
          registerKeyRevocation: (callback) => revoke = callback,
          checkActive: () {},
          onRecoveryKeyConsumed: () =>
              throw StateError('Generated consumed callback failure'),
        ),
      );
      expect(fixture.store.reads, [hex(id(9))]);
    },
  );
  test(
    'key-consumed callback revocation cannot proceed to retained reads',
    () async {
      fixture.store.reads.clear();
      await refused(
        writeExperimentalLocalRepairArchive(
          sodium: sodium,
          selection: fixture.selection,
          source: fixture.source,
          recoveryKey: fixture.recovery,
          kitVaultId: id(1),
          envelopeId: id(9),
          registerKeyRevocation: (callback) => revoke = callback,
          checkActive: () {},
          onRecoveryKeyConsumed: () => revoke!(),
        ),
      );
      expect(fixture.store.reads, [hex(id(9))]);
    },
  );
  test('failed opaque root cleanup retains exact revokers for retry', () async {
    final fault = FaultSodium(sodium), before = Map.of(fixture.store.files);
    final value = writeExperimentalLocalRepairArchive(
      sodium: fault,
      selection: fixture.selection,
      source: fixture.source,
      recoveryKey: fixture.recovery,
      kitVaultId: id(1),
      envelopeId: id(9),
      registerKeyRevocation: (callback) => revoke = callback,
      checkActive: () {},
    );
    try {
      await expectLater(value.toList(), throwsA(isA<StateError>()));
      expect(fault.owned, isNotNull);
      expect(fault.owned!.disposed, isFalse);
      expect(revoke, isNotNull);
      expect(fixture.source.onRevoked, isNotNull);
      // Retry the retained exact owner; do not read freed native memory.
      revoke!();
      expect(fault.owned!.disposed, isTrue);
      expect(fault.owned!.attempts, 2);
      expect(fixture.store.files, before);
    } finally {
      final owned = fault.owned;
      if (owned != null && !owned.disposed) owned.dispose();
    }
  });
  test(
    'failed unregister still restores prior source after root release',
    () async {
      var notified = 0;
      void previous() => notified++;
      fixture.source.onRevoked = previous;
      await expectLater(
        stream(
          registration: (callback) {
            revoke = callback;
            if (callback == null)
              throw StateError('Generated unregister failure');
          },
        ).toList(),
        throwsA(isA<StateError>()),
      );
      expect(fixture.source.onRevoked, same(previous));
      fixture.source.onRevoked!();
      expect(notified, 1);
    },
  );
}
