import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_document_view.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_adoption.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_append_import_test.dart' show BoundarySodium;
import 'experimental_enrolled_wallet_session_test.dart' show PrivateSink;
import 'experimental_paged_migration_test.dart' show MigrationStore;
import 'experimental_persistent_index_session_test.dart' show IndexPort;
import 'support/enrollment_memory_port.dart';
import 'support/paged_snapshot_fixture.dart';

/// Observe root lifetime while all cryptography still uses real delegated SDKs.
final class AdoptionCrypto implements CryptoSumo {
  AdoptionCrypto(this.tracked, this.real);
  final BoundarySodium tracked;
  final SodiumSumo real;
  @override
  Kdf get kdf => tracked.crypto.kdf;
  @override
  Aead get aeadXChaCha20Poly1305IETF =>
      tracked.crypto.aeadXChaCha20Poly1305IETF;
  @override
  GenericHash get genericHash => real.crypto.genericHash;
  @override
  SecretStream get secretStream => real.crypto.secretStream;
  @override
  Auth get auth => real.crypto.auth;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected adoption test crypto');
}

final class AdoptionSdk implements SodiumSumo {
  AdoptionSdk(SodiumSumo real) : tracked = BoundarySodium(real) {
    crypto = AdoptionCrypto(tracked, real);
  }
  final BoundarySodium tracked;
  @override
  late final CryptoSumo crypto;
  @override
  Randombytes get randombytes => tracked.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => tracked.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List bytes) => tracked.secureCopy(bytes);
  @override
  SecureKey secureRandom(int n) => tracked.secureRandom(n);
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected adoption test SDK');
}

final class SourceStore implements ExperimentalSyntheticCiphertextStore {
  SourceStore(this.inner, this.events);
  final ExperimentalSyntheticCiphertextStore inner;
  final List<String> events;
  bool failClose = false, ack = false;
  int closes = 0, cancels = 0;
  @override
  String get fixtureId => inner.fixtureId;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? value) => inner.onRevoked = value;
  @override
  Stream<Uint8List> readObject(Uint8List id) => inner.readObject(id);
  @override
  Future<Uint8List?> readHead() => inner.readHead();
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      inner.installObject(id, bytes);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) =>
      inner.commitHead(expected, next);
  @override
  Future<void> cancel() async {
    cancels++;
    await inner.cancel();
  }

  @override
  Future<void> close() async {
    closes++;
    events.add('sourceClose');
    if (failClose) throw StateError('Held source close');
    await inner.close();
    ack = true;
  }
}

final class SourcePort implements ExperimentalEnrollmentRootPort {
  SourcePort(this.memory, this.events);
  final MemoryPort memory;
  final List<String> events;
  SourceStore? opened;
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async =>
      opened = SourceStore(await memory.openStore(create: create), events);
  @override
  Future<Uint8List> wrap(Uint8List bytes, Uint8List vault) =>
      memory.wrap(bytes, vault);
  @override
  Future<Uint8List> unwrap(Uint8List bytes, Uint8List vault) =>
      memory.unwrap(bytes, vault);
  @override
  Future<void> publishEnrollment(Uint8List bytes) =>
      memory.publishEnrollment(bytes);
  @override
  Future<Uint8List> loadEnrollment(String locator) =>
      memory.loadEnrollment(locator);
  @override
  Future<void> cancel() => memory.cancel();
  @override
  Future<void> close() async {
    events.add('sourceRootClose');
    await memory.close();
  }
}

final class MigrationSource implements ExperimentalPagedMigrationSource {
  MigrationSource(this.sourceStore, this.memory);
  final SourceStore sourceStore;
  final MemoryPort memory;
  void Function()? beforeRead;
  @override
  final Object storageScope = Object();
  @override
  void Function()? get onRevoked => sourceStore.onRevoked;
  @override
  set onRevoked(void Function()? value) => sourceStore.onRevoked = value;
  @override
  Future<Uint8List?> readHead() => sourceStore.readHead();
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    beforeRead?.call();
    yield* sourceStore.readObject(id);
  }

  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    for (final entry in memory.data!.files.entries) {
      final id = Uint8List.fromList([
        for (var at = 0; at < 32; at += 2)
          int.parse(entry.key.substring(at, at + 2), radix: 16),
      ]);
      yield ExperimentalPreservationObject(id: id, length: entry.value.length);
    }
  }
}

