import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sodium/sodium_sumo.dart';
import 'package:docorg/dev/experimental_android_packed_store.dart';
import 'package:vault_crypto/experimental_packed_layout.dart';
import 'package:vault_crypto/experimental_packed_store_port.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

const channel = MethodChannel(ExperimentalAndroidPackedStorePort.channelName);
const instance = '123456789012345678901234567890ab',
    locator = '00000000000000000000000000000004';
Uint8List id(int n) => Uint8List(16)..[15] = n;
Uint8List head() => Uint8List(129)
  ..setRange(0, 5, [68, 83, 87, 72, 2])
  ..setRange(5, 21, id(1));
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late SodiumSumo sodium;
  late SecureKey root;
  late Uint8List encoded;
  late ExperimentalAuthenticatedPackedLayout receipt;
  setUpAll(() async {
    sodium = await SodiumSumoInit.init();
  });
  setUp(() {
    root = sodium.secureRandom(32);
    final record = ExperimentalPackedLayoutRecord(
      vaultId: id(1),
      storeId: id(2),
      generation: id(3),
      baseLogicalHead: head(),
      predecessorSha256: Uint8List(32),
      packs: [
        ExperimentalPackDescriptor(
          storeId: id(2),
          generation: id(8),
          length: 132,
          sha256: Uint8List(32)..fillRange(0, 32, 7),
        ),
      ],
    );
    encoded = ExperimentalPackedLayout.seal(
      sodium: sodium,
      rootKey: root,
      record: record,
      checkActive: () {},
    );
    receipt = ExperimentalPackedLayout.open(
      sodium: sodium,
      rootKey: root,
      encoded: encoded,
      expectedVaultId: id(1),
      expectedStoreId: id(2),
      expectedGeneration: id(3),
      checkActive: () {},
    );
  });
  tearDown(() {
    root.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });
  ExperimentalPackedStoreOpening allocate({bool fresh = false}) =>
      const ExperimentalAndroidPackedStorePort(channel: channel).allocate(
        enrollment: locator,
        storeId: id(2),
        freshUnpublishedTarget: fresh,
      );
  test(
    'authenticated receipt and exact tuple gate actual native admission',
    () async {
      var admits = 0, readPackets = 0;
      final operations = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        operations.add(call.method);
        if (call.method == 'describe')
          return {'instance': instance, 'serial': 1};
        if (call.method == 'openControls')
          return {'handle': '$instance:1', 'head': head(), 'layout': encoded};
        if (call.method == 'admit') admits++;
        if (call.method == 'head') return head();
        if (call.method == 'read')
          return readPackets++ == 0 ? Uint8List.fromList([1, 2, 3]) : null;
        return null;
      });
      final owner = allocate();
      final controls = await owner.openControls();
      final wrong = Uint8List.fromList(encoded)..[encoded.length - 1] ^= 1;
      await expectLater(
        owner.admit(
          authenticated: receipt,
          exactLayout: wrong,
          exactHead: head(),
        ),
        throwsStateError,
      );
      final other = ExperimentalPackedLayout.seal(
        sodium: sodium,
        rootKey: root,
        record: receipt.record,
        checkActive: () {},
      );
      final foreign = ExperimentalPackedLayout.open(
        sodium: sodium,
        rootKey: root,
        encoded: other,
        expectedVaultId: id(1),
        expectedStoreId: id(2),
        expectedGeneration: id(3),
        checkActive: () {},
      );
      await expectLater(
        owner.admit(
          authenticated: foreign,
          exactLayout: encoded,
          exactHead: head(),
        ),
        throwsStateError,
      );
      expect(
        () => (owner as dynamic).admit(
          authenticated: Object(),
          exactLayout: encoded,
          exactHead: head(),
        ),
        throwsA(isA<TypeError>()),
      );
      final changedHead = head()..[128] = 1;
      await expectLater(
        owner.admit(
          authenticated: receipt,
          exactLayout: encoded,
          exactHead: changedHead,
        ),
        throwsStateError,
      );
      expect(admits, 0);
      final store = await owner.admit(
        authenticated: receipt,
        exactLayout: controls.layout!,
        exactHead: controls.head!,
      );
      final leaseStore = store as ExperimentalAppendLeaseStore,
          lease = leaseStore.appendLease;
      await leaseStore.requireAppendLease(lease, head());
      expect(operations.where((v) => v == 'head').length, 1);
      expect(admits, 1);
      expect(await store.readObject(id(2)).toList(), [
        Uint8List.fromList([1, 2, 3]),
      ]);
      expect(operations.where((v) => v == 'closeRead').length, 1);
      await store.installObject(
        id(10),
        Stream.value(Uint8List.fromList([1, 2, 3])),
      );
      expect(operations.sublist(operations.length - 4), [
        'beginInstall',
        'writeInstall',
        'finishInstall',
        'ackInstall',
      ]);
      await owner.close();
      expect(lease.checkCurrent, throwsStateError);
    },
  );
  test('known pre-IO allocation joins lost open and late reply cannot affect replacement', () async {
    var serial = 1;
    final opened = Completer<void>(), late = Completer<Map<String, Object>>();
    final closes = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'describe')
        return {'instance': instance, 'serial': serial};
      if (call.method == 'openControls') {
        final n = (call.arguments as Map)['serial'];
        serial++;
        if (n == 1) {
          opened.complete();
          return late.future;
        }
        return {'handle': '$instance:$n', 'head': head(), 'layout': encoded};
      }
      if (call.method == 'close')
        closes.add((call.arguments as Map)['handle'] as String);
      return null;
    });
    final old = allocate(), pending = old.openControls();
    final refused = expectLater(pending, throwsStateError);
    await opened.future;
    await old.close();
    expect(closes, ['$instance:1']);
    final replacement = allocate();
    await replacement.openControls();
    late.complete({'handle': '$instance:1', 'head': head(), 'layout': encoded});
    await refused;
    final store = await replacement.admit(
      authenticated: receipt,
      exactLayout: encoded,
      exactHead: head(),
    );
    expect(store.fixtureId, '00000000000000000000000000000002');
    await replacement.close();
    expect(closes.last, '$instance:2');
  });
  test('cleanup ACK retry, fresh target mode, and uncertain install preserve input', () async {
    var cleanupFails = true;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'describe') return {'instance': instance, 'serial': 1};
      if (call.method == 'openControls') {
        expect((call.arguments as Map)['freshUnpublishedTarget'], isTrue);
        return {'handle': '$instance:1', 'head': head(), 'layout': encoded};
      }
      if (call.method == 'finishInstall')
        throw PlatformException(code: 'packed_unavailable');
      if (call.method == 'close' && cleanupFails)
        throw PlatformException(code: 'cleanup_required');
      return null;
    });
    final owner = allocate(fresh: true);
    await owner.openControls();
    final store = await owner.admit(
      authenticated: receipt,
      exactLayout: encoded,
      exactHead: head(),
    );
    await expectLater(
      store.installObject(id(10), Stream.value(Uint8List.fromList([1]))),
      throwsA(isA<PlatformException>()),
    );
    expect(calls, isNot(contains('ackInstall')));
    await expectLater(owner.close(), throwsA(isA<PlatformException>()));
    cleanupFails = false;
    await owner.close();
    expect(calls.where((v) => v == 'close').length, 2);
  });
  test('stale actual head invalidates exact append lease and CAS outcome is unknown', () async {
    var serial = 1;
    var wrongHead = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'describe')
        return {'instance': instance, 'serial': serial};
      if (call.method == 'openControls')
        return {
          'handle': '$instance:${serial++}',
          'head': head(),
          'layout': encoded,
        };
      if (call.method == 'head') {
        final actual = head();
        if (wrongHead) actual[128] ^= 1;
        return actual;
      }
      if (call.method == 'commit')
        throw PlatformException(code: 'commit_uncertain');
      return null;
    });
    final owner = allocate();
    await owner.openControls();
    final store = await owner.admit(
      authenticated: receipt,
      exactLayout: encoded,
      exactHead: head(),
    );
    final leases = store as ExperimentalAppendLeaseStore,
        lease = leases.appendLease;
    wrongHead = true;
    await expectLater(
      leases.requireAppendLease(lease, head()),
      throwsStateError,
    );
    expect(lease.checkCurrent, throwsStateError);
    await owner.close();
    final second = allocate();
    await second.openControls();
    final next = await second.admit(
      authenticated: receipt,
      exactLayout: encoded,
      exactHead: head(),
    );
    await expectLater(
      next.commitHead(head(), head()..[128] = 3),
      throwsA(isA<ExperimentalCommitOutcomeUnknown>()),
    );
    await second.close();
  });
}
