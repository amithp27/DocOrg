import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_adoption.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_paged_migration_test.dart' show MigrationStore;
import 'support/paged_snapshot_fixture.dart';

Uint8List sha(Uint8List b) =>
    Uint8List.fromList(crypto.sha256.convert(b).bytes);
bool same(Uint8List? a, Uint8List? b) =>
    a == null ? b == null : b != null && pagedHex(a) == pagedHex(b);
Uint8List wrapper(Uint8List vault, Uint8List key) => Uint8List(100)
  ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
  ..setRange(8, 24, vault)
  ..setRange(24, 40, key);

final class RootPort implements ExperimentalEnrollmentRootPort {
  RootPort(this.events, this.source, {this.fresh = false});
  final List<String> events;
  final MigrationStore source;
  final bool fresh;
  Uint8List? record, transfer;
  bool reserved = false, failPublish = false, failClose = false;
  int wraps = 0, publishes = 0, closes = 0, cancels = 0;
  Completer<Uint8List>? waitingWrap;
  Completer<void>? waitingPublication;
  final wrapEntered = Completer<void>();
  @override
  String? get enrollmentId => fresh
      ? reserved
            ? pagedHex(pagedId(12))
            : null
      : pagedHex(pagedId(2));
  @override
  Uint8List? get storeId => fresh
      ? reserved
            ? pagedId(14)
            : null
      : pagedId(4);
  @override
  Future<Uint8List> wrap(Uint8List bytes, Uint8List vault) async {
    wraps++;
    events.add('wrap');
    reserved = true;
    transfer = bytes;
    wrapEntered.complete();
    if (waitingWrap != null) return waitingWrap!.future;
    return wrapper(vault, pagedId(13));
  }

  @override
  Future<Uint8List> unwrap(Uint8List bytes, Uint8List vault) =>
      throw StateError('No root unwrap/export in adoption');
  @override
  Future<void> publishEnrollment(Uint8List bytes) async {
    expect(events, contains('pairClose'));
    expect(source.inner.closed, isFalse);
    events.add('enrollment');
    publishes++;
    record = Uint8List.fromList(bytes);
    if (waitingPublication != null) return waitingPublication!.future;
    if (failPublish) throw StateError('Lost enrollment ACK');
  }

  @override
  Future<Uint8List> loadEnrollment(String locator) async =>
      Uint8List.fromList(record!);
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) => throw StateError('Migration owner must own allocation');
  @override
  Future<void> cancel() async {
    expect(source.inner.closed, isTrue);
    events.add('rootCancel');
    cancels++;
    final wait = waitingWrap;
    if (wait != null && !wait.isCompleted)
      wait.completeError(StateError('Auth cancelled by exact owner'));
  }

  @override
  Future<void> close() async {
    expect(source.inner.closed, isTrue);
    events.add('rootClose');
    closes++;
    if (failClose) throw StateError('Retain exact root owner');
  }
}

final class Pair implements ExperimentalAdoptionMigrationPorts {
  Pair(this.sourceStore, this.targetRootPort, this.targetStore, this.events);
  @override
  final MigrationStore sourceStore;
  @override
  final RootPort targetRootPort;
  final MigrationStore targetStore;
  final List<String> events;
  bool failClose = false, failOpen = false;
  int opens = 0, closes = 0, cancels = 0;
  @override
  ExperimentalPagedMigrationSource get source => sourceStore;
  @override
  ExperimentalPagedMigrationStore get target => targetStore;
  @override
  Future<void> open(Uint8List head) async {
    events.add('pairOpen');
    opens++;
    if (failOpen) throw StateError('Open uncertain');
  }

  @override
  void revoke() {
    sourceStore.onRevoked?.call();
    targetStore.onRevoked?.call();
  }

  @override
  Future<void> cancel() async {
    events.add('pairCancel');
    cancels++;
  }

  @override
  Future<void> close() async {
    events.add('pairClose');
    closes++;
    if (failClose) throw StateError('Retain exact pair');
  }
}

