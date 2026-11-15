import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_preferences.dart';
import 'package:vault_core/experimental_private_household.dart';
import 'package:vault_core/experimental_private_trips.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';

import 'support/enrollment_memory_port.dart';

String hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  late MemoryPort port;
  late ExperimentalWalletController wallet;
  setUp(() async {
    port = MemoryPort();
    await prepareSyntheticDeviceEnrollment(
      port: port,
      registerKeyRevocation: (_) {},
    );
    wallet = ExperimentalWalletController(
      locator: port.enrollmentId!,
      createPort: () => port,
    );
    await wallet.unlock();
    await wallet.updateHousehold(
      household: ExperimentalPrivateHousehold(
        profile: ExperimentalPrivateProfile(
          officialName: 'Fictional Owner',
          preferences: ExperimentalUserPreferences(
            sort: PreferredDocumentSort.oldestFirst,
          ),
        ),
        members: [
          ExperimentalFamilyMember(id: 'family', name: 'Fictional Family'),
        ],
      ),
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
  });
  tearDown(() async {
    await wallet.dispose();
    port.dispose();
  });
  DocumentReminderDraft draft({int day = 20}) => DocumentReminderDraft(
    date: ReminderDay(2027, 11, day),
    repeat: ExpiryReminderRepeat.weekly,
    enablePhoneNotifications: true,
  );
  Future<void> add({
    ExperimentalDocumentKind kind = ExperimentalDocumentKind.insurance,
    DocumentReminderDraft? reminder,
  }) => wallet.importDocument(
    plaintext: Stream.value(Uint8List.fromList([1, 2, 3])),
    sourceDisplayName: 'Fictional policy',
    kind: kind,
    personIds: {'self'},
    knownPeople: {'self', 'family'},
    reminder: reminder,
    action: wallet.beginAction(),
    reviewedHead: wallet.reviewedListing!.head,
  );
  DocumentExpiryReminder saved() => wallet
      .reviewedListing!
      .household!
      .profile
      .preferences!
      .expiryReminders
      .single;

  for (final kind in [
    ExperimentalDocumentKind.flights,
    ExperimentalDocumentKind.stays,
    ExperimentalDocumentKind.cabsRentals,
    ExperimentalDocumentKind.travelDocument,
    ExperimentalDocumentKind.property,
    ExperimentalDocumentKind.custom,
  ]) {
    test(
      '${kind.name} optional reminder survives reopen and uses forward refusal',
      () async {
        await add(kind: kind, reminder: draft());
        expect(saved().repeat, ExpiryReminderRepeat.weekly);
        final modern = port.data!.files.values
            .where(
              (bytes) =>
                  bytes.length > 5 &&
                  bytes[0] == 0x44 &&
                  bytes[1] == 0x53 &&
                  bytes[2] == 0x57 &&
                  bytes[3] == 0x43 &&
                  bytes[4] == 9,
            )
            .last;
        final before = Uint8List.fromList(modern);
        expect(
          () => rejectExperimentalFutureStorageHeader(
            bytes: modern,
            magic: [0x44, 0x53, 0x57, 0x43],
            maximumVersion: 8,
            component: ExperimentalStorageComponent.catalog,
          ),
          throwsA(isA<ExperimentalUnsupportedStorageFormat>()),
        );
        expect(modern, before);
        await wallet.lock();
        await wallet.unlock();
        expect(saved().repeat, ExpiryReminderRepeat.weekly);
      },
    );
  }

  test(
    'encrypted trip plan survives reopen, document unlink and member edits',
    () async {
      await add();
      final doc = wallet.documents.single;
      final trip = ExperimentalPrivateTrip(
        id: 'cccccccccccccccccccccccccccccc01',
        name: 'Fictional trip',
        createdAtUtc: DateTime.utc(2026),
        updatedAtUtc: DateTime.utc(2026),
        documentIds: {hex(doc.documentId)},
        travelerIds: {'self', 'family'},
        schedule: ExperimentalTripSchedule(
          start: ReminderDay(2027, 1, 2),
          remindBeforeDays: 1,
        ),
        tasks: [
          ExperimentalTripTask(
            id: 'cccccccccccccccccccccccccccccc02',
            title: 'Collect visa',
            reminder: DocumentReminderDraft(
              date: ReminderDay(2026, 12, 20),
              leadDays: 0,
            ),
          ),
        ],
      );
      await wallet.putTrip(
        trip: trip,
        phoneNotificationsRequested: true,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      expect(
        wallet
            .reviewedListing!
            .household!
            .profile
            .preferences!
            .phoneNotificationsRequested,
        isTrue,
      );
      await wallet.lock();
      await wallet.unlock();
      expect(
        wallet.reviewedListing!.trips!.trips.single.tasks.single.title,
        'Collect visa',
      );
      await wallet.deleteDocument(
        documentId: doc.documentId,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      var latest = wallet.reviewedListing!.trips!.trips.single;
      expect(latest.documentIds, isEmpty);
      expect(latest.schedule!.reminderDay, ReminderDay(2027, 1, 1));
      expect(latest.tasks.single.title, 'Collect visa');
      await wallet.putTrip(
        trip: latest.copyWith(travelerIds: {'self'}),
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      latest = wallet.reviewedListing!.trips!.trips.single;
      expect(latest.travelerIds, {'self'});
      expect(latest.tasks.single.title, 'Collect visa');
      await wallet.deleteTrip(
        tripId: trip.id,
        reviewedHead: wallet.reviewedListing!.head,
        action: wallet.beginAction(),
      );
      expect(wallet.reviewedListing!.trips!.trips, isEmpty);
    },
  );

  test('Add publishes document and source-bound reminder together; survives reopen without losing preferences', () async {
    await add(reminder: draft());
    final document = wallet.reviewedListing!.documents.single;
    expect(saved().documentId, hex(document.documentId));
    expect(saved().sourceAssetIds, document.payloadIds.map(hex).toSet());
    expect(saved().expiresOn, draft().date);
    expect(
      wallet
          .reviewedListing!
          .household!
          .profile
          .preferences!
          .phoneNotificationsRequested,
      isTrue,
    );
    expect(
      wallet.reviewedListing!.household!.profile.preferences!.sort,
      PreferredDocumentSort.oldestFirst,
    );
    await wallet.lock();
    await wallet.unlock();
    expect(saved().sourceAssetIds, document.payloadIds.map(hex).toSet());
    expect(saved().expiresOn, draft().date);
  });
  test('Edit changes name, owners and renewal date atomically; Remove reminder keeps document', () async {
    await add(reminder: draft());
    final document = wallet.reviewedListing!.documents.single;
    await wallet.renameDocument(
      documentId: document.documentId,
      reviewedHead: wallet.reviewedListing!.head,
      name: 'Fictional revised policy',
      personIds: {'self', 'family'},
      updateReminder: true,
      reminder: draft(day: 21),
      action: wallet.beginAction(),
    );
    expect(wallet.reviewedListing!.documents.single.personIds, {
      'self',
      'family',
    });
    expect(
      wallet.reviewedListing!.documents.single.name,
      'Fictional revised policy',
    );
    expect(saved().expiresOn, draft(day: 21).date);
    await wallet.renameDocument(
      documentId: document.documentId,
      reviewedHead: wallet.reviewedListing!.head,
      name: 'Fictional revised policy',
      updateReminder: true,
      action: wallet.beginAction(),
    );
    expect(
      wallet.reviewedListing!.household!.profile.preferences!.expiryReminders,
      isEmpty,
    );
    expect(wallet.reviewedListing!.documents.single.personIds, {
      'self',
      'family',
    });
  });
  test('unsupported PAN reminder rejected before source consumption and leaves head untouched', () async {
    var consumed = false;
    Stream<Uint8List> source() async* {
      consumed = true;
      yield Uint8List(1);
    }

    final head = wallet.reviewedListing!.head;
    await expectLater(
      wallet.importDocument(
        plaintext: source(),
        sourceDisplayName: 'Fictional PAN',
        kind: ExperimentalDocumentKind.taxPan,
        personIds: {'self'},
        knownPeople: {'self'},
        reminder: draft(),
      ),
      throwsArgumentError,
    );
    expect(consumed, isFalse);
    expect(port.data!.head, head);
  });
  test(
    'failed file read cannot publish a reminder without its document',
    () async {
      final head = wallet.reviewedListing!.head;
      await expectLater(
        wallet.importDocument(
          plaintext: Stream<Uint8List>.error(
            StateError('Generated read failure'),
          ),
          sourceDisplayName: 'Fictional licence',
          kind: ExperimentalDocumentKind.drivingLicence,
          personIds: {'self'},
          knownPeople: {'self'},
          reminder: draft(),
        ),
        throwsA(isA<Object>()),
      );
      expect(port.data!.head, head);
      await wallet.unlock();
      expect(wallet.reviewedListing!.documents, isEmpty);
      expect(
        wallet.reviewedListing!.household!.profile.preferences!.expiryReminders,
        isEmpty,
      );
    },
  );
  test('re-upload suspends date; Edit confirms new source; ordinary rename preserves reminder', () async {
    await add(reminder: draft());
    var document = wallet.reviewedListing!.documents.single;
    await wallet.replaceDocumentAsset(
      plaintext: Stream.value(Uint8List.fromList([9, 8, 7])),
      documentId: document.documentId,
      payloadId: document.payloadIds.single,
      reviewedHead: wallet.reviewedListing!.head,
      action: wallet.beginAction(),
    );
    document = wallet.reviewedListing!.documents.single;
    expect(
      saved().needsSourceReview(document.payloadIds.map(hex).toSet()),
      isTrue,
    );
    await wallet.renameDocument(
      documentId: document.documentId,
      reviewedHead: wallet.reviewedListing!.head,
      name: 'Confirmed policy',
      updateReminder: true,
      reminder: saved().draft,
      action: wallet.beginAction(),
    );
    expect(
      saved().needsSourceReview(document.payloadIds.map(hex).toSet()),
      isFalse,
    );
    await wallet.renameDocument(
      documentId: document.documentId,
      reviewedHead: wallet.reviewedListing!.head,
      name: 'Renamed policy',
      action: wallet.beginAction(),
    );
    expect(saved().expiresOn, draft().date);
    expect(
      wallet
          .reviewedListing!
          .household!
          .profile
          .preferences!
          .phoneNotificationsRequested,
      isTrue,
    );
  });
}
