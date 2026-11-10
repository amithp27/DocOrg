import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'support/enrollment_memory_port.dart';
export 'support/enrollment_memory_port.dart' show MemoryPort;

void main() {
  test('missing committed store fails without recreating it or changing enrollment', () async {
    final port = MemoryPort();
    try {
      await prepareSyntheticDeviceEnrollment(
        port: port,
        registerKeyRevocation: (_) {},
      );
      final before = Uint8List.fromList(port.record!);
      port.data = null;
      await expectLater(
        reopenSyntheticDeviceEnrollment(
          port: port,
          locator: port.enrollmentId!,
          registerKeyRevocation: (_) {},
        ),
        throwsStateError,
      );
      expect(port.storeOpens, [true, false]);
      expect(port.data, isNull);
      expect(port.record, before);
      expect(port.wraps, 1);
    } finally {
      port.dispose();
    }
  });
  test('prepare releases transfers and independent reopen authenticates the persisted record', () async {
    final port = MemoryPort();
    var registrations = 0;
    try {
      final locator = await prepareSyntheticDeviceEnrollment(
        port: port,
        registerKeyRevocation: (_) => registrations++,
      );
      expect(locator, port.enrollmentId);
      expect(port.transfer!.every((b) => b == 0), isTrue);
      await reopenSyntheticDeviceEnrollment(
        port: port,
        locator: locator,
        registerKeyRevocation: (_) => registrations++,
      );
      expect(port.wraps, 1);
      expect(port.recovered!.every((b) => b == 0), isTrue);
      expect(registrations, 4);
    } finally {
      port.dispose();
    }
  });
  test(
    'missing/corrupt enrollment and wrong root never regenerate a key',
    () async {
      final port = MemoryPort();
      try {
        await expectLater(
          reopenSyntheticDeviceEnrollment(
            port: port,
            locator: port.enrollmentId!,
            registerKeyRevocation: (_) {},
          ),
          throwsStateError,
        );
        expect(port.wraps, 0);
        await prepareSyntheticDeviceEnrollment(
          port: port,
          registerKeyRevocation: (_) {},
        );
        final good = Uint8List.fromList(port.record!);
        port.record![200] ^= 1;
        await expectLater(
          reopenSyntheticDeviceEnrollment(
            port: port,
            locator: port.enrollmentId!,
            registerKeyRevocation: (_) {},
          ),
          throwsA(anything),
        );
        port.record = good;
        port.wrongRoot = true;
        await expectLater(
          reopenSyntheticDeviceEnrollment(
            port: port,
            locator: port.enrollmentId!,
            registerKeyRevocation: (_) {},
          ),
          throwsA(anything),
        );
        expect(port.wraps, 1);
        expect(port.recovered!.every((b) => b == 0), isTrue);
      } finally {
        port.dispose();
      }
    },
  );
  test(
    'late root after background is discarded and cannot revive enrollment',
    () async {
      final port = MemoryPort();
      void Function()? revoke;
      try {
        await prepareSyntheticDeviceEnrollment(
          port: port,
          registerKeyRevocation: (_) {},
        );
        port.onUnwrap = () => revoke!();
        await expectLater(
          reopenSyntheticDeviceEnrollment(
            port: port,
            locator: port.enrollmentId!,
            registerKeyRevocation: (callback) => revoke = callback,
          ),
          throwsStateError,
        );
        expect(port.recovered!.every((b) => b == 0), isTrue);
        expect(port.wraps, 1);
      } finally {
        port.dispose();
      }
    },
  );
  test('failed publication does not retry, delete retained evidence or report success', () async {
    final port = MemoryPort()..failPublish = true;
    try {
      await expectLater(
        prepareSyntheticDeviceEnrollment(
          port: port,
          registerKeyRevocation: (_) {},
        ),
        throwsStateError,
      );
      expect(port.wraps, 1);
      expect(port.transfer!.every((b) => b == 0), isTrue);
      expect(port.record, isNull);
    } finally {
      port.dispose();
    }
  });
}
