// Developer-only: never imported by normal wallet main.dart.
import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

final class ExperimentalAndroidRootCustody
    implements ExperimentalSyntheticRootCustody {
  ExperimentalAndroidRootCustody({
    MethodChannel? channel,
    Future<void> Function()? waitForForeground,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _waitForForeground = waitForForeground ?? (() async {});
  static const channelName = 'docsafe.synthetic.root_custody';
  static Future<int?> repairSyntheticOrphans() =>
      const MethodChannel(channelName)
          .invokeMethod<int>('repairSyntheticOrphans');
  final MethodChannel _channel;
  final Future<void> Function()? _waitForForeground;
  Uint8List? _pendingPlaintext;
  bool get awaitingAuthentication => _busy && !_closed;
  int _generation = 0;
  bool _busy = false, _closed = false;
  String? backing;
  void _check() {
    if (_closed) throw StateError('Root custody closed');
  }

  void _begin() {
    _check();
    if (_busy) throw StateError('Root operation pending');
    _busy = true;
  }

  void _fresh(int generation) {
    _check();
    if (generation != _generation) throw StateError('Root result revoked');
  }

  Uint8List _vault(Uint8List id) {
    if (id.length != 16 || id.every((x) => x == 0)) {
      throw ArgumentError('Invalid vault');
    }
    return Uint8List.fromList(id);
  }

  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vaultId) async {
    final vault = _vault(vaultId);
    if (root.length != 32) throw ArgumentError('Root bounds');
    _begin();
    final generation = _generation;
    Uint8List? bytes;
    try {
      bytes = Uint8List.fromList(root);
      _pendingPlaintext = bytes;
      final reply = await _channel.invokeMapMethod<String, dynamic>('wrap', {
        'root': bytes,
        'vault': vault,
      });
      _fresh(generation);
      final envelope = reply?['envelope'], security = reply?['backing'];
      if (envelope is! Uint8List ||
          envelope.length != 100 ||
          !const ['TEE', 'StrongBox', 'hardware'].contains(security)) {
        throw const FormatException('Invalid protected root response');
      }
      await _waitForForeground?.call();
      _fresh(generation);
      backing = security as String;
      return Uint8List.fromList(envelope);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (identical(_pendingPlaintext, bytes)) _pendingPlaintext = null;
      _busy = false;
    }
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vaultId) async {
    final vault = _vault(vaultId);
    if (envelope.length != 100) throw ArgumentError('Envelope bounds');
    _begin();
    final generation = _generation;
    Uint8List? bytes;
    try {
      final received = await _channel.invokeMethod<Uint8List>('unwrap', {
        'envelope': Uint8List.fromList(envelope),
        'vault': vault,
      });
      // Engine/codec replies can be read-only views. Own a bounded mutable
      // copy; never claim to erase the framework-owned IPC buffer.
      if (received == null || received.length != 32) {
        throw const FormatException('Invalid recovered root');
      }
      bytes = Uint8List.fromList(received);
      _pendingPlaintext = bytes;
      _fresh(generation);
      await _waitForForeground?.call();
      _fresh(generation);
      return Uint8List.fromList(bytes);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (identical(_pendingPlaintext, bytes)) _pendingPlaintext = null;
      _busy = false;
    }
  }

  Future<void> cancel() {
    _generation++;
    _pendingPlaintext?.fillRange(0, _pendingPlaintext!.length, 0);
    return _channel.invokeMethod<void>('cancel');
  }

  Future<void> close() async {
    _closed = true;
    await cancel();
    await _channel.invokeMethod<void>('cleanup');
  }
}
