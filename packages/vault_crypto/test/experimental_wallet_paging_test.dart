import 'package:test/test.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';
import 'support/paged_enrollment_fixture.dart';

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController controller;
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    await seedPagedEnrollment(memory, 129);
    controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await controller.unlock();
  });
  tearDown(() async {
    await controller.dispose();
    memory.dispose();
  });
  test(
    'first page is bounded and continuation returns every ordered ID once',
    () async {
      expect(controller.documents.length, 50);
      expect(controller.hasMoreDocuments, isTrue);
      expect(controller.documents.first.name, 'Generated 128');
      await controller.loadMoreDocuments();
      expect(controller.documents.length, 100);
      await controller.loadMoreDocuments();
      expect(controller.documents.length, 129);
      expect(controller.hasMoreDocuments, isFalse);
      expect(
        controller.documents.map((d) => d.name),
        List.generate(129, (i) => 'Generated ${128 - i}'),
      );
      expect(controller.documents.map((d) => d.name).toSet().length, 129);
      controller.setNewestFirst(false);
      expect(controller.documents.length, 50);
      expect(controller.documents.first.name, 'Generated 0');
    },
  );
  test('duplicate continuation requests coalesce and query changes revoke late append', () async {
    final a = controller.loadMoreDocuments(),
        b = controller.loadMoreDocuments();
    expect(controller.loadingMoreDocuments, isTrue);
    await Future.wait([a, b]);
    expect(controller.documents.length, 100);
    final oldQuery = controller.loadMoreDocuments();
    controller.setQuery('Generated 128');
    await oldQuery;
    expect(controller.documents.single.name, 'Generated 128');
    expect(controller.hasMoreDocuments, isFalse);
    expect(controller.loadingMoreDocuments, isFalse);
  });
  test(
    'lock during pending continuation clears results and prevents their return',
    () async {
      final pending = controller.loadMoreDocuments();
      await controller.lock();
      await pending;
      expect(controller.phase, ExperimentalWalletPhase.locked);
      expect(controller.documents, isEmpty);
      expect(controller.hasMoreDocuments, isFalse);
      expect(controller.loadingMoreDocuments, isFalse);
      await controller.unlock();
      expect(controller.documents.length, 50);
    },
  );
}
