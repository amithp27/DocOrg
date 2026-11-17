import 'package:docorg/main.dart';
import 'package:docorg/widgets/backup_password_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Do not await the dialog result while opening it; its route is still live.
  Future<void> open(
    WidgetTester t,
    void Function(Future<DocSafeBackupPasswordInput?>) result, {
    bool creating = true,
    String hint = '',
  }) async {
    late BuildContext context;
    await t.pumpWidget(
      DocSafeApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
    result(
      showBackupPasswordDialog(context, creating: creating, publicHint: hint),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'confirm password; optional hint; owned password clears on disposal',
    (t) async {
      late Future<DocSafeBackupPasswordInput?> future;
      await open(t, (f) => future = f);
      await t.enterText(
        find.byKey(const ValueKey('backup-password')),
        'A synthetic password',
      );
      await t.enterText(
        find.byKey(const ValueKey('backup-password-confirm')),
        'A synthetic password',
      );
      await t.enterText(
        find.byKey(const ValueKey('backup-password-hint')),
        'A fictional place',
      );
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      final result = (await future)!;
      expect(result.hint, 'A fictional place');
      expect(result.password.any((b) => b != 0), isTrue);
      result.dispose();
      expect(result.password.every((b) => b == 0), isTrue);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'weak/mismatched passwords and password-bearing hint stay in dialog',
    (t) async {
      late Future<DocSafeBackupPasswordInput?> future;
      await open(t, (f) => future = f);
      await t.enterText(find.byKey(const ValueKey('backup-password')), 'short');
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(
        find.text('Use at least 15 characters. Shorten very long passwords.'),
        findsOneWidget,
      );
      await t.enterText(
        find.byKey(const ValueKey('backup-password')),
        'A synthetic password',
      );
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('Passwords do not match.'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('backup-password-confirm')),
        'A synthetic password',
      );
      await t.enterText(
        find.byKey(const ValueKey('backup-password-hint')),
        'Hint: A SYNTHETIC PASSWORD',
      );
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(
        find.text('The hint must not contain your password.'),
        findsOneWidget,
      );
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(await future, isNull);
    },
  );

  testWidgets(
    'restore shows bounded public hint; no confirmation or hint editing',
    (t) async {
      late Future<DocSafeBackupPasswordInput?> future;
      await open(
        t,
        (f) => future = f,
        creating: false,
        hint: 'Family {name} is raw text',
      );
      expect(find.text('Family {name} is raw text'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('backup-password-confirm')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('backup-password-hint')), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('backup-password')),
        '  exact spaces matter  ',
      );
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      final result = (await future)!;
      expect(result.password.first, 32);
      expect(result.password.last, 32);
      result.dispose();
    },
  );

  testWidgets('show/hide and system Back preserve cancellation semantics', (
    t,
  ) async {
    late Future<DocSafeBackupPasswordInput?> future;
    await open(t, (f) => future = f);
    TextField field() => t.widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey('backup-password')),
        matching: find.byType(TextField),
      ),
    );
    expect(field().obscureText, isTrue);
    await t.tap(find.byTooltip('Show password'));
    await t.pumpAndSettle();
    expect(field().obscureText, isFalse);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(await future, isNull);
  });
}
