import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_wallet_creation.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'support/enrollment_memory_port.dart';

final class CreationPort implements ExperimentalEnrollmentRootPort {
  final memory = MemoryPort();
  final events = <String>[];
  Store? store;
  Completer<void>? wrapGate, openGate;
  final wrapEntered = Completer<void>(), openEntered = Completer<void>();
  bool failCancel = false,
      failClose = false,
      failStoreClose = false,
      corrupt = false,
      nonempty = false,
      publishThenFail = false;
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) async {
    events.add('wrap');
    final result = await memory.wrap(root, vault);
    wrapEntered.complete();
    await wrapGate?.future;
    return result;
  }

  @override
  Future<Uint8List> unwrap(Uint8List wrapped, Uint8List vault) =>
      memory.unwrap(wrapped, vault);
  @override
  Future<Uint8List> loadEnrollment(String locator) =>
      memory.loadEnrollment(locator);
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async {
    events.add('open');
    store = Store(this, await memory.openStore(create: create));
    openEntered.complete();
    await openGate?.future;
    return store!;
  }

  @override
  Future<void> publishEnrollment(Uint8List bytes) async {
    events.add('publish');
    expect(store!.closed, true);
    await memory.publishEnrollment(bytes);
    if (publishThenFail) throw StateError('Publication receipt lost');
  }

  @override
  Future<void> cancel() async {
    events.add('cancel');
    if (failCancel) throw StateError('Cancellation pending');
    if (wrapGate?.isCompleted == false) wrapGate!.complete();
    if (openGate?.isCompleted == false) openGate!.complete();
    await memory.cancel();
  }

  @override
  Future<void> close() async {
    events.add('close');
    if (failClose) throw StateError('Close pending');
    await memory.close();
  }
}

final class Store implements ExperimentalSyntheticCiphertextStore {
  Store(this.port, this.inner);
  final CreationPort port;
  final ExperimentalSyntheticCiphertextStore inner;
  bool closed = false;
  @override
  String get fixtureId => inner.fixtureId;
  @override
  void Function()? get onRevoked => inner.onRevoked;
  @override
  set onRevoked(void Function()? value) => inner.onRevoked = value;
  @override
  Future<Uint8List?> readHead() =>
      port.nonempty ? Future.value(Uint8List(129)..[0] = 7) : inner.readHead();
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) {
    port.events.add('install');
    return inner.installObject(id, bytes);
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    await for (final bytes in inner.readObject(id)) {
      final copy = Uint8List.fromList(bytes);
      if (port.corrupt) copy[copy.length - 1] ^= 1;
      yield copy;
    }
  }

  @override
  Future<void> commitHead(Uint8List? previous, Uint8List next) {
    port.events.add('commit');
    return inner.commitHead(previous, next);
  }

  @override
  Future<void> cancel() => inner.cancel();
  @override
  Future<void> close() async {
    port.events.add('store-close');
    if (port.failStoreClose) throw StateError('Store close pending');
    await inner.close();
    closed = true;
  }
}

