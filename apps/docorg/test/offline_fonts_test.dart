import 'dart:io';
import 'dart:ui' as ui;

import 'package:docorg/l10n/offline_fonts.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const samples = [
  'English · Documents',
  'हिन्दी · दस्तावेज़',
  'മലയാളം · രേഖകൾ',
  'தமிழ் · ஆவணங்கள்',
  'ಕನ್ನಡ · ದಾಖಲೆಗಳು',
  'অসমীয়া · ৰ ৱ নথি',
  'বাংলা · নথি',
  'ગુજરાતી · દસ્તાવેજો',
  'اردو · دستاویزات',
];

void main() {
  testWidgets(
    'bundled fallback fonts load offline and preserve all nine script samples',
    (tester) async {
      for (final family in docSafeFontFallbacks) {
        final loader = FontLoader(family)
          ..addFont(rootBundle.load('assets/fonts/$family.ttf'));
        await tester.runAsync(loader.load);
        final license = await tester.runAsync(
          () => rootBundle.loadString('assets/fonts/$family-OFL.txt'),
        );
        expect(license, contains('SIL OPEN FONT LICENSE'));
      }
      final latin = FontLoader('sans-serif')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '../../.toolchains/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
              ).readAsBytesSync(),
            ),
          ),
        );
      await tester.runAsync(latin.load);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 900);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final capture = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: capture,
          child: DocSafeApp(
            home: Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'DocSafe · offline script rendering',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      for (var i = 0; i < samples.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Column(
                            crossAxisAlignment: i == 8
                                ? CrossAxisAlignment.end
                                : CrossAxisAlignment.start,
                            children: [
                              Text(
                                samples[i],
                                textDirection: i == 8
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                style: const TextStyle(fontSize: 22),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                samples[i],
                                textDirection: i == 8
                                    ? TextDirection.rtl
                                    : TextDirection.ltr,
                                style: const TextStyle(fontSize: 9.5),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final value in samples) {
        expect(find.text(value), findsNWidgets(2));
      }
      expect(tester.takeException(), isNull);
      final destination = Platform.environment['DOCSAFE_FONT_CAPTURE'];
      if (destination != null) {
        await tester.runAsync(() async {
          final image =
              await (capture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage(pixelRatio: 1);
          try {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File(destination).writeAsBytes(bytes!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
    },
  );
}
