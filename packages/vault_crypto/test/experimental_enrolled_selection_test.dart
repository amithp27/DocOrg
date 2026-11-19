import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_crypto/experimental_device_enrollment.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_adoption.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_append_import_test.dart' show BoundarySodium, BoundaryKey;
import 'experimental_enrolled_adoption_test.dart'
    show SourcePort, SourceStore, MigrationPair, TargetPort;
import 'support/enrollment_memory_port.dart';
import 'support/paged_snapshot_fixture.dart';

SecureKey real(SecureKey key) => key is BoundaryKey ? key.fault.delegate : key;

final class SelectionKdf implements Kdf {
  SelectionKdf(this.inner);
  final Kdf inner;
  final keys = <BoundaryKey>[];
  bool failClose = false;
  @override
  SecureKey deriveFromKey({
    required SecureKey masterKey,
    required String context,
    required BigInt subkeyId,
    required int subkeyLen,
  }) {
    final key = inner.deriveFromKey(
      masterKey: real(masterKey),
      context: context,
      subkeyId: subkeyId,
      subkeyLen: subkeyLen,
    );
    if (context != 'DSSELC01') return key;
    final observed = BoundaryKey(key, context);
    observed.fault.failClose = failClose;
    keys.add(observed);
    return observed;
  }

  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected selection KDF');
}

final class SelectionAuth implements Auth {
  SelectionAuth(this.inner);
  final Auth inner;
  @override
  int get bytes => inner.bytes;
  @override
  int get keyBytes => inner.keyBytes;
  @override
  SecureKey keygen() => inner.keygen();
  @override
  Uint8List call({required Uint8List message, required SecureKey key}) =>
      inner(message: message, key: real(key));
  @override
  bool verify({
    required Uint8List tag,
    required Uint8List message,
    required SecureKey key,
  }) => inner.verify(tag: tag, message: message, key: real(key));
}

final class SelectionCrypto implements CryptoSumo {
  SelectionCrypto(this.tracked, SodiumSumo sdk)
    : kdf = SelectionKdf(sdk.crypto.kdf),
      auth = SelectionAuth(sdk.crypto.auth);
  final BoundarySodium tracked;
  @override
  final SelectionKdf kdf;
  @override
  final Auth auth;
  @override
  Aead get aeadXChaCha20Poly1305IETF =>
      tracked.crypto.aeadXChaCha20Poly1305IETF;
  @override
  GenericHash get genericHash => tracked.crypto.genericHash;
  @override
  SecretStream get secretStream => tracked.crypto.secretStream;
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected selection crypto');
}

final class SelectionSdk implements SodiumSumo {
  SelectionSdk(SodiumSumo sdk) : tracked = BoundarySodium(sdk) {
    crypto = SelectionCrypto(tracked, sdk);
  }
  final BoundarySodium tracked;
  @override
  late final SelectionCrypto crypto;
  @override
  Randombytes get randombytes => tracked.randombytes;
  @override
  bool memcmp(Uint8List a, Uint8List b) => tracked.memcmp(a, b);
  @override
  SecureKey secureCopy(Uint8List bytes) => tracked.secureCopy(bytes);
  @override
  SecureKey secureRandom(int n) => tracked.secureRandom(n);
  @override
  dynamic noSuchMethod(Invocation i) =>
      throw StateError('Unexpected selection SDK');
}

Uint8List sha(Uint8List bytes) =>
    Uint8List.fromList(crypto.sha256.convert(bytes).bytes);
Uint8List wrapper(Uint8List key) => Uint8List(100)
  ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
  ..setRange(8, 24, pagedId(1))
  ..setRange(24, 40, key);

