// Test double only: delay real encrypted-store reads to expose UI races.
import 'dart:typed_data';

import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import '../../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

final class ReadGatePort implements ExperimentalEnrollmentRootPort {
  ReadGatePort(this.delegate);
  final MemoryPort delegate;
  Future<void> Function()? beforeRead;
  bool failAfterCommit = false;
  int commits = 0;
  @override
  String? get enrollmentId => delegate.enrollmentId;
  @override
  Uint8List? get storeId => delegate.storeId;
  @override
  Future<void> publishEnrollment(Uint8List b) => delegate.publishEnrollment(b);
  @override
  Future<Uint8List> loadEnrollment(String s) => delegate.loadEnrollment(s);
  @override
  Future<Uint8List> wrap(Uint8List a, Uint8List b) => delegate.wrap(a, b);
  @override
  Future<Uint8List> unwrap(Uint8List a, Uint8List b) => delegate.unwrap(a, b);
  @override
  Future<void> cancel() => delegate.cancel();
  @override
  Future<void> close() => delegate.close();
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async => _ReadGateStore(await delegate.openStore(create: create), this);
}

final class _ReadGateStore implements ExperimentalSyntheticCiphertextStore {
  _ReadGateStore(this.delegate, this.port);
  final ExperimentalSyntheticCiphertextStore delegate;
  final ReadGatePort port;
  @override
  String get fixtureId => delegate.fixtureId;
  @override
  void Function()? get onRevoked => delegate.onRevoked;
  @override
  set onRevoked(void Function()? f) {
    delegate.onRevoked = f;
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) =>
      delegate.installObject(id, bytes);
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    await port.beforeRead?.call();
    yield* delegate.readObject(id);
  }

  @override
  Future<Uint8List?> readHead() => delegate.readHead();
  @override
  Future<void> commitHead(Uint8List? a, Uint8List b) async {
    await delegate.commitHead(a, b);
    port.commits++;
    if (port.failAfterCommit) {
      port.failAfterCommit = false;
      throw StateError('Generated lost commit acknowledgement');
    }
  }

  @override
  Future<void> cancel() => delegate.cancel();
  @override
  Future<void> close() => delegate.close();
}
