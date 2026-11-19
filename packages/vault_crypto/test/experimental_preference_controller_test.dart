import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_preference.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_enrolled_preference_test.dart' show PreferencePort;
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';
import 'support/paged_snapshot_fixture.dart';

void main() {
  late SodiumSumo sodium;
  late MemoryPort memory;
  late PreferencePort port;
  ExperimentalWalletController? controller;
  Uint8List? journal, known;
  var writes = 0, openings = 0, callbacks = 0;
  bool dropWrite = false, failAfterWrite = false;
  final releases = <void Function()>[];
  Future<void> Function()? beforeWrite;
  Completer<void>? publicationSettled;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    port = PreferencePort(memory);
    controller = null;
    journal = null;
    known = null;
    writes = 0;
    openings = 0;
    callbacks = 0;
    dropWrite = false;
    failAfterWrite = false;
    beforeWrite = null;
    publicationSettled = null;
    releases.clear();
  });
  tearDown(() async {
    for (final release in releases) release();
    await controller?.dispose();
    memory.dispose();
  });
  ExperimentalWalletController configured(
    ExperimentalWalletSelectionKind kind,
  ) => controller = ExperimentalWalletController(
    locator: memory.enrollmentId!,
    createPort: () {
      openings++;
      return port;
    },
    createSelectionGuard: () => known == null
        ? null
        : ExperimentalEnrolledSelectionGuard(
            selection: known!,
            readGuard: (_) =>
                throw StateError('RESTORE must not inherit old guards'),
            closeMetadataCallbacks: () async {},
          ),
    preferencePublication: ExperimentalWalletPreferencePublication(
      kind: kind,
      createPorts: () => ExperimentalEnrolledPreferencePorts(
        readSelection: () async =>
            journal == null ? null : Uint8List.fromList(journal!),
        publishSelection: (before, next) async {
          expect(controller!.phase, ExperimentalWalletPhase.unlocking);
          expect(controller!.reviewedListing, isNull);
          expect(before, journal);
          writes++;
          final settled = Completer<void>();
          publicationSettled = settled;
          try {
            await beforeWrite?.call();
            if (!dropWrite) journal = Uint8List.fromList(next);
            if (failAfterWrite)
              throw StateError('Generated lost publication acknowledgement');
          } finally {
            settled.complete();
          }
        },
        closeMetadataCallbacks: () async {
          for (final release in releases) release();
          await publicationSettled?.future;
        },
        controlTimeout: const Duration(milliseconds: 100),
      ),
      onPublished: (selection) {
        expect(controller!.phase, ExperimentalWalletPhase.unlocking);
        expect(selection, journal);
        known = Uint8List.fromList(selection);
        callbacks++;
      },
    ),
  );
  ExperimentalWalletSelectionRecord record() {
    final root = sodium.secureCopy(memory.root!);
    try {
      return ExperimentalWalletSelection.open(
        sodium: sodium,
        rootKey: root,
        encoded: journal!,
        expectedTarget: ExperimentalWalletSelectionTarget(
          locator: pagedId(2),
          vaultId: pagedId(1),
          storeId: memory.storeId!,
          enrollmentSha256: Uint8List.fromList(
            crypto.sha256.convert(memory.record!).bytes,
          ),
        ),
        checkActive: () {},
      ).record;
    } finally {
      root.dispose();
    }
  }

  test('explicit CREATE remains unlocking until durable readback, then next unlock guards known choice without rewriting', () async {
    final value = configured(ExperimentalWalletSelectionKind.create);
    final entered = Completer<void>(), release = Completer<void>();
    releases.add(() {
      if (!release.isCompleted) release.complete();
    });
    beforeWrite = () {
      entered.complete();
      return release.future;
    };
    final opening = value.unlock();
    await entered.future;
    expect(value.phase, ExperimentalWalletPhase.unlocking);
    expect(value.documents, isEmpty);
    release.complete();
    await opening;
    expect(value.phase, ExperimentalWalletPhase.ready);
    expect(record().kind, ExperimentalWalletSelectionKind.create);
    expect(callbacks, 1);
    expect(writes, 1);
    beforeWrite = null;
    await value.lock();
    await value.unlock();
    expect(value.phase, ExperimentalWalletPhase.ready);
    expect(openings, 2);
    expect(writes, 1);
    expect(callbacks, 1);
  });

  test('explicit RESTORE uses unrelated old journal SHA only and authenticates new root without old migration guards', () async {
    final oldRoot = sodium.secureRandom(32);
    try {
      journal = ExperimentalWalletSelection.seal(
        sodium: sodium,
        rootKey: oldRoot,
        record: ExperimentalWalletSelectionRecord(
          operationId: pagedId(40),
          predecessorSha256: Uint8List(32),
          target: ExperimentalWalletSelectionTarget(
            locator: pagedId(10),
            vaultId: pagedId(11),
            storeId: pagedId(12),
            enrollmentSha256: Uint8List(32)..[0] = 1,
          ),
          kind: ExperimentalWalletSelectionKind.migrate,
          createdAtUtc: DateTime.utc(2026),
          guards: [
            ExperimentalWalletSelectionGuard(
              locator: pagedId(13),
              storeId: pagedId(14),
              enrollmentSha256: Uint8List(32)..[0] = 2,
              reviewedHeadSha256: Uint8List(32)..[0] = 3,
            ),
          ],
        ),
        checkActive: () {},
      );
    } finally {
      oldRoot.dispose();
    }
    final predecessor = Uint8List.fromList(
      crypto.sha256.convert(journal!).bytes,
    );
    final value = configured(ExperimentalWalletSelectionKind.restore);
    await value.unlock();
    expect(value.phase, ExperimentalWalletPhase.ready);
    expect(record().kind, ExperimentalWalletSelectionKind.restore);
    expect(record().predecessorSha256, predecessor);
    expect(record().guards, isEmpty);
    await value.lock();
    await value.unlock();
    expect(writes, 1);
  });

  test(
    'ordinary unique legacy startup has no preference side effects',
    () async {
      controller = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => port,
      );
      await controller!.unlock();
      expect(controller!.phase, ExperimentalWalletPhase.ready);
      expect(journal, isNull);
      expect(writes, 0);
      expect(callbacks, 0);
    },
  );

  test('CREATE refuses a populated target before journal publication and never exposes ready', () async {
    await seedPagedEnrollment(memory, 1);
    final value = configured(ExperimentalWalletSelectionKind.create);
    await expectLater(value.unlock(), throwsStateError);
    await value.lock();
    expect(value.phase, isNot(ExperimentalWalletPhase.ready));
    expect(journal, isNull);
    expect(writes, 0);
    expect(callbacks, 0);
  });

  test('unresolved publication reconciles read-only once and cannot republish or fall back on next unlock', () async {
    dropWrite = true;
    final value = configured(ExperimentalWalletSelectionKind.restore);
    await expectLater(
      value.unlock(),
      throwsA(isA<ExperimentalWalletPreferenceNeedsReconciliation>()),
    );
    await value.lock();
    expect(value.phase, ExperimentalWalletPhase.locked);
    expect(writes, 1);
    expect(callbacks, 0);
    expect(value.documents, isEmpty);
    final before = openings;
    await expectLater(value.unlock(), throwsStateError);
    expect(writes, 1);
    expect(openings, before);
  });

  test('lock during publication joins exact body and never exposes ready or republishes', () async {
    final value = configured(ExperimentalWalletSelectionKind.restore);
    final entered = Completer<void>(), release = Completer<void>();
    releases.add(() {
      if (!release.isCompleted) release.complete();
    });
    beforeWrite = () {
      entered.complete();
      return release.future;
    };
    final opening = expectLater(
      value.unlock(),
      throwsA(
        anyOf(
          isA<StateError>(),
          isA<ExperimentalWalletPreferenceNeedsReconciliation>(),
        ),
      ),
    );
    await entered.future;
    await value.lock();
    await opening;
    expect(value.phase, ExperimentalWalletPhase.locked);
    expect(value.documents, isEmpty);
    expect(callbacks, 0);
    expect(writes, 1);
    final before = openings;
    await expectLater(value.unlock(), throwsStateError);
    expect(openings, before);
    expect(writes, 1);
  });

  test('lost publication acknowledgement with known actual readback still reaches ready after one write', () async {
    final value = configured(ExperimentalWalletSelectionKind.restore);
    failAfterWrite = true;
    await value.unlock();
    expect(value.phase, ExperimentalWalletPhase.ready);
    expect(writes, 1);
    expect(callbacks, 1);
    expect(known, journal);
  });
}
