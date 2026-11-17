import 'dart:io';
import 'dart:ui' as ui;

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/ui_review_host.dart';
import 'package:docorg/l10n/generated/app_localizations.dart';
import 'package:docorg/l10n/interface_text.dart';
import 'package:docorg/l10n/offline_fonts.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const codes = ['en', 'hi', 'ml', 'ta', 'kn', 'as', 'bn', 'gu', 'ur'];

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

  test('all nine catalogs preserve raw parameters and count boundaries', () {
    const document = 'Save • കുടുംബം “{name}” اردو';
    const source = 'यात्रा {count, plural, other{x}}.png';
    for (final code in codes) {
      final strings = lookupAppLocalizations(Locale(code));
      expect(
        strings.replaceDocumentConfirmation(document, source),
        contains(document),
      );
      expect(
        strings.replaceDocumentConfirmation(document, source),
        contains(source),
      );
      expect(strings.newDocumentType(source), endsWith(source));
      for (final count in [0, 1, 2, 250]) {
        expect(strings.documentFileCount(count), contains('$count'));
        expect(strings.encryptedFileCount(count), contains('$count'));
        expect(strings.tripContentsSummary(count, 32), contains('32'));
      }
      if (code != 'en') {
        expect(strings.msgSave, isNot('Save'));
        expect(strings.msgTripDates, isNot('Trip dates'));
      }
    }
  });

  for (final code in codes) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        '$code real wallet/trip/tasks and saved data at text scale $scale',
        (t) async {
          await fonts(t);
          t.view.physicalSize = Size(scale == 1 ? 390 : 320, 844);
          t.view.devicePixelRatio = 1;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          final capture = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: capture,
              child: DocSafeApp(
                home: Builder(
                  builder: (context) => MaterialApp(
                    locale: Locale(code),
                    debugShowCheckedModeBanner: false,
                    supportedLocales: AppLocalizations.supportedLocales,
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    theme: Theme.of(context),
                    home: const UiReviewHost(),
                  ),
                ),
              ),
            ),
          );
          for (
            var i = 0;
            i < 150 &&
                find.byType(ExperimentalEnrolledWalletPage).evaluate().isEmpty;
            i++
          ) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump(const Duration(milliseconds: 16));
          }
          await t.pumpAndSettle();
          final page = t.widget<ExperimentalEnrolledWalletPage>(
            find.byType(ExperimentalEnrolledWalletPage),
          );
          final wallet = page.controller;
          final before = wallet.reviewedListing!.head.toList();
          final names = wallet.reviewedListing!.documents
              .map((d) => d.name)
              .toList();
          final context = t.element(
            find.byType(ExperimentalEnrolledWalletPage),
          );
          expect(
            Directionality.of(context),
            code == 'ur' ? TextDirection.rtl : TextDirection.ltr,
          );
          final query = find.byKey(const ValueKey('storedDocumentSearch'));
          final passport = interfaceMessage(context, 'Passport');
          await t.enterText(query, passport);
          await t.pumpAndSettle();
          expect(find.text('Sample passport'), findsOneWidget);
          expect(t.widget<TextField>(query).controller!.text, passport);
          await t.enterText(query, '');
          await t.pumpAndSettle();
          FocusManager.instance.primaryFocus?.unfocus();
          await t.pumpAndSettle();
          await t.scrollUntilVisible(
            find.text('Sample Kerala trip').hitTestable(),
            140,
            scrollable: find.byType(Scrollable).first,
          );
          await t.tap(find.text('Sample Kerala trip'));
          await t.pumpAndSettle();
          final strings = lookupAppLocalizations(Locale(code));
          expect(find.text(strings.msgTripDates), findsOneWidget);
          final tasks = find.byKey(const ValueKey('open-trip-tasks'));
          await t.scrollUntilVisible(
            tasks.hitTestable(),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          await t.tap(tasks);
          await t.pumpAndSettle();
          expect(
            find.byKey(const ValueKey('trip-tasks-sheet')),
            findsOneWidget,
          );
          expect(find.text(strings.msgTasks), findsWidgets);
          expect(find.text('Collect the visa'), findsOneWidget);
          expect(
            t
                .widget<Text>(find.byKey(const ValueKey('trip-task-progress')))
                .textDirection,
            TextDirection.ltr,
          );
          expect(wallet.reviewedListing!.head, before);
          expect(wallet.reviewedListing!.documents.map((d) => d.name), names);
          expect(t.takeException(), isNull);
          final output = Platform.environment['DOCSAFE_LANGUAGE_RENDERS'];
          if (output != null) {
            await t.runAsync(() async {
              final boundary =
                  capture.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              final image = await boundary.toImage(pixelRatio: 1);
              try {
                final data = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                final target = File('$output/$code-${scale.toInt()}.png');
                target.parent.createSync(recursive: true);
                target.writeAsBytesSync(data!.buffer.asUint8List());
              } finally {
                image.dispose();
              }
            });
          }
          await t.pumpWidget(const SizedBox.shrink());
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
        },
      );
    }
  }
}