final class TargetPort implements ExperimentalEnrollmentRootPort {
  TargetPort(this.source, this.events);
  final SourcePort source;
  final List<String> events;
  bool reserved = false, metadataClosed = false, failClose = false;
  int wraps = 0, publishes = 0, closes = 0, cancels = 0;
  Uint8List? record, transfer;
  void Function()? onGlobalRevoke;
  Completer<Uint8List>? pendingWrap;
  final wrapEntered = Completer<void>();
  @override
  String? get enrollmentId => reserved ? pagedHex(pagedId(12)) : null;
  @override
  Uint8List? get storeId => reserved ? pagedId(14) : null;
  @override
  Future<Uint8List> wrap(Uint8List bytes, Uint8List vault) async {
    reserved = true;
    wraps++;
    transfer = bytes;
    events.add('wrap');
    wrapEntered.complete();
    if (pendingWrap != null) return pendingWrap!.future;
    return Uint8List(100)
      ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
      ..setRange(8, 24, vault)
      ..setRange(24, 40, pagedId(13));
  }

  @override
  Future<Uint8List> unwrap(Uint8List bytes, Uint8List vault) =>
      throw StateError('No root export/unwrap in adoption');
  @override
  Future<void> publishEnrollment(Uint8List bytes) async {
    expect(events, contains('pairClose'));
    expect(source.opened!.ack, isFalse);
    publishes++;
    record = Uint8List.fromList(bytes);
    events.add('enrollment');
  }

  @override
  Future<Uint8List> loadEnrollment(String locator) async =>
      Uint8List.fromList(record!);
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) => throw StateError('Pair owns target allocation');
  void gate() {
    expect(source.opened!.ack, isTrue);
    expect(metadataClosed, isTrue);
  }

  @override
  Future<void> cancel() async {
    gate();
    cancels++;
    events.add('targetCancel');
    onGlobalRevoke?.call();
    final wait = pendingWrap;
    if (wait != null && !wait.isCompleted)
      wait.completeError(StateError('Auth cancelled'));
  }

  @override
  Future<void> close() async {
    gate();
    closes++;
    events.add('targetClose');
    if (failClose) throw StateError('Held target root close');
    onGlobalRevoke?.call();
  }
}

final class MigrationPair implements ExperimentalAdoptionMigrationPorts {
  MigrationPair(this.sourceStore, this.targetRootPort, this.memory, this.events)
    : source = MigrationSource(sourceStore, memory);
  @override
  final SourceStore sourceStore;
  @override
  final TargetPort targetRootPort;
  final MemoryPort memory;
  final List<String> events;
  @override
  final MigrationSource source;
  @override
  final MigrationStore target = MigrationStore();
  int opens = 0, closes = 0, cancels = 0;
  bool failClose = false;
  @override
  Future<void> open(Uint8List head) async {
    opens++;
    events.add('pairOpen');
  }

  @override
  void revoke() {
    source.onRevoked?.call();
    target.onRevoked?.call();
  }

  @override
  Future<void> cancel() async {
    cancels++;
    events.add('pairCancel');
  }

  @override
  Future<void> close() async {
    closes++;
    events.add('pairClose');
    if (failClose) throw StateError('Held migration pair');
  }
}

final class FailingView implements ExperimentalPrivateDocumentQuarantine {
  final inner = PrivateSink();
  bool fail = true;
  @override
  Future<void> append(Uint8List b) => inner.append(b);
  @override
  Future<void> seal() => inner.seal();
  @override
  void revoke() => inner.revoke();
  @override
  Future<void> discard() async {
    if (fail) throw StateError('Held private view');
    await inner.discard();
  }
}

