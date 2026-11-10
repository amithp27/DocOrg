import 'dart:convert';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_recovery_kit.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'experimental_archive_export_test.dart' show Destination;
import 'support/enrollment_memory_port.dart';
import 'support/recovery_kit_vector.dart';

Uint8List range(int start, int end) =>
    Uint8List.fromList(List.generate(end - start, (i) => start + i));

void main() {
  late SodiumSumo sodium;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  Uint8List vector() =>
      Uint8List.fromList(ascii.encode(syntheticRecoveryKitVector));
  ExperimentalRecoveryKitMaterial decode(Uint8List bytes) =>
      ExperimentalRecoveryKitCodec.decode(sodium: sodium, encoded: bytes);
  Uint8List encode(SecureKey key, {Uint8List? vault, Uint8List? envelope}) =>
      ExperimentalRecoveryKitCodec.encode(
        sodium: sodium,
        recoveryKey: key,
        vaultId: vault ?? range(0, 16),
        envelopeId: envelope ?? range(16, 32),
      );

  test('SDK and libsodium kit encoding matches independent Python vector', () {
    final key = sodium.secureCopy(range(32, 64));
    try {
      final wire = encode(key);
      expect(wire, vector());
      expect(wire.length, ExperimentalRecoveryKitCodec.encodedBytes);
    } finally {
      key.dispose();
    }
  });

  test('decoded IDs and secret survive caller buffer changes', () {
    final wire = vector(), material = decode(wire);
    wire.fillRange(0, wire.length, 0);
    final id = material.vaultId;
    id.fillRange(0, id.length, 0);
    expect(material.vaultId, range(0, 16));
    expect(material.envelopeId, range(16, 32));
    expect(material.toString(), 'Recovery kit (secret concealed)');
    final secret = material.takeSecret();
    material.dispose();
    try {
      expect(secret.runUnlockedSync(Uint8List.fromList), range(32, 64));
    } finally {
      secret.dispose();
    }
  });

  test(
    'every single ASCII position mutation fails without echoing the kit',
    () {
      final good = vector();
      for (var i = 0; i < good.length; i++) {
        final bad = Uint8List.fromList(good)..[i] ^= 1;
        try {
          decode(bad).dispose();
          fail('Corruption at position $i accepted');
        } on FormatException catch (error) {
          expect(error.source, isNull);
          expect(error.message, 'Invalid recovery kit');
          expect(
            error.toString().contains(syntheticRecoveryKitVector),
            isFalse,
          );
        }
      }
    },
  );

  test(
    'unsupported headers and zero IDs fail even with recomputed checksum',
    () {
      final encoded = syntheticRecoveryKitVector.substring(19);
      for (final offset in [4, 5, 6, 7, 23]) {
        final wire = base64Url.decode(encoded);
        if (offset < 7) {
          wire[offset] = 2;
        } else {
          wire.fillRange(offset, offset + 16, 0);
        }
        wire.setRange(
          71,
          103,
          sodium.crypto.genericHash.call(
            message: Uint8List.sublistView(wire, 0, 71),
            outLen: 32,
          ),
        );
        final bad = Uint8List.fromList(
          ascii.encode('DOCSAFE-RECOVERY-1:${base64Url.encode(wire)}'),
        );
        expect(() => decode(bad), throwsFormatException);
      }
    },
  );

  test(
    'bounds, alphabet, padding and noncanonical trailing bits are rejected',
    () {
      final valid = syntheticRecoveryKitVector;
      for (final invalid in [
        '',
        '$valid\n',
        ' $valid',
        valid.substring(0, valid.length - 1),
        '$valid=',
        valid.replaceAll('_', '/').replaceAll('-', '+'),
        valid.replaceFirst('RF', '%52F'),
        '${valid.substring(0, valid.length - 3)}x==',
      ]) {
        expect(
          () => decode(Uint8List.fromList(ascii.encode(invalid))),
          throwsFormatException,
        );
      }
      final nonAscii = vector()..[20] = 255;
      expect(() => decode(nonAscii), throwsFormatException);
      expect(() => decode(Uint8List(1024 * 1024)), throwsFormatException);
    },
  );

  test('secret transfers once; disposal before transfer prevents access', () {
    final first = decode(vector()), second = decode(vector());
    final key = first.takeSecret();
    try {
      expect(() => first.takeSecret(), throwsStateError);
      first.dispose();
      first.dispose();
      second.dispose();
      expect(() => second.takeSecret(), throwsStateError);
    } finally {
      key.dispose();
    }
  });

  test(
    'valid checksum does not authenticate a replacement secret or envelope',
    () {
      final root = sodium.secureRandom(32),
          original = sodium.secureRandom(32),
          replacement = sodium.secureRandom(32);
      try {
        final envelope = ExperimentalRecoveryEnvelope.wrap(
          sodium: sodium,
          rootKey: root,
          recoveryKey: original,
          vaultId: range(0, 16),
          envelopeId: range(16, 32),
        );
        final material = decode(encode(replacement)),
            secret = material.takeSecret();
        material.dispose();
        try {
          expect(
            () => ExperimentalRecoveryEnvelope.unwrap(
              sodium: sodium,
              recoveryKey: secret,
              encoded: envelope,
              expectedVaultId: range(0, 16),
              expectedEnvelopeId: range(16, 32),
            ),
            throwsA(anything),
          );
        } finally {
          secret.dispose();
        }
      } finally {
        root.dispose();
        original.dispose();
        replacement.dispose();
      }
    },
  );

  test(
    'a saved kit can drive protected export without retaining setup keys',
    () async {
      final port = MemoryPort();
      ExperimentalEnrolledWalletSession? session;
      final rootHolder = <SecureKey>[];
      Uint8List? saved;
      try {
        await prepareSyntheticDeviceEnrollment(
          port: port,
          registerKeyRevocation: (_) {},
        );
        final vault = ExperimentalDeviceEnrollment.inspect(port.record!)
            .vaultId;
        final root = sodium.secureCopy(port.root!),
            recovery = sodium.secureRandom(32);
        rootHolder.addAll([root, recovery]);
        final envelope = ExperimentalRecoveryEnvelope.wrap(
          sodium: sodium,
          rootKey: root,
          recoveryKey: recovery,
          vaultId: vault,
          envelopeId: range(16, 32),
        );
        saved = encode(recovery, vault: vault);
        root.dispose();
        recovery.dispose();
        rootHolder.clear();
        final material = decode(saved), secret = material.takeSecret();
        material.dispose();
        try {
          session = await ExperimentalEnrolledWalletSession.unlock(
            port: port,
            locator: port.enrollmentId!,
            registerKeyRevocation: (_) {},
          );
          final destination = Destination();
          final receipt = await session.exportRetainedArchive(
            reviewedHead: (await session.documents()).head,
            recoveryKey: secret,
            envelopeId: range(16, 32),
            recoveryEnvelope: envelope,
            createDestination:
                ({required isCurrent, required registerOwner}) async {
                  registerOwner(destination);
                  return destination;
                },
          );
          expect(receipt.bytes, destination.bytes.length);
          expect(destination.publications, 1);
          expect(
            latin1.decode(destination.bytes).contains('DOCSAFE-RECOVERY-1:'),
            isFalse,
          );
        } finally {
          secret.dispose();
        }
      } finally {
        saved?.fillRange(0, saved.length, 0);
        for (final key in rootHolder) {
          key.dispose();
        }
        await session?.close();
        port.dispose();
      }
    },
  );
}