void main() {
  late SodiumSumo sodium;
  late SelectionSdk sdk;
  late MemoryPort memory;
  late SourcePort port;
  late List<String> events;
  late Uint8List raw;
  late ExperimentalAdoptionRawState retained;
  ExperimentalEnrolledWalletSession? session;
  ExperimentalOpeningWalletCleanup? opening;
  bool missing = false, failClose = false;
  int reads = 0, closes = 0;
  void Function()? registered;
  Completer<ExperimentalAdoptionRawState>? pendingGuard;
  Completer<void>? guardEntered;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    events = [];
    port = SourcePort(memory, events);
    sdk = SelectionSdk(sodium);
    session = null;
    opening = null;
    missing = false;
    failClose = false;
    reads = 0;
    closes = 0;
    registered = null;
    pendingGuard = null;
    guardEntered = null;
    final root = sodium.secureCopy(memory.root!);
    try {
      final oldRecord = ExperimentalDeviceEnrollment.seal(
        sodium: sodium,
        rootKey: root,
        vaultId: pagedId(1),
        enrollmentId: pagedId(50),
        keyId: pagedId(52),
        storeId: pagedId(51),
        wrappedRoot: wrapper(pagedId(52)),
        createdAtUtc: DateTime.utc(2026),
      );
      retained = ExperimentalAdoptionRawState(oldRecord, memory.data!.head!);
      raw = ExperimentalWalletSelection.seal(
        sodium: sodium,
        rootKey: root,
        record: ExperimentalWalletSelectionRecord(
          operationId: pagedId(99),
          predecessorSha256: Uint8List(32),
          kind: ExperimentalWalletSelectionKind.migrate,
          createdAtUtc: DateTime.utc(2026),
          target: ExperimentalWalletSelectionTarget(
            locator: pagedId(2),
            vaultId: pagedId(1),
            storeId: pagedId(4),
            enrollmentSha256: sha(memory.record!),
          ),
          guards: [
            ExperimentalWalletSelectionGuard(
              locator: pagedId(50),
              storeId: pagedId(51),
              enrollmentSha256: sha(oldRecord),
              reviewedHeadSha256: sha(retained.head),
            ),
          ],
        ),
        checkActive: () {},
      );
    } finally {
      root.dispose();
    }
  });
  tearDown(() async {
    failClose = false;
    if (port.opened != null) port.opened!.failClose = false;
    sdk.crypto.kdf.failClose = false;
    for (final key in sdk.crypto.kdf.keys) key.fault.failClose = false;
    final pending = pendingGuard;
    if (pending != null && !pending.isCompleted) pending.complete(retained);
    if (opening != null) await opening!.close();
    if (session != null) await session!.close();
    memory.dispose();
  });
  ExperimentalEnrolledSelectionGuard bundle({Uint8List? bytes}) =>
      ExperimentalEnrolledSelectionGuard(
        selection: bytes ?? raw,
        readGuard: (guard) async {
          reads++;
          events.add('guardRead');
          expect(registered, isNotNull);
          expect(sdk.tracked.root, isNotNull);
          expect(guard.locator, pagedId(50));
          guardEntered?.complete();
          if (missing) throw StateError('Missing retained source');
          if (pendingGuard != null) return pendingGuard!.future;
          return retained;
        },
        closeMetadataCallbacks: () async {
          closes++;
          events.add('metadataClose');
          expect(port.opened == null || port.opened!.ack, isTrue);
          expect(memory.closes, 0);
          expect(sdk.tracked.root?.releases ?? 0, 0);
          if (failClose)
            throw StateError('Retain exact metadata callback owner');
        },
      );
  Future<ExperimentalEnrolledWalletSession> unlock({
    ExperimentalEnrolledSelectionGuard? guard,
    String? locator,
  }) async {
    final result = await ExperimentalEnrolledWalletSession.unlock(
      port: port,
      locator: locator ?? port.enrollmentId!,
      selectionGuard: guard ?? bundle(),
      sodiumOverride: sdk,
      registerKeyRevocation: (callback) => registered = callback,
    );
    session = result;
    return result;
  }

  test('constructor copies1716 raw bytes without IO; MAC binds actual private enrollment and guards recheck each operation', () async {
    final bytes = Uint8List.fromList(raw), guard = bundle(bytes: bytes);
    bytes[bytes.length - 1] ^= 1;
    expect(reads, 0);
    expect(closes, 0);
    final live = await unlock(guard: guard);
    expect(reads, 1);
    expect(sdk.crypto.kdf.keys, hasLength(1));
    expect(sdk.crypto.kdf.keys.single.releases, 1);
    await live.documents();
    await live.documents();
    expect(reads, 3);
    expect(sdk.crypto.kdf.keys, hasLength(1));
    await live.close();
    expect(closes, 1);
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
    expect(
      events.indexOf('sourceClose'),
      lessThan(events.indexOf('metadataClose')),
    );
    expect(
      events.indexOf('metadataClose'),
      lessThan(events.indexOf('sourceRootClose')),
    );
  });
  test(
    'malformed constructor size fails synchronously without ownership IO',
    () {
      expect(() => bundle(bytes: Uint8List(1715)), throwsArgumentError);
      expect(reads, 0);
      expect(closes, 0);
      expect(memory.closes, 0);
    },
  );
  test('bad MAC refuses unlock without ordinary metadata or guard delivery; no null fallback', () async {
    raw[raw.length - 1] ^= 1;
    await expectLater(unlock(), throwsFormatException);
    expect(reads, 0);
    expect(closes, 1);
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
    expect(session, isNull);
  });
  for (final mismatch in ['locator', 'vault', 'store', 'enrollmentHash'])
    test('valid MAC with different target $mismatch binding refuses', () async {
      final root = sodium.secureCopy(memory.root!);
      try {
        raw = ExperimentalWalletSelection.seal(
          sodium: sodium,
          rootKey: root,
          record: ExperimentalWalletSelectionRecord(
            operationId: pagedId(98),
            predecessorSha256: Uint8List(32),
            kind: ExperimentalWalletSelectionKind.create,
            createdAtUtc: DateTime.utc(2026),
            target: ExperimentalWalletSelectionTarget(
              locator: pagedId(mismatch == 'locator' ? 6 : 2),
              vaultId: pagedId(mismatch == 'vault' ? 7 : 1),
              storeId: pagedId(mismatch == 'store' ? 5 : 4),
              enrollmentSha256: mismatch == 'enrollmentHash'
                  ? Uint8List.fromList(List.filled(32, 1))
                  : sha(memory.record!),
            ),
          ),
          checkActive: () {},
        );
      } finally {
        root.dispose();
      }
      await expectLater(unlock(), throwsFormatException);
      expect(reads, 0);
      expect(closes, 1);
      expect(memory.closes, 1);
    });
  test(
    'unsupported selection format cannot fall back to the target enrollment',
    () async {
      raw[4] = 2;
      await expectLater(
        unlock(),
        throwsA(isA<ExperimentalUnsupportedWalletSelectionFormat>()),
      );
      expect(reads, 0);
      expect(sdk.crypto.kdf.keys, isEmpty);
      expect(closes, 1);
      expect(session, isNull);
    },
  );
  test('missing retained source refuses before unlock returns', () async {
    missing = true;
    await expectLater(unlock(), throwsStateError);
    expect(reads, 1);
    expect(closes, 1);
    expect(session, isNull);
  });
  for (final field in ['enrollment', 'head'])
    test('changed $field hash refuses before unlock returns', () async {
      final record = retained.enrollment, head = retained.head;
      if (field == 'enrollment')
        record[222] ^= 1;
      else
        head[128] ^= 1;
      retained = ExperimentalAdoptionRawState(record, head);
      await expectLater(unlock(), throwsStateError);
      expect(session, isNull);
      expect(reads, 1);
      expect(closes, 1);
    });
  test('changed retained source after unlock blocks metadata refresh and locks held session', () async {
    final live = await unlock(),
        old = Uint8List.fromList(memory.data!.head!),
        changed = retained.head;
    changed[128] ^= 1;
    retained = ExperimentalAdoptionRawState(retained.enrollment, changed);
    await expectLater(live.documents(), throwsStateError);
    expect(live.isClosed, isTrue);
    expect(memory.data!.head, old);
    expect(sdk.tracked.root!.releases, 0);
    await live.close();
    expect(closes, 1);
    expect(sdk.tracked.root!.releases, 1);
  });
  test(
    'stale guard blocks mutation before any plaintext source is consumed',
    () async {
      final live = await unlock(), old = Uint8List.fromList(memory.data!.head!);
      missing = true;
      var consumed = false;
      Stream<Uint8List> source() async* {
        consumed = true;
        yield Uint8List.fromList([7]);
      }

      await expectLater(
        live.importDocument(
          plaintext: source(),
          sourceDisplayName: 'Generated.bin',
          kind: ExperimentalDocumentKind.custom,
          personIds: {'self'},
          knownPeople: {'self'},
        ),
        throwsStateError,
      );
      expect(consumed, isFalse);
      expect(memory.data!.head, old);
      expect(live.isClosed, isTrue);
      await live.close();
    },
  );
  test('selection callback close failure retains private R0 and root port until exact owner joins', () async {
    final live = await unlock();
    failClose = true;
    await expectLater(live.close(), throwsStateError);
    expect(port.opened!.ack, isTrue);
    expect(closes, 1);
    expect(sdk.tracked.root!.releases, 0);
    expect(memory.closes, 0);
    expect(registered, isNotNull);
    failClose = false;
    await live.close();
    expect(closes, 2);
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
    expect(registered, isNull);
  });
  test(
    'source close ACK gates metadata owner and global root-port close',
    () async {
      final live = await unlock();
      port.opened!.failClose = true;
      await expectLater(live.close(), throwsStateError);
      expect(port.opened!.ack, isFalse);
      expect(closes, 0);
      expect(sdk.tracked.root!.releases, 0);
      expect(memory.closes, 0);
      port.opened!.failClose = false;
      await live.close();
      expect(closes, 1);
      expect(memory.closes, 1);
    },
  );
  test('failed selection MAC-key disposal stays owned through failed unlock, retry releases each key once', () async {
    sdk.crypto.kdf.failClose = true;
    try {
      await unlock();
      fail('Expected retained MAC-key cleanup');
    } on ExperimentalWalletOpenCleanupRequired catch (error) {
      opening = error.cleanup;
    }
    expect(opening, isNotNull);
    expect(session, isNull);
    expect(sdk.crypto.kdf.keys, hasLength(1));
    final mac = sdk.crypto.kdf.keys.single;
    expect(mac.releases, 0);
    expect(sdk.tracked.root!.releases, 0);
    expect(port.opened!.ack, isTrue);
    expect(closes, 1);
    expect(memory.closes, 0);
    final attempts = mac.fault.closes;
    mac.fault.failClose = false;
    await opening!.close();
    expect(mac.releases, 1);
    expect(mac.fault.closes, attempts + 1);
    expect(sdk.tracked.root!.releases, 1);
    expect(memory.closes, 1);
    expect(closes, 1);
    await opening!.close();
    expect(mac.releases, 1);
    expect(sdk.tracked.root!.releases, 1);
  });
  test('even invalid locator transfers and closes provided metadata owner without clearing unrelated lifecycle', () async {
    var registrations = 0;
    await expectLater(
      ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: 'invalid',
        selectionGuard: bundle(),
        sodiumOverride: sdk,
        registerKeyRevocation: (_) => registrations++,
      ),
      throwsArgumentError,
    );
    expect(reads, 0);
    expect(closes, 1);
    expect(memory.closes, 1);
    expect(port.opened, isNull);
    expect(sdk.tracked.root, isNull);
    expect(registrations, 0);
  });
  test('early opening failure retains callback owner without a session or root until close retry joins', () async {
    failClose = true;
    try {
      await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: 'invalid',
        selectionGuard: bundle(),
        sodiumOverride: sdk,
        registerKeyRevocation: (_) {},
      );
      fail('Expected retained early cleanup');
    } on ExperimentalWalletOpenCleanupRequired catch (error) {
      opening = error.cleanup;
    }
    expect(opening, isNotNull);
    expect(closes, 1);
    expect(memory.closes, 0);
    expect(sdk.tracked.root, isNull);
    expect(port.opened, isNull);
    failClose = false;
    await opening!.close();
    expect(closes, 2);
    expect(memory.closes, 1);
  });
  test('pending guard callback is revoked before late metadata can authorize a mutation', () async {
    final live = await unlock();
    guardEntered = Completer<void>();
    pendingGuard = Completer<ExperimentalAdoptionRawState>();
    final pending = live.documents(),
        assertion = expectLater(pending, throwsStateError);
    await guardEntered!.future;
    await live.close().timeout(const Duration(seconds: 2));
    await assertion;
    expect(live.isClosed, isTrue);
    expect(sdk.tracked.root!.releases, 1);
    pendingGuard!.complete(retained);
    await Future<void>.value();
    expect(memory.closes, 1);
    expect(closes, 1);
  });
  test('selected legacy adoption rechecks guards before fresh-target ownership or reservation', () async {
    final live = await unlock(), target = TargetPort(port, events);
    missing = true;
    var factories = 0;
    final ports = ExperimentalEnrolledAdoptionPorts(
      freshTargetPort: target,
      prepareMigration: (source, fresh) {
        factories++;
        return MigrationPair(source as SourceStore, target, memory, events);
      },
      readSelection: () async => raw,
      readGuard: (_) async => retained,
      readTargetState: (_) async => throw StateError('Not called'),
      reconcileExpectedEnrollment: (_) async => false,
      publishSelection: (_, __) async {},
    );
    await expectLater(
      live.adoptLegacyToPaged(reviewedHead: memory.data!.head!, ports: ports),
      throwsStateError,
    );
    expect(factories, 0);
    expect(target.wraps, 0);
    expect(target.closes, 0);
    expect(memory.closes, 1);
    expect(closes, 1);
  });
  test(
    'null optional bundle keeps existing legacy unlock/read behavior',
    () async {
      final live = await ExperimentalEnrolledWalletSession.unlock(
        port: port,
        locator: port.enrollmentId!,
        sodiumOverride: sdk,
        registerKeyRevocation: (_) {},
      );
      session = live;
      expect((await live.documents()).documents, isEmpty);
      expect(reads, 0);
      expect(closes, 0);
      expect(sdk.crypto.kdf.keys, isEmpty);
    },
  );
}
