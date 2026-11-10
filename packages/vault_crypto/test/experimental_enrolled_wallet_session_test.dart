import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_document_view.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import 'experimental_synthetic_enrollment_probe_test.dart' show MemoryPort;

final class PrivateSink implements ExperimentalPrivateDocumentQuarantine {
  final pending = BytesBuilder();
  Uint8List? bytes;
  bool sealed = false, revoked = false;
  int discards = 0;
  Completer<void>? sealStarted, allowSeal;
  @override
  Future<void> append(Uint8List chunk) async {
    if (revoked || sealed) throw StateError('Private staging closed');
    pending.add(chunk);
  }

  @override
  Future<void> seal() async {
    sealStarted?.complete();
    if (allowSeal != null) await allowSeal!.future;
    if (revoked) throw StateError('Private staging revoked');
    bytes = pending.takeBytes();
    sealed = true;
  }

  Uint8List read() {
    if (!sealed || revoked) throw StateError('Private bytes unavailable');
    return Uint8List.fromList(bytes!);
  }

  @override
  void revoke() {
    revoked = true;
  }

  @override
  Future<void> discard() async {
    discards++;
    bytes?.fillRange(0, bytes!.length, 0);
    pending.clear();
    revoked = true;
  }
}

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
  test('verified private view is revoked and discarded on lock', () async {
    final session = await open();
    await session.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
      sourceDisplayName: 'generated.pdf',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    final doc = (await session.documents()).documents.single;
    final sink = PrivateSink();
    expect(() => sink.read(), throwsStateError);
    final lease = await session.stageDocument(
      documentId: doc.documentId,
      payloadId: doc.payloadIds.single,
      reviewedHead: (await session.documents()).head,
      createQuarantine: () => sink,
    );
    lease.checkActive();
    expect(sink.read(), [7, 8, 9]);
    await session.close();
    expect(lease.isActive, isFalse);
    expect(() => sink.read(), throwsStateError);
    expect(sink.discards, 1);
  });
  test(
    'logical mutation revokes existing view before changing a document',
    () async {
      final session = await open();
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'generated.pdf',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final snapshot = await session.documents(), sink = PrivateSink();
      final doc = snapshot.documents.single;
      final lease = await session.stageDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: (await session.documents()).head,
        createQuarantine: () => sink,
      );
      await session.deleteDocument(
        documentId: doc.documentId,
        reviewedHead: snapshot.head,
      );
      expect(lease.isActive, isFalse);
      expect(() => sink.read(), throwsStateError);
      expect((await session.documents()).documents, isEmpty);
      await session.close();
    },
  );
  test('late sealing after lock cannot activate a viewer lease', () async {
    final session = await open();
    await session.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7])),
      sourceDisplayName: 'generated.pdf',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    final doc = (await session.documents()).documents.single;
    final sink = PrivateSink()
      ..sealStarted = Completer<void>()
      ..allowSeal = Completer<void>();
    final pending = session.stageDocument(
      documentId: doc.documentId,
      payloadId: doc.payloadIds.single,
      reviewedHead: (await session.documents()).head,
      createQuarantine: () => sink,
    );
    final rejected = expectLater(pending, throwsStateError);
    await sink.sealStarted!.future;
    await session.close();
    sink.allowSeal!.complete();
    await rejected;
    expect(() => sink.read(), throwsStateError);
    expect(sink.discards, greaterThanOrEqualTo(1));
  });
  test(
    'stale reviewed head rejects view before creating plaintext staging',
    () async {
      final session = await open();
      final old = (await session.documents()).head;
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'generated.pdf',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final current = await session.documents(), doc = current.documents.single;
      var created = false;
      await expectLater(
        session.stageDocument(
          documentId: doc.documentId,
          payloadId: doc.payloadIds.single,
          reviewedHead: old,
          createQuarantine: () {
            created = true;
            return PrivateSink();
          },
        ),
        throwsStateError,
      );
      expect(created, isFalse);
      expect(port.data!.head, current.head);
      await session.close();
    },
  );
  test(
    'head changed during seal discards staging instead of activating view',
    () async {
      final session = await open();
      await session.importDocument(
        plaintext: Stream.value(Uint8List.fromList([7])),
        sourceDisplayName: 'generated.pdf',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      final current = await session.documents(), doc = current.documents.single;
      final sink = PrivateSink()
        ..sealStarted = Completer<void>()
        ..allowSeal = Completer<void>();
      final pending = session.stageDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: current.head,
        createQuarantine: () => sink,
      );
      final rejected = expectLater(pending, throwsStateError);
      await sink.sealStarted!.future;
      port.data!.head![0] ^= 1;
      sink.allowSeal!.complete();
      await rejected;
      expect(sink.revoked, isTrue);
      expect(sink.discards, 1);
      port.data!.head = current.head;
      await session.close();
    },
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