void main() {
  late CreationPort port;
  late ExperimentalWalletCreation creation;
  setUp(() {
    port = CreationPort();
    creation = ExperimentalWalletCreation(port: port);
  });
  tearDown(() async {
    port.failCancel = false;
    port.failClose = false;
    port.failStoreClose = false;
    await creation.cancel();
    port.memory.dispose();
  });
  test(
    'new wallet has a random authenticated identity and reopens empty',
    () async {
      final locator = await creation.create();
      final bootstrap = ExperimentalDeviceEnrollment.inspect(
        port.memory.record!,
      );
      expect(bootstrap.vaultId, isNot(Uint8List(16)..[15] = 1));
      expect(
        port.events,
        containsAllInOrder([
          'wrap',
          'open',
          'install',
          'commit',
          'store-close',
          'publish',
          'close',
        ]),
      );
      expect(port.memory.transfer, everyElement(0));
      expect(creation.phase, ExperimentalWalletCreationPhase.complete);
      final controller = ExperimentalWalletController(
        locator: locator,
        createPort: () => port.memory,
      );
      try {
        await controller.unlock();
        expect(controller.documents, isEmpty);
      } finally {
        await controller.dispose();
      }
    },
  );
  test(
    'different new wallets do not share the synthetic vault identity',
    () async {
      await creation.create();
      final first = ExperimentalDeviceEnrollment.inspect(port.memory.record!)
          .vaultId;
      final other = CreationPort();
      try {
        await ExperimentalWalletCreation(port: other).create();
        expect(
          ExperimentalDeviceEnrollment.inspect(other.memory.record!).vaultId,
          isNot(first),
        );
      } finally {
        other.memory.dispose();
      }
    },
  );
  test(
    'existing nonempty state is refused before object installation',
    () async {
      port.nonempty = true;
      await expectLater(
        creation.create(),
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      expect(port.events, isNot(contains('install')));
      expect(port.memory.record, isNull);
    },
  );
  test(
    'failed independent catalog authentication never publishes enrollment',
    () async {
      port.corrupt = true;
      await expectLater(
        creation.create(),
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      expect(port.events, isNot(contains('commit')));
      expect(port.memory.record, isNull);
      expect(port.memory.transfer, everyElement(0));
    },
  );
  test('cancellation before start allocates no key or store', () async {
    await creation.cancel();
    expect(() => creation.create(), throwsStateError);
    expect(port.memory.wraps, 0);
    expect(port.store, isNull);
  });
  test(
    'late wrap result is cleared and cannot open a cancelled wallet',
    () async {
      port.wrapGate = Completer<void>();
      final running = creation.create();
      final refused = expectLater(
        running,
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      await port.wrapEntered.future;
      await creation.cancel();
      await refused;
      expect(port.memory.transfer, everyElement(0));
      expect(port.store, isNull);
      expect(port.memory.record, isNull);
      expect(creation.isBusy, false);
    },
  );
  test(
    'late created store stays owned and closes after cancellation',
    () async {
      port.openGate = Completer<void>();
      final running = creation.create();
      final refused = expectLater(
        running,
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      await port.openEntered.future;
      await creation.cancel();
      await refused;
      expect(port.store!.closed, true);
      expect(port.memory.record, isNull);
    },
  );
  test(
    'failed cancellation retains the same operation for cleanup retry',
    () async {
      port.wrapGate = Completer<void>();
      port.failCancel = true;
      final running = creation.create();
      final refused = expectLater(
        running,
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      await port.wrapEntered.future;
      await expectLater(
        creation.cancel(),
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      expect(creation.isBusy, true);
      expect(port.memory.wraps, 1);
      port.failCancel = false;
      await creation.cancel();
      await refused;
      expect(port.memory.wraps, 1);
      expect(creation.isBusy, false);
    },
  );
  test(
    'failed exact store close blocks publication and remains retryable',
    () async {
      port.failStoreClose = true;
      await expectLater(
        creation.create(),
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      final owner = port.store;
      expect(creation.isBusy, true);
      expect(port.memory.record, isNull);
      port.failStoreClose = false;
      await creation.cancel();
      expect(identical(port.store, owner), true);
      expect(owner!.closed, true);
      expect(creation.isBusy, false);
    },
  );
  test(
    'unknown publication preserves committed state without another create',
    () async {
      port.publishThenFail = true;
      await expectLater(
        creation.create(),
        throwsA(
          isA<ExperimentalWalletCreationFailure>().having(
            (error) => error.publicationMayHaveCommitted,
            'publication uncertainty',
            true,
          ),
        ),
      );
      expect(port.memory.record, isNotNull);
      expect(port.memory.data!.head, isNotNull);
      expect(() => creation.create(), throwsStateError);
      expect(port.memory.wraps, 1);
    },
  );
  test(
    'late cancellation of a completed creator cannot cancel a new unlock',
    () async {
      await creation.create();
      final before = port.events.length;
      await creation.cancel();
      expect(port.events.length, before);
    },
  );
  test(
    'failed root close retains publication and exact cleanup ownership',
    () async {
      port.failClose = true;
      await expectLater(
        creation.create(),
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      expect(creation.isBusy, true);
      expect(port.memory.record, isNotNull);
      port.failClose = false;
      await creation.cancel();
      expect(creation.isBusy, false);
      expect(port.memory.wraps, 1);
      expect(port.memory.record, isNotNull);
    },
  );
  test('paged creation reopens through enrolled API, imports and edits without legacy conversion', () async {
    creation = ExperimentalWalletCreation(port: port, pagedStorage: true);
    final locator = await creation.create();
    var session = await ExperimentalEnrolledWalletSession.unlock(
      port: port.memory,
      locator: locator,
      registerKeyRevocation: (_) {},
    );
    try {
      var listing = await session.documents();
      expect(listing.head[4], 2);
      expect(listing.documents, isEmpty);
      final added = await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'Generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
        reviewedHead: listing.head,
      );
      listing = await session.documents();
      expect(listing.documents.single.documentId, added.documentId);
      await session.renameDocument(
        documentId: added.documentId,
        reviewedHead: listing.head,
        name: 'Generated renamed',
      );
      await session.close();
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port.memory,
        locator: locator,
        registerKeyRevocation: (_) {},
      );
      listing = await session.documents();
      expect(listing.head[4], 2);
      expect(listing.documents.single.name, 'Generated renamed');
      expect(
        port.events,
        containsAllInOrder(['install', 'commit', 'store-close', 'publish']),
      );
    } finally {
      await session.close();
    }
  });
  test(
    'paged creation refuses corrupt readback without publishing enrollment',
    () async {
      creation = ExperimentalWalletCreation(port: port, pagedStorage: true);
      port.corrupt = true;
      await expectLater(
        creation.create(),
        throwsA(isA<ExperimentalWalletCreationFailure>()),
      );
      expect(port.events, isNot(contains('commit')));
      expect(port.memory.record, isNull);
      expect(port.memory.transfer, everyElement(0));
    },
  );
  test('paged late wrap cancellation never opens or publishes', () async {
    creation = ExperimentalWalletCreation(port: port, pagedStorage: true);
    port.wrapGate = Completer<void>();
    final running = creation.create(),
        refused = expectLater(
          running,
          throwsA(isA<ExperimentalWalletCreationFailure>()),
        );
    await port.wrapEntered.future;
    await creation.cancel();
    await refused;
    expect(port.store, isNull);
    expect(port.memory.record, isNull);
    expect(port.memory.transfer, everyElement(0));
  });
  test(
    'paged enrollment receipt loss retains the exact reopenable wallet',
    () async {
      creation = ExperimentalWalletCreation(port: port, pagedStorage: true);
      port.publishThenFail = true;
      await expectLater(
        creation.create(),
        throwsA(
          isA<ExperimentalWalletCreationFailure>().having(
            (error) => error.publicationMayHaveCommitted,
            'publication uncertainty',
            true,
          ),
        ),
      );
      expect(port.memory.record, isNotNull);
      expect(port.memory.wraps, 1);
      final session = await ExperimentalEnrolledWalletSession.unlock(
        port: port.memory,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      try {
        expect((await session.documents()).head[4], 2);
      } finally {
        await session.close();
      }
    },
  );
}
