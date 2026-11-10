import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';

void main() {
  test(
    'personal IDs allow one person while travel and property can be shared',
    () {
      expect(
        () => ExperimentalDocumentDraft(
          id: 'id',
          kind: ExperimentalDocumentKind.aadhaar,
          name: 'ID',
          personIds: {'self', 'family'},
        ),
        throwsArgumentError,
      );
      for (final kind in [
        ExperimentalDocumentKind.property,
        ExperimentalDocumentKind.insurance,
        ExperimentalDocumentKind.travelDocument,
      ]) {
        final doc = ExperimentalDocumentDraft(
          id: 'shared',
          kind: kind,
          name: 'Shared',
          personIds: {'self', 'family'},
        );
        expect(doc.personIds, {'self', 'family'});
      }
    },
  );
  test(
    'document drafts allow separate family and multiple vehicle entries',
    () {
      final drafts = [
        ExperimentalDocumentDraft(
          id: 'pan-1',
          kind: ExperimentalDocumentKind.taxPan,
          name: 'PAN',
          personIds: {'self'},
        ),
        ExperimentalDocumentDraft(
          id: 'pan-2',
          kind: ExperimentalDocumentKind.taxPan,
          name: 'PAN',
          personIds: {'family'},
        ),
        ExperimentalDocumentDraft(
          id: 'rc-1',
          kind: ExperimentalDocumentKind.vehicleRegistration,
          name: 'Car RC',
          personIds: {'self'},
        ),
        ExperimentalDocumentDraft(
          id: 'rc-2',
          kind: ExperimentalDocumentKind.vehicleRegistration,
          name: 'Bike RC',
          personIds: {'family'},
        ),
        ExperimentalDocumentDraft(
          id: 'custom',
          kind: ExperimentalDocumentKind.custom,
          name: 'Other document',
          personIds: {'self'},
        ),
      ];
      expect(drafts.map((draft) => draft.id).toSet(), hasLength(5));
      expect(drafts.every((draft) => draft.mayPrepareAsset), isTrue);
      expect(drafts[1].personIds, {'family'});
    },
  );

  test('payment card images stay deferred and invalid document names fail', () {
    for (final kind in [
      ExperimentalDocumentKind.creditCardPlaceholder,
      ExperimentalDocumentKind.debitCardPlaceholder,
    ]) {
      final card = ExperimentalDocumentDraft(
        id: 'card',
        kind: kind,
        name: 'Card',
        personIds: {'self'},
      );
      expect(card.mayPrepareAsset, isFalse);
    }
    expect(
      () => ExperimentalDocumentDraft(
        id: 'x',
        kind: ExperimentalDocumentKind.custom,
        name: ' ',
        personIds: {'self'},
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalDocumentDraft(
        id: 'x',
        kind: ExperimentalDocumentKind.custom,
        name: 'Doc',
        personIds: {'x' * 129},
      ),
      throwsArgumentError,
    );
  });
}
