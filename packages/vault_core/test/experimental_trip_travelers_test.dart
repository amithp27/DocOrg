import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_family_documents.dart';
import 'package:vault_core/experimental_trip_travelers.dart';

void main() {
  test('removed traveler does not silently relink to a same-name person', () {
    final family = ExperimentalFamilyDocuments(selfId: 'self');
    family.addFamilyMember(id: 'old', name: 'Jordan');
    final trip = ExperimentalTripTravelers(family)..tag('old');
    family.removeFamilyMember('old');
    family.addFamilyMember(id: 'new', name: 'Jordan');
    expect(() => trip.identityDocuments(), throwsStateError);
    expect(trip.tagged, contains('old'));
    expect(trip.tagged, isNot(contains('new')));
  });
  test('tagged travelers expose only their existing requested IDs', () {
    final family = ExperimentalFamilyDocuments(selfId: 'self');
    family.addFamilyMember(id: 'a', name: 'Jordan');
    family.addFamilyMember(id: 'b', name: 'Jordan');
    family.addDocument(
      ExperimentalDocumentDraft(
        id: 'self-pan',
        kind: ExperimentalDocumentKind.taxPan,
        name: 'PAN',
        personIds: {'self'},
      ),
    );
    family.addDocument(
      ExperimentalDocumentDraft(
        id: 'a-id',
        kind: ExperimentalDocumentKind.aadhaar,
        name: 'Aadhar',
        personIds: {'a'},
      ),
    );
    family.addDocument(
      ExperimentalDocumentDraft(
        id: 'b-passport',
        kind: ExperimentalDocumentKind.passport,
        name: 'Passport',
        personIds: {'b'},
      ),
    );
    family.addDocument(
      ExperimentalDocumentDraft(
        id: 'insurance',
        kind: ExperimentalDocumentKind.insurance,
        name: 'Insurance',
        personIds: {'a', 'b'},
      ),
    );
    final trip = ExperimentalTripTravelers(family);
    trip.tag('a');
    trip.tag('self');
    expect(trip.identityDocuments()['a']!.map((doc) => doc.id), ['a-id']);
    expect(trip.identityDocuments()['self']!.map((doc) => doc.id), [
      'self-pan',
    ]);
    expect(trip.identityDocuments().containsKey('b'), isFalse);
    trip.untag('a');
    expect(trip.identityDocuments().containsKey('a'), isFalse);
    expect(family.search(personId: 'a').map((doc) => doc.id), contains('a-id'));
    expect(() => trip.tag('missing'), throwsStateError);
  });
}
