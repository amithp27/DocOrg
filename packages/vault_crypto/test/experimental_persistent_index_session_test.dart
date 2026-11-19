import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_persistent_index.dart';
import 'package:vault_crypto/experimental_persistent_index_session.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'support/enrollment_memory_port.dart';
import 'experimental_paged_document_import_test.dart' show ImportFaultSodium;

final class IndexPort implements ExperimentalPersistentIndexPort {
  Uint8List? transfer, seen;
  int opens = 0, revokes = 0, closes = 0;
  bool revoked = false, closed = false, failOpen = false, failClose = false;
  void Function()? onOpen;
  Completer<void>? entered, release;
  @override
  Future<void> open(Uint8List key) async {
    opens++;
    transfer = key;
    seen = Uint8List.fromList(key);
    onOpen?.call();
    entered?.complete();
    await release?.future;
    if (failOpen || revoked) throw StateError('Generated unavailable index');
  }

  @override
  void revoke() {
    revokes++;
    revoked = true;
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Generated close failure');
    closed = true;
    if (release != null && !release!.isCompleted) release!.complete();
  }

  @override
  Future<int> begin(Uint8List cookie, {Uint8List? previousCookie}) async => 0;
  @override
  Future<int> put(List<ExperimentalIndexEntity> batch) async => 0;
  @override
  Future<int> flush() async => 0;
  @override
  Future<int> finish({
    required int documents,
    required int members,
    required int trips,
  }) async => 0;
  @override
  Future<int> admit(Uint8List cookie) async => 0;
  @override
  Future<ExperimentalIndexReply> query(
    Uint8List cookie,
    ExperimentalIndexQuery query,
  ) async => throw UnimplementedError();
}

