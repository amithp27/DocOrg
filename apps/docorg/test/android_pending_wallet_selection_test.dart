import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:vault_crypto/experimental_pending_wallet_selection.dart';

const channel = MethodChannel('docsafe.test.pending.wallet');
Uint8List id(int n) => Uint8List(16)..[15] = n;
String hex(int n) => n.toRadixString(16).padLeft(32, '0');
Uint8List hint() => ExperimentalPendingWalletSelection(
  kind: ExperimentalPendingWalletSelectionKind.restore,
  operationId: id(1),
  locator: id(2),
  storeId: id(4),
  enrollmentSha256: Uint8List(32)..[31] = 5,
  verifiedHeadSha256: Uint8List(32)..[31] = 6,
  observedSelectionSha256:
      ExperimentalPendingWalletSelection.observedSelectionDigest(null),
).encode();
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ExperimentalAndroidRootCustody custody;
  final calls = <String>[];
  Uint8List? current;
  FutureOr<Object?> Function(MethodCall)? respond;
  setUp(() {
    calls.clear();
    current = null;
    respond = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (respond != null) return respond!(call);
      if (call.method == 'wrap') {
        return {
          'envelope': Uint8List(100),
          'backing': 'TEE',
          'enrollment': hex(2),
          'store': id(4),
        };
      }
      if (call.method == 'readPendingWalletSelection') return current;
      if (call.method == 'stagePendingWalletSelection') {
        current = Uint8List.fromList(
          (call.arguments as Map)['next'] as Uint8List,
        );
      }
      if (call.method == 'clearPendingWalletSelection') current = null;
      return null;
    });
    custody = ExperimentalAndroidRootCustody(
      channel: channel,
      createEnrollment: true,
    );
  });
  tearDown(() async {
    respond = null;
    await custody.retryWalletSelectionCleanup();
    await custody.close();
    messenger.setMockMethodCallHandler(channel, null);
  });
  Future<void> reserve() async {
    final key = Uint8List(32)..[0] = 7;
    await custody.wrap(key, id(3));
    key.fillRange(0, key.length, 0);
  }

  test('cold metadata read performs no authentication and returns strict defensive copies', () async {
    current = hint().asUnmodifiableView();
    final value = (await custody.readPendingWalletSelection())!;
    value[0] = 0;
    expect(current![0], 68);
    expect(calls, ['readPendingWalletSelection']);
    await custody.retryWalletSelectionCleanup();
    expect(
      calls.where((m) => ['cancel', 'cleanup', 'wrap', 'unwrap'].contains(m)),
      isEmpty,
    );
  });
  test('fresh unpublished binding stages strict copied bytes; clear uses exact observed record', () async {
    await expectLater(
      custody.stagePendingWalletSelection(
        next: hint(),
        enrollmentRecord: Uint8List(223),
      ),
      throwsStateError,
    );
    expect(calls, isEmpty);
    await reserve();
    calls.clear();
    final bytes = hint();
    await custody.stagePendingWalletSelection(
      next: bytes,
      enrollmentRecord: Uint8List(223),
    );
    bytes[0] = 0;
    expect(await custody.readPendingWalletSelection(), hint());
    await custody.clearPendingWalletSelection(hint());
    expect(await custody.readPendingWalletSelection(), isNull);
    expect(calls, [
      'stagePendingWalletSelection',
      'readPendingWalletSelection',
      'clearPendingWalletSelection',
      'readPendingWalletSelection',
    ]);
    expect(
      calls.where(
        (m) => m == 'publishEnrollment' || m == 'cancel' || m == 'cleanup',
      ),
      isEmpty,
    );
  });
  test('lost stage acknowledgement retains exact intent and blocks blind retry until cleanup/readback', () async {
    await reserve();
    calls.clear();
    respond = (call) {
      if (call.method == 'stagePendingWalletSelection') {
        current = hint();
        throw PlatformException(code: 'pending_selection_uncertain');
      }
      if (call.method == 'readPendingWalletSelection') return current;
      return null;
    };
    ExperimentalPendingWalletSelectionUncertain? held;
    try {
      await custody.stagePendingWalletSelection(
        next: hint(),
        enrollmentRecord: Uint8List(223),
      );
    } on ExperimentalPendingWalletSelectionUncertain catch (error) {
      held = error;
    }
    expect(held, isNotNull);
    expect(held!.next, hint());
    final external = held.next!;
    external[0] = 0;
    expect(held.next, hint());
    await expectLater(
      custody.stagePendingWalletSelection(
        next: hint(),
        enrollmentRecord: Uint8List(223),
      ),
      throwsStateError,
    );
    await custody.retryWalletSelectionCleanup();
    await expectLater(
      custody.publishEnrollment(Uint8List(223)),
      throwsStateError,
    );
    expect(calls.where((m) => m == 'publishEnrollment'), isEmpty);
    expect(await custody.readPendingWalletSelection(), hint());
    expect(calls.where((m) => m == 'stagePendingWalletSelection').length, 1);
    expect(
      calls.where(
        (m) => m == 'cancel' || m == 'cleanup' || m == 'publishEnrollment',
      ),
      isEmpty,
    );
    await custody.publishEnrollment(Uint8List(223));
    expect(calls.where((m) => m == 'publishEnrollment').length, 1);
  });
  test(
    'absent or foreign actual hint never releases lost-stage publication fence',
    () async {
      await reserve();
      calls.clear();
      var failStage = true;
      respond = (call) {
        if (call.method == 'stagePendingWalletSelection' && failStage) {
          throw PlatformException(code: 'pending_selection_uncertain');
        }
        if (call.method == 'readPendingWalletSelection') return current;
        return null;
      };
      await expectLater(
        custody.stagePendingWalletSelection(
          next: hint(),
          enrollmentRecord: Uint8List(223),
        ),
        throwsA(isA<ExperimentalPendingWalletSelectionUncertain>()),
      );
      await custody.retryWalletSelectionCleanup();
      for (final observed in [null, hint()..[23] = 9]) {
        current = observed;
        await custody.readPendingWalletSelection();
        await expectLater(
          custody.publishEnrollment(Uint8List(223)),
          throwsStateError,
        );
        await expectLater(
          custody.publishWalletSelection(expected: null, next: Uint8List(1716)),
          throwsStateError,
        );
        expect(
          calls.where(
            (m) => m == 'publishEnrollment' || m == 'publishWalletSelection',
          ),
          isEmpty,
        );
      }
      current = hint();
      failStage = false;
      expect(await custody.readPendingWalletSelection(), hint());
      await custody.publishEnrollment(Uint8List(223));
      expect(calls.where((m) => m == 'publishEnrollment').length, 1);
    },
  );
  test('malformed and future native hints fail closed without treating them as absence', () async {
    for (final bytes in [Uint8List(151), hint()..[4] = 2]) {
      current = bytes;
      await expectLater(
        custody.readPendingWalletSelection(),
        throwsA(
          anyOf(
            isA<FormatException>(),
            isA<ExperimentalUnsupportedPendingWalletSelectionFormat>(),
          ),
        ),
      );
      await custody.retryWalletSelectionCleanup();
      expect(current, bytes);
    }
    expect(
      calls.where(
        (m) =>
            m == 'clearPendingWalletSelection' ||
            m == 'stagePendingWalletSelection',
      ),
      isEmpty,
    );
  });
  test('pending raw read times out internally; metadata join permits new read and ignores old late reply', () async {
    final old = Completer<Object?>();
    var reads = 0;
    respond = (call) =>
        call.method == 'readPendingWalletSelection' && ++reads == 1
        ? old.future
        : call.method == 'readPendingWalletSelection'
        ? hint()
        : null;
    final reading = expectLater(
      custody.readPendingWalletSelection(),
      throwsA(isA<TimeoutException>()),
    );
    await reading.timeout(const Duration(seconds: 8));
    await custody.retryWalletSelectionCleanup();
    expect(await custody.readPendingWalletSelection(), hint());
    old.completeError(PlatformException(code: 'late_read_error'));
    await Future<void>.delayed(Duration.zero);
    expect(calls.where((m) => m == 'cancel' || m == 'cleanup'), isEmpty);
  });
}
