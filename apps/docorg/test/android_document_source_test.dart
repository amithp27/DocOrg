import 'dart:async';

import 'package:docorg/dev/experimental_android_document_source.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_media.dart';

const channel = MethodChannel(ExperimentalAndroidDocumentSource.channelName);
const sourceId = '00000000000000000000000000000001';
const enrollment = '00000000000000000000000000000002';
Uint8List store() => Uint8List(16)..[15] = 3;
Map<String, Object?> metadata({
  Object? name = 'Synthetic.pdf',
  Object? size,
  Object? media,
}) => {'source': sourceId, 'name': name, 'sizeHint': size, 'mediaType': media};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('input pilot requires an explicit Android debug build; admission stays false', () {
    try {
      for (final platform in TargetPlatform.values) {
        debugDefaultTargetPlatformOverride = platform;
        final enabled =
            kDebugMode &&
            !kIsWeb &&
            const bool.fromEnvironment('DOCSAFE_SOURCE_PILOT') &&
            platform == TargetPlatform.android;
        expect(ExperimentalAndroidDocumentSource.realIntakeAdmitted, false);
        expect(ExperimentalAndroidDocumentSource.developerIntakePilot, enabled);
        expect(
          ExperimentalAndroidDocumentSource.sourceIntakeEnabledForBuild,
          enabled,
        );
      }
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  test(
    'source media hints are optional allowlisted immutable facts only',
    () async {
      Object? media;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'select') return metadata(media: media);
        return null;
      });
      for (final entry in <Object?, ExperimentalDocumentMedia?>{
        null: null,
        'image/png': ExperimentalDocumentMedia.png,
        'image/jpeg': ExperimentalDocumentMedia.jpeg,
        'application/pdf': ExperimentalDocumentMedia.pdf,
        'text/html': null,
        'image/png;extra': null,
      }.entries) {
        media = entry.key;
        final source = (await ExperimentalAndroidDocumentSource.select())!;
        expect(source.declaredMedia, entry.value);
        await source.close();
      }
    },
  );
  test('camera admission failure propagates without any picker or external fallback', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      throw PlatformException(code: 'not_admitted');
    });
    await expectLater(
      ExperimentalAndroidDocumentSource.capture(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'not_admitted',
        ),
      ),
    );
    expect(calls, ['capture']);
  });
  test(
    'generated image factory returns only a bounded native opaque source',
    () async {
      var oversized = false;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'createGeneratedImage') {
          return metadata(
            name: 'Generated camera image',
            size: oversized ? 16 * 1024 * 1024 + 1 : 2048,
            media: 'image/jpeg',
          );
        }
        return null;
      });
      final source = await ExperimentalAndroidDocumentSource.generatedImage();
      expect(source.sizeHint, 2048);
      expect(source.declaredMedia, ExperimentalDocumentMedia.jpeg);
      await source.close();
      oversized = true;
      await expectLater(
        ExperimentalAndroidDocumentSource.generatedImage(),
        throwsFormatException,
      );
      expect(calls, [
        'createGeneratedImage',
        'close',
        'createGeneratedImage',
        'close',
      ]);
    },
  );
  test(
    'generated factory accepts only bounded counts and binds its returned size',
    () async {
      final calls = <String>[];
      var requested = 0;
      var wrong = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'createGenerated') {
          expect((call.arguments as Map).keys, ['bytes']);
          requested = (call.arguments as Map)['bytes'] as int;
          return metadata(size: wrong ? requested + 1 : requested);
        }
        return null;
      });
      for (final bytes in [0, -1, 4 * 1024 * 1024 + 1]) {
        await expectLater(
          ExperimentalAndroidDocumentSource.generated(bytes: bytes),
          throwsArgumentError,
        );
      }
      expect(calls, isEmpty);
      final source = (await ExperimentalAndroidDocumentSource.generated(
        bytes: 196625,
      ));
      expect(source.sizeHint, 196625);
      await source.close();
      wrong = true;
      await expectLater(
        ExperimentalAndroidDocumentSource.generated(bytes: 2),
        throwsFormatException,
      );
      expect(calls, ['createGenerated', 'close', 'createGenerated', 'close']);
    },
  );
  test(
    'close before native open returns prevents any subsequent read',
    () async {
      final opened = Completer<void>(), entered = Completer<void>();
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'select') return metadata();
        if (call.method == 'open') {
          entered.complete();
          await opened.future;
        }
        return null;
      });
      final source = (await ExperimentalAndroidDocumentSource.select())!;
      final failed = expectLater(
        source.read(enrollment: enrollment, storeId: store()).toList(),
        throwsStateError,
      );
      await entered.future;
      await source.close();
      opened.complete();
      await failed;
      expect(calls, ['select', 'open', 'close']);
    },
  );
  test('native admission rejection propagates without a fallback', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      throw PlatformException(code: 'not_admitted');
    });
    await expectLater(
      ExperimentalAndroidDocumentSource.select(),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'not_admitted'),
      ),
    );
    expect(calls, ['select']);
  });
  test('selection cancellation produces no reader or fallback', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    expect(await ExperimentalAndroidDocumentSource.select(), isNull);
    await ExperimentalAndroidDocumentSource.cancelSelection();
    expect(calls, ['select', 'cancelSelection']);
  });
  test('malformed metadata releases exact native source handle', () async {
    var closes = 0;
    Map<String, Object?> reply = metadata();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'select') return reply;
      expect(call.method, 'close');
      expect(call.arguments, {'source': sourceId});
      closes++;
      return null;
    });
    for (final bad in [
      metadata(name: 'bad\nname'),
      metadata(name: ''),
      metadata(name: List.filled(161, 'あ').join()),
      metadata(size: -1),
      metadata(size: ExperimentalAndroidDocumentSource.maxBytes + 1),
      metadata(size: 1.5),
      metadata(media: true),
      metadata(media: List.filled(128, 'x').join()),
    ]) {
      reply = bad;
      await expectLater(
        ExperimentalAndroidDocumentSource.select(),
        throwsFormatException,
      );
    }
    expect(closes, 8);
  });
  test('single-use stream freezes store binding and closes at EOF', () async {
    final calls = <String>[];
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'select') {
        return metadata(size: 1); // hint is not actual size.
      }
      if (call.method == 'open') {
        expect((call.arguments as Map)['store'], store());
        expect((call.arguments as Map)['enrollment'], enrollment);
      }
      if (call.method == 'read' && reads++ == 0) {
        return Uint8List.fromList([1, 2, 3]);
      }
      return null;
    });
    final source = (await ExperimentalAndroidDocumentSource.select())!;
    final callerStore = store();
    final stream = source.read(enrollment: enrollment, storeId: callerStore);
    callerStore.fillRange(0, 16, 0);
    expect(await stream.expand((b) => b).toList(), [1, 2, 3]);
    expect(calls, ['select', 'open', 'read', 'read', 'close']);
    expect(
      () => source.read(enrollment: enrollment, storeId: store()),
      throwsStateError,
    );
    await source.close();
    expect(calls.where((c) => c == 'close').length, 1);
  });
  test(
    'closing pending read suppresses late plaintext without waiting for read',
    () async {
      final pending = Completer<Uint8List>(), reading = Completer<void>();
      var closes = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'select') return metadata();
        if (call.method == 'read') {
          reading.complete();
          return pending.future;
        }
        if (call.method == 'close') closes++;
        return null;
      });
      final source = (await ExperimentalAndroidDocumentSource.select())!;
      final check = expectLater(
        source.read(enrollment: enrollment, storeId: store()).toList(),
        throwsStateError,
      );
      await reading.future;
      await source.close();
      expect(closes, 1);
      pending.complete(Uint8List.fromList([9]));
      await check;
    },
  );
  test(
    'empty oversized and aggregate-over-limit chunks reject before delivery',
    () async {
      var closes = 0, reads = 0, mode = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'select') return metadata();
        if (call.method == 'close') closes++;
        if (call.method == 'read') {
          reads++;
          return Uint8List(
            mode == 0
                ? 0
                : mode == 1
                ? 65537
                : 65536,
          );
        }
        return null;
      });
      for (mode = 0; mode < 3; mode++) {
        reads = 0;
        final source = (await ExperimentalAndroidDocumentSource.select())!;
        var acceptedBytes = 0;
        await expectLater(
          source
              .read(enrollment: enrollment, storeId: store())
              .forEach((chunk) => acceptedBytes += chunk.length),
          throwsFormatException,
        );
        expect(
          acceptedBytes,
          mode == 2 ? ExperimentalAndroidDocumentSource.maxBytes : 0,
        );
        expect(reads, mode == 2 ? 4001 : 1);
      }
      expect(closes, 3);
    },
  );
  test(
    'consumer cancellation closes source and failed cleanup is retryable',
    () async {
      var closes = 0, failClose = false;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'select') return metadata();
        if (call.method == 'read') return Uint8List.fromList([1]);
        if (call.method == 'close') {
          closes++;
          if (failClose) throw PlatformException(code: 'source_cleanup_failed');
        }
        return null;
      });
      final source = (await ExperimentalAndroidDocumentSource.select())!;
      expect(
        await source.read(enrollment: enrollment, storeId: store()).first,
        [1],
      );
      await source.close();
      expect(closes, 1);
      final other = (await ExperimentalAndroidDocumentSource.select())!;
      failClose = true;
      await expectLater(other.close(), throwsA(isA<PlatformException>()));
      failClose = false;
      await other.close();
      expect(closes, 3);
    },
  );
}
