import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_documents.dart';

import 'support/enrollment_memory_port.dart' show MemoryPort;
import 'experimental_original_document_copy_test.dart' show Target;

String hex(Uint8List id) =>
    id.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late MemoryPort port;
  late ExperimentalEnrolledWalletSession session;
  late ExperimentalDocumentList snapshot;
  late ExperimentalStoredDocument document;
  late Target target;
  late Uint8List plaintext;
  late Map<String, Uint8List> original;
  var current = true;
  setUp(() async {
    port = MemoryPort();
    target = Target();
    current = true;
    plaintext = Uint8List.fromList(List.generate(1025, (i) => i % 251));
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    session = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: port.enrollmentId!,
      registerKeyRevocation: (_) {},
    );
    await session.importDocument(
      plaintext: Stream.value(plaintext),
      sourceDisplayName: 'Fictional original.pdf',
      kind: ExperimentalDocumentKind.custom,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    snapshot = await session.documents();
    document = snapshot.documents.single;
    original = {
      for (final entry in port.data!.files.entries)
        entry.key: Uint8List.fromList(entry.value),
    };
  });
  tearDown(() async {
    target.failClose = false;
    target.failInterrupt = false;
    await session.close();
    port.dispose();
  });
  Future<ExperimentalOriginalCopyReceipt> copy({
    Uint8List? doc,
    Uint8List? payload,
    Uint8List? head,
  }) => session.copyOriginalDocument(
    documentId: doc ?? document.documentId,
    payloadId: payload ?? document.payloadIds.single,
    reviewedHead: head ?? snapshot.head,
    target: target,
    isCurrent: () => current,
  );
  void kept() {
    expect(port.data!.files, original);
  }

  Matcher failure({bool? written, bool? verified, bool? cleanup}) =>
      isA<ExperimentalOriginalCopyFailure>()
          .having(
            (e) => e.writeAttempted,
            'external write',
            written ?? anything,
          )
          .having(
            (e) => e.readbackVerified,
            'matching readback',
            verified ?? anything,
          )
          .having(
            (e) => e.cleanupRequired,
            'retained cleanup',
            cleanup ?? anything,
          );

  test('enrolled original copy preserves catalog/files and leaves normal reads usable', () async {
    final result = await copy();
    expect(result.bytes, plaintext.length);
    expect(target.bytes, plaintext);
    expect(target.closes, 1);
    expect(session.isClosed, isFalse);
    expect(session.isBusy, isFalse);
    expect((await session.documents()).head, snapshot.head);
    kept();
  });
  test('enrolled copy snapshots document payload and reviewed head before asynchronous work', () async {
    final doc = document.documentId,
        payload = document.payloadIds.single,
        head = snapshot.head;
    final result = copy(doc: doc, payload: payload, head: head);
    doc[15] ^= 1;
    payload[15] ^= 1;
    head[0] ^= 1;
    await result;
    expect(target.bytes, plaintext);
    kept();
  });
  test('stale reviewed head refuses before destination and preserves caller target ownership', () async {
    final stale = snapshot.head..[0] ^= 1;
    await expectLater(
      copy(head: stale),
      throwsA(failure(written: false, cleanup: false)),
    );
    expect(target.opens, 0);
    expect(target.closes, 0);
    expect(session.isClosed, isTrue);
    kept();
  });
  test(
    'stale original action refuses before destination and relocks',
    () async {
      current = false;
      await expectLater(
        copy(),
        throwsA(failure(written: false, cleanup: false)),
      );
      expect(target.opens, 0);
      expect(target.closes, 0);
      expect(session.isClosed, isTrue);
      kept();
    },
  );
  for (final field in ['document', 'payload']) {
    test(
      'unknown $field refuses before any original bytes are released',
      () async {
        final unknown = Uint8List(16)..[0] = 99;
        await expectLater(
          copy(
            doc: field == 'document' ? unknown : null,
            payload: field == 'payload' ? unknown : null,
          ),
          throwsA(failure(written: false, cleanup: false)),
        );
        expect(target.opens, 0);
        expect(session.isClosed, isTrue);
        kept();
      },
    );
  }
  test('corrupt selected ciphertext refuses before opening target and never repairs originals', () async {
    final id = hex(document.payloadIds.single);
    port.data!.files[id]![40] ^= 1;
    original[id] = Uint8List.fromList(port.data!.files[id]!);
    await expectLater(copy(), throwsA(failure(written: false, cleanup: false)));
    expect(target.opens, 0);
    expect(session.isClosed, isTrue);
    kept();
  });
  test(
    'changed external readback relocks and keeps encrypted originals',
    () async {
      target.corrupt = 'changed';
      await expectLater(
        copy(),
        throwsA(failure(written: true, verified: false, cleanup: false)),
      );
      expect(session.isClosed, isTrue);
      expect(target.closes, 1);
      kept();
    },
  );
  test('session close joins a held external append and rejects overlapping wallet work', () async {
    target.hold = 'append';
    target.entered = Completer<void>();
    target.allow = Completer<void>();
    final result = copy(), rejected = expectLater(copy(), throwsStateError);
    final failed = expectLater(
      result,
      throwsA(failure(written: true, cleanup: false)),
    );
    await target.entered!.future;
    expect(session.isBusy, isTrue);
    await expectLater(session.documents(), throwsStateError);
    await session.close().timeout(const Duration(seconds: 3));
    await failed;
    await rejected;
    expect(target.opens, 1);
    expect(target.closes, 1);
    kept();
  });
  test(
    'failed copy close remains owned until explicit session cleanup retry',
    () async {
      target.failClose = true;
      await expectLater(
        copy(),
        throwsA(failure(written: true, verified: true, cleanup: true)),
      );
      expect(session.isClosed, isTrue);
      expect(session.isBusy, isTrue);
      expect(target.opens, 1);
      await expectLater(session.documents(), throwsStateError);
      target.failClose = false;
      await session.close();
      expect(session.isBusy, isFalse);
      expect(target.opens, 1);
      kept();
    },
  );
  test(
    'late action change after matching readback refuses a success receipt',
    () async {
      target.afterClose = () => current = false;
      await expectLater(
        copy(),
        throwsA(failure(written: true, verified: true, cleanup: false)),
      );
      expect(session.isClosed, isTrue);
      expect(target.bytes, plaintext);
      kept();
    },
  );
  test(
    'late actual head change reports verified external copy uncertainty',
    () async {
      target.afterClose = () => port.data!.head = snapshot.head..[0] ^= 1;
      await expectLater(
        copy(),
        throwsA(failure(written: true, verified: true, cleanup: false)),
      );
      expect(session.isClosed, isTrue);
      expect(target.bytes, plaintext);
      kept();
      expect(port.data!.head, isNot(snapshot.head));
    },
  );
}
