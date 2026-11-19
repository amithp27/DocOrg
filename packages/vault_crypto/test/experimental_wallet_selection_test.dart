import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

import 'experimental_verified_stream_replay_test.dart' show FaultKey;

Uint8List id(int n) => Uint8List(16)..[15] = n;
Uint8List bytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
const enrollmentHash =
    'fe9ce139a51dbebc0188abc4d6e484948a074abda83331099264ab2a59025b97';
const predecessorHash =
    '414804bf97c4a6e4d92838c8f920f02cf2154c5e51547bb1c60678be2d3744cc';
const macKey =
    '6608ccc77d15b1e94b1650306a27f7c70cf7edd414d6f6363c50c29c2bdb32d3';
const createTag =
    '3905d855605f6b5626ecfa34fd7a72bb06b203b807d0f2d7f2fdb65c634fedb0';
const guardHex =
    '0000000000000000000000000000000500000000000000000000000000000006'
    'f2629b4601a5c457a12bac9a1bfff7d74f78ac665d17080c73b468a1714d4d2a'
    '2604fc81df83116916fd88823b77d69f4a2c05ca23535a341a8427a3b43997c1';
const prefixHex =
    '4453575301010100010000000006474846222240'
    '00000000000000000000000000000001'
    '0000000000000000000000000000000000000000000000000000000000000000'
    '00000000000000000000000000000002'
    '00000000000000000000000000000003'
    '00000000000000000000000000000004'
    'fe9ce139a51dbebc0188abc4d6e484948a074abda83331099264ab2a59025b97';

ExperimentalWalletSelectionTarget target({
  int locator = 2,
  int vault = 3,
  int store = 4,
  Uint8List? digest,
}) => ExperimentalWalletSelectionTarget(
  locator: id(locator),
  vaultId: id(vault),
  storeId: id(store),
  enrollmentSha256: digest ?? bytes(enrollmentHash),
);
ExperimentalWalletSelectionGuard guard(int n) =>
    ExperimentalWalletSelectionGuard(
      locator: id(n),
      storeId: id(n + 32),
      enrollmentSha256: Uint8List(32)..[31] = n,
      reviewedHeadSha256: Uint8List(32)..[31] = n + 1,
    );
ExperimentalWalletSelectionGuard vectorGuard() {
  final wire = bytes(guardHex);
  return ExperimentalWalletSelectionGuard(
    locator: Uint8List.sublistView(wire, 0, 16),
    storeId: Uint8List.sublistView(wire, 16, 32),
    enrollmentSha256: Uint8List.sublistView(wire, 32, 64),
    reviewedHeadSha256: Uint8List.sublistView(wire, 64, 96),
  );
}

ExperimentalWalletSelectionRecord candidate({
  ExperimentalWalletSelectionKind kind = ExperimentalWalletSelectionKind.create,
  Iterable<ExperimentalWalletSelectionGuard> guards = const [],
  Uint8List? predecessor,
  DateTime? date,
  ExperimentalWalletSelectionTarget? selected,
}) => ExperimentalWalletSelectionRecord(
  operationId: id(1),
  predecessorSha256: predecessor ?? Uint8List(32),
  target: selected ?? target(),
  kind: kind,
  createdAtUtc: date ?? DateTime.utc(2026, 1, 1, 0, 0, 0, 123, 456),
  guards: guards,
);

