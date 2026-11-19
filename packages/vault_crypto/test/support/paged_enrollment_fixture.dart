// Generated source fixture only: bypasses production migration/adoption gates.
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'enrollment_memory_port.dart';
import 'paged_snapshot_fixture.dart';

Future<void> seedPagedEnrollment(
  MemoryPort memory,
  int count, {
  int historySnapshots = 1,
  DateTime Function(int)? createdAtUtcFor,
  Uint8List Function(int)? plaintextFor,
}) async {
  final sodium = await SodiumSumoInit.init(),
      fixture = PagedFixture(sodium),
      root = sodium.secureCopy(memory.root!),
      writer = ExperimentalPagedWalletSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: pagedId(1),
      ),
      store = await memory.openStore(create: false);
  try {
    final docs = await fixture.documents(
          count,
          createdAtUtcFor: createdAtUtcFor,
          plaintextFor: plaintextFor,
        ),
        candidate = writer.buildSnapshot(
          documents: docs,
          createdAtUtc: DateTime.utc(2026),
          nextObjectId: fixture.nextId,
          household: ExperimentalPrivateHousehold(
            profile: ExperimentalPrivateProfile(
              officialName: 'Generated Owner',
            ),
          ),
        );
    await fixture.installPayloads(store);
    await fixture.install(store, candidate);
    var head = candidate.head;
    for (var i = 1; i < historySnapshots; i++) {
      final next = writer.buildSnapshot(
        documents: docs,
        parentHead: head,
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Generated Owner $i',
          ),
        ),
        createdAtUtc: DateTime.utc(2026).add(Duration(minutes: i)),
        nextObjectId: fixture.nextId,
      );
      await fixture.install(store, next);
      head = next.head;
    }
    await store.commitHead(await store.readHead(), head);
  } finally {
    writer.close();
    root.dispose();
    fixture.close();
    await store.close();
  }
}
