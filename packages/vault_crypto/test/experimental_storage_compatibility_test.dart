import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_history_budget.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/document_store_fixture.dart';
import 'support/enrollment_memory_port.dart';
import 'support/future_catalog_fixture.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late ExperimentalWalletCatalogSession keys;
  late Store store;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    final sealed = keys.seal(
      snapshotId: id(2),
      catalogId: id(3),
      documents: [],
      historyGenesis: true,
    );
    store = Store()..head = sealed.head;
    store.files[hex(id(3))] = sealed.catalog;
  });
  tearDown(() {
    try {
      keys.close();
    } finally {
      root.dispose();
    }
  });
  Matcher unsupported(ExperimentalStorageComponent component) =>
      isA<ExperimentalUnsupportedStorageFormat>()
          .having((error) => error.component, 'component', component)
          .having((error) => error.source, 'source not leaked', isNull);
  void future() {
    final changed = FutureCatalogFixture.pointAtVersion(
      sodium: sodium,
      root: root,
      head: store.head!,
      catalog: store.files[hex(id(3))]!,
    );
    store.head = changed.head;
    store.files[hex(id(3))] = changed.catalog;
  }

  for (final version in [2, 255]) {
    test(
      'known future head $version is refusal-only and preserves supplied bytes',
      () {
        final head = Uint8List.fromList(store.head!)..[4] = version,
            before = Uint8List.fromList(head);
        expect(
          () => keys.openHead(head),
          throwsA(unsupported(ExperimentalStorageComponent.head)),
        );
        expect(head, before);
      },
    );
  }
  test('unknown magic and zero version remain malformed rather than future-format authority', () {
    for (final head in [
      Uint8List.fromList(store.head!)
        ..[0] ^= 1
        ..[4] = 2,
      Uint8List.fromList(store.head!)..[4] = 0,
    ]) {
      expect(
        () => keys.openHead(head),
        throwsA(
          isA<FormatException>().having(
            (e) => e is ExperimentalUnsupportedStorageFormat,
            'not compatibility',
            isFalse,
          ),
        ),
      );
    }
  });
  test('future catalog version is classified only after owned authenticated head and digest agreement', () {
    final altered = Uint8List.fromList(store.files[hex(id(3))]!)
      ..[4] = ExperimentalWalletCatalogSession.maximumCatalogVersion + 1;
    final old = keys.openHead(store.head!);
    expect(
      () => keys.openCatalog(old, altered),
      throwsA(
        isA<FormatException>().having(
          (e) => e is ExperimentalUnsupportedStorageFormat,
          'not compatibility',
          isFalse,
        ),
      ),
    );
    future();
    final selected = keys.openHead(store.head!),
        catalog = store.files[hex(id(3))]!;
    expect(
      () => keys.openCatalog(selected, catalog),
      throwsA(unsupported(ExperimentalStorageComponent.catalog)),
    );
    expect(
      () => keys.inspectAuthenticatedAncestry(selected, catalog),
      throwsA(unsupported(ExperimentalStorageComponent.catalog)),
    );
  });
  test('closed and foreign sessions cannot use compatibility parsing to bypass ownership', () {
    future();
    final selected = keys.openHead(store.head!);
    final other = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      expect(
        () => other.openCatalog(selected, store.files[hex(id(3))]!),
        throwsStateError,
      );
    } finally {
      other.close();
    }
    keys.close();
    expect(
      () => keys.openHead(Uint8List.fromList(store.head!)..[4] = 2),
      throwsStateError,
    );
  });
  test('future current catalog refuses import before source consumption or staging', () async {
    future();
    var consumed = false;
    Stream<Uint8List> input() async* {
      consumed = true;
      yield Uint8List(1);
    }

    final before = Uint8List.fromList(store.head!), files = Map.of(store.files);
    await expectLater(
      importExperimentalDocument(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        plaintext: input(),
        sourceDisplayName: 'Generated',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
        registerKeyRevocation: (_) {},
      ),
      throwsA(unsupported(ExperimentalStorageComponent.catalog)),
    );
    expect(consumed, isFalse);
    expect(store.installs, 0);
    expect(store.commits, 0);
    expect(store.head, before);
    expect(store.files, files);
  });
  test(
    'future ancestor refuses mutation budget with original chain intact',
    () async {
      future();
      final child = keys.seal(
        snapshotId: id(4),
        catalogId: id(5),
        previousHead: store.head,
        documents: [],
      );
      store.head = child.head;
      store.files[hex(id(5))] = child.catalog;
      final before = Uint8List.fromList(store.head!),
          files = Map.of(store.files);
      await expectLater(
        requireExperimentalHistoryCapacity(
          sodium: sodium,
          rootKey: root,
          vaultId: id(1),
          head: before,
          readObject: store.readObject,
          checkActive: () {},
        ),
        throwsA(unsupported(ExperimentalStorageComponent.catalog)),
      );
      expect(store.head, before);
      expect(store.files, files);
      expect(store.installs, 0);
    },
  );
  test('future catalog refuses profile rewrite without discarding old metadata or bytes', () async {
    future();
    final before = Uint8List.fromList(store.head!), files = Map.of(store.files);
    await expectLater(
      updateExperimentalPrivateHousehold(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
        store: store,
        expectedHead: before,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(preferredName: 'Generated'),
        ),
        registerKeyRevocation: (_) {},
      ),
      throwsA(unsupported(ExperimentalStorageComponent.catalog)),
    );
    expect(store.head, before);
    expect(store.files, files);
    expect(store.installs, 0);
    expect(store.commits, 0);
  });
  for (final offset in [4, 5, 6, 62]) {
    test(
      'future enrollment or protection byte $offset refuses before key recovery or store creation',
      () async {
        final memory = MemoryPort();
        ExperimentalWalletController? controller;
        try {
          await prepareSyntheticDeviceEnrollment(
            port: memory,
            registerKeyRevocation: (_) {},
          );
          memory.record![offset] = 2;
          final before = Uint8List.fromList(memory.record!),
              files = Map.of(memory.data!.files),
              head = Uint8List.fromList(memory.data!.head!);
          expect(
            () => ExperimentalDeviceEnrollment.inspect(before),
            throwsA(
              unsupported(
                offset == 62
                    ? ExperimentalStorageComponent.localRoot
                    : ExperimentalStorageComponent.enrollment,
              ),
            ),
          );
          controller = ExperimentalWalletController(
            locator: memory.enrollmentId!,
            createPort: () => memory,
          );
          await expectLater(
            controller.unlock(),
            throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
          );
          await controller.lock();
          expect(
            controller.problem,
            ExperimentalWalletProblem.unsupportedFormat,
          );
          expect(controller.phase, ExperimentalWalletPhase.locked);
          expect(memory.recovered, isNull);
          expect(memory.wraps, 1);
          expect(memory.storeOpens, [true]);
          expect(memory.record, before);
          expect(memory.data!.head, head);
          expect(memory.data!.files, files);
        } finally {
          try {
            await controller?.dispose();
          } finally {
            memory.dispose();
          }
        }
      },
    );
  }
  test('controller conceals metadata and preserves future catalog instead of showing empty wallet', () async {
    final memory = MemoryPort();
    ExperimentalWalletController? controller;
    try {
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      await FutureCatalogFixture.installOnMemory(memory);
      final before = Uint8List.fromList(memory.data!.head!),
          files = Map.of(memory.data!.files);
      controller = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => memory,
      );
      await expectLater(
        controller.unlock(),
        throwsA(unsupported(ExperimentalStorageComponent.catalog)),
      );
      await controller.lock();
      expect(controller.problem, ExperimentalWalletProblem.unsupportedFormat);
      expect(controller.phase, ExperimentalWalletPhase.locked);
      expect(controller.documents, isEmpty);
      expect(memory.data!.head, before);
      expect(memory.data!.files, files);
      expect(memory.wraps, 1);
    } finally {
      try {
        await controller?.dispose();
      } finally {
        memory.dispose();
      }
    }
  });
}
