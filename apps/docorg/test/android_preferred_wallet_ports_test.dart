import 'dart:async';

import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:docorg/enrolled_wallet_main.dart'
    show experimentalAndroidPreferredWalletPorts;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_enrolled_wallet_session.dart';

const channel = MethodChannel('docsafe.test.preference.metadata');
String hex(int n) => n.toRadixString(16).padLeft(32, '0');
Uint8List id(int n) => Uint8List(16)..[15] = n;
// Untrusted syntax-shaped metadata only. These adapter tests make no MAC claim;
// production Session/Controller tests independently exercise real crypto.
Uint8List selection() => Uint8List(1716)
  ..setRange(0, 8, [68, 83, 87, 83, 1, 1, 1, 0])
  ..[8] = 1
  ..setRange(20, 36, id(1))
  ..setRange(68, 84, id(12))
  ..setRange(84, 100, id(3))
  ..setRange(100, 116, id(4))
  ..[147] = 5
  ..[1715] = 7;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ExperimentalAndroidRootCustody custody;
  late ExperimentalEnrolledPreferencePorts ports;
  final calls = <String>[];
  final releases = <void Function()>[];
  Uint8List? journal;
  FutureOr<Object?> Function(MethodCall)? respond;
  setUp(() async {
    calls.clear();
    releases.clear();
    journal = null;
    respond = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (respond != null) return respond!(call);
      if (call.method == 'wrap') {
        return {
          'envelope': Uint8List(100),
          'backing': 'TEE',
          'enrollment': hex(12),
          'store': id(4),
        };
      }
      if (call.method == 'readWalletSelection') return journal;
      if (call.method == 'publishWalletSelection') {
        journal = Uint8List.fromList(
          (call.arguments as Map)['next'] as Uint8List,
        );
      }
      return null;
    });
    custody = ExperimentalAndroidRootCustody(
      channel: channel,
      createEnrollment: true,
    );
    final key = Uint8List(32)..[0] = 7;
    await custody.wrap(key, id(3));
    key.fillRange(0, key.length, 0);
    await custody.publishEnrollment(Uint8List(223));
    ports = experimentalAndroidPreferredWalletPorts(custody);
    calls.clear();
  });
  tearDown(() async {
    for (final release in releases) {
      release();
    }
    respond = null;
    await ports.closeMetadataCallbacks();
    await custody.close();
    messenger.setMockMethodCallHandler(channel, null);
  });
  test('same target custody reads ordered actual journal and cleanup never cancels root/store', () async {
    expect(calls, isEmpty);
    expect(await ports.readSelection(), isNull);
    await ports.publishSelection(null, selection());
    expect(await ports.readSelection(), selection());
    await ports.closeMetadataCallbacks();
    expect(calls, [
      'retryWalletSelectionCleanup',
      'readWalletSelection',
      'publishWalletSelection',
      'retryWalletSelectionCleanup',
      'readWalletSelection',
      'retryWalletSelectionCleanup',
    ]);
    final before = calls.length;
    await expectLater(ports.readSelection(), throwsStateError);
    expect(calls.length, before);
    expect(
      await custody.readWalletSelection(),
      selection(),
    ); // Root remains open.
    expect(calls.where((m) => m == 'cancel' || m == 'cleanup'), isEmpty);
  });
  test('close joins actual pending local metadata body and rejects its late result', () async {
    final entered = Completer<void>(), gate = Completer<Object?>();
    releases.add(() {
      if (!gate.isCompleted) gate.complete(selection());
    });
    respond = (call) {
      if (call.method == 'readWalletSelection') {
        entered.complete();
        return gate.future;
      }
      return null;
    };
    final reading = expectLater(ports.readSelection(), throwsStateError);
    await entered.future;
    var joined = false;
    final closing = ports.closeMetadataCallbacks()..then((_) => joined = true);
    await Future<void>.delayed(Duration.zero);
    expect(joined, isFalse);
    expect(calls.where((m) => m == 'cancel' || m == 'cleanup'), isEmpty);
    gate.complete(selection());
    await reading;
    await closing;
    expect(joined, isTrue);
  });
  test(
    'failed metadata cleanup retains exact retry owner and leaves root usable',
    () async {
      var cleanups = 0;
      respond = (call) {
        if (call.method == 'retryWalletSelectionCleanup' && ++cleanups == 1) {
          throw PlatformException(code: 'selection_cleanup_pending');
        }
        if (call.method == 'readWalletSelection') return selection();
        return null;
      };
      await expectLater(
        ports.closeMetadataCallbacks(),
        throwsA(isA<PlatformException>()),
      );
      await ports.closeMetadataCallbacks();
      expect(cleanups, 2);
      expect(await custody.readWalletSelection(), selection());
      expect(calls.where((m) => m == 'cancel' || m == 'cleanup'), isEmpty);
    },
  );
  test(
    'lost publication reply uses same-port cleanup/readback and never republishes',
    () async {
      final lost = Completer<Object?>();
      releases.add(() {
        if (!lost.isCompleted) lost.complete(null);
      });
      respond = (call) {
        if (call.method == 'publishWalletSelection') {
          journal = selection();
          return lost.future;
        }
        if (call.method == 'readWalletSelection') return journal;
        return null;
      };
      final writing = expectLater(
        ports.publishSelection(null, selection()),
        throwsA(isA<ExperimentalWalletSelectionPublicationUncertain>()),
      );
      // Real async timeout: MethodChannel futures cross the widget fake-clock
      // boundary, so pumping virtual time before admission can miss the timer.
      await writing.timeout(const Duration(seconds: 8));
      expect(await ports.readSelection(), selection());
      expect(calls.where((m) => m == 'publishWalletSelection').length, 1);
      lost.completeError(PlatformException(code: 'late_old_reply'));
      await Future<void>.delayed(Duration.zero);
      await ports.closeMetadataCallbacks();
      expect(calls.where((m) => m == 'cancel' || m == 'cleanup'), isEmpty);
    },
  );
}
