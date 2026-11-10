// Debug-only native adapter. No plaintext path/external intent or disk fallback.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_document_view.dart';

final class ExperimentalPrivateFrame {
  ExperimentalPrivateFrame(
    this.width,
    this.height,
    this.pages,
    this.page,
    this.rgba,
  );
  final int width, height, pages, page;
  final Uint8List rgba;
  void dispose() => rgba.fillRange(0, rgba.length, 0);
}

final class ExperimentalAndroidPrivateView
    implements ExperimentalPrivateDocumentQuarantine {
  ExperimentalAndroidPrivateView({
    required this.enrollment,
    required Uint8List storeId,
  }) : _store = Uint8List.fromList(storeId) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(enrollment) ||
        _store.length != 16) {
      throw ArgumentError('Private view context bounds');
    }
    _install();
  }
  static const maxBytes = 16 * 1024 * 1024;
  static const _channel = MethodChannel('docsafe.experimental.private_view');
  static final _owners = <String, ExperimentalAndroidPrivateView>{};
  static bool _installed = false;
  static void _install() {
    if (_installed) return;
    _installed = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'revoked' && call.arguments is String) {
        _owners[call.arguments]?._markRevoked();
      }
    });
  }

  final String enrollment;
  final Uint8List _store;
  void Function()? onRevoked;
  String? _id;
  Future<String>? _creating;
  Future<void>? _closing;
  bool _revoked = false, _sealed = false, _rendering = false, _writing = false;
  int _written = 0;
  void _check() {
    if (_revoked) throw StateError('Private view revoked');
  }

  Future<String> _open() async {
    final result = await _channel.invokeMethod<Object?>('create', {
      'enrollment': enrollment,
      'store': _store,
    });
    if (result is! Map ||
        result['view'] is! String ||
        !RegExp(r'^[0-9a-f]{32}$').hasMatch(result['view'] as String)) {
      throw const FormatException('Invalid private view handle');
    }
    final id = result['view'] as String;
    _id = id;
    _owners[id] = this;
    final remaining = result['remainingMillis'];
    if (_revoked || remaining is! int || remaining < 1 || remaining > 30000) {
      await _closeNative();
      throw StateError('Private view creation revoked');
    }
    return id;
  }

  Future<String> _ensure() {
    _check();
    return _creating ??= _open();
  }

  @override
  Future<void> append(Uint8List bytes) async {
    _check();
    if (_writing ||
        _sealed ||
        bytes.isEmpty ||
        bytes.length > 65536 ||
        bytes.length > maxBytes - _written) {
      throw StateError('Private view chunk or size bounds');
    }
    _writing = true;
    final copy = Uint8List.fromList(bytes);
    try {
      final id = await _ensure();
      _check();
      await _channel.invokeMethod<void>('append', {'view': id, 'bytes': copy});
      _check();
      _written += copy.length;
    } finally {
      copy.fillRange(0, copy.length, 0);
      _writing = false;
    }
  }

  @override
  Future<void> seal() async {
    _check();
    if (_writing || _sealed || _written < 1) {
      throw StateError('Incomplete private view');
    }
    _writing = true;
    try {
      final id = await _ensure();
      _check();
      await _channel.invokeMethod<void>('seal', {'view': id});
      _check();
      _sealed = true;
    } finally {
      _writing = false;
    }
  }

  Future<ExperimentalPrivateFrame> render({
    required String kind,
    int page = 0,
  }) async {
    _check();
    if (_writing ||
        !_sealed ||
        _rendering ||
        !{
          'auto',
          'image/png',
          'image/jpeg',
          'application/pdf',
        }.contains(kind) ||
        page < 0 ||
        page > 99) {
      throw StateError('Private render unavailable');
    }
    _rendering = true;
    final id = _id!;
    Uint8List? pixels;
    try {
      final result = await _channel.invokeMethod<Object?>('render', {
        'view': id,
        'kind': kind,
        'page': page,
      });
      _check();
      if (result is! Map) throw const FormatException('Invalid private frame');
      final width = result['width'],
          height = result['height'],
          pages = result['pages'],
          actual = result['page'];
      if (width is! int ||
          height is! int ||
          pages is! int ||
          actual is! int ||
          width < 1 ||
          width > 1440 ||
          height < 1 ||
          height > 1440 ||
          width * height > 2000000 ||
          pages < 1 ||
          pages > 100 ||
          actual != page ||
          actual >= pages) {
        throw const FormatException('Private frame bounds');
      }
      pixels = Uint8List(width * height * 4);
      var offset = 0;
      while (true) {
        final bytes = await _channel.invokeMethod<Object?>('readFrame', {
          'view': id,
        });
        _check();
        if (bytes == null) break;
        if (bytes is! Uint8List ||
            bytes.isEmpty ||
            bytes.length > 65536 ||
            bytes.length > pixels.length - offset) {
          throw const FormatException('Private frame chunk bounds');
        }
        // Engine/codec replies may be read-only and are framework-owned.
        // Copy into our bounded mutable frame; only owned memory is wiped.
        pixels.setRange(offset, offset + bytes.length, bytes);
        offset += bytes.length;
      }
      if (offset != pixels.length) {
        throw const FormatException('Truncated private frame');
      }
      _check();
      final frame = ExperimentalPrivateFrame(
        width,
        height,
        pages,
        actual,
        pixels,
      );
      pixels = null;
      return frame;
    } finally {
      pixels?.fillRange(0, pixels.length, 0);
      _rendering = false;
    }
  }

  void _markRevoked() {
    if (_revoked) return;
    _revoked = true;
    try {
      onRevoked?.call();
    } catch (_) {
      /* Observers cannot prevent revocation or cleanup. */
    }
  }

  @override
  void revoke() {
    _markRevoked();
  }

  Future<void> _closeNative() async {
    final id = _id;
    if (id == null) return;
    await _channel.invokeMethod<void>('close', {'view': id});
    if (identical(_owners[id], this)) _owners.remove(id);
    _id = null;
  }

  @override
  Future<void> discard() {
    _markRevoked();
    final closing = _closing;
    if (closing != null) return closing;
    final settled = Completer<void>();
    _closing = settled.future;
    () async {
      try {
        try {
          await _creating;
        } catch (_) {
          /* A late native handle is retained in _id until close succeeds. */
        }
        await _closeNative();
        settled.complete();
      } catch (error, trace) {
        _closing = null;
        settled.completeError(error, trace);
      }
    }();
    return settled.future;
  }
}
