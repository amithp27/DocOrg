import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_selection_discovery.dart';
import 'package:vault_crypto/experimental_wallet_selection.dart';

String hex(int n) => n.toRadixString(16).padLeft(32, '0');
Uint8List id(int n) => Uint8List(16)..[15] = n;
Uint8List selection() => Uint8List(1716)
  ..setRange(0, 8, [68, 83, 87, 83, 1, 1, 1, 0])
  ..[8] = 1
  ..setRange(20, 36, id(1))
  ..setRange(68, 84, id(12))
  ..setRange(84, 100, id(3))
  ..setRange(100, 116, id(4))
  ..[147] = 5
  ..[1715] = 7;

final class Channel extends MethodChannel {
  Channel() : super('docsafe.test.selection-discovery');
  FutureOr<Object?> Function(String, Map<dynamic, dynamic>)? respond;
  final calls = <(String, Map<dynamic, dynamic>)>[];
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    final args = Map<dynamic, dynamic>.from(arguments as Map? ?? {});
    calls.add((method, args));
    if (respond != null) return (await respond!(method, args)) as T?;
    if (method == 'readRetainedWalletState') {
      return {'record': Uint8List(223), 'head': Uint8List(129)} as T?;
    }
    return null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Channel channel;
  final releases = <void Function()>[];
  Completer<Object?> held() {
    final gate = Completer<Object?>();
    releases.add(() {
      if (!gate.isCompleted) gate.complete(null);
    });
    return gate;
  }

