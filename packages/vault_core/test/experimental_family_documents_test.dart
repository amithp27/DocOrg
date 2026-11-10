import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';
import 'package:vault_core/experimental_family_documents.dart';

void main() {
  ExperimentalDocumentDraft doc(String id, String name, String person) =>
      ExperimentalDocumentDraft(
        id: id,
        kind: ExperimentalDocumentKind.taxPan,
        name: name,
        personIds: {person},
      );

  test(
    'shared document appears for each linked person without duplicate results',
    () {
      final index = ExperimentalFamilyDocuments(selfId: 'self');
      index.addFamilyMember(id: 'family', name: 'Jordan');
      final people = {'self', 'family'};
      index.addDocument(
        ExperimentalDocumentDraft(
          id: 'property',
          kind: ExperimentalDocumentKind.property,
          name: 'Property',
          personIds: people,
        ),
      );
      people.clear(); // Caller cannot mutate the saved links.
      expect(index.search(personId: 'self').single.id, 'property');
      expect(index.search(personId: 'family').single.id, 'property');
      expect(index.search(query: 'jordan').single.id, 'property');
      expect(index.search().length, 1);
      expect(() => index.removeFamilyMember('family'), throwsStateError);
      index.assignPeople('property', {'self'});
      index.removeFamilyMember('family');
      expect(index.search().single.id, 'property');
    },
  );

  test('family search intersects selected person and document name', () {
    final index = ExperimentalFamilyDocuments(selfId: 'self');
    index.addFamilyMember(id: 'a', name: 'Jordan');
    index.addFamilyMember(
      id: 'b',
      name: 'Jordan',
    ); // Same name, distinct people.
    index.addDocument(doc('1', 'PAN card', 'self'));
    index.addDocument(doc('2', 'PAN card', 'a'));
    index.addDocument(doc('3', 'Passport', 'a'));
    index.addDocument(doc('4', 'PAN card', 'b'));
    expect(index.search(query: 'pan', personId: 'a').map((d) => d.id), ['2']);
    expect(index.search(personId: 'a').map((d) => d.id), ['2', '3']);
    expect(index.search(query: 'pan').map((d) => d.id), ['1', '2', '4']);
    expect(index.search(query: 'jordan').map((d) => d.id), ['2', '3', '4']);
    expect(index.search(query: 'jordan', personId: 'a').map((d) => d.id), [
      '2',
      '3',
    ]);
    expect(index.search(query: 'jordan', personId: 'self'), isEmpty);
    expect(() => index.search(personId: 'missing'), throwsStateError);
  });

  test('family removal cannot silently delete linked documents', () {
    final index = ExperimentalFamilyDocuments(selfId: 'self');
    index.addFamilyMember(id: 'family', name: 'Family');
    expect(
      () => index.addDocument(doc('bad', 'PAN', 'missing')),
      throwsStateError,
    );
    index.addDocument(doc('1', 'PAN', 'family'));
    expect(() => index.removeFamilyMember('family'), throwsStateError);
    expect(() => index.removeFamilyMember('self'), throwsStateError);
    index.assignPeople('1', {'self'});
    index.removeFamilyMember('family');
    expect(index.search(personId: 'self').single.id, '1');
  });
}
