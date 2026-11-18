import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'experimental_enrolled_wallet_session_test.dart' show PrivateSink;
import 'experimental_original_document_copy_test.dart' show Target;
import 'support/enrollment_memory_port.dart';
import 'support/paged_snapshot_fixture.dart' show pagedId;

void main() {
  late MemoryPort port;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    // Test-only empty-format fixture. This is NOT the production migration or
    // enrollment adoption path; no user document is discarded or overwritten.
    final sodium = await SodiumSumoInit.init(),
        root = sodium.secureCopy(port.root!),
        keys = ExperimentalPagedWalletSession.open(
          sodium: await SodiumSumoInit.init(),
          rootKey: root,
          vaultId: pagedId(1),
        ),
        store = await port.openStore(create: false);
    try {
      final candidate = keys.buildSnapshot(
        documents: [],
        createdAtUtc: DateTime.utc(2026),
        nextObjectId: () => sodium.randombytes.buf(16),
      );
      for (final object in candidate.objects)
        await store.installObject(
          object.objectId,
          Stream.value(object.ciphertext),
        );
      await store.commitHead(await store.readHead(), candidate.head);
    } finally {
      keys.close();
      root.dispose();
      await store.close();
    }
  });
  tearDown(() => port.dispose());
  test('existing enrolled API imports, privately views and downloads paged originals', () async {
    final session = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: port.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    try {
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
        sourceDisplayName: 'Generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final listing = await session.documents(),
          doc = listing.documents.single,
          sink = PrivateSink();
      final view = await session.stageDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: listing.head,
        createQuarantine: () => sink,
      );
      view.checkActive();
      expect(sink.read(), [7, 8, 9]);
      await view.close();
      expect(sink.revoked, isTrue);
      final target = Target(),
          receipt = await session.copyOriginalDocument(
            documentId: doc.documentId,
            payloadId: doc.payloadIds.single,
            reviewedHead: listing.head,
            target: target,
            isCurrent: () => true,
          );
      expect(receipt.bytes, 3);
      expect(target.bytes, [7, 8, 9]);
      expect((await session.documents()).head, listing.head);
    } finally {
      await session.close();
    }
  });
  test(
    'lock revokes a staged paged view and clears its private bytes',
    () async {
      final session = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (_) {},
      );
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'Generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final listing = await session.documents(),
          doc = listing.documents.single,
          sink = PrivateSink();
      final view = await session.stageDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: listing.head,
        createQuarantine: () => sink,
      );
      expect(sink.read(), [7]);
      await session.close();
      expect(() => view.checkActive(), throwsStateError);
      expect(sink.revoked, isTrue);
      expect(sink.bytes?.every((v) => v == 0), isTrue);
    },
  );
}
