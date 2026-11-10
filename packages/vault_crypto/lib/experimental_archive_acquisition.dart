/// Owned asynchronous destination acquisition for the trusted export finalizer.
library;

import 'dart:async';
import 'dart:typed_data';

import 'experimental_archive_export.dart';

/// A trusted adapter MUST register its exact owner before allocating or awaiting
/// external work, return that same owner, and join creation when interrupted.
/// A failed create may still leave its registered owner needing cleanup. No URI,
/// root key or provider account is part of this contract.
typedef ExperimentalArchiveDestinationFactory =
    Future<ExperimentalArchiveDestination> Function({
      required bool Function() isCurrent,
      required void Function(ExperimentalArchiveDestination) registerOwner,
    });

/// Keeps the finalizer's destination identity stable while native creation is
/// pending. Interrupt closes the registered owner BEFORE joining creation, then
/// rechecks late ownership. A factory-contract violation retains admission;
/// absence of a usable create reply never grants deletion of an unknown object.
final class ExperimentalAcquiredArchiveDestination
    implements ExperimentalArchiveDestination {
  ExperimentalAcquiredArchiveDestination({
    required this.create,
    required this.isCurrent,
  });
  final ExperimentalArchiveDestinationFactory create;
  final bool Function() isCurrent;
  ExperimentalArchiveDestination? _owner;
  Future<void>? _acquiring, _interrupting;
  bool _revoked = false;
  Object? _contractFailure;

  bool get _current => !_revoked && isCurrent();

  Future<void> acquire() {
    if (_acquiring != null)
      throw StateError('Archive acquisition already used');
    final result = Completer<void>();
    _acquiring = result.future;
    // Cleanup can precede the producer's await of this result.
    result.future.ignore();
    () async {
      try {
        if (!_current) throw StateError('Archive acquisition revoked');
        final owner = await create(
          isCurrent: () => _current,
          registerOwner: (owner) {
            if (_owner != null) {
              _contractFailure = StateError('Multiple archive owners');
              throw _contractFailure!;
            }
            _owner = owner;
          },
        );
        if (!identical(owner, _owner)) {
          _contractFailure = StateError('Unregistered archive owner');
          throw _contractFailure!;
        }
        _contract();
        if (!_current) throw StateError('Archive acquisition revoked');
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  void _contract() {
    if (_contractFailure != null) throw _contractFailure!;
  }

  Future<ExperimentalArchiveDestination> _ready() async {
    if (_acquiring == null) throw StateError('Archive acquisition not started');
    await _acquiring;
    _contract();
    if (!_current) throw StateError('Archive destination revoked');
    return _owner!;
  }

  Future<void> _settled() async {
    try {
      await _acquiring;
    } catch (_) {
      // Operation caller owns create failure; cleanup still owns registered IO.
    }
    _contract();
  }

  @override
  Future<void> append(Uint8List ciphertext) async =>
      (await _ready()).append(ciphertext);
  @override
  Future<void> finishWrites() async => (await _ready()).finishWrites();
  @override
  Stream<Uint8List> openRead() async* {
    final owner = await _ready();
    await for (final part in owner.openRead()) {
      if (!_current) throw StateError('Archive readback revoked');
      yield part;
    }
  }

  @override
  Future<void> publish() async => (await _ready()).publish();

  @override
  Future<void> interrupt() {
    _revoked = true;
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<void>();
    _interrupting = result.future;
    () async {
      try {
        final early = _owner;
        Object? failure;
        StackTrace? trace;
        try {
          await early?.interrupt();
        } catch (error, stack) {
          failure = error;
          trace = stack;
        }
        await _settled();
        if (_owner != null && !identical(early, _owner)) {
          await _owner!.interrupt();
        }
        if (failure != null) Error.throwWithStackTrace(failure, trace!);
        result.complete();
      } catch (error, trace) {
        _interrupting = null; // Exact-owner interruption remains retryable.
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  @override
  Future<void> abort() async {
    await _settled();
    await _owner?.abort();
  }

  @override
  Future<void> release() async {
    await _settled();
    await _owner?.release();
  }
}
