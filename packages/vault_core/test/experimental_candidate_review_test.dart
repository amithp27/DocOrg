import 'package:test/test.dart';
import 'package:vault_core/experimental_candidate_review.dart';
import 'package:vault_core/experimental_pan_candidates.dart';
import 'package:vault_core/vault_core.dart';

void main() {
  test(
    'extracted PAN-shaped text stays unaccepted until explicitly reviewed',
    () {
      final candidates = experimentalFindPanCandidates('Synthetic ABCDE1234F');
      final session = ExperimentalCandidateReview(OperationEpoch(), [
        ExperimentalFieldCandidate(
          id: 'candidate',
          field: 'pan',
          value: candidates.single.value,
        ),
      ]);
      expect(session.acceptedFields, isEmpty);
      session.accept('candidate');
      expect(session.acceptedFields['pan'], 'ABCDE1234F');
    },
  );
  test('candidate fields require explicit approval and permit correction', () {
    final session = ExperimentalCandidateReview(OperationEpoch(), [
      ExperimentalFieldCandidate(
        id: 'one',
        field: 'number',
        value: 'candidate one',
      ),
      ExperimentalFieldCandidate(
        id: 'two',
        field: 'number',
        value: 'candidate two',
      ),
    ]);
    expect(session.acceptedFields, isEmpty);
    session.accept('one', editedValue: 'corrected value');
    expect(session.acceptedFields, {'number': 'corrected value'});
    session.reject('two');
    expect(() => session.accept('two'), throwsStateError);
    session.setManual('name', 'fictional');
    expect(session.acceptedFields, {
      'number': 'corrected value',
      'name': 'fictional',
    });
    expect(() => session.acceptedFields.clear(), throwsUnsupportedError);
    session.reject('one');
    expect(session.acceptedFields, {'name': 'fictional'});
  });

  test('lock or close prevents access to candidate review results', () {
    final epoch = OperationEpoch();
    final session = ExperimentalCandidateReview(epoch, [
      ExperimentalFieldCandidate(
        id: 'one',
        field: 'number',
        value: 'synthetic',
      ),
    ]);
    session.accept('one');
    epoch.invalidate();
    expect(() => session.acceptedFields, throwsStateError);
    expect(() => session.setManual('name', 'synthetic'), throwsStateError);
    session.close();
    expect(() => session.acceptedFields, throwsStateError);
  });

  test('review rejects duplicate IDs and invalid manual values', () {
    final candidate = ExperimentalFieldCandidate(
      id: 'one',
      field: 'number',
      value: 'synthetic',
    );
    expect(
      () =>
          ExperimentalCandidateReview(OperationEpoch(), [candidate, candidate]),
      throwsArgumentError,
    );
    final session = ExperimentalCandidateReview(OperationEpoch(), [candidate]);
    expect(() => session.setManual('name', ' '), throwsArgumentError);
    expect(session.acceptedFields, isEmpty);
    session.accept('one');
    session.setManual('number', 'manual correction');
    session.reject('one');
    expect(session.acceptedFields, {'number': 'manual correction'});
  });
}
