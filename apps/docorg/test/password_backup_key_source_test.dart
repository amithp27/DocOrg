import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/password_backup_key_source.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_password_backup_header.dart';

void main() {
  late BuildContext context;
  Future<void> show(WidgetTester t) async {
    await t.pumpWidget(
      DocSafeApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold(body: Text('Underlying profile'));
          },
        ),
      ),
    );
  }

  Future<void> enter(WidgetTester t) async {
    await t.enterText(
      find.byKey(const ValueKey('backup-password')),
      'a synthetic password',
    );
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
  }

  testWidgets(
    'wrong password can retry with hint; correct result is transferred once',
    (t) async {
      await show(t);
      var attempts = 0;
      final source = DocSafePasswordBackupKeySource(
        context: () => context,
        isCurrent: () => true,
        readHint: () async => 'A raw {name} hint',
        unlock: (_) async {
          if (++attempts == 1) throw ExperimentalBackupPasswordRejected();
          return Uint8List(159)..fillRange(0, 159, 7);
        },
      );
      final pending = source.read();
      await t.pumpAndSettle();
      expect(find.text('A raw {name} hint'), findsOneWidget);
      await enter(t);
      expect(
        find.text('Password incorrect, or this backup cannot be opened.'),
        findsOneWidget,
      );
      await enter(t);
      final result = await pending;
      expect(result, everyElement(7));
      result.fillRange(0, result.length, 0);
      await source.close();
      expect(() => source.read(), throwsStateError);
      expect(attempts, 2);
      expect(find.text('Underlying profile'), findsOneWidget);
    },
  );

  testWidgets(
    'user Back cancels password without requesting a key or changing the page',
    (t) async {
      await show(t);
      var unlocks = 0;
      final source = DocSafePasswordBackupKeySource(
        context: () => context,
        isCurrent: () => true,
        readHint: () async => '',
        unlock: (_) async {
          unlocks++;
          return Uint8List(159);
        },
      );
      final pending = expectLater(
        source.read(),
        throwsA(isA<ExperimentalPasswordBackupCancelled>()),
      );
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await pending;
      await source.close();
      expect(unlocks, 0);
      expect(find.text('Underlying profile'), findsOneWidget);
    },
  );

  testWidgets(
    'workflow interruption closes only its owned prompt and joins input cancellation',
    (t) async {
      await show(t);
      var interrupted = 0;
      final source = DocSafePasswordBackupKeySource(
        context: () => context,
        isCurrent: () => true,
        readHint: () async => '',
        unlock: (_) async => Uint8List(159),
        interruptInput: () async {
          interrupted++;
        },
      );
      final pending = expectLater(source.read(), throwsStateError);
      await t.pumpAndSettle();
      final stopping = source.interrupt();
      await t.pumpAndSettle();
      await stopping;
      await pending;
      await source.close();
      expect(interrupted, 1);
      expect(find.text('Underlying profile'), findsOneWidget);
      expect(find.byKey(const ValueKey('backup-password')), findsNothing);
    },
  );

  testWidgets('late unlock after interruption is wiped and never returned', (
    t,
  ) async {
    await show(t);
    final reply = Completer<Uint8List>();
    final source = DocSafePasswordBackupKeySource(
      context: () => context,
      isCurrent: () => true,
      readHint: () async => '',
      unlock: (_) => reply.future,
    );
    final pending = expectLater(source.read(), throwsStateError);
    await t.pumpAndSettle();
    await enter(t);
    var stopped = false;
    final stopping = source.interrupt().then((_) => stopped = true);
    await t.pump();
    expect(stopped, isFalse);
    final late = Uint8List(159)..fillRange(0, 159, 9);
    reply.complete(late);
    await t.pumpAndSettle();
    await stopping;
    await pending;
    await source.close();
    expect(late, everyElement(0));
    expect(find.text('Underlying profile'), findsOneWidget);
  });
}
