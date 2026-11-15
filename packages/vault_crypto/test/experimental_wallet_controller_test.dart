import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';

import 'experimental_synthetic_enrollment_probe_test.dart' show MemoryPort;
import 'experimental_enrolled_wallet_session_test.dart' show PrivateSink;
import 'experimental_original_document_copy_test.dart' show Target;

import 'package:vault_crypto/experimental_original_document_copy.dart';

final class GuardPort implements ExperimentalEnrollmentRootPort {
  GuardPort(this.memory);
  final MemoryPort memory;
  Completer<void>? loadStarted, allowLoad, closeStarted, allowClose;
  bool failClose = false, failAfterCommit = false;
  Object? loadFailure;
  @override
  String? get enrollmentId => memory.enrollmentId;
  @override
  Uint8List? get storeId => memory.storeId;
  @override
  Future<Uint8List> loadEnrollment(String locator) async {
    loadStarted?.complete();
    if (allowLoad != null) await allowLoad!.future;
    if (loadFailure != null) throw loadFailure!;
    return memory.loadEnrollment(locator);
  }

  @override
  Future<void> close() async {
    if (closeStarted?.isCompleted == false) closeStarted!.complete();
    if (allowClose != null) await allowClose!.future;
    if (failClose) throw StateError('Synthetic cleanup failed');
    await memory.close();
  }

  @override
  Future<void> cancel() => memory.cancel();
  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async => CommitStore(
    await memory.openStore(create: create),
    () => failAfterCommit,
  );
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) =>
      memory.wrap(root, vault);
  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) =>
      memory.unwrap(envelope, vault);
  @override
  Future<void> publishEnrollment(Uint8List record) =>
      memory.publishEnrollment(record);
}

