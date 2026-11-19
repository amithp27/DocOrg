import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'experimental_append_import_test.dart' show LeasePort;
import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';

void main() {
  for (final enabled in [false, true]) {
    test(
      'controller forwards explicit append=$enabled without changing paged reads',
      () async {
        final memory = MemoryPort();
        await prepareSyntheticDeviceEnrollment(
          port: memory,
          registerKeyRevocation: (_) {},
        );
        await seedPagedEnrollment(memory, 129);
        final port = LeasePort(memory);
        final controller = ExperimentalWalletController(
          locator: memory.enrollmentId!,
          createPort: () => port,
          enableAppend: enabled,
        );
        try {
          await controller.unlock();
          expect(controller.reviewedListing!.documents, hasLength(129));
          expect(controller.documents.length, lessThanOrEqualTo(50));
          final head = controller.reviewedListing!.head,
              action = controller.beginAction();
          await controller.importDocument(
            plaintext: Stream.value(Uint8List.fromList([1, 3, 7])),
            sourceDisplayName: 'Generated.bin',
            kind: ExperimentalDocumentKind.custom,
            customTypeName: 'Generated',
            personIds: {'self'},
            knownPeople: {'self'},
            reviewedHead: head,
            action: action,
          );
          expect(controller.reviewedListing!.documents, hasLength(130));
          expect(port.stores.single.admissions > 0, enabled);
          controller.setQuery('Generated.bin');
          expect(controller.documents, hasLength(1));
        } finally {
          await controller.dispose();
        }
      },
    );
  }
}
