import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart' show ExperimentalCommitOutcomeUnknown;
import 'package:vault_crypto/experimental_wallet_catalog.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'experimental_append_import_test.dart' show LeasePort;
import 'experimental_paged_append_test.dart' show AppendStore, Lease;
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';
import 'support/paged_snapshot_fixture.dart';

// Read counters observe actual encrypted object IO. The oracle independently
// traverses the committed source through the production authenticated reader.
// No elapsed-time or native platform claim is made by these generated fixtures.
void expectSameListing(ExperimentalDocumentList actual, ExperimentalDocumentList oracle) {
  expect(actual.head, oracle.head);
  expect(actual.documents.length, oracle.documents.length);
  for (var i = 0; i < oracle.documents.length; i++) {
    final a = actual.documents[i], b = oracle.documents[i];
    expect(a.documentId, b.documentId);
    expect(a.name, b.name);
    expect(a.kind, b.kind);
    expect(a.customTypeName, b.customTypeName);
    expect(a.createdAtUtc, b.createdAtUtc);
    expect(a.updatedAtUtc, b.updatedAtUtc);
    expect(a.personIds, b.personIds);
    expect(a.payloadIds, b.payloadIds);
    expect(a.storedBytes, b.storedBytes);
    for (final id in b.payloadIds) {
      expect(a.storedBytesFor(id), b.storedBytesFor(id));
      expect(a.metadataFor(id)?.encode(), b.metadataFor(id)?.encode());
    }
  }
  expect(actual.household?.people, oracle.household?.people);
  expect(actual.household?.profile.officialName, oracle.household?.profile.officialName);
  expect(actual.trips?.trips.length, oracle.trips?.trips.length);
  expect(actual.recovery?.entries.length, oracle.recovery?.entries.length);
}

Future<(MemoryPort, LeasePort)> enrollment(int count) async {
  final memory = MemoryPort();
  await prepareSyntheticDeviceEnrollment(port: memory, registerKeyRevocation: (_) {});
  await seedPagedEnrollment(memory, count);
  return (memory, LeasePort(memory));
}

Future<ExperimentalImportedDocument> add(ExperimentalEnrolledWalletSession session, {
  String name = 'Fictional import', DocumentReminderDraft? reminder,
}) => session.importDocument(
  plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
  sourceDisplayName: name,
  kind: reminder == null ? ExperimentalDocumentKind.custom : ExperimentalDocumentKind.passport,
  customTypeName: reminder == null ? 'Generated' : null,
  personIds: {'self'}, knownPeople: {'self'}, reminder: reminder,
  fileMetadata: ExperimentalDocumentFileMetadata(sourceName: 'fictional.bin',
    declaredMediaType: 'application/octet-stream', importedAtUtc: DateTime.utc(2026)),
);

