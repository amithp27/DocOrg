import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_recovery_candidate.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

void main() {
  late SodiumSumo sodium;
  late MemoryPort port;
  ExperimentalEnrolledWalletSession? session;
  ExperimentalWalletController? controller;
  final savedBytes = <Uint8List>[];
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    port = MemoryPort();
    session = null;
    controller = null;
    savedBytes.clear();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
  });
  tearDown(() async {
    for (final bytes in savedBytes) {
      bytes.fillRange(0, bytes.length, 0);
    }
    await controller?.dispose();
    await session?.close();
    port.dispose();
  });
  Future<ExperimentalEnrolledWalletSession> open() async =>
      session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
  Uint8List save(ExperimentalRecoveryKitCandidate kit) {
    final bytes = kit.encodeForSave();
    savedBytes.add(bytes);
    return bytes;
  }

  test(
    'candidate requires exact envelope readback and matching saved kit',
    () async {
      final wallet = await open(), head = (await wallet.documents()).head;
      final original = Uint8List.fromList(head);
      final kit = await wallet.createRecoveryKitCandidate(reviewedHead: head);
      expect(kit.mayRegister, isFalse);
      kit.checkEnvelopeReadback(kit.recoveryEnvelope);
      expect(kit.mayRegister, isFalse);
      kit.checkSavedCopy(save(kit));
      expect(kit.mayRegister, isTrue);
      // Flags are transient checks, not a durable registration or ready backup.
      expect((await wallet.documents()).head, original);
      final copy = kit.reviewedHead;
      copy.fillRange(0, copy.length, 0);
      expect(kit.reviewedHead, original);
      final bad = kit.recoveryEnvelope..[0] ^= 1;
      expect(() => kit.checkEnvelopeReadback(bad), throwsFormatException);
      expect(kit.mayRegister, isFalse);
      kit.checkEnvelopeReadback(kit.recoveryEnvelope);
      expect(kit.mayRegister, isTrue);
      final damaged = save(kit)..[0] ^= 1;
      expect(() => kit.checkSavedCopy(damaged), throwsFormatException);
      expect(kit.mayRegister, isFalse);
    },
  );

  test(
    'replacement kit is independent and leaves the previous pair usable',
    () async {
      final wallet = await open(), head = (await wallet.documents()).head;
      final first = await wallet.createRecoveryKitCandidate(reviewedHead: head),
          second = await wallet.createRecoveryKitCandidate(reviewedHead: head);
      expect(first.envelopeId, isNot(second.envelopeId));
      final firstBytes = save(first), secondBytes = save(second);
      expect(firstBytes, isNot(secondBytes));
      expect(() => first.checkSavedCopy(secondBytes), throwsFormatException);
      for (final pair in [first, second]) {
        final parsed = ExperimentalRecoveryKitCodec.decode(
          sodium: sodium,
          encoded: save(pair),
        );
        final secret = parsed.takeSecret();
        parsed.dispose();
        try {
          final root = ExperimentalRecoveryEnvelope.unwrap(
            sodium: sodium,
            recoveryKey: secret,
            encoded: pair.recoveryEnvelope,
            expectedVaultId: pair.vaultId,
            expectedEnvelopeId: pair.envelopeId,
          );
          try {
            expect(
              root.runUnlockedSync((bytes) => sodium.memcmp(bytes, port.root!)),
              isTrue,
            );
          } finally {
            root.dispose();
          }
        } finally {
          secret.dispose();
        }
      }
      final key = sodium.secureRandom(32);
      try {
        // Matching public IDs/checksum still cannot substitute another secret.
        final forged = ExperimentalRecoveryKitCodec.encode(
          sodium: sodium,
          recoveryKey: key,
          vaultId: first.vaultId,
          envelopeId: first.envelopeId,
        );
        savedBytes.add(forged);
        expect(() => first.checkSavedCopy(forged), throwsFormatException);
      } finally {
        key.dispose();
      }
      expect((await wallet.documents()).head, head);
    },
  );

  test(
    'lock disposes every candidate synchronously and forbids further export',
    () async {
      final wallet = await open(), head = (await wallet.documents()).head;
      final first = await wallet.createRecoveryKitCandidate(reviewedHead: head),
          second = await wallet.createRecoveryKitCandidate(reviewedHead: head);
      first.checkSavedCopy(save(first));
      first.checkEnvelopeReadback(first.recoveryEnvelope);
      final closing = wallet.close();
      expect(first.isDisposed, isTrue);
      expect(second.isDisposed, isTrue);
      expect(first.mayRegister, isFalse);
      expect(() => first.encodeForSave(), throwsStateError);
      expect(() => second.recoveryEnvelope, throwsStateError);
      await closing;
      first.dispose();
      second.dispose();
    },
  );

  test(
    'candidate budget requires disposal before replacement allocation',
    () async {
      final wallet = await open(), head = (await wallet.documents()).head;
      final first = await wallet.createRecoveryKitCandidate(reviewedHead: head);
      await wallet.createRecoveryKitCandidate(reviewedHead: head);
      await expectLater(
        wallet.createRecoveryKitCandidate(reviewedHead: head),
        throwsStateError,
      );
      first.dispose();
      final replacement = await wallet.createRecoveryKitCandidate(
        reviewedHead: head,
      );
      expect(replacement.isActive, isTrue);
    },
  );

  test(
    'stale recovery setup cannot mutate head or create a usable kit',
    () async {
      final wallet = await open(), head = (await wallet.documents()).head;
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'Fictional',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final current = (await wallet.documents()).head;
      await expectLater(
        wallet.createRecoveryKitCandidate(reviewedHead: head),
        throwsStateError,
      );
      expect((await wallet.documents()).head, current);
    },
  );

  test(
    'controller kit creation is revision/action bound and concealed on lock',
    () async {
      final ui = controller = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await ui.unlock();
      final action = ui.beginAction(), head = ui.reviewedListing!.head;
      final kit = await ui.createRecoveryKitCandidate(
        reviewedHead: head,
        action: action,
      );
      expect(ui.phase, ExperimentalWalletPhase.ready);
      expect(ui.reviewedListing!.head, head);
      final close = ui.lock();
      expect(kit.isDisposed, isTrue);
      expect(ui.reviewedListing, isNull);
      await close;
      await ui.unlock();
      expect(
        () => ui.createRecoveryKitCandidate(reviewedHead: head, action: action),
        throwsStateError,
      );
    },
  );

  test('document mutation revokes the previous recovery draft before reading input', () async {
    final wallet = await open(), head = (await wallet.documents()).head;
    final kit = await wallet.createRecoveryKitCandidate(reviewedHead: head);
    kit.checkSavedCopy(save(kit));
    kit.checkEnvelopeReadback(kit.recoveryEnvelope);
    Stream<Uint8List> generated() async* {
      expect(kit.isDisposed, isTrue);
      expect(kit.mayRegister, isFalse);
      yield Uint8List.fromList([7]);
    }

    await wallet.importDocument(
      plaintext: generated(),
      sourceDisplayName: 'Fictional',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    expect((await wallet.documents()).documents, hasLength(1));
    expect(() => kit.encodeForSave(), throwsStateError);
  });
}
