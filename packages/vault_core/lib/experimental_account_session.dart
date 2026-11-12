/// Synthetic portable account-flow model. Not a provider adapter or a security
/// boundary: production code must verify provider results and manage tokens.
/// An account session is separate from vault unlock and cloud authorization.
library;

import 'dart:async';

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

/// SDK-owned restoration/logout and invalidation. Never persist credentials in
/// the portable model. Stream changes can revoke access, never silently accept
/// a different identity or unlock a vault.
abstract interface class ExperimentalManagedAccountAdapter
    implements ExperimentalAccountAdapter {
  Future<ExperimentalAccountIdentity?> restore();
  Future<void> signOut();
  Stream<ExperimentalAccountIdentity?> get authenticationChanges;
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
  ExperimentalManagedAccountAdapter? _managed;
  ExperimentalManagedAccountAdapter? _logoutRequired;
  StreamSubscription<ExperimentalAccountIdentity?>? _subscription;
  final _retired = <Future<void>>[], _cleanupErrors = <Object>[];
  bool _pending = false, _disposed = false, _localOnly = false;
  Completer<void>? _operationDone;

  /// Profile data still requires an unlocked encrypted wallet. Skipping account
  /// login never creates a provider identity, token or cloud authorization.
  bool get canAccessProfile => _identity != null || _localOnly;
  bool get isLocalOnly => _localOnly;
  bool get isSignedIn => _identity != null;
  bool get isPending => _pending;
  bool get needsProviderSignOut => _logoutRequired != null;
  ExperimentalAccountProvider? get provider => _identity?.provider;

  void skipLogin() {
    if (_disposed || _pending || _identity != null || _logoutRequired != null) {
      throw StateError('Account flow unavailable');
    }
    _epoch.invalidate();
    _localOnly = true;
    _notify();
  }

  Future<ExperimentalSignInOutcome> signIn(
    ExperimentalAccountAdapter adapter,
  ) => _authenticate(adapter, adapter.signIn);

  Future<ExperimentalSignInOutcome> restore(
    ExperimentalManagedAccountAdapter adapter,
  ) => _authenticate(adapter, adapter.restore);

  void _retire(StreamSubscription<ExperimentalAccountIdentity?> sub) {
    _retired.add(
      Future<void>.sync(sub.cancel).then<void>(
        (_) {},
        onError: (Object error, StackTrace _) {
          _cleanupErrors.add(error);
        },
      ),
    );
  }

  Future<void> _joinSubscriptions() async {
    while (_retired.isNotEmpty) {
      final tasks = List<Future<void>>.of(_retired);
      _retired.clear();
      await Future.wait(tasks);
    }
    if (_cleanupErrors.isNotEmpty)
      throw StateError('Provider observer cleanup failed');
  }

  Future<ExperimentalSignInOutcome> _authenticate(
    ExperimentalAccountAdapter adapter,
    Future<ExperimentalAccountIdentity?> Function() authenticate,
  ) async {
    if (_disposed ||
        _pending ||
        _identity != null ||
        _localOnly ||
        _logoutRequired != null)
      throw StateError('Account flow unavailable');
    _pending = true;
    final done = Completer<void>();
    _operationDone = done;
    final ticket = _epoch.capture();
    _notify();
    try {
      if (!_epoch.accepts(ticket)) return ExperimentalSignInOutcome.superseded;
      ExperimentalAccountIdentity? identity;
      try {
        if (_retired.isNotEmpty) await _joinSubscriptions();
        if (_cleanupErrors.isNotEmpty)
          throw StateError('Provider observer cleanup failed');
        if (!_epoch.accepts(ticket))
          return ExperimentalSignInOutcome.superseded;
        identity = await authenticate();
      } catch (error, trace) {
        if (!_epoch.accepts(ticket))
          return ExperimentalSignInOutcome.superseded;
        Error.throwWithStackTrace(error, trace);
      }
      if (!_epoch.accepts(ticket)) return ExperimentalSignInOutcome.superseded;
      if (identity == null) return ExperimentalSignInOutcome.cancelled;
      if (identity.provider != adapter.provider)
        throw StateError('Provider mismatch');
      final accepted = identity;
      _identity = identity;
      if (adapter is ExperimentalManagedAccountAdapter) {
        try {
          final sub = adapter.authenticationChanges.listen(
            (next) {
              if (!_epoch.accepts(ticket)) return;
              if (next == null ||
                  next.provider != accepted.provider ||
                  next.subject != accepted.subject)
                clearLocalSession();
            },
            onError: (Object _) {
              if (_epoch.accepts(ticket)) clearLocalSession();
            },
            onDone: () {
              if (_epoch.accepts(ticket)) clearLocalSession();
            },
          );
          if (!_epoch.accepts(ticket))
            _retire(sub);
          else {
            _managed = adapter;
            _subscription = sub;
          }
        } catch (_) {
          clearLocalSession();
          rethrow;
        }
      }
      _notify();
    } finally {
      _pending = false;
      if (identical(_operationDone, done)) _operationDone = null;
      done.complete();
      _notify();
    }
    return _epoch.accepts(ticket)
        ? ExperimentalSignInOutcome.signedIn
        : ExperimentalSignInOutcome.superseded;
  }

  /// Clears local access synchronously. Provider sign-out is separate; committed
  /// vault/profile/family data is never deleted by either operation.
  void clearLocalSession() {
    _epoch.invalidate();
    _identity = null;
    _localOnly = false;
    _managed = null;
    final sub = _subscription;
    _subscription = null;
    if (sub != null) _retire(sub);
    _notify();
  }

  Future<void> signOut() async {
    if (_disposed || _pending) throw StateError('Account flow unavailable');
    _pending = true;
    final done = Completer<void>();
    _operationDone = done;
    final adapter = _logoutRequired ?? _managed;
    _logoutRequired = adapter;
    clearLocalSession();
    try {
      try {
        await _joinSubscriptions();
      } finally {
        await adapter?.signOut();
        _logoutRequired = null;
      }
    } finally {
      _pending = false;
      if (identical(_operationDone, done)) _operationDone = null;
      done.complete();
      _notify();
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    clearLocalSession();
    _listeners.clear();
    await _operationDone?.future;
    await _joinSubscriptions();
  }
}
