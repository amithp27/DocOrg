/// Synchronous key cleanup ownership; no key access or publication authority.
library;

/// A session owns its root-disposal callback and temporarily owns each child
/// revoker. Failed releases remain reachable even after an operation's finally
/// unregisters its current callback. Successful normal operations may transfer
/// their child to another explicit owner (for example a recovery candidate).
final class ExperimentalSessionCleanup {
  ExperimentalSessionCleanup({required void Function() disposeRoot})
    : _disposeRoot = disposeRoot;
  final void Function() _disposeRoot;
  final _failed = <void Function()>{};
  void Function()? _active;
  bool _revoked = false, _rootReleased = false, _cleaning = false;
  bool get cleanupRequired =>
      _failed.isNotEmpty || (_revoked && !_rootReleased);

  void checkActive() {
    if (_revoked || cleanupRequired)
      throw StateError('Session key cleanup required or session revoked');
  }

  void register(void Function()? callback) {
    if (callback == null) {
      // Failed callbacks are separate; unregister cannot lose them.
      _active = null;
      return;
    }
    if (_revoked || _failed.isNotEmpty) {
      _revoked = true;
      _failed.add(callback);
      _release();
      return;
    }
    if (_active != null && !identical(_active, callback)) {
      _retainActive();
      _failed.add(callback);
      _revoked = true;
      _release();
      throw StateError('Overlapping session cleanup ownership');
    }
    _active = callback;
  }

  void finishOperation({required bool completed}) {
    if (completed && !_revoked && _failed.isEmpty) {
      _active = null;
      return;
    }
    _retainActive();
    _release();
  }

  void revoke() {
    _revoked = true;
    _retainActive();
    _release();
  }

  void _retainActive() {
    final active = _active;
    _active = null;
    if (active != null) _failed.add(active);
  }

  void _release() {
    if (_cleaning) return; // The outer pass retains late/reentrant callbacks.
    _cleaning = true;
    Object? failure;
    StackTrace? trace;
    try {
      for (final callback in _failed.toList()) {
        try {
          callback();
          _failed.remove(callback);
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
      if (_revoked && !_rootReleased) {
        try {
          _disposeRoot();
          _rootReleased = true;
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }
    } finally {
      _cleaning = false;
    }
    if (failure != null) Error.throwWithStackTrace(failure, trace!);
    if (cleanupRequired)
      throw StateError('Session cleanup has late pending callbacks');
  }
}
