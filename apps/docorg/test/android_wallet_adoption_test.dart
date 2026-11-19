import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:docorg/dev/experimental_android_wallet_adoption.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

const storeChannel = MethodChannel('docsafe.test.adoption.store');
const rootChannel = MethodChannel('docsafe.test.adoption.root');
String hex(int n) => n.toRadixString(16).padLeft(32, '0');
Uint8List id(int n) => Uint8List(16)..[15] = n;
Uint8List head() => Uint8List(129)
  ..setRange(0, 5, [68, 83, 87, 72, 1])
  ..setRange(5, 21, id(3));
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ExperimentalAndroidCiphertextStore source;
  late ExperimentalAndroidRootCustody root;
  late ExperimentalAndroidAdoptionMigrationPorts pair;
  late ExperimentalAndroidWalletAdoptionCallbacks callbacks;
  final calls = <(String, Map<dynamic, dynamic>)>[];
  final releases = <void Function()>[];
  FutureOr<Object?> Function(MethodCall)? storeReply, rootReply;
  Completer<Object?> held() {
    final gate = Completer<Object?>();
    releases.add(() {
      if (!gate.isCompleted) gate.complete(null);
    });
    return gate;
  }

  Map<String, String> paired() => {
    'fixture': hex(4),
    'token': hex(5),
    'pair': hex(6),
  };
  Object? rootDefault(String method) => switch (method) {
    'wrap' => {
      'envelope': Uint8List(100),
      'backing': 'TEE',
      'enrollment': hex(12),
      'store': id(4),
    },
    'readRetainedWalletState' => {'record': Uint8List(223), 'head': head()},
    'reconcileEnrollmentPublication' => true,
    _ => null,
  };
  setUp(() async {
    calls.clear();
    releases.clear();
    storeReply = null;
    rootReply = null;
    messenger.setMockMethodCallHandler(storeChannel, (call) async {
      final args = Map<dynamic, dynamic>.from(call.arguments as Map? ?? {});
      calls.add((call.method, args));
      if (storeReply != null) return storeReply!(call);
      if (call.method == 'create') return {'fixture': hex(2), 'token': hex(1)};
      if (call.method == 'openMigrationPair') return paired();
      if (call.method == 'head') return head();
      return null;
    });
    messenger.setMockMethodCallHandler(rootChannel, (call) async {
      calls.add((
        call.method,
        Map<dynamic, dynamic>.from(call.arguments as Map? ?? {}),
      ));
      if (rootReply != null) return rootReply!(call);
      return rootDefault(call.method);
    });
    source = await ExperimentalAndroidCiphertextStore.open(
      channel: storeChannel,
    );
    root = ExperimentalAndroidRootCustody(
      channel: rootChannel,
      createEnrollment: true,
    );
    pair = ExperimentalAndroidAdoptionMigrationPorts(
      sourceStore: source,
      targetRootPort: root,
    );
    callbacks = ExperimentalAndroidWalletAdoptionCallbacks(
      targetRootPort: root,
      metadataChannel: rootChannel,
    );
  });
  tearDown(() async {
    for (final release in releases) {
      release();
    }
    storeReply = null;
    rootReply = null;
    await pair.close();
    await callbacks.close();
    await source.close();
    await root.close();
    messenger.setMockMethodCallHandler(storeChannel, null);
    messenger.setMockMethodCallHandler(rootChannel, null);
  });
  Future<void> reserve() async {
    final key = Uint8List(32)..[0] = 7;
    await root.wrap(key, id(3));
    key.fillRange(0, key.length, 0);
  }

  test('preallocation has no IO, exact reservation/pin binding and close preserves source/root', () async {
    expect(calls.map((c) => c.$1), ['create']);
    expect(identical(pair.sourceStore, source), isTrue);
    expect(identical(pair.targetRootPort, root), isTrue);
    expect(() => pair.source, throwsStateError);
    expect(() => pair.open(head()), throwsStateError);
    await reserve();
    final reviewed = head(), snapshot = Uint8List.fromList(reviewed);
    await pair.open(reviewed);
    reviewed[0] = 99;
    expect(calls.map((c) => c.$1), [
      'create',
      'wrap',
      'openMigrationPair',
      'pinPreservationSource',
    ]);
    expect(calls[2].$2['enrollment'], hex(12));
    expect(calls[2].$2['store'], id(4));
    expect(calls[3].$2['expected'], snapshot);
    final capability = pair.source;
    expect(await capability.readHead(), snapshot);
    expect(identical(pair.source.storageScope, source.storageScope), isTrue);
    expect(
      identical(pair.source.storageScope, pair.target.storageScope),
      isFalse,
    );
    await pair.close();
    expect(await source.readHead(), snapshot);
    expect(
      calls.where((c) => ['cancel', 'close', 'cleanup'].contains(c.$1)),
      isEmpty,
    );
    expect(() => pair.target, throwsStateError);
    await expectLater(capability.readHead(), throwsStateError);
    expect(root.enrollmentId, hex(12));
  });
  test('late allocation after cancellation is captured and pair joined without source/root cancel', () async {
    await reserve();
    final gate = held(), entered = Completer<void>();
    storeReply = (call) {
      if (call.method == 'openMigrationPair') {
        entered.complete();
        return gate.future;
      }
      if (call.method == 'head') return head();
      return null;
    };
    final opening = expectLater(pair.open(head()), throwsStateError);
    await entered.future;
    var joined = false;
    final cancelling = pair.cancel()..then((_) => joined = true);
    await cancelling;
    await opening;
    expect(joined, isTrue);
    expect(gate.isCompleted, isFalse);
    gate.complete(paired());
    await Future<void>.delayed(Duration.zero);
    expect(joined, isTrue);
    expect(calls.where((c) => c.$1 == 'pinPreservationSource'), isEmpty);
    expect(calls.where((c) => c.$1 == 'finishMigrationAllocation').length, 1);
    expect(
      calls.where(
        (c) => c.$1 == 'cancel' || c.$1 == 'close' || c.$1 == 'cleanup',
      ),
      isEmpty,
    );
    expect(await source.readHead(), head());
  });
  test(
    'lost pin reply is retired only by exact allocation cleanup ACK',
    () async {
      await reserve();
      final gate = held(), entered = Completer<void>();
      storeReply = (call) {
        if (call.method == 'openMigrationPair') return paired();
        if (call.method == 'pinPreservationSource') {
          entered.complete();
          return gate.future;
        }
        if (call.method == 'head') return head();
        return null;
      };
      final opening = expectLater(pair.open(head()), throwsStateError);
      await entered.future;
      await pair.cancel();
      await opening;
      expect(gate.isCompleted, isFalse);
      expect(await source.readHead(), head());
      gate.completeError(PlatformException(code: 'late_pin_reply'));
      await Future<void>.delayed(Duration.zero);
      expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'close'), isEmpty);
    },
  );
  test(
    'failed exact target close stays owned and retry never closes source',
    () async {
      await reserve();
      await pair.open(head());
      final live = pair.source;
      var finishes = 0;
      storeReply = (call) {
        if (call.method == 'finishMigrationAllocation' && ++finishes == 1) {
          throw PlatformException(code: 'cleanup_failed');
        }
        if (call.method == 'head') return head();
        return null;
      };
      await expectLater(pair.close(), throwsA(isA<PlatformException>()));
      expect(() => pair.target, throwsStateError);
      await expectLater(live.readHead(), throwsStateError);
      await pair.close();
      expect(finishes, 2);
      expect(await source.readHead(), head());
      expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'close'), isEmpty);
    },
  );
  test('revocation notifies both proxy callbacks synchronously and retains borrowed source callback', () async {
    var borrowed = 0;
    void prior() => borrowed++;
    source.onRevoked = prior;
    await reserve();
    await pair.open(head());
    var a = 0, b = 0;
    pair.source.onRevoked = () => a++;
    pair.target.onRevoked = () => b++;
    pair.revoke();
    expect((a, b, borrowed), (1, 1, 0));
    expect(() => pair.source, throwsStateError);
    await pair.cancel();
    expect(identical(source.onRevoked, prior), isTrue);
    expect(borrowed, 0);
    expect(await source.readHead(), head());
  });
  test('failed post-allocation open retains exact nonce until cleanup ACK, preserving source', () async {
    await reserve();
    String? nonce;
    storeReply = (call) {
      final args = call.arguments as Map;
      if (call.method == 'openMigrationPair') {
        nonce = args['attempt'] as String;
        throw PlatformException(code: 'storage_failure');
      }
      if (call.method == 'finishMigrationAllocation') {
        expect(args['attempt'], nonce);
        expect(args['token'], hex(1));
      }
      if (call.method == 'head') return head();
      return null;
    };
    await expectLater(pair.open(head()), throwsA(isA<PlatformException>()));
    expect(nonce, matches(RegExp(r'^[0-9a-f]{32}$')));
    await pair.close();
    expect(await source.readHead(), head());
    expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'close'), isEmpty);
  });
  test('malformed allocated reply is joined by original nonce without borrowing source close', () async {
    await reserve();
    storeReply = (call) {
      if (call.method == 'openMigrationPair') return {'fixture': 'bad'};
      if (call.method == 'head') return head();
      return null;
    };
    await expectLater(pair.open(head()), throwsFormatException);
    await pair.close();
    expect(await source.readHead(), head());
    expect(calls.where((c) => c.$1 == 'finishMigrationAllocation').length, 1);
    expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'close'), isEmpty);
  });
  testWidgets(
    'lost cleanup ACK retains nonce and retry observes late error without source cancellation',
    (tester) async {
      await reserve();
      await pair.open(head());
      final gate = held();
      var cleanups = 0;
      String? nonce;
      storeReply = (call) {
        if (call.method == 'finishMigrationAllocation') {
          final supplied = (call.arguments as Map)['attempt'] as String;
          nonce ??= supplied;
          expect(supplied, nonce);
          if (++cleanups == 1) return gate.future;
        }
        if (call.method == 'head') return head();
        return null;
      };
      final expired = expectLater(
        pair.close(),
        throwsA(isA<TimeoutException>()),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 6));
      await expired;
      expect(() => pair.target, throwsStateError);
      await tester.runAsync(pair.close);
      gate.completeError(PlatformException(code: 'late_cleanup_error'));
      await tester.pump();
      expect(cleanups, 2);
      expect(await source.readHead(), head());
    },
  );
  test(
    'pin failure leaves exact allocation owned until target cleanup retry',
    () async {
      await reserve();
      storeReply = (call) {
        if (call.method == 'openMigrationPair') return paired();
        if (call.method == 'pinPreservationSource') {
          throw PlatformException(code: 'stale_head');
        }
        if (call.method == 'head') return head();
        return null;
      };
      await expectLater(pair.open(head()), throwsA(isA<PlatformException>()));
      await pair.close();
      expect(calls.where((c) => c.$1 == 'finishMigrationAllocation').length, 1);
      expect(await source.readHead(), head());
    },
  );
  test('ordered callbacks use same target cleanup then journal read and exact guard/target bindings', () async {
    await reserve();
    calls.clear();
    expect(await callbacks.readSelection(), isNull);
    expect(calls.map((c) => c.$1), [
      'retryWalletSelectionCleanup',
      'readWalletSelection',
    ]);
    final guard = ExperimentalWalletSelectionGuard(
      locator: id(7),
      storeId: id(8),
      enrollmentSha256: Uint8List(32)..[0] = 1,
      reviewedHeadSha256: Uint8List(32)..[0] = 2,
    );
    expect((await callbacks.readGuard(guard)).enrollment.length, 223);
    expect(calls.last.$2['enrollment'], hex(7));
    expect(calls.last.$2['store'], id(8));
    await expectLater(callbacks.readTargetState(hex(99)), throwsStateError);
    expect((await callbacks.readTargetState(hex(12))).head, head());
    expect(calls.last.$2['store'], id(4));
    expect(
      calls.where(
        (c) => c.$1 == 'cancel' || c.$1 == 'close' || c.$1 == 'cleanup',
      ),
      isEmpty,
    );
  });
  test('publication and reconciliation callbacks forward only the exact fresh target', () async {
    await reserve();
    final record = Uint8List(223)..[0] = 7;
    await root.publishEnrollment(record);
    expect(await callbacks.reconcileExpectedEnrollment(record), isTrue);
    final next = Uint8List(1716)
      ..setRange(68, 84, id(12))
      ..setRange(84, 100, id(3))
      ..setRange(100, 116, id(4));
    await callbacks.publishSelection(null, next);
    expect(calls.last.$1, 'publishWalletSelection');
    expect(calls.where((c) => c.$1 == 'wrap').length, 1);
    expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'cleanup'), isEmpty);
  });
  test('metadata callback owner retains failed close and never cancels target auth', () async {
    var closes = 0;
    rootReply = (call) {
      if (call.method == 'retryWalletSelectionCleanup' && ++closes == 1) {
        throw PlatformException(code: 'cleanup_failed');
      }
      return rootDefault(call.method);
    };
    await expectLater(callbacks.close(), throwsA(isA<PlatformException>()));
    await expectLater(callbacks.readSelection(), throwsStateError);
    await callbacks.close();
    expect(closes, 2);
    expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'cleanup'), isEmpty);
  });
  test('callback close joins late local body and rejects concurrent callbacks without queueing', () async {
    final gate = held(), entered = Completer<void>();
    rootReply = (call) {
      if (call.method == 'readRetainedWalletState') {
        entered.complete();
        return gate.future;
      }
      return rootDefault(call.method);
    };
    final guard = ExperimentalWalletSelectionGuard(
      locator: id(7),
      storeId: id(8),
      enrollmentSha256: Uint8List(32)..[0] = 1,
      reviewedHeadSha256: Uint8List(32)..[0] = 2,
    );
    final reading = expectLater(callbacks.readGuard(guard), throwsStateError);
    await entered.future;
    await expectLater(callbacks.readSelection(), throwsStateError);
    var joined = false;
    final closing = callbacks.close()..then((_) => joined = true);
    await Future<void>.delayed(Duration.zero);
    expect(joined, isFalse);
    gate.complete({'record': Uint8List(223), 'head': head()});
    await reading;
    await closing;
    expect(joined, isTrue);
    expect(calls.where((c) => c.$1 == 'cancel' || c.$1 == 'cleanup'), isEmpty);
  });
}