final class _Kdf implements Kdf {
  _Kdf(this.inner);
  final Kdf inner;
  final keys = <FaultKey>[];
  bool failDispose = false;
  @override
  SecureKey deriveFromKey({
    required SecureKey masterKey,
    required String context,
    required BigInt subkeyId,
    required int subkeyLen,
  }) {
    expect(context, 'DSSELC01');
    expect(subkeyId, BigInt.zero);
    expect(subkeyLen, 32);
    final key = FaultKey(
      inner.deriveFromKey(
        masterKey: masterKey,
        context: context,
        subkeyId: subkeyId,
        subkeyLen: subkeyLen,
      ),
    )..failClose = failDispose;
    keys.add(key);
    return key;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected KDF API');
}

final class _Auth implements Auth {
  _Auth(this.inner);
  final Auth inner;
  Uint8List? lastTag;
  SecureKey real(SecureKey key) => key is FaultKey ? key.delegate : key;
  @override
  int get bytes => inner.bytes;
  @override
  int get keyBytes => inner.keyBytes;
  @override
  SecureKey keygen() => inner.keygen();
  @override
  Uint8List call({required Uint8List message, required SecureKey key}) =>
      lastTag = inner(message: message, key: real(key));
  @override
  bool verify({
    required Uint8List tag,
    required Uint8List message,
    required SecureKey key,
  }) => inner.verify(tag: tag, message: message, key: real(key));
}

final class _Crypto implements CryptoSumo {
  _Crypto(this.kdf, this.auth);
  @override
  final Kdf kdf;
  @override
  final Auth auth;
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected crypto API');
}

final class _Sodium implements SodiumSumo {
  _Sodium(this.inner, this.crypto);
  final SodiumSumo inner;
  @override
  final CryptoSumo crypto;
  @override
  bool memcmp(Uint8List a, Uint8List b) => inner.memcmp(a, b);
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected Sodium API');
}

void main() {
  late SodiumSumo sodium;
  late SecureKey root;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(
    () => root = sodium.secureCopy(
      Uint8List.fromList(List.generate(32, (i) => i)),
    ),
  );
  tearDown(() => root.dispose());
  Uint8List seal(ExperimentalWalletSelectionRecord record) =>
      ExperimentalWalletSelection.seal(
        sodium: sodium,
        rootKey: root,
        record: record,
        checkActive: () {},
      );
  ExperimentalAuthenticatedWalletSelection open(
    Uint8List encoded, {
    SecureKey? key,
    ExperimentalWalletSelectionTarget? expected,
  }) => ExperimentalWalletSelection.open(
    sodium: sodium,
    rootKey: key ?? root,
    encoded: encoded,
    expectedTarget: expected ?? target(),
    checkActive: () {},
  );
  Uint8List resign(Uint8List encoded) {
    final key = sodium.secureCopy(bytes(macKey));
    try {
      final tag = sodium.crypto.auth(
        message: Uint8List.sublistView(
          encoded,
          0,
          ExperimentalWalletSelection.bodyBytes,
        ),
        key: key,
      );
      return Uint8List.fromList(encoded)..setRange(
        ExperimentalWalletSelection.bodyBytes,
        ExperimentalWalletSelection.encodedBytes,
        tag,
      );
    } finally {
      key.dispose();
    }
  }

  test('fixed independent Python KDF/struct/HMAC vectors pin the complete wire', () {
    // Public generated fixtures, computed independently with Python stdlib:
    // k=blake2b(b'',key=bytes(range(32)),digest_size=32,salt=bytes(16),
    //           person=b'DSSELC01'+bytes(8));
    // enrollmentSHA256=sha256(bytes((i*7+3)%256 for i in range(223))).digest();
    // body=struct.pack('>8sBBHQ',b'DSWS\x01\x01\x01\0',kind,count,0,
    //                  1767225600123456)+IDs+predecessor+binding+guard_slots;
    // tag=hmac.new(k,body,hashlib.sha512).digest()[:32].
    // The223-byte digest fixture is not a real enrollment/unlock admission.
    final derived = sodium.crypto.kdf.deriveFromKey(
      masterKey: root,
      context: ExperimentalWalletSelection.kdfContext,
      subkeyId: BigInt.zero,
      subkeyLen: 32,
    );
    try {
      expect(derived.runUnlockedSync(hex), macKey);
    } finally {
      derived.dispose();
    }
    final expected = Uint8List.fromList([
      ...bytes(prefixHex),
      ...List<int>.filled(16 * 96, 0),
      ...bytes(createTag),
    ]);
    expect(expected.length, 1716);
    expect(seal(candidate()), expected);
    expect(open(expected).record.isGenesis, isTrue);
    for (final entry in [
      (
        ExperimentalWalletSelectionKind.migrate,
        '17849a137ee3d554fa475919f8b7360d3f783f82ec3fc61ba13210aca2a2e9e2',
      ),
      (
        ExperimentalWalletSelectionKind.restore,
        'b694f77ba7c9d6e90580fd238ad5ff9eac1dacfe88d39994b9c936339086de50',
      ),
    ]) {
      final wire = seal(
        candidate(
          kind: entry.$1,
          predecessor: bytes(predecessorHash),
          guards: [vectorGuard()],
        ),
      );
      expect(hex(Uint8List.sublistView(wire, 1684)), entry.$2);
      expect(Uint8List.sublistView(wire, 148, 244), bytes(guardHex));
      expect(open(wire).record.kind, entry.$1);
    }
  });

  test('all kinds roundtrip; target, operation, predecessor and time are exact snapshots', () {
    for (final kind in ExperimentalWalletSelectionKind.values) {
      final record = candidate(
        kind: kind,
        guards: kind == ExperimentalWalletSelectionKind.migrate
            ? [guard(10)]
            : [],
        predecessor: bytes(predecessorHash),
      );
      final proof = open(seal(record));
      expect(proof.record.kind, kind);
      expect(proof.record.operationId, id(1));
      expect(proof.record.target.locator, id(2));
      expect(proof.record.target.vaultId, id(3));
      expect(proof.record.target.storeId, id(4));
      expect(proof.record.target.enrollmentSha256, bytes(enrollmentHash));
      expect(
        proof.record.createdAtUtc,
        DateTime.utc(2026, 1, 1, 0, 0, 0, 123, 456),
      );
      expect(proof.record.isGenesis, isFalse);
      proof.requirePredecessor(bytes(predecessorHash));
      expect(
        () => proof.requirePredecessor(Uint8List(32)),
        throwsFormatException,
      );
    }
    // Genesis is a lineage property, not an operation-kind shortcut.
    expect(
      open(seal(candidate(kind: ExperimentalWalletSelectionKind.restore)))
          .record
          .isGenesis,
      isTrue,
    );
    expect(
      open(
        seal(
          candidate(
            kind: ExperimentalWalletSelectionKind.migrate,
            guards: [guard(10)],
          ),
        ),
      ).record.isGenesis,
      isTrue,
    );
  });

  test('guard chain has canonical ordering, exact hashes and zero padding', () {
    final all = [for (var n = 10; n < 26; n++) guard(n)];
    final a = seal(
      candidate(kind: ExperimentalWalletSelectionKind.restore, guards: all),
    );
    final b = seal(
      candidate(
        kind: ExperimentalWalletSelectionKind.restore,
        guards: all.reversed,
      ),
    );
    expect(a, b);
    expect(a.length, ExperimentalWalletSelection.encodedBytes);
    final saved = open(a).record;
    expect(saved.guards.length, 16);
    expect(
      saved.guards.map((g) => g.locator.last),
      List.generate(16, (i) => i + 10),
    );
    expect(saved.guards.first.enrollmentSha256.last, 10);
    expect(saved.guards.first.reviewedHeadSha256.last, 11);
    expect(() => saved.guards.add(guard(30)), throwsUnsupportedError);
    final one = seal(
      candidate(
        kind: ExperimentalWalletSelectionKind.migrate,
        guards: [guard(10)],
      ),
    );
    expect(Uint8List.sublistView(one, 244, 1684), everyElement(0));
  });

  test(
    'input and returned byte buffers cannot mutate a candidate, hint or proof',
    () {
      final operation = id(1),
          previous = bytes(predecessorHash),
          locator = id(2);
      final originalGuard = guard(10), selected = target();
      final record = ExperimentalWalletSelectionRecord(
        operationId: operation,
        predecessorSha256: previous,
        target: ExperimentalWalletSelectionTarget(
          locator: locator,
          vaultId: id(3),
          storeId: id(4),
          enrollmentSha256: bytes(enrollmentHash),
        ),
        kind: ExperimentalWalletSelectionKind.migrate,
        createdAtUtc: DateTime.utc(2026),
        guards: [originalGuard],
      );
      final before = seal(record);
      operation.fillRange(0, 16, 0);
      previous.fillRange(0, 32, 0);
      locator.fillRange(0, 16, 0);
      record.operationId[0] = 99;
      record.predecessorSha256[0] = 99;
      record.target.storeId[0] = 99;
      record.guards.first.reviewedHeadSha256[0] = 99;
      expect(seal(record), before);
      final proof = open(before, expected: selected);
      final hint = ExperimentalWalletSelection.inspect(before);
      before.fillRange(0, before.length, 0);
      hint.target.locator[0] = 99;
      proof.record.target.enrollmentSha256[0] = 99;
      expect(hint.target.locator, id(2));
      expect(proof.record.target.locator, id(2));
    },
  );

  test('every changed wire byte, wrong root and every expected target mismatch reject', () {
    final encoded = seal(
      candidate(
        kind: ExperimentalWalletSelectionKind.migrate,
        guards: [guard(10)],
      ),
    );
    for (var i = 0; i < encoded.length; i++) {
      final changed = Uint8List.fromList(encoded)..[i] ^= 1;
      expect(
        () => open(changed),
        throwsA(isA<FormatException>()),
        reason: 'offset $i',
      );
    }
    final wrong = sodium.secureRandom(32);
    try {
      expect(() => open(encoded, key: wrong), throwsFormatException);
    } finally {
      wrong.dispose();
    }
    for (final expected in [
      target(locator: 9),
      target(vault: 9),
      target(store: 9),
      target(digest: Uint8List(32)..[0] = 1),
    ]) {
      expect(() => open(encoded, expected: expected), throwsFormatException);
    }
  });

  test('key-free public hints parse even a forged MAC and never become authenticated proof', () {
    final encoded = seal(candidate())..[1715] ^= 1;
    final hint = ExperimentalWalletSelection.inspect(encoded);
    expect(hint, isA<ExperimentalUntrustedWalletSelectionHint>());
    expect(hint.target.locator, id(2));
    expect(hint, isNot(isA<ExperimentalAuthenticatedWalletSelection>()));
    expect(() => open(encoded), throwsFormatException);
    // An arbitrary structurally valid target replacement remains only a hint.
    final forged = Uint8List.fromList(encoded)..setRange(68, 84, id(7));
    expect(ExperimentalWalletSelection.inspect(forged).target.locator, id(7));
    expect(
      () => open(forged, expected: target(locator: 7)),
      throwsFormatException,
    );
  });

  test('fixed bounds, trailing bytes and future versions refuse without changing input', () {
    final record = seal(candidate());
    for (final length in [0, 4, 1715, 1717, 4096]) {
      expect(
        () => ExperimentalWalletSelection.inspect(Uint8List(length)),
        throwsFormatException,
      );
    }
    expect(
      () => open(Uint8List.fromList([...record, 0])),
      throwsFormatException,
    );
    for (final at in [4, 5, 6]) {
      final future = Uint8List.fromList(record)..[at] = 2;
      final before = Uint8List.fromList(future);
      expect(
        () => ExperimentalWalletSelection.inspect(future),
        throwsA(isA<ExperimentalUnsupportedWalletSelectionFormat>()),
      );
      expect(() => open(future), throwsFormatException);
      expect(future, before);
    }
  });

  test('even valid MACs cannot admit noncanonical guard order, duplicates, padding or reserved bits', () {
    final valid = seal(
      candidate(
        kind: ExperimentalWalletSelectionKind.restore,
        guards: [guard(10), guard(11)],
      ),
    );
    final cases = <Uint8List>[];
    final swapped = Uint8List.fromList(valid);
    swapped.setRange(148, 244, Uint8List.sublistView(valid, 244, 340));
    swapped.setRange(244, 340, Uint8List.sublistView(valid, 148, 244));
    cases.add(swapped);
    cases.add(
      Uint8List.fromList(valid)
        ..setRange(244, 340, Uint8List.sublistView(valid, 148, 244)),
    );
    cases.add(Uint8List.fromList(valid)..[340] = 1);
    cases.add(Uint8List.fromList(valid)..[7] = 1);
    cases.add(Uint8List.fromList(valid)..[10] = 1);
    cases.add(Uint8List.fromList(valid)..[11] = 1);
    cases.add(Uint8List.fromList(valid)..[9] = 17);
    cases.add(Uint8List.fromList(valid)..[8] = 0);
    cases.add(Uint8List.fromList(valid)..[8] = 4);
    cases.add(Uint8List.fromList(valid)..setRange(68, 84, Uint8List(16)));
    cases.add(Uint8List.fromList(valid)..setRange(116, 148, Uint8List(32)));
    cases.add(Uint8List.fromList(valid)..setRange(148, 164, id(2)));
    cases.add(Uint8List.fromList(valid)..setRange(164, 180, id(4)));
    // Duplicate stores with distinct sorted locators must not hide fork guards.
    cases.add(
      Uint8List.fromList(valid)
        ..setRange(260, 276, Uint8List.sublistView(valid, 164, 180)),
    );
    for (final malformed in cases) {
      final authenticated = resign(malformed);
      expect(
        () => ExperimentalWalletSelection.inspect(authenticated),
        throwsFormatException,
      );
      expect(() => open(authenticated), throwsFormatException);
    }
  });

  test('kind, timestamp, guard count and identity admission are bounded', () {
    expect(
      () => candidate(kind: ExperimentalWalletSelectionKind.migrate),
      throwsArgumentError,
    );
    expect(() => candidate(guards: [guard(10)]), throwsArgumentError);
    expect(
      () => candidate(
        kind: ExperimentalWalletSelectionKind.restore,
        guards: [for (var i = 10; i < 27; i++) guard(i)],
      ),
      throwsArgumentError,
    );
    expect(
      () => candidate(
        kind: ExperimentalWalletSelectionKind.migrate,
        guards: [guard(10), guard(10)],
      ),
      throwsArgumentError,
    );
    expect(() => target(locator: 0), throwsArgumentError);
    expect(() => target(digest: Uint8List(32)), throwsArgumentError);
    expect(() => candidate(date: DateTime(2026)), throwsArgumentError);
    expect(
      () =>
          candidate(date: DateTime.fromMicrosecondsSinceEpoch(-1, isUtc: true)),
      throwsArgumentError,
    );
    expect(
      () => candidate(
        date: DateTime.fromMicrosecondsSinceEpoch(
          ExperimentalWalletSelection.maximumTimeUs + 1,
          isUtc: true,
        ),
      ),
      throwsArgumentError,
    );
    final maximum = candidate(
      date: DateTime.fromMicrosecondsSinceEpoch(
        ExperimentalWalletSelection.maximumTimeUs,
        isUtc: true,
      ),
    );
    expect(open(seal(maximum)).record.createdAtUtc, maximum.createdAtUtc);
    final overflow = seal(candidate())..setRange(12, 20, List.filled(8, 255));
    expect(() => open(resign(overflow)), throwsFormatException);
  });

  test('MAC key is local/disposed; revocation returns no result and wipes computed tag', () {
    final kdf = _Kdf(sodium.crypto.kdf), auth = _Auth(sodium.crypto.auth);
    final wrapped = _Sodium(sodium, _Crypto(kdf, auth));
    var checks = 0;
    expect(
      () => ExperimentalWalletSelection.seal(
        sodium: wrapped,
        rootKey: root,
        record: candidate(),
        checkActive: () {
          if (++checks == 3) throw StateError('Synthetic revoke');
        },
      ),
      throwsStateError,
    );
    expect(kdf.keys.single.closes, 1);
    expect(auth.lastTag, everyElement(0));
    expect(
      root.length,
      32,
    ); // The codec never disposes or exports its borrowed R0.
  });

  test('failed local MAC disposal retains exact derived owner and supports finite retry', () {
    final kdf = _Kdf(sodium.crypto.kdf)..failDispose = true;
    final auth = _Auth(sodium.crypto.auth),
        wrapped = _Sodium(sodium, _Crypto(kdf, auth));
    ExperimentalWalletSelectionCleanupRequired? failure;
    try {
      ExperimentalWalletSelection.seal(
        sodium: wrapped,
        rootKey: root,
        record: candidate(),
        checkActive: () {},
      );
      fail('Expected retained MAC cleanup');
    } on ExperimentalWalletSelectionCleanupRequired catch (error) {
      failure = error;
    }
    expect(auth.lastTag, everyElement(0));
    final retained = failure;
    expect(retained.close, throwsStateError);
    kdf.keys.single.failClose = false;
    retained.close();
    retained.close();
    expect(kdf.keys.single.closes, 3);
    expect(root.length, 32);
  });
}
