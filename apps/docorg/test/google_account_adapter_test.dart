import 'package:docorg/widgets/action_card.dart';

import 'dart:async';
import 'dart:typed_data';

import 'package:docorg/dev/google_account_adapter.dart';
import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/enrolled_account_page.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_account_session.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

// Test-only SDK double. Never supplied by configuredGoogleAdapters.
final class Sdk implements GoogleIdentitySdk {
  final events = StreamController<String?>.broadcast(sync: true);
  int initializations = 0, restores = 0, signIns = 0, signOuts = 0;
  bool failInit = false, failSignOut = false;
  String? subject = 'fictional-google-subject';
  Future<String?>? restoration;
  @override
  Stream<String?> get subjectChanges => events.stream;
  @override
  Future<void> initialize(String client) async {
    initializations++;
    if (failInit) throw StateError('Fictional init error');
  }

  @override
  Future<String?> restore() async {
    restores++;
    return restoration ?? subject;
  }

  @override
  Future<String?> authenticate() async {
    signIns++;
    return subject;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    if (failSignOut) throw StateError('Fictional signout error');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Sdk sdk;
  late GoogleAccountAdapter adapter;
  setUp(() {
    sdk = Sdk();
    adapter = GoogleAccountAdapter(
      configuration: GoogleLoginConfiguration(
        '1234567890-FICTIONALCONFIGONLY.apps.googleusercontent.com',
      ),
      sdk: sdk,
    );
  });
  tearDown(() async {
    await sdk.events.close();
  });
  test(
    'default configuration does not create an adapter or initialize SDK',
    () {
      expect(GoogleLoginConfiguration.fromEnvironment(), isNull);
      expect(configuredGoogleAdapters(), isEmpty);
      expect(sdk.initializations, 0);
      for (final value in [
        '',
        'https://example.invalid',
        ' 123-test.apps.googleusercontent.com',
        '123-test.apps.googleusercontent.com\n',
      ]) {
        expect(() => GoogleLoginConfiguration(value), throwsArgumentError);
      }
    },
  );
  test('SDK restoration returns provider subject only and invalidation revokes access', () async {
    final account = ExperimentalAccountSession();
    try {
      expect(
        await account.restore(adapter),
        ExperimentalSignInOutcome.signedIn,
      );
      expect(sdk.restores, 1);
      expect(sdk.signIns, 0);
      expect(sdk.initializations, 1);
      sdk.events.add(null);
      expect(account.canAccessProfile, isFalse);
      sdk.subject = null;
      expect(
        await account.signIn(adapter),
        ExperimentalSignInOutcome.cancelled,
      );
      expect(sdk.initializations, 1);
    } finally {
      await account.dispose();
    }
  });
  test('failed SDK initialization cannot trigger authentication or an automatic fallback', () async {
    sdk.failInit = true;
    await expectLater(adapter.signIn(), throwsStateError);
    await expectLater(adapter.restore(), throwsStateError);
    expect(sdk.initializations, 1);
    expect(sdk.signIns, 0);
    expect(sdk.restores, 0);
  });
  testWidgets(
    'restored login and retryable logout retain encrypted profile family and documents',
    (tester) async {
      final memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      final wallet = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => memory,
      );
      try {
        await wallet.unlock();
        await wallet.updateHousehold(
          household: ExperimentalPrivateHousehold(
            profile: ExperimentalPrivateProfile(
              preferredName: 'Fictional private name',
            ),
            members: [
              ExperimentalFamilyMember(
                id: 'family',
                name: 'Fictional relative',
              ),
            ],
          ),
          reviewedHead: wallet.reviewedListing!.head,
          action: wallet.beginAction(),
        );
        await wallet.importDocument(
          plaintext: Stream.value(Uint8List.fromList([7, 8, 9])),
          sourceDisplayName: 'Fictional family document',
          kind: ExperimentalDocumentKind.insurance,
          personIds: {'self', 'family'},
          knownPeople: {'self', 'family'},
        );
        await tester.pumpWidget(
          DocSafeApp(
            home: ExperimentalEnrolledWalletPage(
              requireSavedProfile: false,
              controller: wallet,
              accountAdapters: {ExperimentalAccountProvider.google: adapter},
            ),
          ),
        );
        await tester.tap(find.byTooltip('User'));
        await tester.pumpAndSettle();
        expect(sdk.restores, 1);
        expect(sdk.signIns, 0);
        expect(find.text('Fictional private name'), findsWidgets);
        sdk.failSignOut = true;
        await tester.scrollUntilVisible(
          find.byTooltip('Sign out of account'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Sign out of account'));
        await tester.pumpAndSettle();
        expect(wallet.phase, ExperimentalWalletPhase.ready);
        expect(find.text('Fictional private name'), findsNothing);
        expect(find.text('Fictional relative'), findsNothing);
        expect(
          tester
              .widget<DocSafeActionCard>(
                find.widgetWithText(DocSafeActionCard, 'Google'),
              )
              .onPressed,
          isNull,
        );
        expect(find.text('Retry'), findsOneWidget);
        final currentAccount = tester
            .widget<ExperimentalEnrolledAccountPage>(
              find.byType(ExperimentalEnrolledAccountPage),
            )
            .account;
        for (var i = 0; i < 10 && currentAccount.isPending; i++) {
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
        }
        expect(
          currentAccount.isPending,
          isFalse,
          reason: 'Provider cleanup must finish before retry',
        );
        expect(sdk.signOuts, 1);
        sdk.failSignOut = false;
        await tester.ensureVisible(find.byTooltip('Sign out of account'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Sign out of account'));
        await tester.pumpAndSettle();
        for (var i = 0; i < 10 && currentAccount.isPending; i++) {
          await tester.runAsync(() => Future<void>.delayed(Duration.zero));
          await tester.pump();
        }
        expect(sdk.signOuts, 2);
        expect(find.text('Retry'), findsNothing);
        await wallet.unlock();
        await tester.pumpAndSettle();
        expect(
          wallet.reviewedListing!.household!.profile.preferredName,
          'Fictional private name',
        );
        expect(
          wallet.reviewedListing!.household!.members.single.name,
          'Fictional relative',
        );
        expect(wallet.documents.single.personIds, {'self', 'family'});
        expect(find.text('Fictional private name'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      } finally {
        await wallet.dispose();
        memory.dispose();
        await tester.runAsync(sdk.events.close);
      }
    },
  );
  test('SDK signout failure retains a retry before any new login', () async {
    final account = ExperimentalAccountSession();
    try {
      await account.restore(adapter);
      sdk.failSignOut = true;
      await expectLater(account.signOut(), throwsStateError);
      expect(sdk.signOuts, 1);
      expect(account.needsProviderSignOut, isTrue);
      await expectLater(account.restore(adapter), throwsStateError);
      sdk.failSignOut = false;
      await account.signOut();
      expect(sdk.signOuts, 2);
      expect(account.needsProviderSignOut, isFalse);
    } finally {
      await account.dispose();
    }
  });
  testWidgets(
    'Back revokes pending provider restoration and ignores its late identity',
    (tester) async {
      final delayed = Completer<String?>();
      sdk.restoration = delayed.future;
      final memory = MemoryPort();
      await prepareSyntheticDeviceEnrollment(
        port: memory,
        registerKeyRevocation: (_) {},
      );
      final wallet = ExperimentalWalletController(
        locator: memory.enrollmentId!,
        createPort: () => memory,
      );
      try {
        await wallet.unlock();
        await tester.pumpWidget(
          DocSafeApp(
            home: ExperimentalEnrolledWalletPage(
              requireSavedProfile: false,
              controller: wallet,
              accountAdapters: {ExperimentalAccountProvider.google: adapter},
            ),
          ),
        );
        await tester.tap(find.byTooltip('User'));
        await tester.pumpAndSettle();
        final account = tester
            .widget<ExperimentalEnrolledAccountPage>(
              find.byType(ExperimentalEnrolledAccountPage),
            )
            .account;
        expect(account.isPending, isTrue);
        await tester.pageBack();
        await tester.pumpAndSettle();
        delayed.complete('fictional-late-subject');
        await tester.pumpAndSettle();
        expect(account.canAccessProfile, isFalse);
        expect(account.isPending, isFalse);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      } finally {
        await wallet.dispose();
        memory.dispose();
        await tester.runAsync(sdk.events.close);
      }
    },
  );
}
