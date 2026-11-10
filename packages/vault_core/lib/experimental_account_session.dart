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
    try {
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
      return ExperimentalSignInOutcome.signedIn;
    } finally {
      _pending = false;
    }
  }

  /// Clears only local in-memory access. Provider logout/revocation is future work.
  void clearLocalSession() {
    _epoch.invalidate();
    _identity = null;
  }
}
