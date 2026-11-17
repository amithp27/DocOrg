import 'package:docorg/widgets/expiry_reminder_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_preferences.dart';

final initial = DocumentExpiryReminder(
  documentId: '1' * 32,
  sourceAssetIds: {'2' * 32},
  expiresOn: ReminderDay(2027, 1, 31),
);

void main() {
  testWidgets('date is optional until selected; save remains disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DocSafeExpiryReminderEditor(
          documentId: initial.documentId,
          sourceAssetIds: initial.sourceAssetIds,
        ),
      ),
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('expirySave')))
          .onPressed,
      isNull,
    );
    expect(tester.testTextInput.isVisible, isFalse);
    expect(find.byKey(const ValueKey('expiryRemove')), findsNothing);
  });
  testWidgets(
    'Save confirms replacement source; Remove and Cancel have distinct results',
    (tester) async {
      ExpiryReminderEdit? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<ExpiryReminderEdit>(
                    context: context,
                    builder: (_) => DocSafeExpiryReminderEditor(
                      documentId: initial.documentId,
                      sourceAssetIds: {'3' * 32},
                      initial: initial,
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(
        find.text('File replaced. Save to confirm the date for this file.'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('expirySave')));
      await tester.pumpAndSettle();
      expect(result!.reminder!.expiresOn, initial.expiresOn);
      expect(result!.reminder!.sourceAssetIds, {'3' * 32});
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(result, isNull);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('expiryRemove')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.reminder, isNull);
    },
  );
  for (final direction in TextDirection.values) {
    testWidgets('expiry popup fits narrow screen with large text $direction', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: Directionality(textDirection: direction, child: child!),
          ),
          home: DocSafeExpiryReminderEditor(
            documentId: initial.documentId,
            sourceAssetIds: initial.sourceAssetIds,
            initial: initial,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'document reminder toggle controls timing and recurrence without losing the date',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: DocSafeExpiryReminderEditor(
            documentId: initial.documentId,
            sourceAssetIds: initial.sourceAssetIds,
            initial: initial,
          ),
        ),
      );
      final toggle = find.byKey(const ValueKey('expiry-reminder-toggle'));
      final timing = find.byKey(const ValueKey('expiry-reminder-timing'));
      final repeat = find.byKey(const ValueKey('expiryRepeat'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<PopupMenuButton<int>>(timing).enabled, isFalse);
      expect(
        tester
            .widget<DropdownButtonFormField<ExpiryReminderRepeat>>(repeat)
            .onChanged,
        isNull,
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(tester.widget<PopupMenuButton<int>>(timing).enabled, isTrue);
      expect(
        tester
            .widget<DropdownButtonFormField<ExpiryReminderRepeat>>(repeat)
            .onChanged,
        isNotNull,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('expirySave')))
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
