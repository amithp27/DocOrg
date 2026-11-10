import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/dev/experimental_android_private_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('docsafe.experimental.private_view');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const handle = '11111111111111111111111111111111';
  ExperimentalAndroidPrivateView view() => ExperimentalAndroidPrivateView(
    enrollment: handle,
    storeId: Uint8List(16),
  );
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  for (final revokedDuringRead in [false, true]) {
    test(
      'read-only platform pixels preserve ownership; revoked=$revokedDuringRead',
      () async {
        const codec = StandardMethodCodec();
        var reads = 0;
        final reading = Completer<void>();
        final release = Completer<void>();
        ByteData? borrowed;
        messenger.setMockMessageHandler(channel.name, (data) async {
          final call = codec.decodeMethodCall(data!);
          Object? result;
          switch (call.method) {
            case 'create':
              result = {'view': handle, 'remainingMillis': 30000};
            case 'render':
              result = {'width': 1, 'height': 1, 'pages': 1, 'page': 0};
            case 'readFrame':
              if (reads++ == 0) {
                reading.complete();
                if (revokedDuringRead) await release.future;
                result = Uint8List.fromList([241, 203, 127, 255]);
              }
          }
          final encoded = codec.encodeSuccessEnvelope(result);
          final reply = ByteData.sublistView(
            Uint8List.sublistView(encoded).asUnmodifiableView(),
          );
          if (result is Uint8List) borrowed = reply;
          return reply;
        });
        final sink = view();
        await sink.append(Uint8List.fromList([1]));
        await sink.seal();
        final rendering = sink.render(kind: 'image/png');
        if (revokedDuringRead) {
          final rejected = expectLater(rendering, throwsStateError);
          await reading.future;
          sink.revoke();
          release.complete();
          await rejected;
        } else {
          final frame = await rendering;
          expect(frame.rgba, [241, 203, 127, 255]);
          frame.dispose();
          expect(frame.rgba, [0, 0, 0, 0]);
        }
        expect(codec.decodeEnvelope(borrowed!), [241, 203, 127, 255]);
        await sink.discard();
      },
    );
  }
  test(
    'private staging rejects concurrent append and seal while opening',
    () async {
      final created = Completer<Object?>(), started = Completer<void>();
      var appends = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'create') {
          started.complete();
          return created.future;
        }
        if (call.method == 'append') appends++;
        return null;
      });
      final sink = view();
      final first = sink.append(Uint8List.fromList([1]));
      await started.future;
      await expectLater(sink.append(Uint8List.fromList([2])), throwsStateError);
      await expectLater(sink.seal(), throwsStateError);
      created.complete({'view': handle, 'remainingMillis': 30000});
      await first;
      sink.onRevoked = () => throw StateError('Observer failed');
      await sink.discard();
      expect(appends, 1);
    },
  );
  test(
    'late stage creation after discard is closed without appending plaintext',
    () async {
      final created = Completer<Object?>(), started = Completer<void>();
      final methods = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        methods.add(call.method);
        if (call.method == 'create') {
          started.complete();
          return created.future;
        }
        return null;
      });
      final sink = view();
      final append = sink.append(Uint8List.fromList([1]));
      final rejected = expectLater(append, throwsStateError);
      await started.future;
      final close = sink.discard();
      created.complete({'view': handle, 'remainingMillis': 30000});
      await rejected;
      await close;
      expect(methods, ['create', 'close']);
    },
  );
  test('exact sealed frame is bounded and owned pixels are cleared', () async {
    final input = Uint8List.fromList([1, 2, 3]),
        native = Uint8List.fromList([241, 203, 127, 255]);
    Uint8List? appendCopy;
    var reads = 0;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return switch (call.method) {
        'create' => {'view': handle, 'remainingMillis': 30000},
        'append' => () {
          appendCopy = (call.arguments as Map)['bytes'] as Uint8List;
          return null;
        }(),
        'render' => {'width': 1, 'height': 1, 'pages': 1, 'page': 0},
        'readFrame' => reads++ == 0 ? native : null,
        _ => null,
      };
    });
    final sink = view();
    await sink.append(input);
    await sink.seal();
    final frame = await sink.render(kind: 'image/png');
    expect(frame.rgba, [241, 203, 127, 255]);
    expect(input, [1, 2, 3]);
    // Method-channel encoding/decoding makes its own copies; only buffers owned
    // by the Dart adapter can be claimed cleared, not the mock's source array.
    expect(appendCopy, [1, 2, 3]);
    frame.dispose();
    expect(frame.rgba, [0, 0, 0, 0]);
    await sink.discard();
    expect(methods.last, 'close');
  });
  test('truncated/oversized frame metadata never returns a frame', () async {
    for (final width in [1, 1441]) {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'create' => {'view': handle, 'remainingMillis': 30000},
          'render' => {'width': width, 'height': 1, 'pages': 1, 'page': 0},
          _ => null,
        },
      );
      final sink = view();
      await sink.append(Uint8List.fromList([1]));
      await sink.seal();
      await expectLater(sink.render(kind: 'image/png'), throwsFormatException);
      await sink.discard();
    }
  });
  test('revocation during late frame reply prevents reading pixels', () async {
    final reply = Completer<Object?>(), started = Completer<void>();
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'view': handle, 'remainingMillis': 30000};
      }
      if (call.method == 'render') {
        started.complete();
        return reply.future;
      }
      if (call.method == 'readFrame') reads++;
      return null;
    });
    final sink = view();
    await sink.append(Uint8List.fromList([1]));
    await sink.seal();
    final rendering = sink.render(kind: 'image/png');
    final rejected = expectLater(rendering, throwsStateError);
    await started.future;
    sink.revoke();
    reply.complete({'width': 1, 'height': 1, 'pages': 1, 'page': 0});
    await rejected;
    await sink.discard();
    expect(reads, 0);
  });
  test('failed native cleanup remains retryable for the exact owner', () async {
    var closes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'create') {
        return {'view': handle, 'remainingMillis': 30000};
      }
      if (call.method == 'close' && ++closes == 1) {
        throw PlatformException(code: 'view_cleanup_pending');
      }
      return null;
    });
    final sink = view();
    await sink.append(Uint8List.fromList([1]));
    await expectLater(sink.discard(), throwsA(isA<PlatformException>()));
    await sink.discard();
    await sink.discard();
    expect(closes, 2);
  });
  test(
    'invalid context/type/chunk and incomplete seal never call native',
    () async {
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        return null;
      });
      expect(
        () => ExperimentalAndroidPrivateView(
          enrollment: 'bad',
          storeId: Uint8List(16),
        ),
        throwsArgumentError,
      );
      final sink = view();
      await expectLater(sink.append(Uint8List(0)), throwsStateError);
      await expectLater(sink.append(Uint8List(65537)), throwsStateError);
      await expectLater(sink.seal(), throwsStateError);
      await expectLater(
        sink.render(kind: 'file:///tmp/example'),
        throwsStateError,
      );
      await sink.discard();
      expect(calls, 0);
    },
  );
}
