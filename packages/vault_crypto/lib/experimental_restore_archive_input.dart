/// One owned, bounded, single-pass archive input. No authentication claim.
library;

import 'dart:async';
import 'dart:typed_data';

import 'experimental_backup_archive.dart';
import 'experimental_paged_archive.dart';

/// Caller reserves this exact owner before native open/selection. Interrupt must
/// unblock and join reads; close failures retain the capability for exact retry.
abstract interface class ExperimentalRestoreArchiveSource {
  Stream<Uint8List> read();
  Future<void> interrupt();
  Future<void> close();
}

/// Public routing only. A paged snapshot ID remains encrypted inside its head;
/// callers must dispatch by version and never infer authentication from hints.
final class ExperimentalRestoreArchiveHeader {
  ExperimentalRestoreArchiveHeader.legacy(this.legacy) : paged = null;
  ExperimentalRestoreArchiveHeader.paged(this.paged) : legacy = null;
  final ExperimentalArchiveHeader? legacy;
  final ExperimentalPagedArchiveHeader? paged;
  int get formatVersion => paged == null ? 1 : 2;
  Uint8List get vaultId => paged?.vaultId ?? legacy!.vaultId;
  Uint8List get envelopeId => paged?.envelopeId ?? legacy!.envelopeId;
  Uint8List get snapshotId {
    if (legacy == null)
      throw StateError(
        'Paged snapshot identity requires recovery authentication',
      );
    return legacy!.snapshotId;
  }
}

/// Reads only a bounded prefix for public routing hints, then replays those
/// exact owned bytes and continues the SAME stream into authenticated restore.
/// A hint never authorizes writing/publishing a destination. Caller owns close,
/// including after downstream cancellation or malformed input.
final class ExperimentalRestoreArchiveInput {
  ExperimentalRestoreArchiveInput({
    required this.source,
    required this.isCurrent,
  });
  final ExperimentalRestoreArchiveSource source;
  final bool Function() isCurrent;
  final _prefix = <Uint8List>[];
  StreamIterator<Uint8List>? _iterator;
  Future<ExperimentalRestoreArchiveHeader>? _inspection;
  Future<void>? _closing;
  bool _revoked = false, _closed = false, _claimed = false;
  bool get isClosed => _closed;
  void _check() {
    if (_revoked || _closed || !isCurrent())
      throw StateError('Restore archive input revoked');
  }

  Uint8List _copy(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > ExperimentalBackupArchive.maxInputChunk)
      throw const FormatException('Restore archive input bounds');
    return Uint8List.fromList(bytes);
  }

  Future<ExperimentalRestoreArchiveHeader> inspect() {
    _check();
    if (_inspection != null)
      throw StateError('Archive inspection already used');
    final result = Completer<ExperimentalRestoreArchiveHeader>();
    _inspection = result.future;
    result.future.ignore();
    () async {
      try {
        final input = _iterator = StreamIterator(source.read());
        final header = Uint8List(ExperimentalPagedArchive.headerBytes);
        var received = 0, required = 5;
        while (received < required) {
          _check();
          if (!await input.moveNext())
            throw const FormatException('Truncated archive header');
          _check();
          final copy = _copy(input.current);
          _prefix.add(copy);
          var offset = 0;
          while (offset < copy.length && received < required) {
            final count = (required - received).clamp(0, copy.length - offset);
            header.setRange(received, received + count, copy, offset);
            received += count;
            offset += count;
            if (received == 5 && required == 5) {
              if (header[0] != 0x44 ||
                  header[1] != 0x53 ||
                  header[2] != 0x42 ||
                  header[3] != 0x41 ||
                  (header[4] != 1 && header[4] != 2))
                throw const FormatException('Unsupported archive routing');
              required = header[4] == 2
                  ? ExperimentalPagedArchive.headerBytes
                  : ExperimentalBackupArchive.headerBytes;
            }
          }
        }
        final wire = Uint8List.fromList(header.sublist(0, required));
        final value = header[4] == 2
            ? ExperimentalRestoreArchiveHeader.paged(
                ExperimentalPagedArchive.inspectHeader(wire),
              )
            : ExperimentalRestoreArchiveHeader.legacy(
                ExperimentalBackupArchive.inspectHeader(wire),
              );
        _check();
        result.complete(value);
      } catch (error, trace) {
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }

  Stream<Uint8List> stream() {
    _check();
    if (_inspection == null || _claimed)
      throw StateError('Inspect once before consuming restore input');
    _claimed = true;
    return _stream();
  }

  Stream<Uint8List> _stream() async* {
    await _inspection;
    _check();
    for (final chunk in _prefix) {
      _check();
      yield chunk;
      _check();
    }
    _prefix.clear();
    while (true) {
      _check();
      if (!await _iterator!.moveNext()) break;
      _check();
      yield _copy(_iterator!.current);
      _check();
    }
    _check();
  }

  Future<void> close() {
    _revoked = true;
    if (_closed) return Future.value();
    if (_closing != null) return _closing!;
    final result = Completer<void>();
    _closing = result.future;
    () async {
      try {
        // Signal owned native IO BEFORE waiting for a held header/read/cancel.
        await source.interrupt();
        try {
          await _inspection;
        } catch (_) {
          /* The inspection caller owns malformed input. */
        }
        await _iterator?.cancel();
        await source.close();
        _prefix.clear();
        _closed = true;
        result.complete();
      } catch (error, trace) {
        _closing = null;
        result.completeError(error, trace);
      }
    }();
    return result.future;
  }
}
