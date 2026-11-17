@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';
import 'package:vault_crypto/experimental_recovery_registry.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

String hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late SodiumSumo sodium;
  late MemoryPort port;
  late ExperimentalWalletController wallet;
  late Uint8List password;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    password = ExperimentalPasswordBackupHeader.passwordBytes(
      'a synthetic backup password',
    );
    await wallet.unlock();
  });
  tearDown(() async {
    password.fillRange(0, password.length, 0);
    await wallet.dispose();
    port.dispose();
  });

  test('password configuration persists in V10 without pretending a key file was saved', () async {
    final originals = {
      for (final e in port.data!.files.entries)
        e.key: Uint8List.fromList(e.value),
    };
    final head = wallet.reviewedListing!.head.toList();
    final candidate = await wallet.createRecoveryKitCandidate(
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    await wallet.protectRecoveryKitCandidate(
      candidate: candidate,
      password: password,
      hint: 'A fictional memory',
      action: wallet.beginAction(),
    );
    expect(candidate.savedCopyChecked, isFalse);
    expect(candidate.hasPasswordProtection, isTrue);
    expect(candidate.mayRegister, isFalse);
    expect(wallet.reviewedListing!.head, head);
    final protected = candidate.passwordBackupHeader!;
    await wallet.registerRecoveryKitCandidate(
      candidate: candidate,
      action: wallet.beginAction(),
    );
    expect(candidate.isDisposed, isTrue);
    final entry = wallet.reviewedListing!.recovery!.entries.single;
    expect(entry.passwordBackupHeader, protected);
    expect(wallet.reviewedListing!.recovery!.encode()[4], 2);
    final root = sodium.secureCopy(port.root!);
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: entry.vaultId,
    );
    try {
      final selected = keys.openHead(wallet.reviewedListing!.head);
      final catalog = port.data!.files[hex(selected.catalogId)]!;
      expect(catalog[4], 10);
      expect(
        () => rejectExperimentalFutureStorageHeader(
          bytes: catalog,
          magic: const [0x44, 0x53, 0x57, 0x43],
          maximumVersion: 9,
          component: ExperimentalStorageComponent.catalog,
        ),
        throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
      );
    } finally {
      keys.close();
      root.dispose();
    }
    await wallet.lock();
    await wallet.unlock();
    final reopened =
        wallet.reviewedListing!.recovery!.entries.single.passwordBackupHeader!;
    expect(reopened, protected);
    final kit = await ExperimentalPasswordBackupHeader(sodium)
        .open(encoded: reopened, password: password, checkActive: () {});
    try {
      await wallet.verifySavedRecoveryKit(
        reviewedHead: wallet.reviewedListing!.head,
        encodedKit: kit,
        action: wallet.beginAction(),
      );
    } finally {
      kit.fillRange(0, kit.length, 0);
    }
    for (final e in originals.entries) {
      expect(port.data!.files[e.key], e.value);
    }
  });

  test(
    'active password follows explicit changes rather than wall-clock ordering',
    () async {
      final first = await wallet.createRecoveryKitCandidate(
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.protectRecoveryKitCandidate(
        candidate: first,
        password: password,
        action: wallet.beginAction(),
      );
      await wallet.registerRecoveryKitCandidate(
        candidate: first,
        action: wallet.beginAction(),
      );
      final before = wallet.reviewedListing!.recovery!;
      final second = await wallet.createRecoveryKitCandidate(
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.protectRecoveryKitCandidate(
        candidate: second,
        password: password,
        hint: 'Another fictional memory',
        action: wallet.beginAction(),
      );
      final replacement = ExperimentalRecoveryRegistration.create(
        sodium: sodium,
        vaultId: second.vaultId,
        envelopeId: second.envelopeId,
        recoveryEnvelope: second.recoveryEnvelope,
        passwordBackupHeader: second.passwordBackupHeader,
        createdAtUtc: DateTime.utc(2020),
      );
      final mixed = before.add(replacement);
      expect(mixed.activePasswordEnvelopeId, second.envelopeId);
      final decoded = ExperimentalRecoveryRegistry.decode(
        sodium: sodium,
        encoded: mixed.encode(),
        expectedVaultId: mixed.vaultId,
      );
      expect(decoded.activePasswordRegistration!.envelopeId, second.envelopeId);
      final forged = Uint8List.fromList(mixed.encode())..fillRange(22, 38, 0);
      expect(
        () => ExperimentalRecoveryRegistry.decode(
          sodium: sodium,
          encoded: forged,
          expectedVaultId: mixed.vaultId,
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'legacy registry encoding stays V1 and future/malformed registries refuse',
    () async {
      final candidate = await wallet.createRecoveryKitCandidate(
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      final kit = candidate.encodeForSave();
      try {
        candidate.checkSavedCopy(kit);
      } finally {
        kit.fillRange(0, kit.length, 0);
      }
      await wallet.registerRecoveryKitCandidate(
        candidate: candidate,
        action: wallet.beginAction(),
      );
      final registry = wallet.reviewedListing!.recovery!,
          bytes = registry.encode();
      expect(bytes[4], 1);
      expect(registry.hasPasswordBackups, isFalse);
      expect(
        ExperimentalRecoveryRegistry.decode(
          sodium: sodium,
          encoded: bytes,
          expectedVaultId: registry.vaultId,
        ).encode(),
        bytes,
      );
      for (final bad in [
        Uint8List.fromList(bytes)..[4] = 3,
        Uint8List.fromList([...bytes, 0]),
        Uint8List.fromList(bytes)..[4] = 2,
      ]) {
        expect(
          () => ExperimentalRecoveryRegistry.decode(
            sodium: sodium,
            encoded: bad,
            expectedVaultId: registry.vaultId,
          ),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'password registration is immutable and malformed lengths refuse',
    () async {
      final candidate = await wallet.createRecoveryKitCandidate(
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.protectRecoveryKitCandidate(
        candidate: candidate,
        password: password,
        action: wallet.beginAction(),
      );
      await wallet.registerRecoveryKitCandidate(
        candidate: candidate,
        action: wallet.beginAction(),
      );
      final extended = wallet.reviewedListing!.recovery!,
          entry = extended.entries.single;
      final legacy = ExperimentalRecoveryRegistration.create(
        sodium: sodium,
        vaultId: entry.vaultId,
        envelopeId: entry.envelopeId,
        recoveryEnvelope: entry.recoveryEnvelope,
        createdAtUtc: entry.createdAtUtc,
      );
      expect(legacy.passwordBackupHeader, isNull);
      final returned = entry.passwordBackupHeader!;
      returned[0] ^= 1;
      expect(entry.passwordBackupHeader!.first, 0x44);
      final bytes = extended.encode();
      for (final bad in [
        Uint8List.fromList(bytes.sublist(0, bytes.length - 1)),
        Uint8List.fromList([...bytes, 0]),
        Uint8List.fromList(bytes)
          ..[bytes.length - entry.passwordBackupHeader!.length - 2] = 255,
      ]) {
        expect(
          () => ExperimentalRecoveryRegistry.decode(
            sodium: sodium,
            encoded: bad,
            expectedVaultId: entry.vaultId,
          ),
          throwsFormatException,
        );
      }
    },
  );
}
