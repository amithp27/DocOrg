import 'support/wallet_actions.dart';

// Full shared-widget journeys over an isolated encrypted memory wallet.
// Picker/camera and root custody are explicit test doubles; native coverage is separate.
import 'dart:typed_data';
import 'dart:async';

import 'support/read_gate_port.dart';

import 'package:vault_core/experimental_document_file_metadata.dart';

import 'dart:io';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:docorg/main.dart';
import 'package:docorg/dev/enrolled_wallet_page.dart';
import 'package:docorg/dev/profile_photos.dart';
import 'package:docorg/dev/ui_review_adapters.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';

import '../../../packages/vault_crypto/test/support/enrollment_memory_port.dart';

String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
void main() {
  late MemoryPort port;
  late ReadGatePort gated;
  late ExperimentalWalletController wallet;
  late List<ExperimentalIntakeRoute> picked;
  Uint8List? sourceBytes;
  bool cancelPicker = false;
  var unwraps = 0;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    gated = ReadGatePort(port);
    wallet = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => gated,
    );
    await wallet.unlock();
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(officialName: 'Fictional Owner'),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Fictional Family'),
        ],
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    picked = [];
    sourceBytes = null;
    cancelPicker = false;
    unwraps = 0;
    port.onUnwrap = () => unwraps++;
  });
  tearDown(() async {
    await wallet.dispose();
    port.dispose();
  });
  Future<void> show(WidgetTester t) async {
    await t.pumpWidget(
      DocSafeApp(
        home: ExperimentalEnrolledWalletPage(
          controller: wallet,
          showDevelopmentNotice: false,
          sourceIntakeAvailable: true,
          pickSource: (route) async {
            picked.add(route);
            return cancelPicker
                ? null
                : UiReviewIntakeSource(
                    route == ExperimentalIntakeRoute.select
                        ? 'Device selected.png'
                        : 'Camera captured.png',
                    sourceBytes ??
                        Uint8List.fromList([
                          137,
                          80,
                          78,
                          71,
                          13,
                          10,
                          26,
                          10,
                          7,
                          8,
                          9,
                        ]),
                  );
          },
          cancelSourceSelection: () async {},
          waitForSourceForeground: () async {},
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> visible(WidgetTester t, Finder f) async {
    await t.scrollUntilVisible(
      f,
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
  }

  Future<void> click(WidgetTester t, String tooltip) async {
    final f = find.byTooltip(tooltip).hitTestable();
    await visible(t, f);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> png(
    WidgetTester t, {
    Color color = const Color(0xFFF1CB7F),
  }) async {
    sourceBytes = await t.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
          .drawRect(const Rect.fromLTWH(0, 0, 24, 24), Paint()..color = color);
      final picture = recorder.endRecording(),
          image = await recorderImage(picture);
      try {
        return Uint8List.fromList(
          (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
              .asUint8List(),
        );
      } finally {
        image.dispose();
        picture.dispose();
      }
    });
  }

  Future<void> photoSettled(WidgetTester t) async {
    for (var i = 0; i < 150; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await t.pump();
      if (wallet.phase == ExperimentalWalletPhase.ready &&
          find.byType(RawImage).evaluate().isNotEmpty) {
        break;
      }
    }
    await t.pumpAndSettle();
  }

  Future<void> import(WidgetTester t, String name, {bool visa = false}) async {
    if (visa) {
      final field = find.descendant(
        of: find.byKey(const ValueKey('storedDocumentType')),
        matching: find.byType(TextField),
      );
      await t.tap(field);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Search document types'));
      await t.pumpAndSettle();
      await t.enterText(field, 'VISA');
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(MenuItemButton, 'VISA'));
      await t.pumpAndSettle();
    }
    await t.enterText(
      find.byKey(const ValueKey('generatedFriendlyName')),
      name,
    );
    await click(t, 'Save document');
  }

  Future<void> add(
    String name,
    ExperimentalDocumentKind kind, {
    Set<String> owners = const {'self'},
  }) => wallet.importDocument(
    plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
    sourceDisplayName: 'generated.bin',
    friendlyName: name,
    kind: kind,
    personIds: owners,
    knownPeople: {'self', 'family'},
  );
  Future<void> trip() => wallet.putTrip(
    trip: ExperimentalPrivateTrip(
      id: '11111111111111111111111111111111',
      name: 'Existing trip',
      createdAtUtc: DateTime.utc(2020),
      updatedAtUtc: DateTime.utc(2020),
      travelerIds: {'self'},
      documentIds: {},
    ),
    reviewedHead: wallet.reviewedListing!.head,
    action: wallet.beginAction(),
  );

  testWidgets('F01 explicit lock action requests authentication exactly once', (
    t,
  ) async {
    await show(t);
    await wallet.lock();
    await t.pumpAndSettle();
    expect(find.text('Tap to unlock'), findsOneWidget);
    expect(find.byIcon(Icons.fingerprint_rounded), findsNothing);
    await t.tap(find.byTooltip('Unlock wallet'));
    await t.pumpAndSettle();
    expect(unwraps, 1);
    expect(wallet.phase, ExperimentalWalletPhase.ready);
  });
  testWidgets(
    'F02 latest rapid name edit autosaves; invalid empty name preserves saved profile',
    (t) async {
      await show(t);
      await click(t, 'User');
      expect(find.byTooltip('Save encrypted profile'), findsNothing);
      final name = find.byKey(const ValueKey('Full name'));
      await t.enterText(name, 'First');
      await t.pump(const Duration(milliseconds: 300));
      await t.enterText(name, 'Latest Full Name');
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Latest Full Name',
      );
      expect(find.byType(Divider), findsWidgets);
      await visible(t, find.text('Preferences'));
      expect(find.text('Preferences'), findsOneWidget);
      await t.scrollUntilVisible(
        name,
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.enterText(name, '  ');
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(find.text('Enter your full name.'), findsOneWidget);
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Latest Full Name',
      );
      expect(wallet.phase, ExperimentalWalletPhase.ready);
    },
  );
  testWidgets(
    'F02 Back joins pending autosave and encrypted name survives relock',
    (t) async {
      await show(t);
      await click(t, 'User');
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Saved before Back',
      );
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('User'), findsOneWidget);
      await wallet.lock();
      await wallet.unlock();
      await t.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Saved before Back',
      );
    },
  );
  testWidgets(
    'F02 failed autosave preserves committed profile and offers draft only after verified unlock',
    (t) async {
      await show(t);
      await click(t, 'User');
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Recover this draft',
      );
      final original = Uint8List.fromList(port.data!.head!);
      port.data!.head = Uint8List.fromList(original)..[0] ^= 1;
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      expect(find.text('Recover this draft'), findsNothing);
      port.data!.head = original;
      await t.tap(find.byTooltip('Unlock private profile'));
      await t.pumpAndSettle();
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('Full name')))
            .controller!
            .text,
        'Recover this draft',
      );
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Fictional Owner',
      );
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Recovered name',
      );
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Recovered name',
      );
    },
  );
  testWidgets(
    'F02 uncertain save is reconciled from authenticated catalog without claiming a committed name was lost',
    (t) async {
      await show(t);
      await click(t, 'User');
      gated.failAfterCommit = true;
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Committed despite lost acknowledgement',
      );
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.locked);
      await t.tap(find.byTooltip('Unlock private profile'));
      await t.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Committed despite lost acknowledgement',
      );
      expect(
        find.text(
          'Your last name change was not saved. Check it and try again.',
        ),
        findsNothing,
      );
      expect(find.text('Saved on this device'), findsNothing);
    },
  );
  testWidgets(
    'F02 invalid edit can be kept or explicitly cancelled back to the saved name',
    (t) async {
      await show(t);
      await click(t, 'User');
      await t.enterText(find.byKey(const ValueKey('Full name')), '');
      await t.pump();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Name not saved'), findsOneWidget);
      await t.tap(find.text('Keep editing'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('Full name')), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Use saved name'));
      await t.pumpAndSettle();
      expect(find.byTooltip('User'), findsOneWidget);
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Fictional Owner',
      );
    },
  );
  testWidgets(
    'F02 pasted whitespace normalizes once and semantic no-op edits do not consume history',
    (t) async {
      await show(t);
      await click(t, 'User');
      final before = gated.commits;
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        '   Pasted Full Name  ',
      );
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Pasted Full Name',
      );
      expect(gated.commits, before + 1);
      await t.enterText(
        find.byKey(const ValueKey('Full name')),
        'Pasted Full Name   ',
      );
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(gated.commits, before + 1);
      expect(find.text('Saved on this device'), findsNothing);
    },
  );
  testWidgets(
    'F11 new trip hides family master IDs before selection and exposes them under Traveller IDs',
    (t) async {
      await add(
        'Family master passport',
        ExperimentalDocumentKind.passport,
        owners: {'family'},
      );
      await show(t);
      await tapWalletAction(t, 'Create trip');
      await t.pumpAndSettle();
      expect(find.text('Family master passport'), findsNothing);
      await click(t, 'Add documents to trip');
      await t.tap(find.byTooltip('Choose wallet documents'));
      await t.pumpAndSettle();
      expect(find.text('Family master passport'), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.text('Traveller IDs'));
      await t.pumpAndSettle();
      await click(t, 'Manage trip members');
      await t.tap(find.text('Fictional Family'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Save trip members'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('trip-person-family')));
      await t.pumpAndSettle();
      expect(find.text('Family master passport'), findsOneWidget);
    },
  );
  testWidgets(
    'F11 older explicitly attached ID for a non-traveller stays visible and keeps its link when editing',
    (t) async {
      await add(
        'Previously attached ID',
        ExperimentalDocumentKind.passport,
        owners: {'family'},
      );
      final id = hex(wallet.reviewedListing!.documents.single.documentId);
      await wallet.putTrip(
        trip: ExperimentalPrivateTrip(
          id: '11111111111111111111111111111111',
          name: 'Existing trip',
          createdAtUtc: DateTime.utc(2020),
          updatedAtUtc: DateTime.utc(2020),
          travelerIds: {'self'},
          documentIds: {id},
        ),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      await show(t);
      await t.tap(find.text('Existing trip'));
      await t.pumpAndSettle();
      await visible(t, find.text('Previously attached ID'));
      expect(find.text('Previously attached ID'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byTooltip('Edit trip').hitTestable(),
        -160,
        scrollable: find.byType(Scrollable).first,
      );
      await click(t, 'Edit trip');
      await visible(t, find.text('Previously attached ID'));
      expect(find.text('Previously attached ID'), findsOneWidget);
      await click(t, 'Save trip');
      expect(wallet.reviewedListing!.trips!.trips.single.documentIds, {id});
    },
  );
  testWidgets(
    'F05 family edit preserves identity; remove cancel keeps member and confirmed removal keeps other members',
    (t) async {
      await show(t);
      await click(t, 'User');
      await click(t, 'Edit family member');
      await t.enterText(
        find.widgetWithText(TextField, 'Name'),
        'Renamed Family',
      );
      await t.enterText(
        find.widgetWithText(TextField, 'Relationship (optional)'),
        'Sibling',
      );
      await t.pump();
      await t.tap(find.byTooltip('Save family member'));
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.household!.members.single.id, 'family');
      expect(
        wallet.reviewedListing!.household!.members.single.name,
        'Renamed Family',
      );
      await click(t, 'Remove family member');
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.household!.members.length, 1);
      await click(t, 'Remove family member');
      await t.tap(find.widgetWithText(TextButton, 'Remove'));
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.household!.members, isEmpty);
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Fictional Owner',
      );
    },
  );
  for (final route in ExperimentalIntakeRoute.values) {
    testWidgets(
      'F05 new family photo ${route.name} is staged, saved and visible without another unlock',
      (t) async {
        await png(t);
        await show(t);
        await click(t, 'User');
        await click(t, 'Add family member');
        await t.tap(
          find.byTooltip(
            route == ExperimentalIntakeRoute.select
                ? 'Select family photo'
                : 'Capture family photo',
          ),
        );
        await photoSettled(t);
        expect(find.byType(RawImage), findsWidgets);
        expect(wallet.reviewedListing!.household!.members.length, 1);
        await t.enterText(
          find.widgetWithText(TextField, 'Name'),
          'New Fictional Family',
        );
        await t.pump();
        await t.tap(find.byTooltip('Save family member'));
        await photoSettled(t);
        final family = wallet.reviewedListing!.household!.members.singleWhere(
          (m) => m.name == 'New Fictional Family',
        );
        expect(
          wallet.reviewedListing!.documents
              .where(isProfilePortrait)
              .single
              .personIds,
          {family.id},
        );
        expect(picked, [route]);
        expect(unwraps, 0);
        expect(wallet.phase, ExperimentalWalletPhase.ready);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.textContaining(' photo'), findsNothing);
        expect(find.text('No documents yet'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'F05 Cancel discards a staged family photo and creates no member/document',
    (t) async {
      await png(t);
      await show(t);
      await click(t, 'User');
      await click(t, 'Add family member');
      await t.tap(find.byTooltip('Select family photo'));
      await photoSettled(t);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.household!.members.length, 1);
      expect(wallet.reviewedListing!.documents, isEmpty);
    },
  );
  testWidgets(
    'F04 repeated portrait update replaces payload, stays hidden and never asks for reauthentication',
    (t) async {
      await png(t);
      await show(t);
      await click(t, 'User');
      Future<void> choose() async {
        await click(t, 'Select profile photo');
        await photoSettled(t);
      }

      await t.tap(find.byIcon(Icons.add_a_photo_outlined));
      await t.pumpAndSettle();
      await choose();
      final firstHead = wallet.reviewedListing!.head.toString();
      final first = wallet.reviewedListing!.documents.singleWhere(
        isProfilePortrait,
      );
      await png(t, color: const Color(0xFF2244DD));
      await t.tap(find.byIcon(Icons.add_a_photo_outlined));
      await t.pumpAndSettle();
      await choose();
      for (
        var i = 0;
        i < 150 && wallet.reviewedListing!.head.toString() == firstHead;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      await photoSettled(t);
      final latest = wallet.reviewedListing!.documents.singleWhere(
        isProfilePortrait,
      );
      expect(hex(latest.documentId), hex(first.documentId));
      expect(
        hex(latest.payloadIds.single),
        isNot(hex(first.payloadIds.single)),
      );
      expect(wallet.reviewedListing!.head.toString(), isNot(firstHead));
      List<int>? rendered;
      for (var i = 0; i < 150; i++) {
        rendered = await t.runAsync(() async {
          final image = t.widget<RawImage>(find.byType(RawImage).first).image;
          final bytes = await image?.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (bytes == null) return <int>[];
          return bytes.buffer.asUint8List(bytes.offsetInBytes, 4).toList();
        });
        if (rendered?.join(',') == '34,68,221,255') break;
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await t.pump();
      }
      expect(rendered, [34, 68, 221, 255]);
      expect(unwraps, 0);
      expect(find.byType(RawImage), findsWidgets);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('No documents yet'), findsOneWidget);
      await tapWalletAction(t, 'Create trip');
      await t.pumpAndSettle();
      await click(t, 'Add documents to trip');
      await t.tap(find.byTooltip('Choose wallet documents'));
      await t.pumpAndSettle();
      expect(find.textContaining(' photo'), findsNothing);
      expect(find.textContaining('wallet is empty'), findsOneWidget);
    },
  );
  for (final saved in [false, true]) {
    for (final route in ExperimentalIntakeRoute.values) {
      testWidgets(
        'F10 ${saved ? 'saved' : 'new'} trip ${route.name} imports a device source and links it before reopening',
        (t) async {
          if (saved) await trip();
          await show(t);
          if (saved) {
            await t.tap(find.text('Existing trip'));
            await t.pumpAndSettle();
          } else {
            await tapWalletAction(t, 'Create trip');
            await t.pumpAndSettle();
            await t.enterText(
              find.byKey(const ValueKey('tripName')),
              'New trip',
            );
          }
          await click(t, 'Add documents to trip');
          await t.tap(
            find.byTooltip(
              route == ExperimentalIntakeRoute.select
                  ? 'Select a new trip file'
                  : 'Capture a new trip photo',
            ),
          );
          await t.pumpAndSettle();
          expect(picked, [route]);
          expect(
            find.byKey(const ValueKey('generatedFriendlyName')),
            findsOneWidget,
          );
          await import(t, 'Trip attachment');
          final doc = wallet.reviewedListing!.documents.single;
          expect(wallet.reviewedListing!.trips!.trips.single.documentIds, {
            hex(doc.documentId),
          });
          await visible(t, find.text('Trip attachment'));
          expect(find.text('Trip attachment'), findsOneWidget);
          expect(
            find.text('Wallet changed or locked. Reopen this trip.'),
            findsNothing,
          );
          expect(
            doc.metadataFor(doc.payloadIds.single)!.sourceName,
            route == ExperimentalIntakeRoute.select
                ? 'Device selected.png'
                : 'Camera captured.png',
          );
          expect(unwraps, 0);
          expect(t.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'F10 cancelled external picker retains named trip and existing documents',
    (t) async {
      cancelPicker = true;
      await show(t);
      await tapWalletAction(t, 'Create trip');
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('tripName')),
        'Trip retained',
      );
      await click(t, 'Add documents to trip');
      await t.tap(find.byTooltip('Select a new trip file'));
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.trips!.trips.single.name, 'Trip retained');
      expect(wallet.reviewedListing!.documents, isEmpty);
      expect(find.text('Trip retained'), findsOneWidget);
    },
  );
  testWidgets(
    'F10 Wallet links existing files without calling device picker or duplicating payloads; traveller IDs stay separate',
    (t) async {
      await add('Tagged passport', ExperimentalDocumentKind.passport);
      await add('Existing policy', ExperimentalDocumentKind.insurance);
      final payloads = wallet.reviewedListing!.documents
          .map((d) => hex(d.payloadIds.single))
          .toSet();
      await show(t);
      await tapWalletAction(t, 'Create trip');
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('tripName')), 'Linked trip');
      expect(find.text('Tagged passport'), findsNothing);
      await click(t, 'Add documents to trip');
      await t.tap(find.byTooltip('Choose wallet documents'));
      await t.pumpAndSettle();
      expect(find.text('Tagged passport'), findsNothing);
      await t.tap(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Existing policy'),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Add selected documents'));
      await t.pumpAndSettle();
      await click(t, 'Save trip');
      expect(picked, isEmpty);
      expect(
        wallet.reviewedListing!.documents
            .map((d) => hex(d.payloadIds.single))
            .toSet(),
        payloads,
      );
      expect(wallet.reviewedListing!.trips!.trips.single.documentIds.length, 1);
    },
  );
  for (final choice in ['skip', 'existing', 'new']) {
    testWidgets(
      'F09 VISA optional trip handoff $choice preserves original and links only when selected',
      (t) async {
        if (choice == 'existing') await trip();
        await show(t);
        await tapWalletAction(t, 'Add document');
        await t.pumpAndSettle();
        await t.tap(find.byTooltip('Select file'));
        await t.pumpAndSettle();
        await import(t, 'Optional VISA', visa: true);
        expect(find.text('Add VISA to a trip?'), findsOneWidget);
        if (choice == 'skip') {
          await t.tap(find.byTooltip('Keep VISA without a trip'));
          await t.pumpAndSettle();
          expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
        } else if (choice == 'existing') {
          await t.tap(
            find.descendant(
              of: find.byType(BottomSheet),
              matching: find.text('Existing trip'),
            ),
          );
          await t.pumpAndSettle();
        } else {
          await t.tap(find.byTooltip('Create trip for VISA'));
          await t.pumpAndSettle();
          await t.enterText(
            find.byKey(const ValueKey('tripName')),
            'VISA trip',
          );
          await click(t, 'Save trip');
        }
        final doc = wallet.reviewedListing!.documents.single;
        expect(doc.kind, ExperimentalDocumentKind.visa);
        if (choice != 'skip') {
          expect(wallet.reviewedListing!.trips!.trips.single.documentIds, {
            hex(doc.documentId),
          });
        }
        expect(wallet.phase, ExperimentalWalletPhase.ready);
        expect(t.takeException(), isNull);
      },
    );
  }
  for (final failure in ['cancel', 'malformed', 'oversized']) {
    testWidgets(
      'F04 family photo $failure keeps the form and creates no document',
      (t) async {
        if (failure == 'cancel') cancelPicker = true;
        if (failure == 'oversized') {
          sourceBytes = Uint8List(16 * 1024 * 1024 + 1);
        }
        await show(t);
        await click(t, 'User');
        await click(t, 'Add family member');
        await t.tap(find.byTooltip('Select family photo'));
        await t.pumpAndSettle();
        // Image descriptor failure completes outside the fake clock.
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await t.pumpAndSettle();
        expect(find.widgetWithText(TextField, 'Name'), findsOneWidget);
        expect(wallet.reviewedListing!.documents, isEmpty);
        expect(wallet.reviewedListing!.household!.members.length, 1);
        expect(unwraps, 0);
        if (failure != 'cancel') {
          expect(
            find.textContaining('Choose a JPEG or PNG photo'),
            findsOneWidget,
          );
        }
        await t.enterText(find.widgetWithText(TextField, 'Name'), '   ');
        await t.pump();
        await t.tap(find.byTooltip('Save family member'));
        await t.pumpAndSettle();
        expect(wallet.reviewedListing!.household!.members.length, 1);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'F05 portrait-only member can be removed without touching other documents',
    (t) async {
      await png(t);
      await add('Other original', ExperimentalDocumentKind.insurance);
      await show(t);
      await click(t, 'User');
      await click(t, 'Edit family member');
      await t.tap(find.byTooltip('Select family photo'));
      await photoSettled(t);
      await t.tap(find.byTooltip('Save family member'));
      await photoSettled(t);
      expect(
        wallet.reviewedListing!.documents.where(isProfilePortrait).length,
        1,
      );
      final original = wallet.reviewedListing!.documents.singleWhere(
        (d) => !isProfilePortrait(d),
      );
      await click(t, 'Remove family member');
      await t.tap(find.widgetWithText(TextButton, 'Remove'));
      await t.pumpAndSettle();
      expect(wallet.reviewedListing!.household!.members, isEmpty);
      expect(wallet.reviewedListing!.documents.length, 1);
      expect(
        hex(wallet.reviewedListing!.documents.single.documentId),
        hex(original.documentId),
      );
      expect(wallet.phase, ExperimentalWalletPhase.ready);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'F09 cancelling a VISA new-trip draft preserves the already saved original',
    (t) async {
      await show(t);
      await tapWalletAction(t, 'Add document');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Select file'));
      await t.pumpAndSettle();
      await import(t, 'VISA stays saved', visa: true);
      await t.tap(find.byTooltip('Create trip for VISA'));
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      // A preselected document makes the new trip a dirty draft.
      if (find.text('Discard unsaved changes?').evaluate().isNotEmpty) {
        await t.tap(find.text('Discard'));
        await t.pumpAndSettle();
      }
      expect(wallet.reviewedListing!.documents.single.name, 'VISA stays saved');
      expect(wallet.reviewedListing!.trips?.trips ?? [], isEmpty);
      expect(find.byKey(const ValueKey('tripName')), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'F07 slow avatar read cannot revoke a new document form or race its Save',
    (t) async {
      await png(t);
      await wallet.importDocument(
        plaintext: Stream.value(sourceBytes!),
        sourceDisplayName: 'Profile photo.png',
        friendlyName: 'Internal family portrait',
        customTypeName: profilePhotoType,
        kind: ExperimentalDocumentKind.custom,
        personIds: {'family'},
        knownPeople: {'self', 'family'},
        fileMetadata: ExperimentalDocumentFileMetadata(
          sourceName: 'Profile photo.png',
          declaredMediaType: 'image/png',
          importedAtUtc: DateTime.now().toUtc(),
        ),
      );
      await show(t);
      await tapWalletAction(t, 'Add document');
      await t.pumpAndSettle();
      final started = Completer<void>(), release = Completer<void>();
      gated.beforeRead = () async {
        if (!started.isCompleted) {
          started.complete();
          await release.future;
        }
      };
      try {
        await t.tap(find.byTooltip('Select file'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        expect(started.isCompleted, isTrue);
        expect(wallet.phase, ExperimentalWalletPhase.working);
        final name = find.byKey(const ValueKey('generatedFriendlyName'));
        expect(name, findsOneWidget);
        await t.enterText(name, 'Import despite avatar IO');
        await t.pump();
        await t.ensureVisible(find.byTooltip('Save document'));
        await t.tap(find.byTooltip('Save document'));
        await t.pump();
        expect(
          wallet.reviewedListing!.documents.where((d) => !isProfilePortrait(d)),
          isEmpty,
        );
        release.complete();
        await t.pumpAndSettle();
        expect(
          wallet.reviewedListing!.documents
              .where((d) => !isProfilePortrait(d))
              .single
              .name,
          'Import despite avatar IO',
        );
        expect(wallet.phase, ExperimentalWalletPhase.ready);
        expect(unwraps, 0);
      } finally {
        if (!release.isCompleted) release.complete();
        gated.beforeRead = null;
      }
    },
  );
  testWidgets(
    'F07 internal portrait types cannot be created through the custom-document picker',
    (t) async {
      await show(t);
      await tapWalletAction(t, 'Add document');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Select file'));
      await t.pumpAndSettle();
      final field = find.descendant(
        of: find.byKey(const ValueKey('storedDocumentType')),
        matching: find.byType(TextField),
      );
      await t.tap(find.byTooltip('Search document types'));
      await t.pumpAndSettle();
      await t.enterText(field, profilePhotoType);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Add document type'));
      await t.pumpAndSettle();
      expect(find.widgetWithText(InputChip, profilePhotoType), findsNothing);
      expect(wallet.reviewedListing!.documents, isEmpty);
      expect(
        find.text(
          'Choose another document type. Profile photos are managed in User.',
        ),
        findsOneWidget,
      );
    },
  );
  testWidgets(
    'P02 500 searches, rapid autosave and 15 portrait replacements stay correct and bounded',
    (t) async {
      final path = Platform.environment['DOCSAFE_UI_STRESS_REPORT'];
      if (path == null || File(path).existsSync()) {
        throw StateError('Use a fresh report path');
      }
      final rssBefore = ProcessInfo.currentRss, clock = Stopwatch()..start();
      for (var i = 0; i < 40; i++) {
        await add('Stress record $i', ExperimentalDocumentKind.insurance);
      }
      final cold = Stopwatch()..start();
      await show(t);
      final firstScreenUs = cold.elapsedMicroseconds;
      final queries = <int>[];
      for (var i = 0; i < 510; i++) {
        final query = 'Stress record ${i % 40}', sample = Stopwatch()..start();
        await t.enterText(
          find.byKey(const ValueKey('storedDocumentSearch')),
          query,
        );
        await t.pump();
        final expected = {
          for (var j = 0; j < 40; j++)
            if ('Stress record $j'.contains(query)) 'Stress record $j',
        };
        expect(wallet.documents.map((d) => d.name).toSet(), expected);
        if (i >= 10) queries.add(sample.elapsedMicroseconds);
        expect(t.takeException(), isNull);
      }
      await t.tap(find.byTooltip('Clear search'));
      await t.pumpAndSettle();
      await click(t, 'User');
      for (var i = 0; i < 100; i++) {
        await t.enterText(
          find.byKey(const ValueKey('Full name')),
          'Latest stress owner $i',
        );
        await t.pump(const Duration(milliseconds: 5));
      }
      await t.pump(const Duration(milliseconds: 800));
      await t.pumpAndSettle();
      expect(
        wallet.reviewedListing!.household!.profile.officialName,
        'Latest stress owner 99',
      );
      await png(t);
      for (var i = 0; i < 15; i++) {
        final before = wallet.reviewedListing!.head.toString();
        await t.tap(find.byIcon(Icons.add_a_photo_outlined));
        await t.pumpAndSettle();
        await click(t, 'Select profile photo');
        for (
          var wait = 0;
          wait < 150 && wallet.reviewedListing!.head.toString() == before;
          wait++
        ) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        await photoSettled(t);
        expect(
          wallet.reviewedListing!.documents.where(isProfilePortrait).length,
          1,
        );
        expect(wallet.reviewedListing!.head.toString(), isNot(before));
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.textContaining(' photo'), findsNothing);
      expect(unwraps, 0);
      expect(
        wallet.reviewedListing!.documents
            .where((d) => !isProfilePortrait(d))
            .length,
        40,
      );
      final sorted = [...queries]..sort(),
          p95 = sorted[(sorted.length * .95).ceil() - 1];
      // Provisional HOST-test budgets declared before measurement, not phone FPS promises.
      expect(p95, lessThanOrEqualTo(250000));
      expect(ProcessInfo.maxRss, lessThanOrEqualTo(768 * 1024 * 1024));
      File(path).writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert({
          'scope': 'Flutter test host; RAM custody/store/picker; no device fps/battery claim',
          'documents': 40,
          'search_warmups': 10,
          'search_samples': 500,
          'name_edits_coalesced': 100,
          'portrait_updates': 15,
          'first_screen_us': firstScreenUs,
          'search_p50_us': sorted[249],
          'search_p95_us': p95,
          'search_max_us': sorted.last,
          'rss_before_bytes': rssBefore,
          'peak_process_rss_bytes': ProcessInfo.maxRss,
          'elapsed_us': clock.elapsedMicroseconds,
          'host_budgets': {'search_p95_us': 250000, 'peak_process_rss_bytes': 768 * 1024 * 1024},
          'raw_search_us': queries,
          'unexpected_auth_prompts': unwraps,
          'final_portrait_records': 1,
          'ordinary_documents_preserved': 40,
        })}\n',
      );
    },
    skip: Platform.environment['DOCSAFE_UI_STRESS'] != '1',
  );
}

Future<ui.Image> recorderImage(ui.Picture picture) => picture.toImage(24, 24);
