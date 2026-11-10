/// Synthetic in-memory candidate review. Not OCR, persistence, a secure memory
/// boundary, or authentication. Managed strings cannot be guaranteed erased.
library;

import 'src/operation_epoch.dart';

final class ExperimentalFieldCandidate {
  ExperimentalFieldCandidate({
    required this.id,
    required this.field,
    required this.value,
  }) {
    if (id.trim().isEmpty ||
        id.length > 128 ||
        field.trim().isEmpty ||
        field.length > 128 ||
        value.trim().isEmpty ||
        value.length > 4096) {
      throw ArgumentError('Invalid synthetic field candidate');
    }
  }
  final String id, field, value;
}

final class ExperimentalCandidateReview {
  ExperimentalCandidateReview(
    OperationEpoch epoch,
    Iterable<ExperimentalFieldCandidate> candidates,
  ) : _epoch = epoch,
      _ticket = epoch.capture() {
    for (final candidate in candidates) {
      if (_candidates.length == 64 || _candidates.containsKey(candidate.id)) {
        throw ArgumentError('Too many or duplicate candidates');
      }
      _candidates[candidate.id] = candidate;
    }
  }

  final OperationEpoch _epoch;
  final OperationTicket _ticket;
  final Map<String, ExperimentalFieldCandidate> _candidates = {};
  final Map<String, String> _accepted = {};
  final Map<String, String> _acceptedSource = {};
  final Set<String> _rejected = {};
  bool _closed = false;

  void _check() {
    if (_closed || !_epoch.accepts(_ticket)) throw StateError('Review closed');
  }

  /// Values appear here only after an explicit accept or manual entry.
  Map<String, String> get acceptedFields {
    _check();
    return Map.unmodifiable(_accepted);
  }

  void accept(String id, {String? editedValue}) {
    _check();
    final candidate = _candidates[id];
    if (candidate == null || _rejected.contains(id))
      throw StateError('Candidate unavailable');
    setManual(candidate.field, editedValue ?? candidate.value);
    _acceptedSource[candidate.field] = id;
  }

  void reject(String id) {
    _check();
    final candidate = _candidates[id];
    if (candidate == null) throw StateError('Candidate unavailable');
    _rejected.add(id);
    if (_acceptedSource[candidate.field] == id) {
      _accepted.remove(candidate.field);
      _acceptedSource.remove(candidate.field);
    }
  }

  void setManual(String field, String value) {
    _check();
    if (field.trim().isEmpty ||
        field.length > 128 ||
        value.trim().isEmpty ||
        value.length > 4096) {
      throw ArgumentError('Invalid reviewed field');
    }
    _accepted[field] = value;
    _acceptedSource.remove(field);
  }

  /// Drops owned references only; it cannot guarantee secure memory erasure.
  void close() {
    _closed = true;
    _accepted.clear();
    _acceptedSource.clear();
    _candidates.clear();
    _rejected.clear();
  }
}
