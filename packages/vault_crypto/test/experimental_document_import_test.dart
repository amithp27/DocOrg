import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_document_import.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

import 'support/document_store_fixture.dart';

import 'package:vault_crypto/experimental_wallet_catalog.dart';

Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class VerifySink implements ExperimentalPlaintextQuarantine {
  int seen = 0;
  @override
  Future<void> append(Uint8List bytes) async {
    expect(bytes.every((b) => b == 7), isTrue);
    seen += bytes.length;
  }

  @override
  Future<void> discard() async {}
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  late Store store;
  late Uint8List oldHead;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    root = sodium.secureRandom(32);
    store = Store();
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final sealed = keys.seal(
        snapshotId: id(2),
        catalogId: id(3),
        documents: [],
      );
      store.files[hex(id(3))] = sealed.catalog;
      store.head = sealed.head;
      oldHead = Uint8List.fromList(sealed.head);
    } finally {
      keys.close();
    }
  });
  tearDown(() => root.dispose());
  Stream<Uint8List> source([int size = 196613]) async* {
    for (var i = 0; i < size; i += 8192) {
      final n = (size - i).clamp(0, 8192);
      yield Uint8List(n)..fillRange(0, n, 7);
    }
  }

  Future<ExperimentalImportedDocument> add({
    Stream<Uint8List>? bytes,
    String? friendly,
    ExperimentalDocumentKind kind = ExperimentalDocumentKind.custom,
    Set<String> people = const {'self'},
    void Function(void Function()? callback)? register,
    Uint8List? reviewedHead,
  }) => importExperimentalDocument(
    sodium: sodium,
    rootKey: root,
    vaultId: id(1),
    store: store,
    plaintext: bytes ?? source(),
    sourceDisplayName: 'generated-scan.pdf',
    friendlyName: friendly,
    kind: kind,
    personIds: people,
    knownPeople: {'self', 'family'},
    registerKeyRevocation: register ?? (_) {},
    now: () => DateTime.utc(2026, 11, 10, 12),
    reviewedHead: reviewedHead,
  );
  test('changed reviewed head rejects before reading source or installing ciphertext', () async {
    final reviewed = Uint8List.fromList(store.head!);
    await add(bytes: source(1));
    final current = Uint8List.fromList(store.head!), installs = store.installs;
    var consumed = false;
    Stream<Uint8List> delayed() async* {
      consumed = true;
      yield Uint8List.fromList([7]);
    }

    await expectLater(
      add(bytes: delayed(), reviewedHead: reviewed),
      throwsStateError,
    );
    expect(consumed, isFalse);
    expect(store.installs, installs);
    expect(store.head, current);
  });
  test('imports streamed bytes with friendly name, UTC time and authenticated owners', () async {
    final first = await add(
      friendly: 'Shared policy',
      kind: ExperimentalDocumentKind.insurance,
      people: {'self', 'family'},
    );
    final second = await add(bytes: source(1));
    expect(store.commits, 2);
    expect(first.name, 'Shared policy');
    expect(first.createdAtUtc, DateTime.utc(2026, 11, 10, 12));
    expect(first.plaintextBytes, 196613);
    expect(second.name, 'generated-scan.pdf');
    expect(first.documentId, isNot(second.documentId));
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(1),
    );
    try {
      final head = keys.openHead(store.head!);
      final opened = keys.openCatalog(head, store.files[hex(head.catalogId)]!);
      final docs = keys.documents(opened);
      expect(docs.length, 2);
      expect(docs.first.personIds, {'self', 'family'});
      final sinks = <VerifySink>[];
      final proof = await keys.verifyAll(
        opened,
        readCiphertext: store.readObject,
        createQuarantine: () {
          final sink = VerifySink();
          sinks.add(sink);
          return sink;
        },
      );
      expect(keys.headForCommit(proof, store.head!), store.head);
      expect(sinks.map((s) => s.seen).reduce((a, b) => a + b), 196614);
      expect(store.files.containsKey(hex(id(3))), isTrue);
    } finally {
      keys.close();
    }
  });
  test(
    'invalid owner/type and missing wallet reject before source consumption',
    () async {
      var read = false;
      Stream<Uint8List> input() async* {
        read = true;
        yield Uint8List(1);
      }

      await expectLater(
        add(bytes: input(), people: {'unknown'}),
        throwsStateError,
      );
      await expectLater(
        add(
          bytes: input(),
          kind: ExperimentalDocumentKind.creditCardPlaceholder,
        ),
        throwsStateError,
      );
      await expectLater(
        add(
          bytes: input(),
          kind: ExperimentalDocumentKind.passport,
          people: {'self', 'family'},
        ),
        throwsArgumentError,
      );
      store.head = null;
      await expectLater(add(bytes: input()), throwsStateError);
      expect(read, isFalse);
      expect(store.installs, 0);
      expect(store.commits, 0);
    },
  );
  test(
    'source failure/empty/oversized chunks retain old committed state',
    () async {
      Stream<Uint8List> interrupted() async* {
        yield Uint8List(65536);
        throw StateError('Generated source interrupted');
      }

      for (final stream in [
        interrupted(),
        const Stream<Uint8List>.empty(),
        Stream.value(Uint8List(65537)),
      ]) {
        await expectLater(add(bytes: stream), throwsA(anything));
        expect(store.head, oldHead);
        expect(store.commits, 0);
      }
      expect(store.files.containsKey(hex(id(3))), isTrue);
    },
  );
  test('corrupt installed ciphertext never publishes', () async {
    store.corrupt = true;
    await expectLater(add(), throwsA(anything));
    expect(store.head, oldHead);
    expect(store.commits, 0);
  });
  test(
    'native revocation disposes operation and preserves the prior listener',
    () async {
      var previousCalls = 0;
      void previous() => previousCalls++;
      store.onRevoked = previous;
      store.revokeDuringWrite = true;
      var cleared = false;
      await expectLater(
        add(
          register: (callback) {
            if (callback == null) cleared = true;
          },
        ),
        throwsStateError,
      );
      expect(previousCalls, 1);
      expect(identical(store.onRevoked, previous), isTrue);
      expect(cleared, isTrue);
      expect(store.head, oldHead);
      expect(store.commits, 0);
    },
  );
  test(
    'ambiguous publication retains a recoverable new document without retry',
    () async {
      store.failAfterCommit = true;
      await expectLater(
        add(),
        throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
      );
      expect(store.commits, 1);
      final keys = ExperimentalWalletCatalogSession.open(
        sodium: sodium,
        rootKey: root,
        vaultId: id(1),
      );
      try {
        final head = keys.openHead(store.head!);
        final opened = keys.openCatalog(
          head,
          store.files[hex(head.catalogId)]!,
        );
        expect(keys.documents(opened).single.name, 'generated-scan.pdf');
      } finally {
        keys.close();
      }
    },
  );
}
