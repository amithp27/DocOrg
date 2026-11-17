import 'support/wallet_actions.dart';

import 'package:docorg/widgets/compact_timestamp.dart';

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:docorg/dev/ui_review_adapters.dart';
import 'package:docorg/dev/original_download_services.dart';

import '../../../packages/vault_crypto/test/experimental_user_original_download_test.dart'
    show UserTarget;

import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/profile_photos.dart';
import 'package:docorg/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

void main() {
  late MemoryPort memory;
  late ExperimentalWalletController wallet;
  setUp(() async {
    memory = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: memory,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: memory.enrollmentId!,
      createPort: () => memory,
    );
    await wallet.unlock();
  });
  tearDown(() async {
    await wallet.dispose();
    memory.dispose();
  });
  Future<void> show(
    WidgetTester t, {
    bool sources = false,
    bool initialSetup = false,
    Uint8List? photo,
    ExperimentalOriginalDownloadServices? share,
  }) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          requireSavedProfile: initialSetup,
          controller: wallet,
          showDevelopmentNotice: false,
          shareServices: share,
          sourceIntakeAvailable: sources,
          pickSource: sources
              ? (_) async => photo == null
                    ? null
                    : UiReviewIntakeSource('portrait.png', photo)
              : null,
          cancelSourceSelection: sources ? () async {} : null,
          waitForSourceForeground: sources ? () async {} : null,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> visible(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(
      f,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
  }

  Future<void> household() => wallet.updateHousehold(
    household: ExperimentalPrivateHousehold(
      profile: ExperimentalPrivateProfile(
        officialName: 'Fictional Owner',
        birthDate: '2000-01-01',
        address: 'Previously saved address',
      ),
      members: [
        ExperimentalFamilyMember(id: 'family', name: 'Fictional Member'),
      ],
    ),
    reviewedHead: wallet.reviewedListing!.head,
    action: wallet.beginAction(),
  );
  Future<void> doc(String name, ExperimentalDocumentKind kind) =>
      wallet.importDocument(
        plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
        sourceDisplayName: name,
        kind: kind,
        personIds: {'self'},
        knownPeople: wallet.reviewedListing?.household?.personIds ?? {'self'},
      );

  testWidgets(
    'missing portraits use the first initial and retain a small name caption',
    (t) async {
      await t.pumpWidget(
        DocSafeApp(
          home: Scaffold(
            body: DocSafePerson(
              wallet: wallet,
              personId: 'self',
              name: '  Anaya Example  ',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('A'), findsOneWidget);
      expect(find.text('  Anaya Example  '), findsOneWidget);
      expect(find.byType(RawImage), findsNothing);
      final initial = t.widget<Text>(find.text('A'));
      expect(
        initial.style!.color,
        Theme.of(t.element(find.text('A'))).colorScheme.primary,
      );
      final face = find.ancestor(
        of: find.text('A'),
        matching: find.byType(ClipOval),
      );
      expect(t.getSize(face), const Size(48, 48));
      await t.pumpWidget(
        DocSafeApp(
          home: Scaffold(
            body: DocSafePerson(
              wallet: wallet,
              personId: 'family',
              name: 'ബാല',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('ബാ'), findsOneWidget);
      expect(find.text('A'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Share verifies the original before handing off and keeps the entry session',
    (t) async {
      await doc('Share fixture', ExperimentalDocumentKind.custom);
      final target = UserTarget(wallet);
      var published = 0, unlocks = 0;
      memory.onUnwrap = () => unlocks++;
      await show(
        t,
        share: ExperimentalOriginalDownloadServices(
          chooseTarget: (_, register) async {
            expect(wallet.phase, ExperimentalWalletPhase.ready);
            register(target);
            return target;
          },
          cancelSelection: () async {},
          waitForForeground: () async {},
          publish: () async {
            expect(target.data.bytes, [1, 2, 3]);
            expect(target.closed, isTrue);
            published++;
          },
        ),
      );
      await t.tap(find.text('Share fixture'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Share document'));
      await t.pumpAndSettle();
      expect(find.text('Share original?'), findsOneWidget);
      await t.tap(find.text('Share').last);
      await t.pumpAndSettle();
      expect(published, 1);
      expect(unlocks, 0);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
    },
  );
  for (final family in [false, true]) {
    testWidgets(
      'encrypted ${family ? 'family capture' : 'self selection'} portrait renders with a small name caption',
      (t) async {
        await household();
        final png = await t.runAsync(() async {
          final recorder = ui.PictureRecorder();
          final canvas = Canvas(recorder);
          canvas.drawRect(
            const Rect.fromLTWH(0, 0, 32, 32),
            Paint()..color = const Color(0xFFFFCC77),
          );
          final picture = recorder.endRecording();
          final image = await picture.toImage(32, 32);
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            return Uint8List.fromList(data!.buffer.asUint8List());
          } finally {
            image.dispose();
            picture.dispose();
          }
        });
        await show(t, sources: true, photo: png);
        await t.tap(find.byTooltip('User'));
        await t.pumpAndSettle();
        if (family) {
          final face = find.byWidgetPredicate(
            (w) => w is DocSafePerson && w.personId == 'family',
          );
          await visible(t, face);
          await t.tap(face);
        } else {
          await t.tap(find.byTooltip('Add photo'));
        }
        await t.pumpAndSettle();
        await t.tap(
          find.byTooltip(
            family ? 'Capture profile photo' : 'Select profile photo',
          ),
        );
        for (var i = 0; i < 100; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
          if (wallet.reviewedListing!.documents.any(
                (d) => d.customTypeName == profilePhotoType,
              ) &&
              wallet.phase == ExperimentalWalletPhase.ready) {
            break;
          }
        }
        await t.pumpAndSettle();
        final photo = wallet.reviewedListing!.documents.singleWhere(
          (d) => d.customTypeName == profilePhotoType,
        );
        expect(photo.personIds, {family ? 'family' : 'self'});
        expect(
          photo.metadataFor(photo.payloadIds.single)!.declaredMediaType,
          'image/png',
        );
        for (
          var i = 0;
          i < 100 && find.byType(RawImage).evaluate().isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        expect(find.byType(RawImage), findsWidgets);
        final savedFace = find.byWidgetPredicate(
          (w) =>
              w is DocSafePerson && w.personId == (family ? 'family' : 'self'),
        );
        if (!family) {
          final field = t.getRect(find.byKey(const ValueKey('Full name')));
          final face = t.getRect(savedFace);
          expect(face.right, lessThanOrEqualTo(field.left));
          expect((face.center.dy - field.center.dy).abs(), lessThan(48));
        }
        var previewUnlocks = 0;
        memory.onUnwrap = () => previewUnlocks++;
        await t.tap(savedFace);
        await t.pump();
        for (
          var i = 0;
          i < 100 &&
              find
                  .byKey(const ValueKey('profilePhotoPreview'))
                  .evaluate()
                  .isEmpty;
          i++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        final enlarged = find.byKey(const ValueKey('profilePhotoPreview'));
        expect(enlarged, findsOneWidget);
        expect(t.getSize(enlarged).width, greaterThan(64));
        expect(wallet.phase, ExperimentalWalletPhase.ready);
        expect(find.byTooltip('Select profile photo'), findsNothing);
        await t.tap(find.byTooltip('Close photo preview'));
        await t.pumpAndSettle();
        expect(enlarged, findsNothing);
        expect(previewUnlocks, 0);
        await t.tap(savedFace);
        await t.pump();
        await wallet.lock();
        await t.pumpAndSettle();
        expect(find.byType(DocSafePortraitPreview), findsNothing);
        expect(find.byKey(const ValueKey('profilePhotoPreview')), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'branding refresh resets home filters without another unlock or data loss',
    (t) async {
      await household();
      await doc('Owner policy', ExperimentalDocumentKind.insurance);
      var unwraps = 0;
      memory.onUnwrap = () => unwraps++;
      await show(t);
      await t.tap(find.byTooltip('Search members'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'Missing',
      );
      await t.pumpAndSettle();
      final before = wallet.reviewedListing!.head;
      await t.tap(find.byTooltip('Refresh wallet'));
      await t.pumpAndSettle();
      expect(wallet.query, isEmpty);
      expect(wallet.personFilter, isNull);
      expect(wallet.reviewedListing!.head, before);
      expect(wallet.documents.single.name, 'Owner policy');
      expect(find.text('Owner policy'), findsOneWidget);
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(unwraps, 0);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('first-use Continue stays above the Android keyboard', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetViewInsets);
    await show(t, initialSetup: true);
    await t.enterText(
      find.byKey(const ValueKey('Full name')),
      'Fictional Owner',
    );
    await t.pump(const Duration(milliseconds: 800));
    await t.pumpAndSettle();
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    await t.pumpAndSettle();
    expect(
      t.getRect(find.byTooltip('Open wallet')).bottom,
      lessThanOrEqualTo(544),
    );
    await t.tap(find.byTooltip('Open wallet'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('storedDocumentSearch')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('profile identity row fits $width with enlarged text', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = Size(width, 900);
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await household();
      await show(t, sources: true);
      await t.tap(find.byTooltip('User'));
      await t.pumpAndSettle();
      final row = t.getRect(find.byKey(const ValueKey('profileIdentityRow')));
      final name = t.getRect(find.byKey(const ValueKey('Full name')));
      expect(name.left, greaterThan(row.left));
      expect(name.right, lessThanOrEqualTo(row.right));
      expect(row.right, lessThanOrEqualTo(width));
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'floating Add exposes labelled Document and Trip choices and Back preserves the wallet',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      t.view.viewPadding = const FakeViewPadding(bottom: 24);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetViewPadding);
      await household();
      await show(t);
      final add = find.byTooltip('Add to wallet');
      expect(t.getSize(add).shortestSide, greaterThanOrEqualTo(64));
      expect(t.getRect(add).bottom, lessThanOrEqualTo(820));
      expect(find.byTooltip('Create trip'), findsNothing);
      await t.tap(add);
      await t.pumpAndSettle();
      expect(find.text('Document'), findsOneWidget);
      expect(find.text('Trip'), findsOneWidget);
      expect(find.byTooltip('Add generated document'), findsOneWidget);
      expect(find.byTooltip('Create trip'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('Create trip'), findsNothing);
      expect(add, findsOneWidget);
      expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
      await tapWalletAction(t, 'Create trip');
      expect(find.byKey(const ValueKey('tripName')), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await tapWalletAction(t, 'Add generated document');
      expect(
        find.byKey(const ValueKey('generatedFriendlyName')),
        findsOneWidget,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(wallet.documents, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('open Add menu cannot create after lock and a new unlock', (
    t,
  ) async {
    await household();
    await show(t);
    await t.tap(find.byTooltip('Add to wallet'));
    await t.pumpAndSettle();
    await wallet.lock();
    await wallet.unlock();
    await t.pumpAndSettle();
    final action = t.widget<DocSafeIconAction>(
      find.byWidgetPredicate(
        (w) => w is DocSafeIconAction && w.tooltip == 'Create trip',
      ),
    );
    expect(action.onPressed, isNull);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('tripName')), findsNothing);
    expect(wallet.documents, isEmpty);
    expect(t.takeException(), isNull);
  });
  for (final size in [
    const Size(320, 800),
    const Size(390, 844),
    const Size(1280, 900),
  ]) {
    testWidgets('Add choices fit ${size.width} width with 200 percent text', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      t.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await household();
      await show(t);
      await t.tap(find.byTooltip('Add to wallet'));
      await t.pumpAndSettle();
      for (final label in ['Add generated document', 'Create trip']) {
        final bounds = t.getRect(find.byTooltip(label));
        expect(bounds.width, greaterThanOrEqualTo(48));
        expect(bounds.height, greaterThanOrEqualTo(48));
        expect(bounds.left, greaterThanOrEqualTo(0));
        expect(bounds.right, lessThanOrEqualTo(size.width));
        expect(bounds.bottom, lessThanOrEqualTo(size.height));
      }
      expect(t.takeException(), isNull);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('Add to wallet'), findsOneWidget);
    });
  }
  testWidgets(
    'first-use profile remains until a name is saved and survives reopening',
    (t) async {
      await show(t, initialSetup: true);
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      expect(find.byTooltip('Add to wallet'), findsNothing);
      expect(find.byTooltip('Add family member'), findsNothing);
      await t.enterText(find.byKey(const ValueKey('Full name')), '   ');
      await t.pump();
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      expect(wallet.reviewedListing!.household, isNull);
      await wallet.lock();
      await wallet.unlock();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Fictional Owner',
      );
      await t.pump();
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Open wallet'));
      await t.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(
        wallet.reviewedListing?.household?.profile.officialName,
        'Fictional Owner',
      );
      expect(find.byTooltip('Add to wallet'), findsOneWidget);
      await wallet.lock();
      await wallet.unlock();
      await t.pumpAndSettle();
      expect(find.byTooltip('Add to wallet'), findsOneWidget);
      await t.tap(find.byTooltip('User'));
      await t.pumpAndSettle();
      expect(find.byTooltip('Add family member'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'local account opens by default and family appears only after saving full name',
    (t) async {
      await show(t);
      await t.tap(find.byTooltip('User'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      expect(find.byTooltip('Add family member'), findsNothing);
      expect(find.textContaining('Birth date'), findsNothing);
      expect(find.textContaining('Address'), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Fictional Owner',
      );
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      await visible(t, find.byTooltip('Add family member'));
      expect(find.byTooltip('Add family member'), findsOneWidget);
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Fictional Owner',
      );
      expect(find.byTooltip('Lock wallet'), findsNothing);
    },
  );
  testWidgets(
    'family name appears only under the face with edit and remove on the right',
    (t) async {
      await household();
      await show(t);
      await t.tap(find.byTooltip('User'));
      await t.pumpAndSettle();
      final face = find.byWidgetPredicate(
        (w) => w is DocSafePerson && w.personId == 'family',
      );
      await visible(t, face);
      expect(
        find.descendant(of: face, matching: find.text('Fictional')),
        findsOneWidget,
      );
      expect(find.text('Fictional Member'), findsNothing);
      expect(
        wallet.reviewedListing!.household!.members.single.name,
        'Fictional Member',
      );
      final edit = find.byTooltip('Edit family member'),
          remove = find.byTooltip('Remove family member');
      expect(t.getTopLeft(edit).dx, greaterThan(t.getTopRight(face).dx));
      expect(
        t.getTopLeft(remove).dx,
        greaterThanOrEqualTo(t.getTopRight(edit).dx),
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('editing full name preserves existing hidden historical fields', (
    t,
  ) async {
    await household();
    await show(t);
    await t.tap(find.byTooltip('User'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('Full name')), 'Renamed Owner');
    await t.pump(const Duration(milliseconds: 800));
    await t.pumpAndSettle();
    final profile = wallet.reviewedListing!.household!.profile;
    expect(profile.officialName, 'Renamed Owner');
    expect(profile.birthDate, '2000-01-01');
    expect(profile.address, 'Previously saved address');
  });
  testWidgets(
    'document edit changes name and identity owner atomically without changing file IDs',
    (t) async {
      await household();
      await doc('Test Passport', ExperimentalDocumentKind.passport);
      final original = wallet.reviewedListing!.documents.single;
      await show(t);
      await t.tap(find.text('Test Passport'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Edit document name'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('editDocumentName')),
        'New Passport',
      );
      final person = find.byWidgetPredicate(
        (w) => w is DocSafePerson && w.personId == 'family',
      );
      await t.tap(person);
      await t.pump();
      await t.ensureVisible(find.byTooltip('Save document changes'));
      await t.tap(find.byTooltip('Save document changes'));
      await t.pumpAndSettle();
      final changed = wallet.reviewedListing!.documents.single;
      expect(changed.name, 'New Passport');
      expect(changed.personIds, {'family'});
      expect(changed.documentId, original.documentId);
      expect(changed.payloadIds.single, original.payloadIds.single);
      expect(changed.createdAtUtc, original.createdAtUtc);
      expect(changed.updatedAtUtc, isNotNull);
      await wallet.lock();
      await wallet.unlock();
      await t.pumpAndSettle();
      await t.tap(find.text('New Passport'));
      await t.pumpAndSettle();
      final dates = t.widget<DocSafeRecordDates>(
        find.byType(DocSafeRecordDates),
      );
      expect(dates.created, original.createdAtUtc);
      expect(dates.updated, changed.updatedAtUtc);
    },
  );
  testWidgets(
    'trip and documents share one chronological list and scope filters',
    (t) async {
      await doc('Recent Policy', ExperimentalDocumentKind.insurance);
      await wallet.putTrip(
        trip: ExperimentalPrivateTrip(
          id: '1'.padLeft(32, '0'),
          name: 'Older Trip',
          createdAtUtc: DateTime.utc(2020),
          updatedAtUtc: DateTime.utc(2020),
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await show(t);
      expect(
        t.getTopLeft(find.text('Recent Policy')).dy,
        lessThan(t.getTopLeft(find.text('Older Trip')).dy),
      );
      await t.tap(find.byTooltip('Sort documents'));
      await t.pumpAndSettle();
      await t.tap(
        find.widgetWithText(CheckedPopupMenuItem<String>, 'Oldest first'),
      );
      await t.pumpAndSettle();
      expect(
        t.getTopLeft(find.text('Older Trip')).dy,
        lessThan(t.getTopLeft(find.text('Recent Policy')).dy),
      );
      await t.tap(find.byTooltip('Search trips'));
      await t.pumpAndSettle();
      expect(find.text('Recent Policy'), findsNothing);
      expect(find.text('Older Trip'), findsOneWidget);
      await t.tap(find.byTooltip('Search documents'));
      await t.pumpAndSettle();
      expect(find.text('Older Trip'), findsNothing);
      expect(find.text('Recent Policy'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'insurance',
      );
      await t.pumpAndSettle();
      expect(find.text('Recent Policy'), findsOneWidget);
    },
  );
  testWidgets(
    'member scope shows readable faces or initials at phone width and filters the selected person',
    (t) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await household();
      await doc('Owner policy', ExperimentalDocumentKind.insurance);
      await show(t);
      await t.tap(find.byTooltip('Search members'));
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('storedDocumentSearch')),
        'Fictional Owner',
      );
      await t.pumpAndSettle();
      final face = find.byWidgetPredicate(
        (w) => w is DocSafePerson && w.personId == 'self',
      );
      expect(face, findsOneWidget);
      expect(find.text('F'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(face);
      await t.pumpAndSettle();
      expect(find.text('Owner policy'), findsOneWidget);
      expect(wallet.personFilter, 'self');
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'home controls stay on one row without Everyone and reset restores all members',
    (t) async {
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await household();
      await doc('Everyone policy', ExperimentalDocumentKind.insurance);
      await show(t);
      expect(find.byTooltip('Filter by family member'), findsNothing);
      expect(find.text('Newest first'), findsNothing);
      expect(find.text('User'), findsOneWidget);
      expect(find.text('Members'), findsOneWidget);
      final controls = [
        'Search trips',
        'Search documents',
        'Search members',
        'Sort documents',
      ];
      final y = t.getCenter(find.byTooltip(controls.first)).dy;
      var previousX = -1.0;
      for (final tooltip in controls) {
        final x = t.getCenter(find.byTooltip(tooltip)).dx;
        expect(x, greaterThan(previousX));
        previousX = x;
        expect(t.getCenter(find.byTooltip(tooltip)).dy, closeTo(y, 1));
        expect(
          t.getSize(find.byTooltip(tooltip)).width,
          greaterThanOrEqualTo(48),
        );
      }
      await t.tap(find.byTooltip('Search members'));
      await t.pumpAndSettle();
      await t.tap(find.text('Fictional Member'));
      await t.pumpAndSettle();
      expect(find.text('Everyone policy'), findsNothing);
      await t.tap(find.byTooltip('Reset filters'));
      await t.pumpAndSettle();
      expect(wallet.personFilter, isNull);
      expect(find.text('Everyone policy'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'expanded traveller sections do not add divider lines below a new trip name',
    (t) async {
      await show(t);
      await tapWalletAction(t, 'Create trip');
      await t.pumpAndSettle();
      final heading = find.text('Traveller IDs');
      final info = find.byTooltip('About traveller IDs');
      expect(t.getCenter(heading).dy, closeTo(t.getCenter(info).dy, 1));
      expect(t.getRect(info).left - t.getRect(heading).right, lessThan(16));
      await t.tap(heading);
      await t.pumpAndSettle();
      for (final key in [
        const ValueKey('tripTravelers'),
        const ValueKey('trip-person-self'),
      ]) {
        final tile = t.widget<ExpansionTile>(find.byKey(key));
        for (final shape in [tile.shape, tile.collapsedShape]) {
          if (shape is Border) {
            expect([shape.top, shape.right, shape.bottom, shape.left].every((side) => side.style == BorderStyle.none), isTrue);
          } else if (shape is OutlinedBorder) {
            expect(shape.side.style, BorderStyle.none);
          } else {
            fail('Traveller sections need an explicit borderless shape');
          }
        }
      }
      final person = t.widget<DocSafePerson>(
        find.descendant(
          of: find.byKey(const ValueKey('trip-person-self')),
          matching: find.byType(DocSafePerson),
        ),
      );
      final context = t.element(find.byKey(const ValueKey('trip-person-self')));
      expect(person.nameColor, Theme.of(context).colorScheme.primary);
      expect(person.size, 36);
      await visible(t, find.byTooltip('Add documents to trip').hitTestable());
      final add = t.widget<DocSafeIconAction>(
        find.byWidgetPredicate(
          (w) => w is DocSafeIconAction && w.tooltip == 'Add documents to trip',
        ),
      );
      expect(add.icon, Icons.add_rounded);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'custom folder is inside Document menu and has member tags without traveller IDs',
    (t) async {
      await show(t, sources: true);
      await tapWalletAction(t, 'Add document');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Create custom folder'));
      await t.pumpAndSettle();
      expect(find.text('New folder'), findsOneWidget);
      expect(find.text('Traveller IDs'), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('tripName')),
        'Meeting notes',
      );
      await t.pump();
      await t.tap(find.byTooltip('Save folder'));
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.trips!.trips.single.isFolder, isTrue);
      expect(wallet.reviewedListing!.trips!.trips.single.travelerIds, isEmpty);
      await wallet.lock();
      await wallet.unlock();
      expect(wallet.reviewedListing!.trips!.trips.single.name, 'Meeting notes');
    },
  );
  testWidgets(
    'backgrounding a creation draft no longer locks even after the old grace interval',
    (t) async {
      await show(t);
      await tapWalletAction(t, 'Create trip');
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('tripName')),
        'Draft to keep',
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pump(const Duration(minutes: 3));
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pumpAndSettle();
      expect(find.text('Draft to keep'), findsOneWidget);
      expect(find.byTooltip('Lock wallet'), findsNothing);
    },
  );
}
