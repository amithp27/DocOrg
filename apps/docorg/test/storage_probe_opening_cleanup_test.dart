import 'package:docorg/storage_bridge_probe_main.dart' as probe;
import 'package:docorg/dev/experimental_android_ciphertext_store.dart';
import 'package:docorg/dev/experimental_android_root_custody.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'developer probe retains failed opening and releases it only through joined retry',
    (tester) async {
      final memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      final head = Uint8List.fromList(memory.data!.head!),
          files = Map.of(memory.data!.files);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const roots = MethodChannel(ExperimentalAndroidRootCustody.channelName),
          store = MethodChannel(ExperimentalAndroidCiphertextStore.channelName);
      var failCleanup = true, loadCalls = 0, openCalls = 0, cleanupCalls = 0;
      messenger.setMockMethodCallHandler(roots, (call) async {
        switch (call.method) {
          case 'loadEnrollment':
            loadCalls++;
            return {
              'record': Uint8List.fromList(memory.record!),
              'store': Uint8List(16)..[15] = 4,
              'backing': 'TEE',
            };
          case 'unwrap':
            return Uint8List.fromList(memory.root!);
          case 'cancel':
            return null;
          case 'cleanup':
            cleanupCalls++;
              if (failCleanup) {
              throw PlatformException(code: 'generated_cleanup_failure');
              }
            return null;
          default:
            fail('No key creation or publication expected');
        }
      });
      messenger.setMockMethodCallHandler(store, (call) async {
          if (call.method == 'options') {
          return {
            'automatic': true,
            'mode': 'enroll_check',
            'enrollment': memory.enrollmentId,
          };
          }
        if (call.method == 'openEnrolledStore') {
          openCalls++;
          throw PlatformException(code: 'generated_open_failure');
        }
        if (call.method == 'report') return null;
        fail('No document write or reset expected');
      });
      try {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        probe.main();
        await tester.pumpAndSettle();
        expect(find.text('Retry document release'), findsOneWidget);
        expect(
          find.text(
            'Cleanup required. Retry releasing the previous document probe.',
          ),
          findsOneWidget,
        );
        expect(loadCalls, 1);
        expect(openCalls, 1);
        expect(
          tester
              .widget<ElevatedButton>(
                find.widgetWithText(
                  ElevatedButton,
                  'Start encrypted save/reopen',
                ),
              )
              .onPressed,
          isNull,
        );
        failCleanup = false;
        await tester.tap(find.text('Retry document release'));
        await tester.pumpAndSettle();
        expect(find.text('Retry document release'), findsNothing);
        expect(
          find.text('Previous document probe released. Existing data kept.'),
          findsOneWidget,
        );
        expect(loadCalls, 1);
        expect(openCalls, 1);
        expect(cleanupCalls, greaterThanOrEqualTo(2));
        expect(memory.data!.head, head);
        expect(memory.data!.files, files);
        expect(memory.wraps, 1);
      } finally {
        failCleanup = false;
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        messenger.setMockMethodCallHandler(roots, null);
        messenger.setMockMethodCallHandler(store, null);
        memory.dispose();
      }
    },
  );
}
