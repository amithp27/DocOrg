import 'package:docorg/dev/device_preferences.dart';
import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

void main() {
  testWidgets(
    'all nine choices persist; cancel and reopen preserve names and encrypted files',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      var hint = 'en', unwraps = 0;
      final hintWrites = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(DocSafeDevicePreferences.channel, (
            call,
          ) async {
            if (call.method == 'readLanguage') return hint;
            if (call.method == 'writeLanguage') {
              hint = call.arguments as String;
              hintWrites.add(hint);
              return true;
            }
            return false;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(DocSafeDevicePreferences.channel, null),
      );
      final port = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: port,
        registerKeyRevocation: (_) {},
      );
      port.onUnwrap = () => unwraps++;
      var wallet = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      addTearDown(() async {
        await wallet.dispose();
        port.dispose();
      });
      await wallet.unlock();
      await wallet.updateHousehold(
        household: ExperimentalPrivateHousehold(
          profile: ExperimentalPrivateProfile(
            officialName: 'Save • الأسرة {name}',
          ),
          members: [ExperimentalFamilyMember(id: 'family', name: 'Language')],
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: 'Language {count}.bin',
        kind: ExperimentalDocumentKind.custom,
        personIds: {'self'},
        knownPeople: {'self', 'family'},
      );
      final payload = wallet.documents.single.payloadIds.single
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      final ciphertext = Uint8List.fromList(port.data!.files[payload]!);
      Future<void> show() async {
        await t.pumpWidget(
          DocSafeApp(
            home: ExperimentalEnrolledWalletPage(
              controller: wallet,
              requireSavedProfile: false,
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await show();
      await t.tap(find.byTooltip('User'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.text('Preferences').hitTestable(),
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Preferences'));
      await t.pumpAndSettle();
      Future<void> picker() async {
        final row = find.byKey(const ValueKey('preference-language'));
        await t.scrollUntilVisible(
          row.hitTestable(),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(row);
        await t.pumpAndSettle();
      }

      for (final code in [
        'hi',
        'ml',
        'ta',
        'kn',
        'as',
        'bn',
        'gu',
        'ur',
        'en',
      ]) {
        await picker();
        final search = find.byKey(const ValueKey('languageSearch'));
        await t.enterText(search, code);
        await t.pumpAndSettle();
        final choice = find.byKey(ValueKey('language-$code'));
        expect(t.widget<RadioListTile<String>>(choice).enabled, isTrue);
        await t.tap(choice);
        await t.pumpAndSettle();
        expect(wallet.reviewedListing!.household!.profile.languageTag, code);
        expect(
          Localizations.localeOf(
            t.element(find.byKey(const ValueKey('preference-language'))),
          ).languageCode,
          code,
        );
        expect(
          wallet.reviewedListing!.household!.profile.officialName,
          'Save • الأسرة {name}',
        );
        expect(
          wallet.reviewedListing!.household!.members.single.name,
          'Language',
        );
        expect(wallet.documents.single.name, 'Language {count}.bin');
        expect(port.data!.files[payload], ciphertext);
        expect(unwraps, 1);
        expect(hint, code);
      }
      await picker();
      await t.enterText(find.byKey(const ValueKey('languageSearch')), 'ur');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('language-ur')));
      await t.pumpAndSettle();
      final head = wallet.reviewedListing!.head.toList();
      await picker();
      await t.enterText(find.byKey(const ValueKey('languageSearch')), 'en');
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.head, head);
      expect(wallet.reviewedListing!.household!.profile.languageTag, 'ur');
      await t.pumpWidget(const SizedBox.shrink());
      // The page owns its controller. Reopening uses a fresh controller over
      // the retained encrypted store, as an app restart would.
      await wallet.dispose();
      wallet = ExperimentalWalletController(
        locator: port.enrollmentId!,
        createPort: () => port,
      );
      await wallet.unlock();
      await show();
      expect(wallet.reviewedListing!.household!.profile.languageTag, 'ur');
      expect(wallet.reviewedListing!.head, head);
      expect(
        Localizations.localeOf(
          t.element(find.byType(ExperimentalEnrolledWalletPage)),
        ).languageCode,
        'ur',
      );
      expect(
        Directionality.of(
          t.element(find.byType(ExperimentalEnrolledWalletPage)),
        ),
        TextDirection.rtl,
      );
      expect(port.data!.files[payload], ciphertext);
      expect(unwraps, 2);
      expect(
        hintWrites.every(DocSafeDevicePreferences.languageCodes.contains),
        isTrue,
      );
      expect(t.takeException(), isNull);
      debugDefaultTargetPlatformOverride = null;
    },
  );
}
