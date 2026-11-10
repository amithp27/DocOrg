// Developer-only: never imported by normal wallet main.dart.
import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

final class ExperimentalAndroidRootCustody
    implements ExperimentalSyntheticRootCustody {
  ExperimentalAndroidRootCustody({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);
  static const channelName = 'docsafe.synthetic.root_custody';
  final MethodChannel _channel;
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
      backing = security as String;
      return Uint8List.fromList(envelope);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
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
      bytes = await _channel.invokeMethod<Uint8List>('unwrap', {
        'envelope': Uint8List.fromList(envelope),
        'vault': vault,
      });
      _fresh(generation);
      if (bytes == null || bytes.length != 32) {
        throw const FormatException('Invalid recovered root');
      }
      return Uint8List.fromList(bytes);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      _busy = false;
    }
  }

  Future<void> cancel() {
    _generation++;
    return _channel.invokeMethod<void>('cancel');
  }

  Future<void> close() async {
    _closed = true;
    await cancel();
    await _channel.invokeMethod<void>('cleanup');
  }
}
