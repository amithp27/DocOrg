/// Candidate single-file reader. Password authentication unlocks recovery
/// material; existing archive/inventory/payload verification is STILL required.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';

import 'experimental_password_backup_header.dart';
import 'experimental_restore_archive_input.dart';

/// One owned stream, bounded prefix buffering, no seeks/reopen or plaintext
/// temporary file. Public hints grant no wallet/namespace/publication authority.
final class ExperimentalPasswordBackupInput
    implements ExperimentalRestoreArchiveSource {
  ExperimentalPasswordBackupInput({
    required this.source,
    required this.sodium,
    required this.checkActive,
  });
  final ExperimentalRestoreArchiveSource source;
  final SodiumSumo sodium;
  final void Function() checkActive;
  static Future<ExperimentalPasswordBackupInput> create({
    required ExperimentalRestoreArchiveSource source,
    required void Function() checkActive,
  }) async {
    checkActive();
    final sodium = await SodiumSumoInit.init();
    checkActive();
    return ExperimentalPasswordBackupInput(
      source: source,
      sodium: sodium,
      checkActive: checkActive,
    );
  }

  StreamIterator<Uint8List>? _iterator;
  Uint8List _remaining = Uint8List(0);
  Future<Uint8List>? _inspection;
  Future<Uint8List>? _unlockJob;
  Future<void>? _closing;
  bool _revoked = false,
      _closed = false,
      _claimed = false,
      _unlocking = false,
      _authenticated = false;

  void _check() {
    checkActive();
    if (_revoked || _closed) throw StateError('Password backup input revoked');
  }

  Uint8List _copy(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > 65536) {
      throw const FormatException('Password backup input frame bounds');
    }
    return Uint8List.fromList(bytes);
  }

  Future<Uint8List> _exact(int count) async {
    final bytes = Uint8List(count);
    var offset = 0;
    while (offset < count) {
      _check();
      if (_remaining.isEmpty) {
        if (!await _iterator!.moveNext())
          throw const FormatException('Truncated password backup header');
        _check();
        _remaining = _copy(_iterator!.current);
      }
      final take = (count - offset).clamp(0, _remaining.length);
      bytes.setRange(offset, offset + take, _remaining);
      offset += take;
      _remaining = Uint8List.sublistView(_remaining, take);
    }
    return bytes;
  }

  Future<Uint8List> _header() {
    _check();
    return _inspection ??= () async {
      _iterator = StreamIterator(source.read());
      final prefix = await _exact(10);
      final length = ExperimentalPasswordBackupHeader.encodedLengthFromPrefix(
        prefix,
      );
      final rest = await _exact(length - prefix.length);
      final header = Uint8List.fromList([...prefix, ...rest]);
      ExperimentalPasswordBackupHeader.inspect(header);
      _check();
      return header;
    }();
  }

  Future<ExperimentalPasswordBackupHint> inspect() async =>
      ExperimentalPasswordBackupHeader.inspect(await _header());

  /// Returns owned mutable kit bytes; caller clears them after transfer to the
  /// existing restore engine. No password or decoded secret is retained here.
  Future<Uint8List> unlock(Uint8List password) {
    _check();
    if (_unlocking || _authenticated || _claimed)
      throw StateError('Password backup unlock ownership');
    _unlocking = true;
    final job = _unlockJob = () async {
      try {
        final encoded = await _header();
        final kit = await ExperimentalPasswordBackupHeader(sodium)
            .open(encoded: encoded, password: password, checkActive: _check);
        _authenticated = true;
        return kit;
      } finally {
        _unlocking = false;
      }
    }();
    job.ignore();
    return job;
  }

  @override
  Stream<Uint8List> read() {
    _check();
    if (!_authenticated || _claimed)
      throw StateError('Unlock once before reading backup archive');
    _claimed = true;
    return _read();
  }

  Stream<Uint8List> _read() async* {
    _check();
    if (_remaining.isNotEmpty) {
      final chunk = Uint8List.fromList(_remaining);
      _remaining = Uint8List(0);
      yield chunk;
      _check();
    }
    while (true) {
      _check();
      if (!await _iterator!.moveNext()) break;
      _check();
      yield _copy(_iterator!.current);
      _check();
    }
  }

  @override
  Future<void> interrupt() {
    _revoked = true;
    return source.interrupt();
  }

  @override
  Future<void> close() {
    _revoked = true;
    if (_closed) return Future.value();
    return _closing ??= () async {
      try {
        // Native interruption first, before joining any held header read.
        await source.interrupt();
        try {
          await _inspection;
        } catch (_) {
          /* Reader owns its error. */
        }
        try {
          await _unlockJob;
        } catch (_) {
          /* Unlock caller owns its error. */
        }
        await _iterator?.cancel();
        await source.close();
        _remaining = Uint8List(0);
        _closed = true;
      } catch (_) {
        _closing = null; // Exact owner retained for retryable cleanup.
        rethrow;
      }
    }();
  }
}
