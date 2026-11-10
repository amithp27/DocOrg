import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'experimental_synthetic_enrollment_probe_test.dart' show MemoryPort;

void main() {
  late MemoryPort port;
  void Function()? revoke;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
  });
  tearDown(() => port.dispose());
  Future<ExperimentalEnrolledWalletSession> open({void Function()? locked}) =>
      ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        registerKeyRevocation: (callback) => revoke = callback,
        onLocked: locked,
      );
  test(
    'session owns keys through list/import/delete and closes all native owners',
    () async {
      final session = await open();
      expect((await session.documents()).documents, isEmpty);
      final imported = await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'generated.pdf',
        friendlyName: 'My test document',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final saved = await session.documents();
      expect(saved.documents.single.documentId, imported.documentId);
      await session.deleteDocument(
        documentId: imported.documentId,
        reviewedHead: saved.head,
      );
      expect((await session.documents()).documents, isEmpty);
      final closing = session.close();
      expect(session.isClosed, isTrue);
      await closing;
      expect(revoke, isNull);
      expect(port.closes, 1);
      await expectLater(session.documents(), throwsStateError);
    },
  );
  test('lock revokes in-flight source and never revives session after late completion', () async {
    final session = await open();
    final started = Completer<void>(), release = Completer<void>();
    final before = Uint8List.fromList(port.data!.head!);
    Stream<Uint8List> source() async* {
      started.complete();
      yield Uint8List(65536);
      await release.future;
      yield Uint8List(1);
    }

    final pending = session.importDocument(
      plaintext: source(),
      sourceDisplayName: 'generated.pdf',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    final rejected = expectLater(pending, throwsStateError);
    await started.future;
    await expectLater(session.documents(), throwsStateError);
    await session.close();
    release.complete();
    await rejected;
    expect(port.data!.head, before);
    expect(session.isClosed, isTrue);
  });
  test('external revocation clears ownership immediately', () async {
    var locks = 0;
    final session = await open(locked: () => locks++);
    revoke!();
    expect(session.isClosed, isTrue);
    expect(locks, 1);
    await session.close();
    expect(locks, 1);
    expect(revoke, isNull);
  });
  test('observer failure cannot prevent native release', () async {
    final session = await open(
      locked: () => throw StateError('Observer failed'),
    );
    await expectLater(session.close(), throwsStateError);
    expect(session.isClosed, isTrue);
    expect(port.closes, 1);
    expect(revoke, isNull);
  });
}
