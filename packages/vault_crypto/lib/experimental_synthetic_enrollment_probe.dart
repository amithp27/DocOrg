/// Generated-root enrollment/reopen orchestration, not production enrollment.
library;

import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_device_enrollment.dart';
import 'experimental_synthetic_store_probe.dart';
import 'experimental_wallet_catalog.dart';
import 'experimental_stream_decryption.dart';

abstract interface class ExperimentalEnrollmentRootPort
    implements ExperimentalSyntheticRootCustody {
  String? get enrollmentId;
  Uint8List? get storeId;
  Future<void> publishEnrollment(Uint8List encoded);
  Future<Uint8List> loadEnrollment(String locator);
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  });
  Future<void> cancel();
  Future<void> close();
}

Uint8List _vault() => Uint8List(16)..[15] = 1;
String _hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class _Discard implements ExperimentalPlaintextQuarantine {
  @override
  Future<void> append(Uint8List bytes) async {}
  @override
  Future<void> discard() async {}
}

Future<Uint8List> _catalogBytes(
  ExperimentalSyntheticCiphertextStore store,
  Uint8List id,
  void Function() check,
) async {
  final bytes = BytesBuilder();
  await for (final part in store.readObject(id)) {
    check();
    if (part.isEmpty ||
        part.length > 65536 ||
        bytes.length + part.length >
            ExperimentalWalletCatalogSession.maxPlaintextBytes + 93) {
      throw const FormatException('Enrolled catalog bounds');
    }
    bytes.add(part);
  }
  check();
  return bytes.takeBytes();
}

Future<String> prepareSyntheticDeviceEnrollment({
  required ExperimentalEnrollmentRootPort port,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) async {
  final sodium = await SodiumSumoInit.init();
  final root = sodium.secureRandom(32);
  ExperimentalWalletCatalogSession? keys;
  ExperimentalSyntheticCiphertextStore? dataStore;
  var active = true;
  void revoke() {
    if (!active) return;
    active = false;
    keys?.close();
    root.dispose();
  }

  void check() {
    if (!active) throw StateError('Enrollment session revoked');
    keys?.checkActive();
  }

  try {
    registerKeyRevocation(revoke);
    check();
    final transfer = root.runUnlockedSync(Uint8List.fromList);
    late Uint8List wrapper;
    try {
      wrapper = await port.wrap(transfer, _vault());
    } finally {
      transfer.fillRange(0, transfer.length, 0);
    }
    check();
    final locator = port.enrollmentId, store = port.storeId;
    if (locator == null ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(locator) ||
        store == null ||
        wrapper.length != 100) {
      throw const FormatException('Incomplete enrollment reservation');
    }
    final enrollment = Uint8List.fromList([
      for (var i = 0; i < 32; i += 2)
        int.parse(locator.substring(i, i + 2), radix: 16),
    ]);
    final keyId = Uint8List.fromList(wrapper.sublist(24, 40));
    final record = ExperimentalDeviceEnrollment.seal(
      sodium: sodium,
      rootKey: root,
      vaultId: _vault(),
      enrollmentId: enrollment,
      keyId: keyId,
      storeId: store,
      wrappedRoot: wrapper,
      createdAtUtc: DateTime.now().toUtc(),
    );
    ExperimentalDeviceEnrollment.open(
      sodium: sodium,
      rootKey: root,
      encoded: record,
      expectedVaultId: _vault(),
      expectedEnrollmentId: enrollment,
      expectedKeyId: keyId,
      expectedStoreId: store,
    );
    check();
    // Publish the enrollment only AFTER its new empty store is authentic/durable.
    dataStore = await port.openStore(create: true);
    dataStore.onRevoked = revoke;
    check();
    if (await dataStore.readHead() != null)
      throw StateError('New enrolled store is not empty; retained');
    keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: _vault(),
    );
    final sealed = keys.seal(
      historyGenesis: true,
      snapshotId: sodium.randombytes.buf(16),
      catalogId: sodium.randombytes.buf(16),
      documents: [],
    );
    final initialHead = keys.openHead(sealed.head);
    await dataStore.installObject(
      initialHead.catalogId,
      Stream.value(sealed.catalog),
    );
    final opened = keys.openCatalog(
      initialHead,
      await _catalogBytes(dataStore, initialHead.catalogId, check),
    );
    final proof = await keys.verifyAll(
      opened,
      readCiphertext: dataStore.readObject,
      createQuarantine: _Discard.new,
    );
    check();
    await dataStore.commitHead(null, keys.headForCommit(proof, sealed.head));
    check();
    await dataStore.close();
    dataStore = null;
    keys.close();
    keys = null;
    await port.publishEnrollment(record);
    check();
    return locator;
  } finally {
    try {
      registerKeyRevocation(null);
    } finally {
      revoke();
      await dataStore?.close();
    }
  }
}

/// Recovered root must authenticate the stored record before accepting store ID.
/// No old root or root-derived key is retained by prepare/reopen.
Future<void> reopenSyntheticDeviceEnrollment({
  required ExperimentalEnrollmentRootPort port,
  required String locator,
  required void Function(void Function()? revoke) registerKeyRevocation,
}) async {
  if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator))
    throw ArgumentError('Invalid enrollment locator');
  final sodium = await SodiumSumoInit.init();
  SecureKey? root;
  ExperimentalWalletCatalogSession? keys;
  ExperimentalSyntheticCiphertextStore? dataStore;
  var active = true;
  void revoke() {
    if (!active) return;
    active = false;
    keys?.close();
    root?.dispose();
    root = null;
  }

  void check() {
    if (!active) throw StateError('Enrollment reopen revoked');
    keys?.checkActive();
  }

  try {
    registerKeyRevocation(revoke);
    check();
    final encoded = await port.loadEnrollment(locator);
    check();
    final boot = ExperimentalDeviceEnrollment.inspect(encoded),
        store = port.storeId;
    if (_hex(boot.enrollmentId) != locator || store == null)
      throw const FormatException('Enrollment locator mismatch');
    final recovered = await port.unwrap(boot.wrappedRoot, boot.vaultId);
    try {
      check();
      if (recovered.length != 32)
        throw const FormatException('Root transfer bounds');
      root = sodium.secureCopy(recovered);
    } finally {
      recovered.fillRange(0, recovered.length, 0);
    }
    ExperimentalDeviceEnrollment.open(
      sodium: sodium,
      rootKey: root!,
      encoded: encoded,
      expectedVaultId: boot.vaultId,
      expectedEnrollmentId: boot.enrollmentId,
      expectedKeyId: boot.keyId,
      expectedStoreId: store,
    );
    check();
    dataStore = await port.openStore(create: false);
    dataStore.onRevoked = revoke;
    check();
    final head = await dataStore.readHead();
    if (head == null)
      throw StateError('Missing committed enrolled store; recovery required');
    keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root!,
      vaultId: boot.vaultId,
    );
    final openedHead = keys.openHead(head);
    final catalog = keys.openCatalog(
      openedHead,
      await _catalogBytes(dataStore, openedHead.catalogId, check),
    );
    final proof = await keys.verifyAll(
      catalog,
      readCiphertext: dataStore.readObject,
      createQuarantine: _Discard.new,
    );
    keys.headForCommit(proof, head);
    check();
  } finally {
    try {
      registerKeyRevocation(null);
    } finally {
      revoke();
      await dataStore?.close();
    }
  }
}
