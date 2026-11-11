import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';
import 'experimental_recovery_registration_failure_test.dart' show FaultPort;

String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late SodiumSumo sodium;
  late MemoryPort memory;
  late FaultPort port;
  late ExperimentalEnrolledWalletSession session;
  ExperimentalWalletController? controller;
  late Uint8List saved, head, envelope;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    memory = MemoryPort();
    port = FaultPort(memory);
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    session = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: port.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    final listing = await session.documents();
    final candidate = await session.createRecoveryKitCandidate(
      reviewedHead: listing.head,
    );
    saved = candidate.encodeForSave();
    candidate.checkSavedCopy(saved);
    await session.registerRecoveryKitCandidate(candidate);
    final registered = await session.documents();
    head = registered.head;
    envelope = registered.recovery!.entries.single.envelopeId;
    port.installs = 0;
    port.commits = 0;
    controller = null;
  });
  tearDown(() async {
    await controller?.dispose();
    await session.close();
    saved.fillRange(0, saved.length, 0);
    memory.dispose();
  });
  Future<void> check({Uint8List? kit, Uint8List? review}) =>
      session.verifySavedRecoveryKit(
        reviewedHead: review ?? head,
        encodedKit: kit ?? saved,
      );
  Map<String, List<int>> snapshot() => {
    for (final entry in memory.data!.files.entries)
      entry.key: entry.value.toList(),
  };

  test('saved kit proves exact wallet and wrapper without writes or original plaintext', () async {
    final before = snapshot(),
        input = Uint8List.fromList(saved),
        reads = <String>[];
    port.beforeRead = (id) async => reads.add(hex(id));
    await check();
    expect(snapshot(), before);
    expect(memory.data!.head, head);
    expect(port.installs, 0);
    expect(port.commits, 0);
    expect(saved, input);
    expect(reads, hasLength(2));
    expect(reads.last, hex(envelope));
  });
  test('checksum-valid wrong secret fails envelope authentication', () async {
    final wrong = sodium.secureRandom(32);
    final bytes = ExperimentalRecoveryKitCodec.encode(
      sodium: sodium,
      vaultId: ExperimentalDeviceEnrollment.inspect(memory.record!).vaultId,
      envelopeId: envelope,
      recoveryKey: wrong,
    );
    wrong.dispose();
    final before = snapshot();
    try {
      await expectLater(check(kit: bytes), throwsA(anything));
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
    expect(snapshot(), before);
    expect(port.installs, 0);
    expect(port.commits, 0);
  });
  test(
    'foreign vault and unregistered envelope refuse before wrapper access',
    () async {
      final secret = sodium.secureRandom(32);
      try {
        for (final foreign in [true, false]) {
          final bytes = ExperimentalRecoveryKitCodec.encode(
            sodium: sodium,
            vaultId: foreign
                ? (Uint8List(16)..[15] = 99)
                : ExperimentalDeviceEnrollment.inspect(memory.record!).vaultId,
            envelopeId: foreign ? envelope : (Uint8List(16)..[15] = 100),
            recoveryKey: secret,
          );
          final reads = <String>[];
          port.beforeRead = (id) async => reads.add(hex(id));
          try {
            await expectLater(check(kit: bytes), throwsA(anything));
          } finally {
            bytes.fillRange(0, bytes.length, 0);
          }
          expect(reads, isNot(contains(hex(envelope))));
        }
      } finally {
        secret.dispose();
      }
      expect(port.commits, 0);
      expect(port.installs, 0);
    },
  );
  for (final missing in [true, false]) {
    test(
      'missing/corrupt immutable wrapper refuses without repair; missing=$missing',
      () async {
        if (missing) {
          memory.data!.files.remove(hex(envelope));
        } else {
          memory.data!.files[hex(envelope)]![110] ^= 1;
        }
        final before = snapshot();
        await expectLater(check(), throwsA(anything));
        expect(snapshot(), before);
        expect(port.installs, 0);
        expect(port.commits, 0);
        expect(memory.data!.head, head);
      },
    );
  }
  test('stale reviewed head refuses before catalog/wrapper read', () async {
    final reads = <String>[];
    port.beforeRead = (id) async => reads.add(hex(id));
    await expectLater(
      check(review: Uint8List.fromList(head)..[128] ^= 1),
      throwsStateError,
    );
    expect(reads, isEmpty);
    expect(port.commits, 0);
  });
  test('head change after proof prevents successful check', () async {
    var count = 0;
    port.beforeHead = () async {
      if (++count == 2)
        memory.data!.head = Uint8List.fromList(head)..[128] ^= 1;
    };
    await expectLater(check(), throwsStateError);
    expect(count, 2);
    expect(port.commits, 0);
    memory.data!.head = Uint8List.fromList(head);
  });
  test(
    'lock during catalog read revokes keys and late IO cannot succeed',
    () async {
      final entered = Completer<void>(), release = Completer<void>();
      port.beforeRead = (_) async {
        entered.complete();
        await release.future;
      };
      final pending = check(),
          rejected = expectLater(check(), throwsStateError);
      await rejected;
      await entered.future;
      final failed = expectLater(pending, throwsA(anything));
      await session.close();
      release.complete();
      await failed;
      expect(port.commits, 0);
      expect(port.installs, 0);
    },
  );
  test('malformed fixed input and oversized kit do not read storage', () async {
    var reads = 0;
    port.beforeHead = () async {
      reads++;
    };
    await expectLater(check(kit: Uint8List(159)), throwsFormatException);
    expect(() => check(kit: Uint8List(160)), throwsArgumentError);
    expect(reads, 0);
    expect(port.commits, 0);
  });
  test(
    'controller checks saved kit and invalidates old action on lock',
    () async {
      await session.close();
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      final action = ui.beginAction();
      await ui.verifySavedRecoveryKit(
        reviewedHead: head,
        encodedKit: saved,
        action: action,
      );
      expect(ui.phase, ExperimentalWalletPhase.ready);
      expect(port.commits, 0);
      expect(port.installs, 0);
      await ui.lock();
      expect(
        () => ui.verifySavedRecoveryKit(
          reviewedHead: head,
          encodedKit: saved,
          action: action,
        ),
        throwsStateError,
      );
    },
  );
  test(
    'controller refuses late success when refresh observer locks wallet',
    () async {
      await session.close();
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      final action = ui.beginAction();
      ui.onChanged = () {
        if (ui.phase == ExperimentalWalletPhase.ready) unawaited(ui.lock());
      };
      await expectLater(
        ui.verifySavedRecoveryKit(
          reviewedHead: head,
          encodedKit: saved,
          action: action,
        ),
        throwsStateError,
      );
      await ui.lock();
      expect(ui.phase, ExperimentalWalletPhase.locked);
      expect(port.commits, 0);
    },
  );
}
