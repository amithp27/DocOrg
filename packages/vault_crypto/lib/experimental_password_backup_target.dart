/// Candidate single-file header decorator; no native/local-destination admission.
library;

import 'dart:typed_data';

import 'experimental_password_backup_header.dart';
import 'experimental_user_backup.dart';

/// Existing handoff still verifies the entire encrypted archive independently.
/// This decorator also requires byte-exact header readback before exposing that
/// archive. It never deletes, overwrites or labels a partial file successful.
final class ExperimentalPasswordBackupTarget
    implements ExperimentalUserBackupTarget, ExperimentalBackupTargetLocation {
  ExperimentalPasswordBackupTarget({
    required this.target,
    required Uint8List header,
  }) : _header = Uint8List.fromList(header) {
    ExperimentalPasswordBackupHeader.inspect(_header);
  }
  final ExperimentalUserBackupTarget target;
  final Uint8List _header;
  @override
  ExperimentalBackupDestinationInfo? get destinationInfo {
    final located = target;
    return located is ExperimentalBackupTargetLocation
        ? (located as ExperimentalBackupTargetLocation).destinationInfo
        : null;
  }

  bool _busy = false,
      _started = false,
      _finished = false,
      _revoked = false,
      _readbackClaimed = false;

  Future<void> _write(Future<void> Function() operation) async {
    if (_revoked || _busy || _finished)
      throw StateError('Password backup target unavailable');
    _busy = true;
    try {
      await operation();
    } catch (_) {
      _revoked = true;
      rethrow;
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> authorize() => _write(target.authorize);

  @override
  Future<void> append(Uint8List ciphertext) => _write(() async {
    if (ciphertext.isEmpty || ciphertext.length > 65536)
      throw const FormatException('Password backup frame bounds');
    // Take ownership before any asynchronous write; do not retry a possibly
    // completed prefix append after an uncertain native acknowledgement.
    final copy = Uint8List.fromList(ciphertext);
    if (!_started) {
      _started = true;
      await target.append(Uint8List.fromList(_header));
    }
    if (_revoked) throw StateError('Password backup target revoked');
    await target.append(copy);
  });

  @override
  Future<void> finishWrites() => _write(() async {
    if (!_started) throw StateError('Missing password backup archive');
    await target.finishWrites();
    if (_revoked) throw StateError('Password backup target revoked');
    _finished = true;
  });

  @override
  Stream<Uint8List> readback() {
    if (_revoked || !_finished || _readbackClaimed)
      throw StateError('Password backup readback ownership');
    _readbackClaimed = true;
    return _readback();
  }

  Stream<Uint8List> _readback() async* {
    var offset = 0;
    await for (final input in target.readback()) {
      if (_revoked) throw StateError('Password backup target revoked');
      if (input.isEmpty || input.length > 65536)
        throw const FormatException('Password backup readback frame bounds');
      final bytes = Uint8List.fromList(input);
      var at = 0;
      while (offset < _header.length && at < bytes.length) {
        if (bytes[at++] != _header[offset++])
          throw const FormatException(
            'Password backup header readback mismatch',
          );
      }
      if (at < bytes.length) yield Uint8List.sublistView(bytes, at);
    }
    if (_revoked) throw StateError('Password backup target revoked');
    if (offset != _header.length)
      throw const FormatException('Truncated password backup readback');
  }

  @override
  Future<void> interrupt() {
    _revoked = true;
    return target.interrupt();
  }

  @override
  Future<void> close() {
    _revoked = true;
    return target.close();
  }
}