void main() {
  late SodiumSumo sodium;
  late PagedFixture fixture;
  late MigrationStore source, target;
  late RootPort sourceRoot, targetRoot;
  late Pair pair;
  late List<String> events;
  late Uint8List legacy;
  Uint8List? selection;
  late Map<String, ExperimentalAdoptionRawState> guards;
  bool reconcile = true,
      failSelection = false,
      commitSelection = true,
      conflict = false,
      failSourceClose = false,
      badTarget = false,
      failMetadataClose = false;
  int selectionWrites = 0, reconciles = 0, sourceCloses = 0;
  Completer<void>? lostSelectionAck;
  Completer<ExperimentalAdoptionRawState>? heldTargetRead;
  ExperimentalWalletAdoption? active;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() async {
    fixture = PagedFixture(sodium);
    source = MigrationStore();
    target = MigrationStore();
    events = [];
    guards = {};
    selection = null;
    sourceRoot = RootPort(events, source);
    targetRoot = RootPort(events, source, fresh: true);
    pair = Pair(source, targetRoot, target, events);
    reconcile = true;
    failSelection = false;
    commitSelection = true;
    conflict = false;
    failSourceClose = false;
    badTarget = false;
    failMetadataClose = false;
    selectionWrites = 0;
    reconciles = 0;
    sourceCloses = 0;
    lostSelectionAck = null;
    heldTargetRead = null;
    active = null;
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: fixture.root,
      vaultId: pagedId(1),
    );
    try {
      final docs = await fixture.documents(2);
      await fixture.installPayloads(source);
      final genesis = keys.seal(
        snapshotId: pagedId(7999),
        catalogId: pagedId(8999),
        documents: const [],
        historyGenesis: true,
      );
      await source.installObject(pagedId(8999), Stream.value(genesis.catalog));
      final first = keys.seal(
            snapshotId: pagedId(8000),
            catalogId: pagedId(9000),
            documents: docs,
            previousHead: genesis.head,
          ),
          second = keys.seal(
            snapshotId: pagedId(8001),
            catalogId: pagedId(9001),
            documents: [docs.last],
            previousHead: first.head,
          );
      await source.installObject(pagedId(9000), Stream.value(first.catalog));
      await source.installObject(pagedId(9001), Stream.value(second.catalog));
      await source.installObject(pagedId(700), const Stream.empty());
      await source.installObject(
        pagedId(701),
        Stream.value(Uint8List.fromList([99, 0, 255])),
      );
      legacy = second.head;
      source.inner.head = legacy;
      sourceRoot.record = ExperimentalDeviceEnrollment.seal(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        enrollmentId: pagedId(2),
        keyId: pagedId(3),
        storeId: pagedId(4),
        wrappedRoot: wrapper(pagedId(1), pagedId(3)),
        createdAtUtc: DateTime.utc(2026),
      );
    } finally {
      keys.close();
      fixture.releaseInputKeys();
    }
  });
  tearDown(() async {
    failSourceClose = false;
    pair.failClose = false;
    targetRoot.failClose = false;
    final ack = lostSelectionAck;
    if (ack != null && !ack.isCompleted) ack.complete();
    final publication = targetRoot.waitingPublication;
    if (publication != null && !publication.isCompleted) publication.complete();
    final raw = heldTargetRead;
    if (raw != null && !raw.isCompleted)
      raw.complete(
        ExperimentalAdoptionRawState(targetRoot.record!, target.inner.head!),
      );
    if (active != null) await active!.cancel();
    fixture.close();
  });
  ExperimentalWalletAdoption owner({
    Duration timeout = const Duration(seconds: 6),
  }) => ExperimentalWalletAdoption(
    sodium: sodium,
    sourceRoot: fixture.root,
    sourcePort: sourceRoot,
    sourceStore: source,
    sourceEnrollment: sourceRoot.record!,
    vaultId: pagedId(1),
    sourceStoreId: pagedId(4),
    sourceLocator: pagedId(2),
    reviewedLegacyHead: legacy,
    freshTargetPort: targetRoot,
    migration: pair,
    controlTimeout: timeout,
    checkCurrent: () {},
    nextObjectId: fixture.nextId,
    now: () => DateTime.utc(2026, 11, 19),
    readSelection: () async {
      events.add('selectionRead');
      return selection == null ? null : Uint8List.fromList(selection!);
    },
    readGuard: (guard) async => guards[pagedHex(guard.locator)]!,
    reconcileExpectedEnrollment: (record) async {
      reconciles++;
      return reconcile && same(record, targetRoot.record);
    },
    readTargetState: (locator) async {
      events.add('targetRead');
      expect(source.inner.closed, isFalse);
      expect(locator, targetRoot.enrollmentId);
      if (heldTargetRead != null) return heldTargetRead!.future;
      final head = Uint8List.fromList(target.inner.head!);
      if (badTarget) head[128] ^= 1;
      return ExperimentalAdoptionRawState(targetRoot.record!, head);
    },
    publishSelection: (expected, proposed) async {
      selectionWrites++;
      events.add('selectionWrite');
      expect(source.inner.closed, isFalse);
      expect(same(expected, selection), isTrue);
      if (commitSelection) selection = Uint8List.fromList(proposed);
      if (conflict)
        selection = Uint8List(ExperimentalWalletSelection.encodedBytes);
      if (lostSelectionAck != null) return lostSelectionAck!.future;
      if (failSelection) throw StateError('Lost selection ACK');
    },
    closeMetadataCallbacks: () async {
      events.add('metadataClose');
      expect(source.inner.closed, isTrue);
      if (failMetadataClose) throw StateError('Retain metadata owner');
    },
    closeSourceStore: () async {
      events.add('sourceClose');
      sourceCloses++;
      if (failSourceClose) throw StateError('Retain source owner');
      await source.close();
    },
  );
  Future<ExperimentalWalletAdoptionResult> run(
    ExperimentalWalletAdoption value,
  ) {
    active = value;
    return value.run(
      registerOwner: (registered) =>
          expect(identical(value, registered), isTrue),
    );
  }

  ExperimentalWalletSelectionTarget sourceBinding() =>
      ExperimentalWalletSelectionTarget(
        locator: pagedId(2),
        vaultId: pagedId(1),
        storeId: pagedId(4),
        enrollmentSha256: sha(sourceRoot.record!),
      );
  void prior({int guardCount = 0}) {
    final entries = <ExperimentalWalletSelectionGuard>[];
    for (var i = 0; i < guardCount; i++) {
      final locator = pagedId(100 + i),
          store = pagedId(200 + i),
          key = pagedId(300 + i);
      final record = ExperimentalDeviceEnrollment.seal(
        sodium: sodium,
        rootKey: fixture.root,
        vaultId: pagedId(1),
        enrollmentId: locator,
        keyId: key,
        storeId: store,
        wrappedRoot: wrapper(pagedId(1), key),
        createdAtUtc: DateTime.utc(2026),
      );
      final raw = ExperimentalAdoptionRawState(record, legacy);
      guards[pagedHex(locator)] = raw;
      entries.add(
        ExperimentalWalletSelectionGuard(
          locator: locator,
          storeId: store,
          enrollmentSha256: sha(record),
          reviewedHeadSha256: sha(legacy),
        ),
      );
    }
    selection = ExperimentalWalletSelection.seal(
      sodium: sodium,
      rootKey: fixture.root,
      record: ExperimentalWalletSelectionRecord(
        operationId: pagedId(500),
        predecessorSha256: Uint8List(32),
        target: sourceBinding(),
        kind: entries.isEmpty
            ? ExperimentalWalletSelectionKind.create
            : ExperimentalWalletSelectionKind.restore,
        createdAtUtc: DateTime.utc(2026),
        guards: entries,
      ),
      checkActive: () {},
    );
  }

  test('real migration preserves every source object/history and orders publication/cleanup', () async {
    prior(guardCount: 2);
    final previous = Uint8List.fromList(selection!),
        old = {
          for (final e in source.inner.objects.entries)
            e.key: Uint8List.fromList(e.value),
        },
        adopt = owner();
    final result = await run(adopt);
    expect(adopt.phase, ExperimentalAdoptionPhase.complete);
    expect(adopt.isReleased, isTrue);
    expect(result.locator, pagedHex(pagedId(12)));
    expect(targetRoot.transfer!.every((b) => b == 0), isTrue);
    expect(source.inner.head, legacy);
    for (final e in old.entries) {
      expect(source.inner.objects[e.key], e.value);
      expect(target.inner.objects[e.key], e.value);
    }
    final selected = ExperimentalWalletSelection.open(
      sodium: sodium,
      rootKey: fixture.root,
      encoded: result.selection,
      expectedTarget: ExperimentalWalletSelectionTarget(
        locator: pagedId(12),
        vaultId: pagedId(1),
        storeId: pagedId(14),
        enrollmentSha256: sha(result.enrollment),
      ),
      checkActive: () {},
    );
    expect(selected.record.guards, hasLength(3));
    expect(selected.record.predecessorSha256, sha(previous));
    final reopened = MigrationStore();
    reopened.inner.objects.addAll(target.inner.objects);
    reopened.inner.head = result.head;
    final paged = fixture.session();
    try {
      final full = await paged.verifyTraversal(
        head: result.head,
        publishedHead: result.head,
        source: reopened,
        legacyRootKey: fixture.root,
        checkCurrent: () {},
      );
      expect(full.historySnapshots, 4);
      expect(full.recordCount, 1);
    } finally {
      paged.close();
    }
    expect(events.indexOf('pairClose'), lessThan(events.indexOf('enrollment')));
    expect(
      events.indexOf('sourceClose'),
      greaterThan(events.indexOf('selectionWrite')),
    );
    expect(
      events.indexOf('rootClose'),
      greaterThan(events.indexOf('sourceClose')),
    );
    expect(sourceRoot.closes, 0);
    expect(sourceRoot.cancels, 0);
    fixture.root.runUnlockedSync((bytes) => expect(bytes, hasLength(32)));
    expect(targetRoot.wraps, 1);
    expect(targetRoot.publishes, 1);
    expect(selectionWrites, 1);
  });
  test('invalid previous MAC refuses before any new reservation', () async {
    prior();
    selection![selection!.length - 1] ^= 1;
    await expectLater(run(owner()), throwsFormatException);
    expect(targetRoot.wraps, 0);
    expect(pair.opens, 0);
    expect(selectionWrites, 0);
  });
  test(
    'diverged/missing carried guard refuses before wrapping, no fallback',
    () async {
      prior(guardCount: 1);
      final raw = guards.values.single, bad = raw.head..[128] ^= 1;
      guards[guards.keys.single] = ExperimentalAdoptionRawState(
        raw.enrollment,
        bad,
      );
      await expectLater(run(owner()), throwsStateError);
      expect(targetRoot.wraps, 0);
      expect(selectionWrites, 0);
    },
  );
  test('guard limit refuses without trimming/reserving', () async {
    prior(guardCount: 16);
    final old = Uint8List.fromList(selection!);
    await expectLater(run(owner()), throwsStateError);
    expect(selection, old);
    expect(targetRoot.wraps, 0);
  });
  test(
    'carried guard changed during migration is rechecked before selection',
    () async {
      prior(guardCount: 1);
      final old = Uint8List.fromList(selection!);
      var changed = false;
      source.beforeRead = (_) async {
        if (!changed) {
          changed = true;
          final raw = guards.values.single, bad = raw.head;
          bad[128] ^= 1;
          guards[guards.keys.single] = ExperimentalAdoptionRawState(
            raw.enrollment,
            bad,
          );
        }
      };
      final adopt = owner();
      await expectLater(run(adopt), throwsStateError);
      expect(selection, old);
      expect(selectionWrites, 0);
      expect(targetRoot.publishes, 1);
    },
  );
  test(
    'target exact enrollment/head readback must match before selection',
    () async {
      badTarget = true;
      final adopt = owner();
      await expectLater(run(adopt), throwsStateError);
      expect(selectionWrites, 0);
      expect(adopt.phase, ExperimentalAdoptionPhase.reconciliationRequired);
      expect(targetRoot.publishes, 1);
    },
  );
  test('enrollment lost ACK reconciles original exact attempt once', () async {
    targetRoot.failPublish = true;
    final result = await run(owner());
    expect(result.head[4], 2);
    expect(reconciles, 1);
    expect(targetRoot.publishes, 1);
    expect(selectionWrites, 1);
  });
  test('permanently lost enrollment reply requires original-attempt reconciliation, no new publication', () async {
    targetRoot.waitingPublication = Completer<void>();
    final adopt = owner(timeout: const Duration(milliseconds: 20));
    final result = await run(adopt);
    expect(result.head[4], 2);
    expect(reconciles, 1);
    expect(targetRoot.publishes, 1);
    expect(selectionWrites, 1);
    targetRoot.waitingPublication!.completeError(
      StateError('Late enrollment transport error'),
    );
    await Future<void>.value();
    await Future<void>.value();
    expect(adopt.isReleased, isTrue);
    expect(adopt.checkpoint.lateErrorTypes, contains('StateError'));
  });
  test(
    'unreconciled enrollment never publishes selection or retries allocation',
    () async {
      prior();
      final previous = Uint8List.fromList(selection!);
      targetRoot.failPublish = true;
      reconcile = false;
      final adopt = owner();
      await expectLater(
        run(adopt),
        throwsA(isA<ExperimentalAdoptionNeedsReconciliation>()),
      );
      expect(adopt.phase, ExperimentalAdoptionPhase.reconciliationRequired);
      expect(selection, previous);
      expect(targetRoot.wraps, 1);
      expect(targetRoot.publishes, 1);
      expect(selectionWrites, 0);
      expect(adopt.checkpoint.expectedEnrollment, hasLength(223));
    },
  );
  test(
    'uncertain selection accepts only exact proposed ordered readback',
    () async {
      failSelection = true;
      final result = await run(owner());
      expect(selection, result.selection);
      expect(selectionWrites, 1);
      expect(targetRoot.wraps, 1);
    },
  );
  for (final other in [false, true])
    test(
      'selection ${other ? 'conflict' : 'old state'} stops without CAS retry',
      () async {
        prior();
        failSelection = true;
        commitSelection = false;
        conflict = other;
        final adopt = owner();
        await expectLater(
          run(adopt),
          throwsA(isA<ExperimentalAdoptionNeedsReconciliation>()),
        );
        expect(
          adopt.phase,
          other
              ? ExperimentalAdoptionPhase.conflict
              : ExperimentalAdoptionPhase.reconciliationRequired,
        );
        expect(selectionWrites, 1);
        expect(targetRoot.wraps, 1);
      },
    );
  test('lost initial selection callback uses ordered barrier; late errors grant no authority', () async {
    lostSelectionAck = Completer<void>();
    final adopt = owner(timeout: const Duration(milliseconds: 20));
    final result = await run(adopt);
    expect(result.selection, selection);
    expect(adopt.isReleased, isTrue);
    lostSelectionAck!.completeError(StateError('Late transport error'));
    await Future<void>.value();
    await Future<void>.value();
    expect(adopt.phase, ExperimentalAdoptionPhase.complete);
    expect(adopt.checkpoint.lateErrorTypes, contains('StateError'));
    expect(selectionWrites, 1);
  });
  test(
    'permanently unjoined metadata callback never receives false cleanup ACK',
    () async {
      heldTargetRead = Completer<ExperimentalAdoptionRawState>();
      final adopt = owner(timeout: const Duration(milliseconds: 20));
      await expectLater(
        run(adopt),
        throwsA(isA<ExperimentalAdoptionCleanupRequired>()),
      );
      expect(adopt.isReleased, isFalse);
      expect(adopt.checkpoint.unjoinedSteps, contains('readTargetState'));
      heldTargetRead!.complete(
        ExperimentalAdoptionRawState(targetRoot.record!, target.inner.head!),
      );
      await Future<void>.value();
      await adopt.retryClose();
      expect(adopt.isReleased, isTrue);
      expect(selectionWrites, 0);
    },
  );
  test('auth waits are not a six-second migration timeout; cancel wipes transfer and joins without self-await', () async {
    targetRoot.waitingWrap = Completer<Uint8List>();
    final adopt = owner(timeout: const Duration(milliseconds: 20));
    final pending = run(adopt),
        assertion = expectLater(pending, throwsStateError);
    await targetRoot.wrapEntered.future;
    adopt.revoke();
    expect(targetRoot.transfer!.every((b) => b == 0), isTrue);
    await adopt.cancel();
    await assertion;
    expect(adopt.phase, ExperimentalAdoptionPhase.cancelled);
    expect(adopt.isReleased, isTrue);
    expect(sourceRoot.closes, 0);
    expect(sourceRoot.cancels, 0);
  });
  test('failed source close gates every target root operation until explicit retry', () async {
    failSourceClose = true;
    final adopt = owner();
    await expectLater(
      run(adopt),
      throwsA(isA<ExperimentalAdoptionCleanupRequired>()),
    );
    expect(source.inner.closed, isFalse);
    expect(targetRoot.closes, 0);
    expect(targetRoot.cancels, 0);
    expect(adopt.isReleased, isFalse);
    expect(sourceCloses, 1);
    failSourceClose = false;
    await adopt.retryClose();
    expect(sourceCloses, 2);
    expect(targetRoot.closes, 1);
    expect(adopt.isReleased, isTrue);
  });
  test(
    'failed migration join keeps source/root owners, no enrollment publication',
    () async {
      pair.failClose = true;
      final adopt = owner();
      await expectLater(
        run(adopt),
        throwsA(isA<ExperimentalAdoptionCleanupRequired>()),
      );
      expect(sourceCloses, 0);
      expect(targetRoot.closes, 0);
      expect(targetRoot.publishes, 0);
      expect(adopt.isReleased, isFalse);
      pair.failClose = false;
      await adopt.retryClose();
      expect(sourceCloses, 1);
      expect(targetRoot.closes, 1);
      expect(targetRoot.wraps, 1);
    },
  );
  test(
    'metadata cleanup failure gates target root cleanup until exact retry',
    () async {
      failMetadataClose = true;
      final value = owner();
      await expectLater(
        run(value),
        throwsA(isA<ExperimentalAdoptionCleanupRequired>()),
      );
      expect(value.isReleased, isFalse);
      expect(source.inner.closed, isTrue);
      expect(targetRoot.closes, 0);
      expect(targetRoot.cancels, 0);
      failMetadataClose = false;
      await value.retryClose();
      expect(value.isReleased, isTrue);
      expect(
        events.indexOf('sourceClose'),
        lessThan(events.indexOf('metadataClose')),
      );
    },
  );
}