String hex(Uint8List bytes) =>
    bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(
    () => root = sodium.secureCopy(
      Uint8List.fromList(List.generate(32, (i) => i)),
    ),
  );
  tearDown(() => root.dispose());
  test('only independent DSIDX001 derivation reaches index; transfer wiped and root borrowed', () async {
    final port = IndexPort();
    ExperimentalPersistentIndexSession? registered;
    final owner = await ExperimentalPersistentIndexSession.open(
      sodium: sodium,
      rootKey: root,
      port: port,
      registerOwner: (value) {
        registered = value;
        expect(port.opens, 0);
      },
      checkCurrent: () {},
    );
    expect(identical(owner, registered), true);
    expect(
      hex(port.seen!),
      'd65bab4097070a0e10910689c25727fa8d9bfc57a0e34c4afcfdaf231629366e',
    );
    expect(port.transfer!.every((v) => v == 0), true);
    expect(port.seen, isNot(root.runUnlockedSync(Uint8List.fromList)));
    owner.requireReady();
    await owner.close();
    expect(owner.isReleased, true);
    expect(port.closed, true);
    expect(root.runUnlockedSync((v) => v[31]), 31);
  });
  test(
    'close while opening wipes transfer and joins late native completion',
    () async {
      final port = IndexPort()
        ..entered = Completer()
        ..release = Completer();
      late ExperimentalPersistentIndexSession owner;
      final opening = ExperimentalPersistentIndexSession.open(
        sodium: sodium,
        rootKey: root,
        port: port,
        registerOwner: (value) => owner = value,
        checkCurrent: () {},
      );
      final refused = expectLater(opening, throwsStateError);
      await port.entered!.future;
      owner.revoke();
      expect(port.transfer!.every((v) => v == 0), true);
      await owner.close();
      await refused;
      expect(owner.isReleased, true);
      expect(() => owner.requireReady(), throwsStateError);
    },
  );
  test('failed open and failed cleanup return the exact retry owner', () async {
    final port = IndexPort()
      ..failOpen = true
      ..failClose = true;
    ExperimentalIndexOpeningCleanupRequired? retained;
    try {
      await ExperimentalPersistentIndexSession.open(
        sodium: sodium,
        rootKey: root,
        port: port,
        registerOwner: (_) {},
        checkCurrent: () {},
      );
      fail('Expected retained cleanup');
    } on ExperimentalIndexOpeningCleanupRequired catch (error) {
      retained = error;
    }
    expect(retained, isNotNull);
    expect(retained.owner.isReleased, false);
    expect(port.transfer!.every((v) => v == 0), true);
    port.failClose = false;
    await retained.owner.close();
    expect(retained.owner.isReleased, true);
  });
  test(
    'revocation from registration prevents derivation and key admission',
    () async {
      final port = IndexPort();
      await expectLater(
        ExperimentalPersistentIndexSession.open(
          sodium: sodium,
          rootKey: root,
          port: port,
          registerOwner: (owner) => owner.revoke(),
          checkCurrent: () {},
        ),
        throwsStateError,
      );
      expect(port.opens, 0);
      expect(port.closed, true);
    },
  );
  test(
    'authority loss after open closes instead of returning a ready adapter',
    () async {
      final port = IndexPort();
      var active = true;
      port.onOpen = () => active = false;
      await expectLater(
        ExperimentalPersistentIndexSession.open(
          sodium: sodium,
          rootKey: root,
          port: port,
          registerOwner: (_) {},
          checkCurrent: () {
            if (!active) throw StateError('Generated revoked authority');
          },
        ),
        throwsStateError,
      );
      expect(port.closed, true);
      expect(port.transfer!.every((v) => v == 0), true);
    },
  );
  test(
    'failed derived-key disposal retains exact owner even after port join',
    () async {
      final tracked = ImportFaultSodium(sodium), port = IndexPort();
      port.onOpen = () {
        tracked.keys.single.failClose = true;
      };
      ExperimentalIndexOpeningCleanupRequired? retained;
      try {
        await ExperimentalPersistentIndexSession.open(
          sodium: tracked,
          rootKey: root,
          port: port,
          registerOwner: (_) {},
          checkCurrent: () {},
        );
        fail('Expected key cleanup owner');
      } on ExperimentalIndexOpeningCleanupRequired catch (error) {
        retained = error;
      }
      expect(retained, isNotNull);
      expect(port.closed, true);
      expect(retained.owner.isReleased, false);
      expect(port.transfer!.every((v) => v == 0), true);
      tracked.keys.single.failClose = false;
      await retained.owner.close();
      expect(retained.owner.isReleased, true);
    },
  );
  test(
    'enrolled close during pending index open joins before releasing root port',
    () async {
      final memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      final wallet = await ExperimentalEnrolledWalletSession.unlock(
        port: memory,
        locator: memory.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      final port = IndexPort()
        ..entered = Completer()
        ..release = Completer();
      final opening = wallet.attachPersistentIndex(port),
          refused = expectLater(opening, throwsStateError);
      await port.entered!.future;
      await wallet.close();
      await refused;
      expect(port.transfer!.every((v) => v == 0), true);
      expect(port.closed, true);
      expect(wallet.isClosed, true);
      memory.dispose();
    },
  );
  test('background index opening never takes the authoritative source operation lock', () async {
    final memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    final wallet = await ExperimentalEnrolledWalletSession.unlock(
      port: memory,
      locator: memory.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    final port = IndexPort()
      ..entered = Completer()
      ..release = Completer();
    final opening = wallet.attachPersistentIndex(port);
    await port.entered!.future;
    expect(wallet.isBusy, false);
    expect((await wallet.documents()).documents, isEmpty);
    final publicId = wallet.vaultId;
    publicId.fillRange(0, publicId.length, 0);
    expect(wallet.vaultId.any((v) => v != 0), true);
    port.release!.complete();
    await opening;
    await wallet.close();
    memory.dispose();
  });
  test('failed enrolled index close blocks replacement and root release until retry', () async {
    final memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    final wallet = await ExperimentalEnrolledWalletSession.unlock(
      port: memory,
      locator: memory.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    final port = IndexPort();
    await wallet.attachPersistentIndex(port);
    await expectLater(
      wallet.attachPersistentIndex(IndexPort()),
      throwsStateError,
    );
    final before = memory.closes;
    port.failClose = true;
    await expectLater(wallet.close(), throwsStateError);
    expect(port.revoked, true);
    expect(memory.closes, before);
    port.failClose = false;
    await wallet.close();
    expect(memory.closes, before + 1);
    expect(port.closed, true);
    memory.dispose();
  });
  test(
    'disposable index open failure leaves authenticated source listing usable',
    () async {
      final memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      final wallet = await ExperimentalEnrolledWalletSession.unlock(
        port: memory,
        locator: memory.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      final failed = IndexPort()..failOpen = true;
      await expectLater(wallet.attachPersistentIndex(failed), throwsStateError);
      expect(wallet.isClosed, false);
      expect((await wallet.documents()).documents, isEmpty);
      expect(failed.closed, true);
      final replacement = IndexPort();
      await wallet.attachPersistentIndex(replacement);
      await wallet.closePersistentIndex();
      expect(wallet.isClosed, false);
      await wallet.close();
      memory.dispose();
    },
  );
}