final class CommitStore implements ExperimentalSyntheticCiphertextStore {
  CommitStore(this.delegate, this.fail);
  final ExperimentalSyntheticCiphertextStore delegate;
  final bool Function() fail;
  @override
  String get fixtureId => delegate.fixtureId;
  @override
  void Function()? get onRevoked => delegate.onRevoked;
  @override
  set onRevoked(void Function()? callback) {
    delegate.onRevoked = callback;
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) =>
      delegate.installObject(id, ciphertext);
  @override
  Stream<Uint8List> readObject(Uint8List id) => delegate.readObject(id);
  @override
  Future<Uint8List?> readHead() => delegate.readHead();
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    await delegate.commitHead(expected, next);
    if (fail())
      throw ExperimentalCommitOutcomeUnknown(
        StateError('Synthetic lost reply after commit'),
      );
  }

  @override
  Future<void> cancel() => delegate.cancel();
  @override
  Future<void> close() => delegate.close();
}

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController controller;
  final ports = <GuardPort>[];
  setUp(() async {
    memory = MemoryPort();
    ports.clear();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () {
        final port = GuardPort(memory);
        ports.add(port);
        return port;
      },
    );
  });
  tearDown(() async {
    await controller.dispose();
    memory.dispose();
  });
  Future<void> add(String name) => controller.importDocument(
    plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
    sourceDisplayName: 'generated.bin',
    friendlyName: name,
    kind: ExperimentalDocumentKind.custom,
    personIds: {'self'},
    knownPeople: {'self'},
  );
  test(
    'saved custom types are not reinterpreted as translated built-ins',
    () async {
      controller.setDocumentTypeSearchLabels({
        ExperimentalDocumentKind.custom: 'अन्य दस्तावेज़',
      });
      await controller.unlock();
      await controller.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'generated.bin',
        friendlyName: 'Saved custom type',
        customTypeName: 'Insurance',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      controller.setQuery('अन्य दस्तावेज़');
      expect(controller.documents, isEmpty);
      controller.setQuery('Insurance');
      expect(controller.documents.single.customTypeName, 'Insurance');
      expect(controller.documents.single.name, 'Saved custom type');
    },
  );

  test(
    'localized index labels do not write, unwrap or invalidate wallet actions',
    () async {
      await controller.unlock();
      await controller.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'generated.bin',
        friendlyName: 'Generated policy',
        kind: ExperimentalDocumentKind.insurance,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      await add('बीमा'); // Saved name must still participate in the same query.
      final head = Uint8List.fromList(controller.reviewedListing!.head);
      final files = {
        for (final entry in memory.data!.files.entries)
          entry.key: Uint8List.fromList(entry.value),
      };
      final action = controller.beginAction();
      var unwraps = 0, changes = 0;
      memory.onUnwrap = () => unwraps++;
      controller.onChanged = () => changes++;
      final labels = {ExperimentalDocumentKind.insurance: 'बीमा'};
      controller.setDocumentTypeSearchLabels(labels);
      labels[ExperimentalDocumentKind.insurance] = 'Caller changed map';
      expect(changes, 1);
      controller.setDocumentTypeSearchLabels({
        ExperimentalDocumentKind.insurance: 'बीमा',
      });
      expect(changes, 1);
      controller.setQuery('बीमा');
      expect(controller.documents.map((d) => d.name).toSet(), {
        'Generated policy',
        'बीमा',
      });
      expect(controller.isCurrentAction(action), isTrue);
      expect(controller.reviewedListing!.head, head);
      expect(memory.data!.files, files);
      expect(unwraps, 0);
      expect(
        () => controller.setDocumentTypeSearchLabels({
          ExperimentalDocumentKind.insurance: '',
        }),
        throwsArgumentError,
      );
      expect(controller.documents.length, 2);
      controller.setDocumentTypeSearchLabels({});
      expect(controller.documents.single.name, 'बीमा');
      controller.setDocumentTypeSearchLabels({
        ExperimentalDocumentKind.insurance: 'ഇൻഷുറൻസ്',
      });
      await controller.lock();
      expect(controller.documents, isEmpty);
      await controller.unlock();
      controller.setQuery('ഇൻഷുറൻസ്');
      expect(controller.documents.single.name, 'Generated policy');
      controller.setQuery('insurance');
      expect(controller.documents.single.name, 'Generated policy');
      await controller.dispose();
      expect(
        () => controller.setDocumentTypeSearchLabels({}),
        throwsStateError,
      );
    },
  );
  test(
    'indexed type search survives relock and rejects locked queries',
    () async {
      await controller.unlock();
      await controller.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'generated.bin',
        friendlyName: 'Generated record',
        kind: ExperimentalDocumentKind.insurance,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      controller.setQuery('insurance');
      expect(controller.documents.single.name, 'Generated record');
      controller.setQuery('nonexistent');
      expect(controller.documents, isEmpty);
      controller.setQuery('');
      await controller.lock();
      expect(controller.documents, isEmpty);
      expect(() => controller.setQuery('insurance'), throwsStateError);
      await controller.unlock();
      controller.setQuery('insurance');
      expect(controller.documents.length, 1);
    },
  );
  test(
    'rename keeps file identity, ownership, creation time and indexed lookup',
    () async {
      await controller.unlock();
      await add('Old fictional label');
      final before = controller.documents.single,
          head = controller.reviewedListing!.head;
      await controller.renameDocument(
        documentId: before.documentId,
        reviewedHead: head,
        name: '  New fictional label  ',
        action: controller.beginAction(),
      );
      final renamed = controller.documents.single;
      expect(renamed.documentId, before.documentId);
      expect(renamed.payloadIds, before.payloadIds);
      expect(renamed.personIds, before.personIds);
      expect(renamed.createdAtUtc, before.createdAtUtc);
      controller.setQuery('old fictional');
      expect(controller.documents, isEmpty);
      controller.setQuery('new fictional');
      expect(controller.documents.single.name, 'New fictional label');
      await controller.lock();
      await controller.unlock();
      expect(controller.documents.single.name, 'New fictional label');
      await expectLater(
        controller.renameDocument(
          documentId: before.documentId,
          reviewedHead: head,
          name: 'Stale replacement',
          action: controller.beginAction(),
        ),
        throwsStateError,
      );
      await controller.unlock();
      expect(controller.documents.single.name, 'New fictional label');
    },
  );
  test('family filter uses stable ownership and combines with dynamic search and sort', () async {
    await controller.unlock();
    await controller.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Anaya Example'),
        ],
      ),
      reviewedHead: controller.reviewedListing!.head,
      action: controller.beginAction(),
    );
    for (final entry in [
      ('My record', {'self'}),
      ('Family record', {'family'}),
      ('Shared policy', {'self', 'family'}),
    ]) {
      await controller.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: entry.$1,
        kind: ExperimentalDocumentKind.insurance,
        personIds: entry.$2,
        knownPeople: {'self', 'family'},
      );
    }
    controller.setPersonFilter('family');
    expect(
      controller.documents.map((d) => d.name),
      unorderedEquals(['Family record', 'Shared policy']),
    );
    controller.setQuery('policy');
    expect(controller.documents.single.name, 'Shared policy');
    controller.setQuery('Anaya');
    expect(controller.documents.length, 2);
    controller.setNewestFirst(false);
    expect(controller.personFilter, 'family');
    expect(() => controller.setPersonFilter('unknown'), throwsArgumentError);
    expect(controller.personFilter, 'family');
    controller.setQuery('');
    controller.setPersonFilter('self');
    expect(
      controller.documents.map((d) => d.name),
      unorderedEquals(['My record', 'Shared policy']),
    );
    await controller.lock();
    expect(controller.personFilter, isNull);
    expect(controller.query, isEmpty);
    expect(controller.documents, isEmpty);
    await controller.unlock();
    expect(controller.documents.length, 3);
  });
  test('different family IDs with the same display name never mix a selected member filter', () async {
    await controller.unlock();
    await controller.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(),
        members: [
          ExperimentalFamilyMember(id: 'a', name: 'Same name'),
          ExperimentalFamilyMember(id: 'b', name: 'Same name'),
        ],
      ),
      reviewedHead: controller.reviewedListing!.head,
      action: controller.beginAction(),
    );
    for (final person in ['a', 'b']) {
      await controller.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1])),
        sourceDisplayName: 'Record $person',
        kind: ExperimentalDocumentKind.custom,
        personIds: {person},
        knownPeople: {'self', 'a', 'b'},
      );
    }
    controller.setQuery('Same name');
    expect(controller.documents.length, 2);
    controller.setPersonFilter('a');
    expect(controller.documents.single.name, 'Record a');
    controller.setPersonFilter('b');
    expect(controller.documents.single.name, 'Record b');
    controller.setPersonFilter(null);
    expect(controller.documents.length, 2);
  });
  test('original copy snapshots review and refreshes without modifying stored documents', () async {
    await controller.unlock();
    await add('Generated original');
    final before = controller.documents.single, target = Target();
    final doc = before.documentId,
        payload = before.payloadIds.single,
        head = controller.reviewedListing!.head;
    final result = controller.copyOriginalDocument(
      documentId: doc,
      payloadId: payload,
      reviewedHead: head,
      action: controller.beginAction(),
      target: target,
    );
    doc.fillRange(0, doc.length, 0);
    payload.fillRange(0, payload.length, 0);
    head.fillRange(0, head.length, 0);
    expect((await result).bytes, 3);
    expect(target.bytes, [1, 2, 3]);
    expect(target.closes, 1);
    expect(controller.documents.single.documentId, before.documentId);
    expect(controller.documents.single.payloadIds, before.payloadIds);
    expect(controller.phase, ExperimentalWalletPhase.ready);
  });
  test(
    'old original-copy action refuses before touching the selected target',
    () async {
      await controller.unlock();
      await add('Generated original');
      final before = controller.documents.single,
          head = controller.reviewedListing!.head,
          action = controller.beginAction();
      await controller.lock();
      await controller.unlock();
      final target = Target();
      expect(
        () => controller.copyOriginalDocument(
          documentId: before.documentId,
          payloadId: before.payloadIds.single,
          reviewedHead: head,
          action: action,
          target: target,
        ),
        throwsStateError,
      );
      expect(target.opens, 0);
      expect(target.closes, 0);
    },
  );
  test('locking original copy interrupts held output before joining session cleanup', () async {
    await controller.unlock();
    await add('Generated original');
    final doc = controller.documents.single;
    final target = Target()
      ..hold = 'append'
      ..entered = Completer<void>()
      ..allow = Completer<void>();
    final result = controller.copyOriginalDocument(
      documentId: doc.documentId,
      payloadId: doc.payloadIds.single,
      reviewedHead: controller.reviewedListing!.head,
      action: controller.beginAction(),
      target: target,
    );
    final rejected = expectLater(
      result,
      throwsA(
        isA<ExperimentalOriginalCopyFailure>().having(
          (e) => e.writeAttempted,
          'partial output',
          true,
        ),
      ),
    );
    await target.entered!.future;
    await controller.lock().timeout(const Duration(seconds: 3));
    await rejected;
    expect(target.interrupts, greaterThanOrEqualTo(1));
    expect(target.closes, 1);
    expect(controller.documents, isEmpty);
    await controller.unlock();
    expect(controller.documents.single.documentId, doc.documentId);
  });
  test(
    'late ready observer lock preserves verified original-copy uncertainty',
    () async {
      await controller.unlock();
      await add('Generated original');
      final doc = controller.documents.single, target = Target();
      Future<void>? locked;
      controller.onChanged = () {
        if (controller.phase == ExperimentalWalletPhase.ready && locked == null)
          locked = controller.lock();
      };
      final result = controller.copyOriginalDocument(
        documentId: doc.documentId,
        payloadId: doc.payloadIds.single,
        reviewedHead: controller.reviewedListing!.head,
        action: controller.beginAction(),
        target: target,
      );
      await expectLater(
        result,
        throwsA(
          isA<ExperimentalOriginalCopyFailure>()
              .having((e) => e.writeAttempted, 'external original', true)
              .having(
                (e) => e.readbackVerified,
                'verified before relock',
                true,
              ),
        ),
      );
      await locked;
      expect(target.bytes, [1, 2, 3]);
      expect(target.closes, 1);
      expect(controller.phase, ExperimentalWalletPhase.locked);
    },
  );
  test('original readback mismatch locks controller and preserves catalog for next unlock', () async {
    await controller.unlock();
    await add('Generated original');
    final doc = controller.documents.single,
        target = Target()..corrupt = 'changed';
    final result = controller.copyOriginalDocument(
      documentId: doc.documentId,
      payloadId: doc.payloadIds.single,
      reviewedHead: controller.reviewedListing!.head,
      action: controller.beginAction(),
      target: target,
    );
    await expectLater(
      result,
      throwsA(
        isA<ExperimentalOriginalCopyFailure>().having(
          (e) => e.readbackVerified,
          'not matched',
          false,
        ),
      ),
    );
    await controller.lock();
    await controller.unlock();
    expect(controller.documents.single.documentId, doc.documentId);
  });
  test('replacement snapshots caller-owned review bytes and refreshes the same document', () async {
    await controller.unlock();
    await add('Generated original');
    final before = controller.documents.single;
    final document = before.documentId,
        payload = before.payloadIds.single,
        head = controller.reviewedListing!.head;
    final task = controller.replaceDocumentAsset(
      plaintext: Stream.value(Uint8List.fromList([42, 43, 44])),
      documentId: document,
      payloadId: payload,
      reviewedHead: head,
      action: controller.beginAction(),
    );
    document.fillRange(0, document.length, 0);
    payload.fillRange(0, payload.length, 0);
    head.fillRange(0, head.length, 0);
    await task;
    final after = controller.documents.single;
    expect(after.documentId, before.documentId);
    expect(after.payloadIds.single, isNot(before.payloadIds.single));
    expect(after.name, before.name);
    expect(after.createdAtUtc, before.createdAtUtc);
    await controller.lock();
    await controller.unlock();
    expect(
      controller.documents.single.payloadIds.single,
      after.payloadIds.single,
    );
  });
  test('revoked replacement action cannot consume an input', () async {
    await controller.unlock();
    await add('Generated original');
    final before = controller.documents.single,
        action = controller.beginAction(),
        head = controller.reviewedListing!.head;
    await controller.lock();
    var reads = 0;
    Stream<Uint8List> input() async* {
      reads++;
      yield Uint8List.fromList([42]);
    }

    expect(
      () => controller.replaceDocumentAsset(
        plaintext: input(),
        documentId: before.documentId,
        payloadId: before.payloadIds.single,
        reviewedHead: head,
        action: action,
      ),
      throwsStateError,
    );
    expect(reads, 0);
  });
  test('encrypted household reopens and family-name search follows stable document links', () async {
    await controller.unlock();
    final private = ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(preferredName: 'Fictional owner'),
      members: [
        ExperimentalFamilyMember(id: 'family', name: 'Fictional family name'),
      ],
    );
    await controller.updateHousehold(
      household: private,
      reviewedHead: controller.reviewedListing!.head,
      action: controller.beginAction(),
    );
    await controller.importDocument(
      plaintext: Stream.value(Uint8List.fromList([7])),
      sourceDisplayName: 'generated.bin',
      friendlyName: 'Generated policy',
      kind: ExperimentalDocumentKind.insurance,
      personIds: {'self', 'family'},
      knownPeople: private.personIds,
    );
    controller.setQuery('family name');
    expect(controller.documents.length, 1);
    final oldAction = controller.beginAction(),
        head = controller.reviewedListing!.head;
    await controller.lock();
    expect(controller.reviewedListing, isNull);
    expect(controller.documents, isEmpty);
    await controller.unlock();
    expect(
      controller.reviewedListing!.household!.profile.preferredName,
      'Fictional owner',
    );
    expect(
      () => controller.updateHousehold(
        household: private,
        reviewedHead: head,
        action: oldAction,
      ),
      throwsStateError,
    );
    controller.setQuery('family name');
    expect(controller.documents.single.name, 'Generated policy');
    final changed = private.rename(
      ExperimentalFamilyMember(
        id: 'family',
        name: 'Renamed fictional relative',
      ),
    );
    await controller.updateHousehold(
      household: changed,
      reviewedHead: controller.reviewedListing!.head,
      action: controller.beginAction(),
    );
    expect(controller.documents, isEmpty);
    controller.setQuery('Renamed fictional');
    expect(controller.documents.length, 1);
  });
  test('old action cannot save delete or view after lock/reunlock even if the head is unchanged', () async {
    await controller.unlock();
    await add('Keep this generated record');
    final reviewed = controller.reviewedListing!,
        document = controller.documents.single,
        action = controller.beginAction();
    await controller.lock();
    await controller.unlock();
    final before = Uint8List.fromList(memory.data!.head!);
    var createdView = false;
    expect(
      () => controller.stagePrivateDocument(
        documentId: document.documentId,
        payloadId: document.payloadIds.single,
        reviewedHead: reviewed.head,
        action: action,
        createQuarantine: () {
          createdView = true;
          return PrivateSink();
        },
      ),
      throwsStateError,
    );
    expect(createdView, isFalse);
    var consumed = false;
    Stream<Uint8List> input() async* {
      consumed = true;
      yield Uint8List(1);
    }

    expect(
      () => controller.importDocument(
        action: action,
        plaintext: input(),
        sourceDisplayName: 'generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      ),
      throwsStateError,
    );
    expect(
      () => controller.deleteDocument(
        action: action,
        documentId: document.documentId,
        reviewedHead: reviewed.head,
      ),
      throwsStateError,
    );
    expect(consumed, isFalse);
    expect(memory.data!.head, before);
    expect(controller.phase, ExperimentalWalletPhase.ready);
  });
  test(
    'a captured action remains valid inside its one in-flight import',
    () async {
      await controller.unlock();
      final action = controller.beginAction();
      var checked = false;
      Stream<Uint8List> input() async* {
        controller.requireAction(action);
        checked = true;
        yield Uint8List(3);
      }

      await controller.importDocument(
        action: action,
        plaintext: input(),
        sourceDisplayName: 'generated.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self'},
      );
      expect(checked, isTrue);
      expect(controller.documents.length, 1);
    },
  );
  test('controller drives persisted list search import and reviewed deletion without exposing keys', () async {
    await controller.unlock();
    expect(controller.phase, ExperimentalWalletPhase.ready);
    expect(controller.documents, isEmpty);
    await add('Generated Alpha');
    await add('Generated Beta');
    expect(controller.documents.length, 2);
    controller.setQuery('ALPHA');
    expect(controller.documents.single.name, 'Generated Alpha');
    final doc = controller.documents.single,
        reviewed = controller.reviewedListing!;
    controller.setNewestFirst(false);
    await controller.deleteDocument(
      documentId: doc.documentId,
      reviewedHead: reviewed.head,
    );
    expect(controller.documents, isEmpty);
    final closing = controller.lock();
    expect(controller.documents, isEmpty);
    expect(controller.reviewedListing, isNull);
    expect(controller.query, isEmpty);
    await closing;
    await controller.unlock();
    expect(controller.documents.single.name, 'Generated Beta');
    expect(memory.wraps, 1);
  });
  test('replacement unlock waits for native close and never shares lifecycle ownership', () async {
    await controller.unlock();
    final old = ports.single;
    old.closeStarted = Completer<void>();
    old.allowClose = Completer<void>();
    final closing = controller.lock();
    await old.closeStarted!.future;
    final next = controller.unlock();
    await Future<void>.delayed(Duration.zero);
    expect(ports.length, 1);
    expect(controller.documents, isEmpty);
    old.allowClose!.complete();
    await closing;
    await next;
    expect(ports.length, 2);
    expect(controller.phase, ExperimentalWalletPhase.ready);
  });
  test('background during unlock rejects its late result before a replacement can open', () async {
    // Gate only the first factory's load; no real system prompt is involved.
    final first = GuardPort(memory)
      ..loadStarted = Completer<void>()
      ..allowLoad = Completer<void>();
    await controller.dispose();
    controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () {
        final port = ports.isEmpty ? first : GuardPort(memory);
        ports.add(port);
        return port;
      },
    );
    final failed = expectLater(controller.unlock(), throwsStateError);
    await first.loadStarted!.future;
    final closing = controller.lock(), replacement = controller.unlock();
    await Future<void>.delayed(Duration.zero);
    expect(controller.phase, ExperimentalWalletPhase.locking);
    expect(ports.length, 1);
    first.allowLoad!.complete();
    await failed;
    await closing;
    await replacement;
    expect(ports.length, 2);
    expect(controller.phase, ExperimentalWalletPhase.ready);
    expect(memory.wraps, 1);
  });
  test(
    'failed cleanup blocks new unlock until explicit release retry succeeds',
    () async {
      await controller.unlock();
      ports.single.failClose = true;
      await expectLater(controller.lock(), throwsStateError);
      expect(controller.phase, ExperimentalWalletPhase.blocked);
      expect(controller.problem, ExperimentalWalletProblem.cleanupFailed);
      expect(controller.documents, isEmpty);
      await expectLater(controller.unlock(), throwsStateError);
      expect(ports.length, 1);
      ports.single.failClose = false;
      await controller.lock();
      await controller.unlock();
      expect(ports.length, 2);
      expect(memory.wraps, 1);
    },
  );
  test(
    'lock interrupts owned source and joins stale import without publishing it',
    () async {
      await controller.unlock();
      final before = Uint8List.fromList(memory.data!.head!);
      final started = Completer<void>(), release = Completer<void>();
      var sourceCancelled = false;
      Stream<Uint8List> source() async* {
        started.complete();
        yield Uint8List(65536);
        await release.future;
        yield Uint8List(1);
      }

      final failed = expectLater(
        controller.importDocument(
          plaintext: source(),
          sourceDisplayName: 'generated.bin',
          kind: ExperimentalDocumentKind.custom,
          personIds: {'self'},
          knownPeople: {'self'},
          cancelSource: () async {
            sourceCancelled = true;
            release.complete();
          },
        ),
        throwsStateError,
      );
      await started.future;
      final closing = controller.lock();
      expect(controller.documents, isEmpty);
      expect(controller.reviewedListing, isNull);
      await closing;
      await failed;
      expect(sourceCancelled, isTrue);
      expect(memory.data!.head, before);
      await controller.unlock();
      expect(controller.documents, isEmpty);
    },
  );
  test('stale delete confirmation locks for reconciliation and preserves both saved documents', () async {
    await controller.unlock();
    await add('First');
    final reviewed = controller.reviewedListing!,
        id = controller.documents.single.documentId;
    await add('Second');
    final before = Uint8List.fromList(memory.data!.head!);
    await expectLater(
      controller.deleteDocument(documentId: id, reviewedHead: reviewed.head),
      throwsStateError,
    );
    await controller.lock();
    expect(memory.data!.head, before);
    await controller.unlock();
    expect(controller.documents.length, 2);
  });
  test(
    'failed source cancellation stays owned through explicit cleanup retry',
    () async {
      await controller.unlock();
      final started = Completer<void>(), release = Completer<void>();
      var attempts = 0;
      Stream<Uint8List> source() async* {
        started.complete();
        yield Uint8List(65536);
        await release.future;
        yield Uint8List(1);
      }

      final failed = expectLater(
        controller.importDocument(
          plaintext: source(),
          sourceDisplayName: 'generated.bin',
          kind: ExperimentalDocumentKind.custom,
          personIds: {'self'},
          knownPeople: {'self'},
          cancelSource: () async {
            attempts++;
            if (!release.isCompleted) release.complete();
            if (attempts == 1)
              throw StateError('Synthetic source release failed');
          },
        ),
        throwsStateError,
      );
      await started.future;
      await expectLater(controller.lock(), throwsStateError);
      await failed;
      expect(controller.phase, ExperimentalWalletPhase.blocked);
      await expectLater(controller.unlock(), throwsStateError);
      await controller.lock();
      expect(attempts, 2);
      await controller.unlock();
      expect(controller.documents, isEmpty);
    },
  );
  test('uncertain publication reports reconciliation even when session revokes before the UI catch', () async {
    await controller.unlock();
    ports.single.failAfterCommit = true;
    await expectLater(
      add('Retained after lost reply'),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    await controller.lock();
    expect(controller.problem, ExperimentalWalletProblem.operationFailed);
    expect(controller.documents, isEmpty);
    await controller.unlock();
    expect(controller.documents.single.name, 'Retained after lost reply');
    expect(memory.wraps, 1);
  });
  test('observer failure cannot prevent synchronous metadata clearing and native release', () async {
    await controller.unlock();
    await add('Private generated title');
    controller.onChanged = () =>
        throw StateError('Synthetic rendering failure');
    final closing = controller.lock();
    expect(controller.documents, isEmpty);
    expect(controller.reviewedListing, isNull);
    await closing;
    expect(controller.phase, ExperimentalWalletPhase.locked);
    expect(memory.closes, greaterThan(0));
  });
  test('dispose cancels pending unlock and prevents a late session or future reuse', () async {
    final first = GuardPort(memory)
      ..loadStarted = Completer<void>()
      ..allowLoad = Completer<void>();
    await controller.dispose();
    controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => first,
    );
    final failed = expectLater(controller.unlock(), throwsStateError);
    await first.loadStarted!.future;
    final disposed = controller.dispose();
    expect(controller.documents, isEmpty);
    expect(controller.isDisposed, isTrue);
    first.allowLoad!.complete();
    await failed;
    await disposed;
    await expectLater(controller.unlock(), throwsStateError);
  });

  test('late unsupported-format error after independent lock cannot replace the current generation problem', () async {
    await controller.dispose();
    final port = GuardPort(memory)
      ..loadStarted = Completer<void>()
      ..allowLoad = Completer<void>()
      ..loadFailure = const ExperimentalUnsupportedStorageFormat(
        ExperimentalStorageComponent.enrollment,
      );
    controller = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => port,
    );
    final before = Uint8List.fromList(memory.data!.head!),
        files = Map.of(memory.data!.files);
    final opening = controller.unlock();
    final rejected = expectLater(
      opening,
      throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
    );
    await port.loadStarted!.future;
    final closing = controller.lock();
    port.allowLoad!.complete();
    await rejected;
    await closing;
    expect(controller.phase, ExperimentalWalletPhase.locked);
    expect(
      controller.problem,
      isNot(ExperimentalWalletProblem.unsupportedFormat),
    );
    expect(controller.documents, isEmpty);
    expect(memory.data!.head, before);
    expect(memory.data!.files, files);
    expect(memory.wraps, 1);
  });
  test('failed transient revocation stays owned and blocks unlock until explicit retry', () async {
    await controller.unlock();
    var fail = true, calls = 0;
    controller.registerTransientRevocation(() {
      calls++;
      if (fail) throw StateError('Generated cleanup failure');
    });
    await expectLater(controller.lock(), throwsStateError);
    expect(controller.phase, ExperimentalWalletPhase.blocked);
    expect(controller.reviewedListing, isNull);
    await expectLater(controller.unlock(), throwsStateError);
    expect(calls, 1);
    fail = false;
    await controller.lock();
    expect(calls, 2);
    expect(controller.phase, ExperimentalWalletPhase.locked);
    await controller.unlock();
    expect(controller.phase, ExperimentalWalletPhase.ready);
  });
  test('waitForIdle joins existing work without unlocking or starting a second operation', () async {
    await expectLater(controller.waitForIdle(), throwsStateError);
    expect(controller.phase, ExperimentalWalletPhase.locked);
    await controller.unlock();
    final started = Completer<void>(), release = Completer<void>();
    Stream<Uint8List> source() async* {
      started.complete();
      await release.future;
      yield Uint8List.fromList([7, 8, 9]);
    }

    final work = controller.importDocument(
      plaintext: source(),
      sourceDisplayName: 'generated.bin',
      kind: ExperimentalDocumentKind.insurance,
      personIds: {'self'},
      knownPeople: {'self'},
    );
    await started.future;
    var idle = false;
    final joined = controller.waitForIdle().then((_) => idle = true);
    await Future<void>.delayed(Duration.zero);
    expect(idle, isFalse);
    expect(controller.phase, ExperimentalWalletPhase.working);
    release.complete();
    await work;
    await joined;
    expect(idle, isTrue);
    expect(controller.documents.length, 1);
    expect(controller.phase, ExperimentalWalletPhase.ready);
    await controller.lock();
    await expectLater(controller.waitForIdle(), throwsStateError);
  });
}
