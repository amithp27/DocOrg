import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_document_file_metadata.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  ExperimentalDocumentFileMetadata facts(String name) =>
      ExperimentalDocumentFileMetadata(
        sourceName: name,
        declaredMediaType: 'application/pdf',
        importedAtUtc: DateTime.utc(2026, 11, 11),
      );
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> add() => wallet.importDocument(
    plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
    sourceDisplayName: 'Fictional source.pdf',
    friendlyName: 'Our agreement',
    kind: ExperimentalDocumentKind.custom,
    customTypeName: 'Rental agreement',
    fileMetadata: facts('Fictional source.pdf'),
    personIds: {'self'},
    knownPeople: {'self'},
  );
  test('custom type and file facts survive relock, metadata edits and dynamic type search', () async {
    await add();
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    await wallet.lock();
    await wallet.unlock();
    final doc = wallet.documents.single;
    expect(doc.customTypeName, 'Rental agreement');
    expect(
      doc.metadataFor(doc.payloadIds.single)!.sourceName,
      'Fictional source.pdf',
    );
    wallet.setQuery('rental');
    expect(wallet.documents.single.name, 'Our agreement');
    expect(() => doc.metadataFor(Uint8List(16)), throwsArgumentError);
  });
  test('reupload preserves custom classification and entry date but uses new source facts', () async {
    await add();
    final original = wallet.documents.single;
    await wallet.replaceDocumentAsset(
      plaintext: Stream.value(Uint8List.fromList([4, 5, 6])),
      documentId: original.documentId,
      payloadId: original.payloadIds.single,
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
      fileMetadata: facts('Replacement.pdf'),
    );
    await wallet.lock();
    await wallet.unlock();
    final next = wallet.documents.single;
    expect(next.documentId, original.documentId);
    expect(next.createdAtUtc, original.createdAtUtc);
    expect(next.customTypeName, 'Rental agreement');
    expect(
      next.metadataFor(next.payloadIds.single)!.sourceName,
      'Replacement.pdf',
    );
  });
  test('reupload with unknown source facts does not reuse obsolete filename or MIME', () async {
    await add();
    final original = wallet.documents.single;
    await wallet.replaceDocumentAsset(
      plaintext: Stream.value(Uint8List.fromList([4])),
      documentId: original.documentId,
      payloadId: original.payloadIds.single,
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    final next = wallet.documents.single;
    expect(next.customTypeName, 'Rental agreement');
    expect(next.metadataFor(next.payloadIds.single), isNull);
  });
  test('invalid custom classification refuses before source consumption or publication', () async {
    var consumed = false;
    Stream<Uint8List> bytes() async* {
      consumed = true;
      yield Uint8List.fromList([1]);
    }

    final head = wallet.reviewedListing!.head;
    await expectLater(
      wallet.importDocument(
        plaintext: bytes(),
        sourceDisplayName: 'Fictional ID',
        kind: ExperimentalDocumentKind.passport,
        customTypeName: 'Rental agreement',
        personIds: {'self'},
        knownPeople: {'self'},
      ),
      throwsArgumentError,
    );
    expect(consumed, isFalse);
    await wallet.unlock();
    expect(wallet.reviewedListing!.head, head);
  });
}
