/// Synthetic in-memory import state model. Not a durable journal or a vault.
///
/// The caller must perform actual authentication, durable I/O, publication,
/// locking and recovery. Transitions record assertions by that caller; they do
/// not verify files or make a database transaction atomic with session lock.
library;

import 'src/operation_epoch.dart';

enum ExperimentalImportState {
  staging,
  verified,
  published,
  committed,
  abandoned,
}

final class ExperimentalImportOperation {
  ExperimentalImportOperation(this._epoch) : _ticket = _epoch.capture();

  final OperationEpoch _epoch;
  final OperationTicket _ticket;
  ExperimentalImportState _state = ExperimentalImportState.staging;

  ExperimentalImportState get state => _state;

  void _advance(
    ExperimentalImportState expected,
    ExperimentalImportState next,
  ) {
    if (!_epoch.accepts(_ticket)) throw StateError('Import session invalid');
    if (_state != expected) throw StateError('Invalid import transition');
    _state = next;
  }

  /// Caller asserts the complete staged content was authenticated.
  void markVerified() => _advance(
    ExperimentalImportState.staging,
    ExperimentalImportState.verified,
  );

  /// Caller asserts the verified ciphertext was published under a unique ID.
  void markPublished() => _advance(
    ExperimentalImportState.verified,
    ExperimentalImportState.published,
  );

  /// Caller must coordinate this transition with its actual index transaction.
  void markCommitted() => _advance(
    ExperimentalImportState.published,
    ExperimentalImportState.committed,
  );

  /// Abandonment does not delete files and cannot undo an already committed item.
  void abandon() {
    if (_state == ExperimentalImportState.committed)
      throw StateError('Already committed');
    _state = ExperimentalImportState.abandoned;
  }
}
