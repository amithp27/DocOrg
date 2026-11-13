import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('icon action accessibility bounds match its actual hit target', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var taps = 0;
      await tester.pumpWidget(
        DocSafeApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerLeft,
              child: DocSafeIconAction(
                label: 'Recovery',
                tooltip: 'Backup & recovery',
                icon: Icons.settings_backup_restore,
                onPressed: () => taps++,
              ),
            ),
          ),
        ),
      );
      final action = find.byType(DocSafeIconAction);
      final button = find.descendant(
        of: action,
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.button == true,
        ),
      );
      expect(
        tester.getSemantics(button).rect.width,
        tester.getSize(action).width,
      );
      await tester.tapAt(tester.getCenter(action));
      expect(taps, 1);
    } finally {
      semantics.dispose();
    }
  });
}