void main() {
  test('actual enrolled 129 to 130 and sequential deltas match full source oracle without projection reads', () async {
    final (memory, port) = await enrollment(129);
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port, locator: port.enrollmentId!, registerKeyRevocation: (_) {}, enableAppend: true,
    );
    try {
      var previous = await session.documents();
      for (var i = 0; i < 16; i++) {
        final imported = await add(session, name: 'Generated $i');
        final receipt = imported.projectionReceipt!;
        expect(receipt.recordCount, 130 + i);
        expect(receipt.beforeHead, previous.head);
        final beforeCopy = receipt.beforeHead;
        beforeCopy[0] ^= 1;
        final rowCopy = receipt.row.documentId;
        rowCopy[0] ^= 1;
        final payloadCopy = receipt.row.payloadIds.single;
        payloadCopy[0] ^= 1;
        expect(receipt.beforeHead, isNot(beforeCopy));
        expect(receipt.row.documentId, isNot(rowCopy));
        expect(receipt.row.payloadIds.single, isNot(payloadCopy));
        final store = port.stores.single;
        store.reads.clear();
        final projected = (await session.projectImportedDocument(previous: previous, imported: imported))!;
        expect(store.reads, isEmpty, reason: 'Projection must read only the head/lease, never objects');
        expect(identical(projected.household, previous.household), isTrue);
        final oracle = await session.documents();
        expectSameListing(projected, oracle);
        previous = projected;
      }
    } finally {
      await session.close();
      memory.dispose();
    }
  });

  test('old and already-after baselines refuse replay while a valid projection remains usable', () async {
    final (memory, port) = await enrollment(2);
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port, locator: port.enrollmentId!, registerKeyRevocation: (_) {}, enableAppend: true,
    );
    try {
      final first = await session.documents();
      final imported = await add(session);
      final after = await session.documents();
      await expectLater(session.projectImportedDocument(previous: after, imported: imported), throwsStateError);
      expectSameListing((await session.projectImportedDocument(previous: first, imported: imported))!, after);
      final second = await add(session);
      await expectLater(session.projectImportedDocument(previous: first, imported: second), throwsStateError);
      await expectLater(session.projectImportedDocument(previous: first, imported: imported), throwsStateError);
    } finally {
      await session.close();
      memory.dispose();
    }
  });

  test('oldest-first listing projects in order and incomplete filtered listing refuses', () async {
    final (memory, port) = await enrollment(2);
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port, locator: port.enrollmentId!, registerKeyRevocation: (_) {}, enableAppend: true,
    );
    try {
      final previous = await session.documents(newestFirst: false);
      final incomplete = await session.documents(query: 'No matching generated document');
      final imported = await add(session);
      await expectLater(session.projectImportedDocument(previous: incomplete, imported: imported), throwsStateError);
      final projected = (await session.projectImportedDocument(previous: previous, imported: imported))!;
      expectSameListing(projected, await session.documents(newestFirst: false));
    } finally {
      await session.close();
      memory.dispose();
    }
  });

  test('default and reminder-changing imports issue no receipt and use authenticated fallback', () async {
    for (final mode in ['default', 'reminder']) {
      final (memory, port) = await enrollment(2);
      final session = await ExperimentalEnrolledWalletSession.unlock(
        port: port, locator: port.enrollmentId!, registerKeyRevocation: (_) {}, enableAppend: mode != 'default',
      );
      try {
        final previous = await session.documents();
        final imported = await add(session, reminder: mode == 'reminder'
          ? DocumentReminderDraft(date: ReminderDay(2030, 1, 1)) : null);
        expect(imported.projectionReceipt, isNull);
        expect(await session.projectImportedDocument(previous: previous, imported: imported), isNull);
        final full = await session.documents();
        expect(full.documents, hasLength(3));
        if (mode == 'reminder') expect(full.household!.profile.preferences!.expiryReminders, hasLength(1));
      } finally {
        await session.close();
        memory.dispose();
      }
    }
  });

  test('invalidated enrolled lease refuses an existing receipt', () async {
    final (memory, port) = await enrollment(1);
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port, locator: port.enrollmentId!, registerKeyRevocation: (_) {}, enableAppend: true,
    );
    try {
      final before = await session.documents(), imported = await add(session);
      port.stores.single.lease.live = false;
      await expectLater(session.projectImportedDocument(previous: before, imported: imported), throwsStateError);
    } finally {
      await session.close();
      memory.dispose();
    }
  });

  test('controller preserves search sort pagination and unchanged rows across incremental import', () async {
    final (memory, port) = await enrollment(129);
    final controller = ExperimentalWalletController(locator: port.enrollmentId!, createPort: () => port, enableAppend: true);
    try {
      await controller.unlock();
      expect(controller.phase, ExperimentalWalletPhase.ready);
      final original = controller.reviewedListing!;
      await controller.loadMoreDocuments();
      controller.setNewestFirst(false);
      // First append seeds the authenticated baseline; second must not reread
      // the former whole-wallet root through a listing/index rebuild.
      for (var i = 0; i < 2; i++) {
        final store = port.stores.single;
        store.reads.clear();
        await controller.importDocument(
          plaintext: Stream.value(Uint8List.fromList([1, 2])), sourceDisplayName: 'Needle $i',
          kind: ExperimentalDocumentKind.custom, customTypeName: 'Generated',
          personIds: {'self'}, knownPeople: {'self'},
        );
        expect(controller.phase, ExperimentalWalletPhase.ready);
        expect(controller.newestFirst, isFalse);
        expect(controller.reviewedListing!.documents.length, 130 + i);
        // Reusing unchanged DTO identities also proves the listing was projected.
        final row = original.documents.first;
        expect(identical(controller.reviewedListing!.documents.singleWhere(
          (d) => pagedHex(d.documentId) == pagedHex(row.documentId)), row), isTrue);
        if (i == 1) {
          final originalsRead = [for (var n = 0; n < 129; n++)
            store.reads[pagedHex(pagedId(100000 + n))] ?? 0];
          expect(originalsRead.where((n) => n > 0).length, lessThanOrEqualTo(128));
        }
      }
      controller.setQuery('Needle');
      expect(controller.documents.map((d) => d.name), ['Needle 0', 'Needle 1']);
      expect(controller.hasMoreDocuments, isFalse);
      controller.setNewestFirst(true);
      expect(controller.documents.map((d) => d.name), ['Needle 1', 'Needle 0']);
      controller.setQuery('');
      final ids = <String>{};
      for (;;) {
        for (final doc in controller.documents) ids.add(pagedHex(doc.documentId));
        if (!controller.hasMoreDocuments) break;
        await controller.loadMoreDocuments();
      }
      expect(ids, hasLength(131));
    } finally {
      await controller.dispose();
      memory.dispose();
    }
  });

  group('receipt context and cleanup boundaries', () {
    late SodiumSumo sodium;
    late PagedFixture fixture;
    late ExperimentalPagedWalletSession keys;
    late ExperimentalPagedAppendOwner owner;
    late AppendStore store;
    late ExperimentalDocumentList previous;
    setUpAll(() async { sodium = await SodiumSumoInit.init(); });
    setUp(() async {
      fixture = PagedFixture(sodium);
      keys = fixture.session();
      store = AppendStore();
      final docs = await fixture.documents(2), candidate = keys.buildSnapshot(
        documents: docs, createdAtUtc: DateTime.utc(2026), nextObjectId: fixture.nextId,
      );
      await fixture.installPayloads(store);
      await fixture.install(store, candidate);
      fixture.releaseInputKeys();
      store.inner.head = candidate.head;
      previous = await readExperimentalWalletDocuments(sodium: sodium, rootKey: fixture.root,
        vaultId: pagedId(1), store: store, registerKeyRevocation: (_) {});
      owner = await keys.seedAppend(store: store, head: candidate.head, checkCurrent: () {});
    });
    tearDown(() { owner.close(); keys.close(); fixture.close(); });
    Future<ExperimentalImportedDocument> write({void Function(void Function()?)? register,
      Stream<Uint8List>? source}) => importExperimentalDocument(
      sodium: sodium, rootKey: fixture.root, vaultId: pagedId(1), store: store,
      plaintext: source ?? Stream.value(Uint8List.fromList([1, 2])), sourceDisplayName: 'Generated',
      kind: ExperimentalDocumentKind.custom, personIds: {'self'}, knownPeople: {'self'},
      append: owner, registerKeyRevocation: register ?? (_) {},
    );

    test('foreign store identity vault head and reseeded owner cannot replay receipt', () async {
      final imported = await write(), receipt = imported.projectionReceipt!;
      ExperimentalDocumentList apply({AppendStore? source, Uint8List? vault, Uint8List? head,
          ExperimentalPagedAppendOwner? liveOwner}) => applyExperimentalImportProjection(
        previous: previous, receipt: receipt, store: source ?? store, owner: liveOwner ?? owner,
        vaultId: vault ?? pagedId(1), committedHead: head ?? store.inner.head!,
      );
      expect(apply().documents, hasLength(3));
      final foreign = AppendStore(); // deliberately shares the fixture label
      expect(foreign.fixtureId, store.fixtureId);
      expect(() => apply(source: foreign), throwsStateError);
      expect(() => apply(vault: pagedId(2)), throwsStateError);
      expect(() => apply(head: previous.head), throwsStateError);
      final other = await keys.seedAppend(store: store, head: store.inner.head!, checkCurrent: () {});
      try { expect(() => apply(liveOwner: other), throwsStateError); }
      finally { other.close(); }
      store.lease = Lease();
      await expectLater(owner.requireImportContext(store: store, vaultId: pagedId(1), head: receipt.afterHead), throwsStateError);
      expect(() => apply(), throwsStateError);
    });

    test('failed outer cleanup after exact publication never delivers a receipt', () async {
      ExperimentalImportedDocument? delivered;
      final old = store.inner.head!;
      await expectLater(() async {
        delivered = await write(register: (callback) {
          if (callback == null) throw StateError('Injected outer registration cleanup');
        });
      }(), throwsA(isA<ExperimentalCommitOutcomeUnknown>()));
      expect(delivered, isNull);
      expect(store.inner.head, isNot(old));
      expect(store.inner.commits, 1);
    });

    test('ambiguous publication never delivers a receipt or retries source publication', () async {
      store.inner.failAfterCommit = true;
      ExperimentalImportedDocument? delivered;
      await expectLater(() async { delivered = await write(); }(), throwsA(isA<ExperimentalCommitOutcomeUnknown>()));
      expect(delivered, isNull);
      expect(owner.isClosed, isTrue);
      expect(store.inner.commits, 1);
    });

    test('source cancellation cannot deliver a receipt or publish', () async {
      final old = store.inner.head!;
      ExperimentalImportedDocument? delivered;
      Stream<Uint8List> source() async* {
        yield Uint8List.fromList([1]);
        store.lease.live = false;
        yield Uint8List.fromList([2]);
      }
      await expectLater(() async { delivered = await write(source: source()); }(), throwsStateError);
      expect(delivered, isNull);
      expect(store.inner.head, old);
      expect(store.inner.commits, 0);
      expect(owner.isClosed, isTrue);
    });

    test('replacement deliberately uses full listing fallback', () async {
      final selected = previous.documents.first;
      final imported = await replaceExperimentalDocumentAsset(
        sodium: sodium, rootKey: fixture.root, vaultId: pagedId(1), store: store,
        plaintext: Stream.value(Uint8List.fromList([3, 4])), documentId: selected.documentId,
        payloadId: selected.payloadIds.single, reviewedHead: previous.head,
        registerKeyRevocation: (_) {}, append: owner,
      );
      expect(imported.projectionReceipt, isNull);
      expect(owner.recordCount, 2);
    });
  });
}
