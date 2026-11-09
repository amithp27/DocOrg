/// Invalidates asynchronous results when the owning workflow is left or locked.
///
/// This contains no keys and performs no authentication. The application must
/// invalidate synchronously on lock/background/source replacement, then check
/// a captured ticket immediately before publishing any asynchronous result.
/// Platform key disposal and native handoffs remain separate responsibilities.
final class OperationEpoch {
  Object _current = Object();

  OperationTicket capture() => OperationTicket._(this, _current);

  void invalidate() => _current = Object();

  bool accepts(OperationTicket ticket) =>
      identical(ticket._owner, this) && identical(ticket._epoch, _current);
}

/// Opaque, in-process ticket; never serialize or use as an authentication proof.
final class OperationTicket {
  const OperationTicket._(this._owner, this._epoch);

  final OperationEpoch _owner;
  final Object _epoch;
}
