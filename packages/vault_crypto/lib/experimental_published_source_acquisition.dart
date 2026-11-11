/// Owned asynchronous acquisition of a published private ciphertext source.
library;

import 'dart:async';
import 'dart:typed_data';

import 'experimental_archive_handoff.dart';

/// Trusted factory registers its exact owner BEFORE allocating/awaiting IO and
/// returns that same owner. Interrupt MUST join pending opens even when an
/// individual create reply is late/lost. No deletion or secret API is offered.
typedef ExperimentalPublishedArchiveSourceFactory =
    Future<ExperimentalPublishedArchiveSource> Function({
      required bool Function() isCurrent,
      required void Function(ExperimentalPublishedArchiveSource) registerOwner,
    });

final class ExperimentalAcquiredPublishedSource
    implements ExperimentalPublishedArchiveSource {
  ExperimentalAcquiredPublishedSource({
    required this.create,
    required this.isCurrent,
  });
  final ExperimentalPublishedArchiveSourceFactory create;
  final bool Function() isCurrent;
  ExperimentalPublishedArchiveSource? _owner, _unexpected;
  final _extra = <ExperimentalPublishedArchiveSource>[];
  Future<void>? _acquiring, _interrupting, _closing;
  bool _revoked = false, _closed = false;
  Object? _contractFailure;
  bool get _current => !_revoked && !_closed && isCurrent();
  bool get isClosed => _closed;
  void _contract() {
    if (_contractFailure != null) throw _contractFailure!;
  }

  Future<void> acquire() {
    if (_acquiring != null || _revoked || _closed)
      throw StateError('Published source acquisition already used');
    final result = Completer<void>();
    _acquiring = result.future;
    result.future.ignore(); // Cleanup may precede the producer's await.
    () async {
      try {
        if (!_current) throw StateError('Published source acquisition revoked');
        final owner = await create(
          isCurrent: () => _current,
          registerOwner: (owner) {
            if (_owner != null) {
              // Keep the distinct known owner even after factory contract failure;
              // a missing usable reply is never proof that its IO disappeared.
              if (!identical(_owner, owner) &&
                  !_extra.any((entry) => identical(entry, owner)))
                _extra.add(owner);
              _contractFailure = StateError('Multiple published source owners');
              throw _contractFailure!;
            }
            _owner = owner;
          },
        );
        if (!identical(owner, _owner)) {
          _unexpected = owner;
          _contractFailure = StateError('Unregistered published source owner');
          throw _contractFailure!;
        }
        _contract();
        if (!_current) throw StateError('Published source acquisition revoked');
        result.complete();
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Future<void> _settled() async {
    try {
      await _acquiring;
    } catch (_) {
      /* Caller owns creation failure. */
    }
  }

  @override
  Stream<Uint8List> read() async* {
    if (_acquiring == null)
      throw StateError('Published source acquisition not started');
    await _acquiring;
    _contract();
    if (!_current) throw StateError('Published source revoked');
    await for (final bytes in _owner!.read()) {
      if (!_current) throw StateError('Published source revoked');
      yield bytes;
      if (!_current) throw StateError('Queued published source revoked');
    }
    if (!_current) throw StateError('Published source completion revoked');
  }

  Iterable<ExperimentalPublishedArchiveSource> get _known sync* {
    if (_owner != null) yield _owner!;
    if (_unexpected != null && !identical(_unexpected, _owner))
      yield _unexpected!;
    for (final owner in _extra) {
      if (!identical(owner, _unexpected)) yield owner;
    }
  }

  @override
  Future<void> interrupt() {
    _revoked = true;
    final pending = _interrupting;
    if (pending != null) return pending;
    final result = Completer<void>();
    _interrupting = result.future;
    () async {
      Object? failure;
      StackTrace? trace;
      final early = _known.toList();
      Future<void> stop(ExperimentalPublishedArchiveSource owner) async {
        try {
          await owner.interrupt();
        } catch (error, stack) {
          failure ??= error;
          trace ??= stack;
        }
      }

      try {
        // Out-of-band cancellation precedes pending factory/open join.
        await Future.wait(early.map(stop));
        await _settled();
        await Future.wait(
          _known
              .where((owner) => !early.any((entry) => identical(entry, owner)))
              .map(stop),
        );
        _contract();
        if (failure != null) Error.throwWithStackTrace(failure!, trace!);
        result.complete();
      } catch (error, stack) {
        _interrupting = null;
        result.completeError(error, stack);
      }
    }();
    return result.future;
  }

  @override
  Future<void> close() => _closing ??= _close();
  Future<void> _close() async {
    try {
      if (_closed) return;
      await interrupt();
      await _owner?.close();
      _closed = true;
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}
