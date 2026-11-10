import 'package:test/test.dart';
import 'package:vault_core/experimental_document_draft.dart';

void main() {
  test(
    'document drafts allow separate family and multiple vehicle entries',
    () {
      final drafts = [
        ExperimentalDocumentDraft(
          id: 'pan-1',
          kind: ExperimentalDocumentKind.taxPan,
          name: 'PAN',
          personId: 'self',
        ),
        ExperimentalDocumentDraft(
          id: 'pan-2',
          kind: ExperimentalDocumentKind.taxPan,
          name: 'PAN',
          personId: 'family',
        ),
        ExperimentalDocumentDraft(
          id: 'rc-1',
          kind: ExperimentalDocumentKind.vehicleRegistration,
          name: 'Car RC',
          personId: 'self',
        ),
        ExperimentalDocumentDraft(
          id: 'rc-2',
          kind: ExperimentalDocumentKind.vehicleRegistration,
          name: 'Bike RC',
          personId: 'family',
        ),
        ExperimentalDocumentDraft(
          id: 'custom',
          kind: ExperimentalDocumentKind.custom,
          name: 'Other document',
          personId: 'self',
        ),
      ];
      expect(drafts.map((draft) => draft.id).toSet(), hasLength(5));
      expect(drafts.every((draft) => draft.mayPrepareAsset), isTrue);
      expect(drafts[1].personId, 'family');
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
        personId: 'self',
      );
      expect(card.mayPrepareAsset, isFalse);
    }
    expect(
      () => ExperimentalDocumentDraft(
        id: 'x',
        kind: ExperimentalDocumentKind.custom,
        name: ' ',
        personId: 'self',
      ),
      throwsArgumentError,
    );
    expect(
      () => ExperimentalDocumentDraft(
        id: 'x',
        kind: ExperimentalDocumentKind.custom,
        name: 'Doc',
        personId: 'x' * 129,
      ),
      throwsArgumentError,
    );
  });
}
