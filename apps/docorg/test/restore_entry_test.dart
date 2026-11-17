import 'package:docorg/enrolled_wallet_main.dart';
import 'package:docorg/dev/experimental_android_restore_files.dart';
import 'package:docorg/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const roots = MethodChannel('docsafe.synthetic.root_custody'),
      store = MethodChannel('docsafe.synthetic.catalog_store'),
      files = MethodChannel(ExperimentalAndroidRestoreFiles.channelName);
  late List<String> rootCalls, fileCalls;
  var malformed = false;
  var oneEnrollment = false;
  var unsupported = false, zeroEnrollment = false;
  setUp(() {
    rootCalls = [];
    fileCalls = [];
    malformed = false;
    oneEnrollment = false;
    unsupported = false;
    zeroEnrollment = false;
    messenger.setMockMethodCallHandler(roots, (call) async {
      rootCalls.add(call.method);
      if (call.method == 'listEnrollments') {
        if (unsupported) {
          throw PlatformException(code: 'storage_format_unsupported');
        }
        if (zeroEnrollment) return ['00000000000000000000000000000000'];
        return malformed
            ? ['../invalid']
            : oneEnrollment
            ? ['00000000000000000000000000000002']
            : <String>[];
      }
      fail('No old root or new enrollment authentication expected');
    });
    messenger.setMockMethodCallHandler(store, (call) async {
      expect(call.method, 'options');
      return <String, Object>{};
    });
    messenger.setMockMethodCallHandler(files, (call) async {
      fileCalls.add(call.method);
      final args = call.arguments as Map;
      if (call.method == 'chooseKey' || call.method == 'chooseArchive') {
        return {'capability': args['capability'], 'selected': false};
      }
      if (call.method == 'interrupt' || call.method == 'close') return null;
      fail('No secret or archive read expected');
    });
  });
  tearDown(() {
    for (final channel in [roots, store, files]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
  testWidgets(
    'unsupported native namespace keeps compatible-version guidance and separate Restore without an empty wallet',
    (tester) async {
      unsupported = true;
      await tester.pumpWidget(
        const DocSafeApp(home: ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'This wallet needs a compatible version of DocSafe. Your files have been kept.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('No generated test wallet'), findsNothing);
      expect(find.byTooltip('Restore a separate wallet'), findsOneWidget);
      expect(rootCalls, ['listEnrollments']);
      expect(fileCalls, isEmpty);
    },
  );
  testWidgets(
    'zero native locator refuses rather than selecting or creating an enrollment',
    (tester) async {
      zeroEnrollment = true;
      await tester.pumpWidget(
        const DocSafeApp(home: ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Existing wallet could not be loaded. Nothing was reset.'),
        findsOneWidget,
      );
      expect(find.textContaining('No generated test wallet'), findsNothing);
      expect(rootCalls, ['listEnrollments']);
    },
  );
  testWidgets(
    'empty native entry reaches account-free Restore without a fake old wallet',
    (tester) async {
      await tester.pumpWidget(
        const DocSafeApp(home: ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Restore a separate wallet'));
      await tester.pumpAndSettle();
      expect(find.text('Backup & recovery'), findsOneWidget);
      expect(find.text('Unlock'), findsNothing);
      expect(find.byTooltip('Continue with Google'), findsNothing);
      await tester.runAsync(() async {
        await tester.tap(find.byTooltip('Restore encrypted backup'));
      });
      for (var i = 0; i < 200 && !fileCalls.contains('close'); i++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('Action cancelled.'), findsNothing);
      expect(rootCalls, ['listEnrollments']);
      expect(fileCalls, contains('chooseArchive'));
      expect(fileCalls, isNot(contains('chooseKey')));
      expect(fileCalls, isNot(contains('readKey')));
    },
  );
  testWidgets(
    'invalid native enrollment discovery refuses fallback and leaves Restore accessible',
    (tester) async {
      malformed = true;
      await tester.pumpWidget(
        const DocSafeApp(home: ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Existing wallet could not be loaded. Nothing was reset.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Restore a separate wallet'), findsOneWidget);
      expect(rootCalls, ['listEnrollments']);
      expect(fileCalls, isEmpty);
    },
  );
  testWidgets(
    'locked selected wallet reaches Recover without loading its old root',
    (tester) async {
      oneEnrollment = true;
      await tester.pumpWidget(
        const DocSafeApp(home: ExperimentalExistingWalletEntry()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('User'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preferences'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('preference-recovery')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Older backups'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Recover files on this phone'), findsOneWidget);
      await tester.runAsync(
        () async => tester.tap(find.byTooltip('Recover files on this phone')),
      );
      for (var n = 0; n < 200 && !fileCalls.contains('close'); n++) {
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1)),
        );
      }
      await tester.pumpAndSettle();
      expect(find.text('Action cancelled.'), findsNothing);
      expect(rootCalls, ['listEnrollments']);
      expect(fileCalls, contains('chooseKey'));
      expect(fileCalls, isNot(contains('chooseArchive')));
      expect(fileCalls, isNot(contains('readKey')));
    },
  );
}
