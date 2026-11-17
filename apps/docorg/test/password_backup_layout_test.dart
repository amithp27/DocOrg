import 'dart:io';
import 'dart:ui' as ui;

import 'package:docorg/l10n/interface_text.dart';
import 'package:docorg/main.dart';
import 'package:docorg/l10n/offline_fonts.dart';
import 'package:flutter/services.dart';
import 'package:docorg/widgets/backup_password_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  var fontsLoaded = false;
  Future<void> fonts(WidgetTester t) async {
    if (fontsLoaded) return;
    for (final family in docSafeFontFallbacks) {
      final loader = FontLoader(family)
        ..addFont(rootBundle.load('assets/fonts/$family.ttf'));
      await t.runAsync(loader.load);
    }
    for (final entry in {
      'sans-serif': 'Roboto-Regular.ttf',
      'MaterialIcons': 'MaterialIcons-Regular.otf',
    }.entries) {
      final loader = FontLoader(entry.key)
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '../../.toolchains/flutter/bin/cache/artifacts/material_fonts/${entry.value}',
              ).readAsBytesSync(),
            ),
          ),
        );
      await t.runAsync(loader.load);
    }
    fontsLoaded = true;
  }

  for (final code in ['en', 'hi', 'ml', 'ta', 'kn', 'as', 'bn', 'gu', 'ur']) {
    for (final creating in [true, false]) {
      testWidgets(
        '$code password ${creating ? 'setup' : 'restore'} at 320px and 200% text',
        (t) async {
          await fonts(t);
          t.view.physicalSize = const Size(320, 720);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = 2;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          late BuildContext context;
          final capture = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: capture,
              child: DocSafeApp(
                home: Builder(
                  builder: (c) {
                    context = c;
                    return const Scaffold(body: Text('Fictional wallet'));
                  },
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          DocSafeLocaleScope.maybeOf(context)!.select(code);
          await t.pumpAndSettle();
          final result = DocSafeBackupPasswordPrompt().show(
            context,
            creating: creating,
            publicHint: 'A fictional place • {name}',
          );
          await t.pumpAndSettle();
          expect(
            Directionality.of(t.element(find.byType(AlertDialog))),
            code == 'ur' ? TextDirection.rtl : TextDirection.ltr,
          );
          expect(t.takeException(), isNull);
          final field = find.byKey(const ValueKey('backup-password'));
          await t.ensureVisible(field);
          await t.enterText(field, 'A synthetic password');
          await t.pumpAndSettle();
          if (creating) {
            final confirmation = find.byKey(
              const ValueKey('backup-password-confirm'),
            );
            await t.ensureVisible(confirmation);
            await t.enterText(confirmation, 'A synthetic password');
            final hint = find.byKey(const ValueKey('backup-password-hint'));
            await t.ensureVisible(hint);
            await t.enterText(hint, 'A fictional place');
          }
          await t.pumpAndSettle();
          final button = find.widgetWithText(
            FilledButton,
            interfaceMessage(context, 'Continue'),
          );
          final rect = t.getRect(button);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(320));
          expect(rect.bottom, lessThanOrEqualTo(720));
          if (code == 'en' || code == 'ur') {
            await t.runAsync(() async {
              final boundary =
                  capture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: 1);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              final target = File(
                '../../.local/verification/password-layout/$code-${creating ? 'setup' : 'restore'}.png',
              );
              target.parent.createSync(recursive: true);
              target.writeAsBytesSync(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await t.tap(button);
          await t.pumpAndSettle();
          final input = await result;
          expect(input, isNotNull);
          input!.dispose();
          expect(find.byType(AlertDialog), findsNothing);
          expect(find.text('Fictional wallet'), findsOneWidget);
          expect(t.takeException(), isNull);
        },
      );
    }
  }
}
