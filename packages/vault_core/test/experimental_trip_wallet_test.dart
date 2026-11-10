import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_family_documents.dart';
import 'package:vault_core/experimental_trip_folder.dart';
import 'package:vault_core/experimental_trip_wallet.dart';

void main() {
  test('shared trip document remains discoverable for each linked person', () {
    final family = ExperimentalFamilyDocuments(selfId: 'self');
    family.addFamilyMember(id: 'family', name: 'Jordan');
    family.addDocument(
      ExperimentalDocumentDraft(
        id: 'booking',
        kind: ExperimentalDocumentKind.travelDocument,
        name: 'Hotel booking',
        personIds: {'self', 'family'},
      ),
    );
    final wallet = ExperimentalTripWallet();
    wallet.addItem('booking');
    wallet.addTrip(ExperimentalTripFolder(id: 'trip', title: 'Trip'));
    wallet.link('trip', 'booking');
    expect(family.search(personId: 'self').single.id, 'booking');
    expect(family.search(personId: 'family').single.id, 'booking');
    expect(wallet.trip('trip')!.members, {'booking'});
    wallet.deleteTrip('trip');
    expect(wallet.itemIds, contains('booking'));
    expect(family.search(query: 'jordan').single.id, 'booking');
  });
  test('wallet rejects missing references and preserves items when a trip is deleted', () {
    final wallet = ExperimentalTripWallet();
    wallet.addItem('passport');
    wallet.addTrip(ExperimentalTripFolder(id: 'trip-a', title: 'Trip A'));
    expect(() => wallet.link('trip-a', 'missing'), throwsStateError);
    expect(() => wallet.link('missing', 'passport'), throwsStateError);
    expect(() => wallet.addItem('passport'), throwsStateError);
    expect(
      () => wallet.addTrip(
        ExperimentalTripFolder(id: 'bad', title: 'Bad').link('missing'),
      ),
      throwsStateError,
    );
    wallet.link('trip-a', 'passport');
    wallet.deleteTrip('trip-a');
    expect(wallet.itemIds, contains('passport'));
  });

  test('deleting a wallet item removes its links from all trips', () {
    final wallet = ExperimentalTripWallet();
    wallet.addItem('passport');
    wallet.addItem('ticket');
    for (final id in ['trip-a', 'trip-b']) {
      wallet.addTrip(ExperimentalTripFolder(id: id, title: 'Trip'));
      wallet.link(id, 'passport');
    }
    wallet.link('trip-a', 'ticket');
    wallet.deleteItem('passport');
    expect(wallet.itemIds, isNot(contains('passport')));
    expect(wallet.trip('trip-a')!.members, {'ticket'});
    expect(wallet.trip('trip-b')!.members, isEmpty);
    expect(() => wallet.deleteItem('passport'), throwsStateError);
  });
}
