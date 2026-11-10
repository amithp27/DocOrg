import 'package:test/test.dart';
import 'package:vault_core/experimental_import_operation.dart';
import 'package:vault_core/vault_core.dart';

void main() {
  test('only verified and published imports can commit', () {
    final op = ExperimentalImportOperation(OperationEpoch());
    expect(op.markCommitted, throwsStateError);
    expect(op.markPublished, throwsStateError);
    op.markVerified();
    expect(op.markVerified, throwsStateError);
    expect(op.markCommitted, throwsStateError);
    op.markPublished();
    op.markCommitted();
    expect(op.state, ExperimentalImportState.committed);
    expect(op.abandon, throwsStateError);
    expect(op.markCommitted, throwsStateError);
  });

  test(
    'lock at each precommit stage rejects stale operations after reopening',
    () {
      for (var phase = 0; phase < 3; phase++) {
        final epoch = OperationEpoch();
        final op = ExperimentalImportOperation(epoch);
        if (phase >= 1) op.markVerified();
        if (phase >= 2) op.markPublished();
        epoch.invalidate();
        epoch.invalidate(); // A later unlock cannot revive an old operation.
        final attempt = [
          op.markVerified,
          op.markPublished,
          op.markCommitted,
        ][phase];
        expect(attempt, throwsStateError);
        op.abandon();
        expect(op.state, ExperimentalImportState.abandoned);
        expect(op.markCommitted, throwsStateError);
      }
    },
  );

  test('abandoned imports cannot be revived', () {
    final op = ExperimentalImportOperation(OperationEpoch());
    op.abandon();
    expect(op.markVerified, throwsStateError);
    expect(op.markPublished, throwsStateError);
    expect(op.markCommitted, throwsStateError);
  });
}
