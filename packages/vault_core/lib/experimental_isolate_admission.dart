/// Synthetic single-isolate admission model. Not a cross-isolate/process lock,
/// OS lock, durable journal, production mutex or proof that cleanup completed.
library;

final class ExperimentalIsolateAdmission {
  static Object? _holder;

  /// All instances in this isolate share one slot. An actual platform adapter
  /// still needs native cross-isolate/process coordination and lifecycle checks.
  ExperimentalAdmissionLease acquire() {
    if (_holder != null) throw StateError('Another operation is active');
    final token = Object();
    _holder = token;
    return ExperimentalAdmissionLease._(token);
  }
}

final class ExperimentalAdmissionLease {
  ExperimentalAdmissionLease._(this._token);
  final Object _token;
  bool _cancelled = false;
  bool _released = false;
  Future<void>? _pendingCleanup;

  bool get isActive =>
      !_cancelled &&
      !_released &&
      identical(ExperimentalIsolateAdmission._holder, _token);

  /// Cancellation revokes use but deliberately keeps the slot held until the
  /// caller has stopped I/O and attempted cleanup.
  void cancel() {
    _cancelled = true;
  }

  /// Runs caller-supplied cleanup before release. Failure keeps admission held
  /// and can be retried. This cannot prove the cleanup callback is honest.
  Future<void> releaseAfterCleanup(Future<void> Function() cleanup) {
    if (_released) return Future.value();
    _cancelled = true;
    return _pendingCleanup ??= _finish(cleanup);
  }

  Future<void> _finish(Future<void> Function() cleanup) async {
    try {
      if (!identical(ExperimentalIsolateAdmission._holder, _token)) {
        throw StateError('Foreign admission lease');
      }
      await cleanup();
      if (!identical(ExperimentalIsolateAdmission._holder, _token)) {
        throw StateError('Foreign admission lease');
      }
      ExperimentalIsolateAdmission._holder = null;
      _released = true;
    } finally {
      _pendingCleanup = null;
    }
  }
}
