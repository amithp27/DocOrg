/// Synthetic portable account-flow model. Not a provider adapter or a security
/// boundary: production code must verify provider results and manage tokens.
/// An account session is separate from vault unlock and cloud authorization.
library;

import 'src/operation_epoch.dart';

enum ExperimentalAccountProvider { google, apple }

enum ExperimentalSignInOutcome { signedIn, cancelled, superseded }

final class ExperimentalAccountIdentity {
  ExperimentalAccountIdentity({required this.provider, required this.subject}) {
    if (subject.isEmpty || subject.length > 512 || subject.trim().isEmpty) {
      throw ArgumentError('Invalid provider subject');
    }
  }
  final ExperimentalAccountProvider provider;
  final String subject;
}

/// Only a future reviewed platform adapter may assert provider authentication.
abstract interface class ExperimentalAccountAdapter {
  ExperimentalAccountProvider get provider;
  Future<ExperimentalAccountIdentity?> signIn();
}

final class ExperimentalAccountSession {
  final _listeners = <void Function()>{};
  void addListener(void Function() listener) => _listeners.add(listener);
  void removeListener(void Function() listener) => _listeners.remove(listener);
  void _notify() {
    for (final listener in _listeners.toList()) {
      try {
        listener();
      } catch (_) {
        /* Observers cannot prevent session revocation. */
      }
    }
  }

  final _epoch = OperationEpoch();
  ExperimentalAccountIdentity? _identity;
  bool _pending = false;

  bool get canAccessProfile => _identity != null;
  bool get isPending => _pending;
  ExperimentalAccountProvider? get provider => _identity?.provider;

  Future<ExperimentalSignInOutcome> signIn(
    ExperimentalAccountAdapter adapter,
  ) async {
    if (_pending || _identity != null)
      throw StateError('Account flow unavailable');
    _pending = true;
    final ticket = _epoch.capture();
    _notify();
    try {
      if (!_epoch.accepts(ticket)) return ExperimentalSignInOutcome.superseded;
      ExperimentalAccountIdentity? identity;
      try {
        identity = await adapter.signIn();
      } catch (error, trace) {
        if (!_epoch.accepts(ticket))
          return ExperimentalSignInOutcome.superseded;
        Error.throwWithStackTrace(error, trace);
      }
      if (!_epoch.accepts(ticket)) return ExperimentalSignInOutcome.superseded;
      if (identity == null) return ExperimentalSignInOutcome.cancelled;
      if (identity.provider != adapter.provider)
        throw StateError('Provider mismatch');
      _identity = identity;
      _notify();
      return _epoch.accepts(ticket)
          ? ExperimentalSignInOutcome.signedIn
          : ExperimentalSignInOutcome.superseded;
    } finally {
      _pending = false;
      _notify();
    }
  }

  /// Clears only local in-memory access. Provider logout/revocation is future work.
  void clearLocalSession() {
    _epoch.invalidate();
    _identity = null;
    _notify();
  }
}