void main() {
  late SodiumSumo sodium;
  late AdoptionSdk sdk;
  late MemoryPort memory;
  late SourcePort port;
  late TargetPort target;
  late ExperimentalEnrolledWalletSession session;
  late List<String> events;
  MigrationPair? pair;
  Uint8List? selection;
  void Function()? revoke;
  bool failMetadata = false;
  int metadataCloses = 0, factories = 0;
  FailingView? heldView;
  IndexPort? heldIndex;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    events = [];
    port = SourcePort(memory, events);
    target = TargetPort(port, events);
    sdk = AdoptionSdk(sodium);
    pair = null;
    selection = null;
    revoke = null;
    failMetadata = false;
    metadataCloses = 0;
    factories = 0;
    heldView = null;
    heldIndex = null;
    session = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: port.enrollmentId!,
      registerKeyRevocation: (callback) => revoke = callback,
      sodiumOverride: sdk,
    );
    await session.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      sourceDisplayName: 'Generated.bin',
      kind: ExperimentalDocumentKind.custom,
      customTypeName: 'Generated',
      personIds: {'self'},
      knownPeople: {'self'},
    );
  });
  tearDown(() async {
    failMetadata = false;
    target.failClose = false;
    port.opened!.failClose = false;
    if (pair != null) pair!.failClose = false;
    if (heldView != null) heldView!.fail = false;
    if (heldIndex != null) heldIndex!.failClose = false;
    for (final key in sdk.tracked.crypto.kdf.keys) key.fault.failClose = false;
    await session.close();
    memory.dispose();
  });
  ExperimentalEnrolledAdoptionPorts bundle({
    void Function(MigrationPair)? configure,
  }) => ExperimentalEnrolledAdoptionPorts(
    freshTargetPort: target,
    prepareMigration: (source, fresh) {
      factories++;
      expect(identical(source, port.opened), isTrue);
      expect(identical(fresh, target), isTrue);
      final created = MigrationPair(
        source as SourceStore,
        target,
        memory,
        events,
      );
      pair = created;
      configure?.call(created);
      return created;
    },
    readSelection: () async => selection,
    readGuard: (_) async => throw StateError('No carried guards in fixture'),
    readTargetState: (locator) async =>
        ExperimentalAdoptionRawState(target.record!, pair!.target.inner.head!),
    reconcileExpectedEnrollment: (_) async => false,
    publishSelection: (expected, proposed) async {
      expect(expected, isNull);
      selection = Uint8List.fromList(proposed);
      events.add('selection');
    },
    closeMetadataCallbacks: () async {
      metadataCloses++;
      expect(port.opened!.ack, isTrue);
      events.add('metadataClose');
      if (failMetadata) throw StateError('Held metadata owner');
      target.metadataClosed = true;
    },
  );
  Future<ExperimentalWalletAdoptionResult> adopt({
    ExperimentalEnrolledAdoptionPorts? ports,
    Uint8List? head,
  }) => session.adoptLegacyToPaged(
    reviewedHead: head ?? Uint8List.fromList(memory.data!.head!),
    ports: ports ?? bundle(),
  );
  test('actual session privately adopts, preserves every source byte, and closes old root only after ordered joins', () async {
    final oldHead = Uint8List.fromList(memory.data!.head!),
        old = {
          for (final e in memory.data!.files.entries)
            e.key: Uint8List.fromList(e.value),
        };
    target.onGlobalRevoke = () => revoke?.call();
    final result = await adopt();
    expect(result.head[4], 2);
    expect(session.isClosed, isTrue);
    expect(sdk.tracked.root!.releases, 1);
    expect(
      session.adoptionCheckpoint!.phase,
      ExperimentalAdoptionPhase.complete,
    );
    expect(selection, result.selection);
    expect(memory.data!.head, oldHead);
    for (final e in old.entries) {
      expect(memory.data!.files[e.key], e.value);
      expect(pair!.target.inner.objects[e.key], e.value);
    }
    expect(factories, 1);
    expect(target.wraps, 1);
    expect(target.publishes, 1);
    expect(port.opened!.closes, 1);
    expect(memory.closes, 1);
    expect(
      events.indexOf('sourceClose'),
      lessThan(events.indexOf('metadataClose')),
    );
    expect(
      events.indexOf('metadataClose'),
      lessThan(events.indexOf('targetClose')),
    );
    expect(
      events.indexOf('targetClose'),
      lessThan(events.indexOf('sourceRootClose')),
    );
    expect(target.transfer!.every((b) => b == 0), isTrue);
    await expectLater(session.documents(), throwsStateError);
  });
  test('busy adoption excludes other session work and cancellation joins without source-close self-await', () async {
    target.pendingWrap = Completer<Uint8List>();
    final pending = adopt(), assertion = expectLater(pending, throwsStateError);
    await target.wrapEntered.future;
    expect(session.isBusy, isTrue);
    expect(sdk.tracked.root!.releases, 0);
    await expectLater(session.documents(), throwsStateError);
    await expectLater(adopt(), throwsStateError);
    expect(factories, 1);
    final index = IndexPort();
    await expectLater(session.attachPersistentIndex(index), throwsStateError);
    expect(index.opens, 0);
    await session.close().timeout(const Duration(seconds: 2));
    await assertion;
    expect(session.isClosed, isTrue);
    expect(sdk.tracked.root!.releases, 1);
    expect(port.opened!.ack, isTrue);
    expect(target.transfer!.every((b) => b == 0), isTrue);
  });
  test('failed source close retains exact adoption and R0 until explicit close retry', () async {
    port.opened!.failClose = true;
    await expectLater(
      adopt(),
      throwsA(isA<ExperimentalEnrolledAdoptionCleanupRequired>()),
    );
    expect(session.isClosed, isTrue);
    expect(sdk.tracked.root!.releases, 0);
    expect(memory.closes, 0);
    expect(target.cancels, 0);
    expect(target.closes, 0);
    expect(metadataCloses, 0);
    expect(session.adoptionCheckpoint!.expectedSelection, isNotNull);
    await expectLater(session.documents(), throwsStateError);
    port.opened!.failClose = false;
    await session.close();
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
    expect(target.closes, 1);
  });
  test('failed metadata-owner join retains root/source port until that same owner joins', () async {
    failMetadata = true;
    await expectLater(
      adopt(),
      throwsA(isA<ExperimentalEnrolledAdoptionCleanupRequired>()),
    );
    expect(port.opened!.ack, isTrue);
    expect(target.closes, 0);
    expect(target.cancels, 0);
    expect(sdk.tracked.root!.releases, 0);
    expect(memory.closes, 0);
    final attempts = metadataCloses;
    failMetadata = false;
    await session.close();
    expect(metadataCloses, attempts + 1);
    expect(target.closes, 1);
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
  });
  test('failed target root close cannot release borrowed session root or source root port', () async {
    target.failClose = true;
    await expectLater(
      adopt(),
      throwsA(isA<ExperimentalEnrolledAdoptionCleanupRequired>()),
    );
    expect(port.opened!.ack, isTrue);
    expect(target.metadataClosed, isTrue);
    expect(sdk.tracked.root!.releases, 0);
    expect(memory.closes, 0);
    target.failClose = false;
    await session.close();
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
    final closes = target.closes;
    await session.close();
    expect(target.closes, closes);
    expect(sdk.tracked.root!.releases, 1);
  });
  test('real migration child-key disposal failure retains R0 before source/native root release', () async {
    final ports = bundle(
      configure: (created) {
        created.source.beforeRead = () {
          for (final key in sdk.tracked.crypto.kdf.keys.where(
            (key) => key.releases == 0,
          ))
            key.fault.failClose = true;
        };
      },
    );
    await expectLater(
      adopt(ports: ports),
      throwsA(isA<ExperimentalEnrolledAdoptionCleanupRequired>()),
    );
    expect(sdk.tracked.root!.releases, 0);
    expect(port.opened!.ack, isFalse);
    expect(target.closes, 0);
    expect(memory.closes, 0);
    pair!.source.beforeRead = null;
    for (final key in sdk.tracked.crypto.kdf.keys) key.fault.failClose = false;
    await session.close();
    expect(sdk.tracked.root!.releases, 1);
    expect(port.opened!.ack, isTrue);
    expect(memory.closes, 1);
  });
  test('stale reviewed source stops before factory ownership or destination reservation', () async {
    final stale = Uint8List.fromList(memory.data!.head!);
    stale[128] ^= 1;
    await expectLater(adopt(head: stale), throwsStateError);
    expect(factories, 0);
    expect(target.wraps, 0);
    expect(target.closes, 0);
    expect(target.cancels, 0);
  });
  test('authenticated enrollment is frozen at unlock and later divergence cannot be adopted', () async {
    memory.record![222] ^= 1;
    await expectLater(adopt(), throwsStateError);
    expect(target.wraps, 0);
    expect(selection, isNull);
    expect(session.isClosed, isTrue);
  });
  test(
    'existing source root port cannot be transferred as a fresh target',
    () async {
      final bad = ExperimentalEnrolledAdoptionPorts(
        freshTargetPort: port,
        prepareMigration: (_, __) => throw StateError('Must not call factory'),
        readSelection: () async => null,
        readGuard: (_) async => throw StateError('Not called'),
        readTargetState: (_) async => throw StateError('Not called'),
        reconcileExpectedEnrollment: (_) async => false,
        publishSelection: (_, __) async {},
      );
      await expectLater(adopt(ports: bad), throwsArgumentError);
      expect(session.isClosed, isFalse);
      expect(sdk.tracked.root!.releases, 0);
      expect(memory.closes, 0);
    },
  );
  test('failed index preflight retains exact index and blocks root before transfer', () async {
    final index = IndexPort();
    heldIndex = index;
    await session.attachPersistentIndex(index);
    index.failClose = true;
    await expectLater(
      adopt(),
      throwsA(isA<ExperimentalEnrolledAdoptionCleanupRequired>()),
    );
    expect(factories, 0);
    expect(target.wraps, 0);
    expect(sdk.tracked.root!.releases, 0);
    expect(memory.closes, 0);
    expect(port.opened!.ack, isFalse);
    index.failClose = false;
    await session.close();
    expect(index.closed, isTrue);
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
  });
  test('failed private-view preflight retains its owner and blocks root disposal before any target transfer', () async {
    final listing = await session.documents(),
        row = listing.documents.single,
        sink = FailingView();
    heldView = sink;
    // Stage through the real session; callback receives no session/root capability.
    await session.stageDocument(
      documentId: row.documentId,
      payloadId: row.payloadIds.single,
      reviewedHead: listing.head,
      createQuarantine: () => sink,
    );
    await expectLater(
      adopt(),
      throwsA(isA<ExperimentalEnrolledAdoptionCleanupRequired>()),
    );
    expect(factories, 0);
    expect(target.wraps, 0);
    expect(target.closes, 0);
    expect(sdk.tracked.root!.releases, 0);
    expect(memory.closes, 0);
    expect(port.opened!.ack, isFalse);
    expect(sink.inner.revoked, isTrue);
    sink.fail = false;
    await session.close();
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
  });
}
