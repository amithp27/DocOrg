// Opt-in rendered shared-widget review; fictional RAM wallet only.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/ui_review_host.dart';
import 'package:docorg/main.dart';
import 'package:docorg/l10n/offline_fonts.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final enabled = Platform.environment['DOCSAFE_LAYOUT_CAPTURE'] == '1';
  testWidgets(
    'render shared wallet, profile, preferences, recovery, dialogs and trips at phone and desktop widths',
    (tester) async {
      final output = Directory(Platform.environment['DOCSAFE_LAYOUT_OUTPUT']!);
      output.createSync(recursive: true);
      // flutter_test does not automatically register bundled fallback fonts.
      // The picker shows all scripts even while the interface is English.
      for (final family in docSafeFontFallbacks) {
        final loader = FontLoader(family)
          ..addFont(rootBundle.load('assets/fonts/$family.ttf'));
        await tester.runAsync(loader.load);
      }
      final regular = File(
        '../../.toolchains/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      );
      final font = FontLoader(
        'sans-serif',
      )..addFont(Future.value(ByteData.sublistView(regular.readAsBytesSync())));
      await tester.runAsync(font.load);
      final icons = FontLoader('MaterialIcons')
        ..addFont(
          Future.value(
            ByteData.sublistView(
              File(
                '../../.toolchains/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
              ).readAsBytesSync(),
            ),
          ),
        );
      await tester.runAsync(icons.load);
      final capture = GlobalKey();
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      Future<void> save(String name) async {
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final boundary =
            capture.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 1);
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            File('${output.path}/$name.png')
                .writeAsBytesSync(data!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      for (final size in [
        const Size(390, 844),
        const Size(411, 891),
        const Size(1280, 900),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          RepaintBoundary(
            key: capture,
            child: const DocSafeApp(home: UiReviewHost()),
          ),
        );
        for (
          var i = 0;
          i < 150 &&
              find.byType(ExperimentalEnrolledWalletPage).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byType(ExperimentalEnrolledWalletPage), findsOneWidget);
        await save('wallet-${size.width.toInt()}');
        await tester.tap(find.byTooltip('Add to wallet'));
        await save('wallet-add-${size.width.toInt()}');
        await tester.tap(find.text('Trip'));
        await tester.pumpAndSettle();
        await save('new-trip-${size.width.toInt()}');
        await tester.ensureVisible(find.byKey(const ValueKey('trip-start-date')));
        await tester.tap(find.byKey(const ValueKey('trip-start-date')));
        await save('new-trip-calendar-${size.width.toInt()}');
        expect(find.widgetWithText(TextButton,'Done'),findsOneWidget);
        expect(tester.widget<Visibility>(find.byKey(const ValueKey('trip-form-save-visibility'))).visible,isFalse);
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('User'));

        await save('profile-${size.width.toInt()}');
        for (final entry in {
          'Edit family member': 'family-edit',
          'Add family member': 'family-add',
          'Remove family member': 'family-linked-removal',
        }.entries) {
          await tester.ensureVisible(find.byTooltip(entry.key));
          await tester.tap(find.byTooltip(entry.key));
          await save('${entry.value}-${size.width.toInt()}');
          if (entry.key == 'Remove family member') {
            // The fictional member is linked; refusal is inline, not a dialog.
            expect(
              find.text(
                'This member has linked documents or trips. Reassign them before removing the member.',
              ),
              findsOneWidget,
            );
          } else {
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
        }
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('User'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(find.text('Preferences'));
        await tester.tap(find.text('Preferences'));
        await save('preferences-${size.width.toInt()}');
        for (final entry in {
          'preference-backup': 'backup-frequency',
          'preference-storage': 'storage-usage',
          'preference-sort': 'default-sorting',
        }.entries) {
          await tester.ensureVisible(find.byKey(ValueKey(entry.key)));
          await tester.tap(find.byKey(ValueKey(entry.key)));
          await save('${entry.value}-${size.width.toInt()}');
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
        }

        await tester.ensureVisible(
          find.byKey(const ValueKey('preference-language')),
        );
        await tester.tap(find.byKey(const ValueKey('preference-language')));
        await save('language-picker-${size.width.toInt()}');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('preference-recovery')),
        );
        await tester.tap(find.byKey(const ValueKey('preference-recovery')));
        await save('backup-recovery-${size.width.toInt()}');
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Sample Kerala trip'));
        await save('trip-${size.width.toInt()}');
        await tester.tap(find.byKey(const ValueKey('trip-start-date')));
        await save('trip-range-calendar-${size.width.toInt()}');
        await tester.tap(find.byType(CloseButton));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('open-trip-tasks')),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.byKey(const ValueKey('open-trip-tasks')));
        await save('trip-tasks-${size.width.toInt()}');
        await tester.tap(find.byTooltip('Add task'));
        await save('trip-task-editor-${size.width.toInt()}');
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Traveller IDs'),
          -100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(find.text('Traveller IDs'));
        await save('trip-travellers-${size.width.toInt()}');
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('tripDocumentSearch')),
          140,
          scrollable: find.byType(Scrollable).first,
        );
        await save('trip-search-${size.width.toInt()}');
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Family insurance'));
        await save('document-${size.width.toInt()}');
        await tester.tap(find.byTooltip('Delete document'));
        await save('document-delete-${size.width.toInt()}');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();

        await tester.tap(find.byTooltip('Edit document name'));
        await save('document-edit-${size.width.toInt()}');
        await tester.ensureVisible(
          find.byKey(const ValueKey('documentReminderDraft')),
        );
        await tester.tap(find.byKey(const ValueKey('documentReminderDraft')));
        await save('document-reminder-${size.width.toInt()}');
        await tester.tap(find.byKey(const ValueKey('expiryDate')));
        await save('document-reminder-calendar-${size.width.toInt()}');
        await tester.tap(find.text('Cancel').last);
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();

        final page = tester.widget<ExperimentalEnrolledWalletPage>(
          find.byType(ExperimentalEnrolledWalletPage),
        );
        final original = page.controller.reviewedListing!.documents.singleWhere(
          (doc) => doc.name == 'Family insurance',
        );
        await page.controller.renameDocument(
          documentId: original.documentId,
          reviewedHead: page.controller.reviewedListing!.head,
          name: 'Family insurance updated',
          action: page.controller.beginAction(),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Family insurance updated'));
        await save('document-updated-${size.width.toInt()}');
        await tester.tap(find.byType(BackButton).first);
        await tester.pumpAndSettle();
        await page.controller.lock();
        await save('unlock-${size.width.toInt()}');

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
    },
    skip: !enabled,
  );
}
