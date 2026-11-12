// Debug-only candidate. Native admission remains disabled; normal UI does not import this.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:vault_core/experimental_document_media.dart';
import 'package:vault_crypto/experimental_stream_encryption.dart';

/// Owns a system-selected content handle, never a caller-supplied URI/path.
/// Provider size is only a hint; every actual chunk is independently bounded.
/// Source/IPC plaintext buffers have no managed-memory erasure guarantee.
final class ExperimentalAndroidDocumentSource {
  ExperimentalAndroidDocumentSource._(
    this._channel,
    this._token,
    this.displayName,
    this.sizeHint,
    this.declaredMedia,
  );
  static const channelName = 'docsafe.experimental.document_source';
  // Must stay false until physical picker/camera, lifecycle and cleanup gates
  // pass. Native ADMITTED independently rejects real input; UI is no bypass.
  static const realIntakeAdmitted = false;

  /// Explicit Android developer build; does not assert production admission.
  static bool get developerIntakePilot =>
      kDebugMode &&
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      const bool.fromEnvironment('DOCSAFE_SOURCE_PILOT');
  static bool get sourceIntakeEnabledForBuild =>
      realIntakeAdmitted || developerIntakePilot;
  static const maxBytes = ExperimentalStreamEncryption.maxFileBytes;
  static final _id = RegExp(r'^[0-9a-f]{32}$');
  final MethodChannel _channel;
  final String _token;
  final String displayName;
  final int? sizeHint;

  /// A provider hint, never decoder permission or complete content validation.
  final ExperimentalDocumentMedia? declaredMedia;
  bool _closed = false, _started = false;
  Future<void>? _closing;
  int _generation = 0;

  /// Returns null for user cancellation. Native not_admitted must propagate;
  /// there is no alternate picker, arbitrary path or unprotected-file fallback.
  static Future<ExperimentalAndroidDocumentSource?> select({
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    final reply = await channel.invokeMapMethod<String, dynamic>('select');
    return _decode(reply, channel);
  }

  /// Native non-exported in-memory capture candidate; native admission errors
  /// propagate and never open an external camera/gallery fallback.
  static Future<ExperimentalAndroidDocumentSource?> capture({
    MethodChannel channel = const MethodChannel(channelName),
  }) async => _decode(
    await channel.invokeMapMethod<String, dynamic>('capture'),
    channel,
  );

  /// Valid fictional native JPEG through the same sealed capture-source reader.
  /// Does not request permission, open a camera or accept arbitrary bytes/paths.
  static Future<ExperimentalAndroidDocumentSource> generatedImage({
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    final source = await _decode(
      await channel.invokeMapMethod<String, dynamic>('createGeneratedImage'),
      channel,
    );
    if (source == null) throw const FormatException('Missing generated image');
    if (source.sizeHint == null ||
        source.sizeHint! < 1 ||
        source.sizeHint! > 16 * 1024 * 1024) {
      await source.close();
      throw const FormatException('Generated image size bound');
    }
    return source;
  }

  /// Controlled native file-backed fixture only. No external URI/path, selected
  /// user file, picker-admission override or root/content key crosses this API.
  static Future<ExperimentalAndroidDocumentSource> generated({
    int bytes = 196625,
    MethodChannel channel = const MethodChannel(channelName),
  }) async {
    if (bytes < 1 || bytes > 4 * 1024 * 1024) {
      throw ArgumentError('Generated fixture bound');
    }
    final reply = await channel.invokeMapMethod<String, dynamic>(
      'createGenerated',
      {'bytes': bytes},
    );
    final source = await _decode(reply, channel);
    if (source == null) throw const FormatException('Missing generated source');
    if (source.sizeHint != bytes) {
      await source.close();
      throw const FormatException('Generated fixture size mismatch');
    }
    return source;
  }

  static Future<ExperimentalAndroidDocumentSource?> _decode(
    Map<String, dynamic>? reply,
    MethodChannel channel,
  ) async {
    if (reply == null) return null;
    final token = reply['source'],
        name = reply['name'],
        size = reply['sizeHint'],
        media = reply['mediaType'];
    try {
      if (token is! String ||
          !_id.hasMatch(token) ||
          name is! String ||
          name.trim().isEmpty ||
          name.length > 240 ||
          utf8.encode(name).length > 480 ||
          name.runes.any((c) => c < 32 || c == 127) ||
          (media != null && (media is! String || media.length > 127)) ||
          (size != null && (size is! int || size < 0 || size > maxBytes))) {
        throw const FormatException('Invalid selected document metadata');
      }
      return ExperimentalAndroidDocumentSource._(
        channel,
        token,
        name,
        size as int?,
        switch (media) {
          'application/pdf' => ExperimentalDocumentMedia.pdf,
          'image/jpeg' => ExperimentalDocumentMedia.jpeg,
          'image/png' => ExperimentalDocumentMedia.png,
          _ => null,
        },
      );
    } catch (_) {
      // Only the native-returned opaque token can be closed. No source deletion.
      if (token is String && _id.hasMatch(token)) {
        await channel.invokeMethod<void>('close', {'source': token});
      }
      rethrow;
    }
  }

  static Future<void> cancelSelection({
    MethodChannel channel = const MethodChannel(channelName),
  }) => channel.invokeMethod<void>('cancelSelection');

  void _fresh(int generation) {
    if (_closed || generation != _generation) {
      throw StateError('Document source revoked');
    }
  }

  /// Single-use stream; root authentication must bind the exact enrolled store.
  /// Open only after returning from the external picker and unlocking the vault.
  Stream<Uint8List> read({
    required String enrollment,
    required Uint8List storeId,
  }) {
    if (_closed || _started) {
      throw StateError('Document source consumed/closed');
    }
    if (!_id.hasMatch(enrollment) ||
        storeId.length != 16 ||
        storeId.every((b) => b == 0)) {
      throw ArgumentError('Invalid source enrollment/store binding');
    }
    _started = true;
    // Freeze before the lazy stream starts, including caller-owned ID bytes.
    final store = Uint8List.fromList(storeId), generation = _generation;
    return _read(enrollment, store, generation);
  }

  Stream<Uint8List> _read(
    String enrollment,
    Uint8List store,
    int generation,
  ) async* {
    var total = 0;
    try {
      _fresh(generation);
      await _channel.invokeMethod<void>('open', {
        'source': _token,
        'enrollment': enrollment,
        'store': store,
      });
      _fresh(generation);
      while (true) {
        _fresh(generation);
        final chunk = await _channel.invokeMethod<Uint8List>('read', {
          'source': _token,
        });
        _fresh(generation);
        if (chunk == null) break;
        if (chunk.isEmpty ||
            chunk.length > 65536 ||
            total + chunk.length > maxBytes) {
          throw const FormatException('Document source exceeds read bounds');
        }
        total += chunk.length;
        yield Uint8List.fromList(chunk);
      }
    } finally {
      await close();
    }
  }

  /// Revoke synchronously; invoke native cancellation immediately even if a read
  /// is pending. Native acknowledges after provider cancellation/reader release
  /// and its IO barrier. A failed release can be retried, never reused for reads.
  Future<void> close() {
    if (!_closed) {
      _closed = true;
      _generation++;
    }
    return _closing ??= _release();
  }

  Future<void> _release() async {
    try {
      await _channel.invokeMethod<void>('close', {'source': _token});
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}
