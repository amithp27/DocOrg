import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

final class _Data {
  Uint8List? head;
  final files = <String, Uint8List>{};
}

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class _Store implements ExperimentalSyntheticCiphertextStore {
  _Store(this.data);
  final _Data data;
  bool closed = false;
  @override
  String get fixtureId => 'enrolled';
  @override
  void Function()? onRevoked;
  void check() {
    if (closed) throw StateError('Store closed');
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    check();
    final bytes = BytesBuilder();
    await for (final part in ciphertext) {
      check();
      bytes.add(part);
    }
    data.files[_hex(id)] = bytes.takeBytes();
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    check();
    yield data.files[_hex(id)] ?? (throw StateError('Missing catalog'));
  }

  @override
  Future<Uint8List?> readHead() async {
    check();
    return data.head;
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    check();
    final current = data.head;
    if (current == null
        ? expected != null
        : expected == null || _hex(current) != _hex(expected))
      throw StateError('CAS failed');
    data.head = Uint8List.fromList(next);
  }

  @override
  Future<void> cancel() async {
    onRevoked?.call();
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

final class MemoryPort implements ExperimentalEnrollmentRootPort {
  // Test double only: no OS key protection is provided by this memory port.
  Uint8List? root, record, transfer, recovered;
  bool failPublish = false, wrongRoot = false;
  void Function()? onUnwrap;
  int wraps = 0;
  _Data? data;
  final storeOpens = <bool>[];
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async {
    storeOpens.add(create);
    if (create) {
      if (data != null) throw StateError('Existing store retained');
      data = _Data();
    }
    if (data == null) throw StateError('Missing store; recovery required');
    return _Store(data!);
  }

  @override
  String? get enrollmentId => '00000000000000000000000000000002';
  @override
  Uint8List? get storeId => Uint8List(16)..[15] = 4;
  @override
  Future<Uint8List> wrap(Uint8List bytes, Uint8List vault) async {
    wraps++;
    transfer = bytes;
    root = Uint8List.fromList(bytes);
    return Uint8List(100)
      ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
      ..setRange(8, 24, vault)
      ..setRange(24, 40, Uint8List(16)..[15] = 3);
  }

  @override
  Future<void> publishEnrollment(Uint8List encoded) async {
    if (failPublish) throw StateError('Uncertain publication');
    expect(
      data?.head,
      isNotNull,
      reason: 'Store must be committed before enrollment is visible',
    );
    record = Uint8List.fromList(encoded);
  }

  @override
  Future<Uint8List> loadEnrollment(String locator) async {
    if (record == null) throw StateError('Recovery required');
    return Uint8List.fromList(record!);
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) async {
    recovered = Uint8List.fromList(root!);
    if (wrongRoot) recovered![0] ^= 1;
    onUnwrap?.call();
    return recovered!;
  }

  int cancels = 0, closes = 0;
  @override
  Future<void> cancel() async {
    cancels++;
  }

  @override
  Future<void> close() async {
    closes++;
  }

  void dispose() {
    root?.fillRange(0, root!.length, 0);
  }
}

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