  setUp(() {
    channel = Channel();
    releases.clear();
  });
  tearDown(() async {
    for (final release in releases) {
      release();
    }
    channel.respond = null;
    await ExperimentalAndroidSelectionDiscovery.retryRetainedCleanup();
  });
  test('untrusted syntax chooses only existing exact target, no missing or requested fallback', () {
    expect(
      experimentalSelectionHintLocator(
        enrollments: [hex(12), hex(13)],
        requested: null,
        selection: selection(),
      ),
      hex(12),
    );
    expect(
      experimentalSelectionHintLocator(
        enrollments: [hex(12)],
        requested: hex(12),
        selection: selection(),
      ),
      hex(12),
    );
    for (final requested in [hex(13), hex(99), true]) {
      expect(
        () => experimentalSelectionHintLocator(
          enrollments: [hex(12), hex(13)],
          requested: requested,
          selection: selection(),
        ),
        throwsFormatException,
      );
    }
    expect(
      () => experimentalSelectionHintLocator(
        enrollments: [hex(13)],
        requested: null,
        selection: selection(),
      ),
      throwsFormatException,
    );
    for (final bytes in [
      Uint8List(1715),
      Uint8List(1717),
      selection()..[4] = 2,
      selection()..[8] = 99,
    ]) {
      expect(
        () => experimentalSelectionHintLocator(
          enrollments: [hex(12)],
          requested: null,
          selection: bytes,
        ),
        throwsFormatException,
      );
    }
  });
  test('missing hint preserves legacy unique/explicit/multiple behavior and validates entries', () {
    expect(
      experimentalSelectionHintLocator(
        enrollments: [hex(12)],
        requested: null,
        selection: null,
      ),
      hex(12),
    );
    expect(
      experimentalSelectionHintLocator(
        enrollments: [hex(12), hex(13)],
        requested: null,
        selection: null,
      ),
      isNull,
    );
    expect(
      experimentalSelectionHintLocator(
        enrollments: [],
        requested: null,
        selection: null,
      ),
      isNull,
    );
    expect(
      experimentalSelectionHintLocator(
        enrollments: [hex(12), hex(13)],
        requested: hex(13),
        selection: null,
      ),
      hex(13),
    );
    for (final entries in [
      [hex(12), hex(12)],
      ['0' * 32],
      ['invalid'],
    ]) {
      expect(
        () => experimentalSelectionHintLocator(
          enrollments: entries,
          requested: null,
          selection: null,
        ),
        throwsFormatException,
      );
    }
  });
  test('discovery construction performs no IO; readonly reply is copied and only metadata RPCs are used', () async {
    final owner = ExperimentalAndroidSelectionDiscovery(channel: channel);
    expect(channel.calls, isEmpty);
    final raw = selection().asUnmodifiableView();
    channel.respond = (m, args) => m == 'readWalletSelection' ? raw : null;
    final copy = await owner.read();
    copy![0] = 99;
    expect(raw[0], 68);
    await owner.close();
    expect(owner.isReleased, isTrue);
    expect(channel.calls.map((c) => c.$1), [
      'readWalletSelection',
      'retryWalletSelectionCleanup',
    ]);
    expect(
      channel.calls.where(
        (c) => ['cancel', 'cleanup', 'wrap', 'unwrap'].contains(c.$1),
      ),
      isEmpty,
    );
  });
  test('malformed/unsupported native response is explicit and needs cleanup before retry', () async {
    final owner = ExperimentalAndroidSelectionDiscovery(channel: channel);
    channel.respond = (m, args) =>
        m == 'readWalletSelection' ? Uint8List(1715) : null;
    await expectLater(owner.read(), throwsFormatException);
    await expectLater(owner.read(), throwsStateError);
    await owner.retryCleanup();
    channel.respond = (m, args) {
      if (m == 'readWalletSelection') {
        throw PlatformException(code: 'selection_format_unsupported');
      }
      return null;
    };
    await expectLater(
      owner.read(),
      throwsA(isA<ExperimentalUnsupportedWalletSelectionFormat>()),
    );
    await owner.close();
  });
  test('disposed pending result joins before replacement; failed close owner remains reachable', () async {
    final gate = held(), entered = Completer<void>();
    var cleanups = 0;
    final owner = ExperimentalAndroidSelectionDiscovery(channel: channel);
    channel.respond = (m, args) {
      if (m == 'readWalletSelection') {
        entered.complete();
        return gate.future;
      }
      if (m == 'retryWalletSelectionCleanup' && ++cleanups == 1) {
        throw PlatformException(code: 'selection_cleanup_pending');
      }
      return null;
    };
    final reading = expectLater(owner.read(), throwsStateError);
    await entered.future;
    await expectLater(owner.close(), throwsA(isA<PlatformException>()));
    expect(
      () => ExperimentalAndroidSelectionDiscovery(channel: channel),
      throwsStateError,
    );
    var joined = false;
    final retry = ExperimentalAndroidSelectionDiscovery.retryRetainedCleanup()
      ..then((_) => joined = true);
    await Future<void>.delayed(Duration.zero);
    expect(joined, isFalse);
    gate.complete(selection());
    await reading;
    await retry;
    expect(joined, isTrue);
    final replacement = ExperimentalAndroidSelectionDiscovery(channel: channel);
    await replacement.close();
    expect(
      channel.calls.where((c) => c.$1 == 'cancel' || c.$1 == 'cleanup'),
      isEmpty,
    );
  });
  test('lost codec times out internally; exact cleanup permits new read and late old error cannot clear it', () async {
    final old = held(), fresh = held();
    final owner = ExperimentalAndroidSelectionDiscovery(channel: channel);
    channel.respond = (m, args) =>
        m == 'readWalletSelection' ? old.future : null;
    await expectLater(
      owner.read(),
      throwsA(isA<TimeoutException>()),
    ); // Real bounded six seconds.
    await expectLater(owner.read(), throwsStateError);
    await owner.retryCleanup();
    channel.respond = (m, args) =>
        m == 'readWalletSelection' ? fresh.future : null;
    final reading = owner.read();
    old.completeError(PlatformException(code: 'late_old_reply'));
    await Future<void>.delayed(Duration.zero);
    await expectLater(owner.read(), throwsStateError);
    fresh.complete(selection());
    expect(await reading, selection());
    await owner.close();
  });
  test('guard metadata failed cleanup remains retryable and closed callbacks admit no new IO', () async {
    final guard = experimentalAndroidSelectionGuard(
      selection(),
      metadataChannel: channel,
    );
    var cleanups = 0;
    channel.respond = (m, args) {
      if (m == 'retryWalletSelectionCleanup' && ++cleanups == 1) {
        throw PlatformException(code: 'cleanup_failed');
      }
      return null;
    };
    await expectLater(
      guard.closeMetadataCallbacks(),
      throwsA(isA<PlatformException>()),
    );
    final before = channel.calls.length;
    final source = ExperimentalWalletSelectionGuard(
      locator: id(7),
      storeId: id(8),
      enrollmentSha256: Uint8List(32)..[0] = 1,
      reviewedHeadSha256: Uint8List(32)..[0] = 2,
    );
    await expectLater(guard.readGuard(source), throwsStateError);
    expect(channel.calls.length, before);
    await guard.closeMetadataCallbacks();
    expect(cleanups, 2);
  });
  test('no-IO guard factory freezes bytes and maps only exact key-free guard metadata bindings', () async {
    final raw = selection();
    final guard = experimentalAndroidSelectionGuard(
      raw,
      metadataChannel: channel,
    );
    expect(channel.calls, isEmpty);
    raw[0] = 99;
    expect(guard.rawSelection[0], 68);
    final copy = guard.rawSelection;
    copy[0] = 0;
    expect(guard.rawSelection[0], 68);
    final source = ExperimentalWalletSelectionGuard(
      locator: id(7),
      storeId: id(8),
      enrollmentSha256: Uint8List(32)..[0] = 1,
      reviewedHeadSha256: Uint8List(32)..[0] = 2,
    );
    expect((await guard.readGuard(source)).enrollment.length, 223);
    expect(channel.calls.last.$1, 'readRetainedWalletState');
    expect(channel.calls.last.$2['enrollment'], hex(7));
    expect(channel.calls.last.$2['store'], id(8));
    await guard.closeMetadataCallbacks();
    expect(
      channel.calls.where(
        (c) => ['cancel', 'cleanup', 'wrap', 'unwrap'].contains(c.$1),
      ),
      isEmpty,
    );
  });
}
