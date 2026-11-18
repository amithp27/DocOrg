// Developer-only: never imported by normal wallet main.dart.
import 'package:flutter/services.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_storage_compatibility.dart';

import 'experimental_android_ciphertext_store.dart';

final class ExperimentalAndroidRootCustody
    implements ExperimentalEnrollmentRootPort {
  ExperimentalAndroidRootCustody({
    MethodChannel? channel,
    Future<void> Function()? waitForForeground,
    this.createEnrollment = false,
  }) : _channel = channel ?? const MethodChannel(channelName),
       _waitForForeground = waitForForeground ?? (() async {});
  static const channelName = 'docsafe.synthetic.root_custody';
  static Future<int?> repairSyntheticOrphans() =>
      const MethodChannel(channelName)
          .invokeMethod<int>('repairSyntheticOrphans');
  final bool createEnrollment;
  String? _enrollmentId;
  Uint8List? _storeId;
  @override
  String? get enrollmentId => _enrollmentId;
  @override
  Uint8List? get storeId =>
      _storeId == null ? null : Uint8List.fromList(_storeId!);
  static Future<List<String>?> listEnrollments() async {
    try {
      return await const MethodChannel(channelName)
          .invokeListMethod<String>('listEnrollments');
    } on PlatformException catch (error) {
      if (error.code == 'storage_format_unsupported') {
        throw const ExperimentalUnsupportedStorageFormat(
          ExperimentalStorageComponent.enrollment,
        );
      }
      rethrow;
    }
  }

  final MethodChannel _channel;
  final Future<void> Function()? _waitForForeground;
  Uint8List? _pendingPlaintext;
  Future<void>? _cancelling, _closing;
  bool get awaitingAuthentication => _authenticating && !_closed;
  int _generation = 0;
  bool _busy = false, _closed = false, _authenticating = false;
  String? backing;
  void _check() {
    if (_closed) throw StateError('Root custody closed');
  }

  void _begin({bool authentication = false}) {
    _check();
    if (_busy) throw StateError('Root operation pending');
    _busy = true;
    _authenticating = authentication;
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
    _begin(authentication: true);
    final generation = _generation;
    Uint8List? bytes;
    try {
      bytes = Uint8List.fromList(root);
      _pendingPlaintext = bytes;
      final reply = await _channel.invokeMapMethod<String, dynamic>('wrap', {
        'root': bytes,
        'vault': vault,
        if (createEnrollment) 'enroll': true,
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
      if (createEnrollment) {
        final locator = reply?['enrollment'], store = reply?['store'];
        if (locator is! String ||
            !RegExp(r'^[0-9a-f]{32}$').hasMatch(locator) ||
            store is! Uint8List ||
            store.length != 16 ||
            store.every((b) => b == 0)) {
          throw const FormatException('Invalid enrollment reservation');
        }
        _enrollmentId = locator;
        _storeId = Uint8List.fromList(store);
      }
      backing = security as String;
      return Uint8List.fromList(envelope);
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
      if (identical(_pendingPlaintext, bytes)) _pendingPlaintext = null;
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vaultId) async {
    final vault = _vault(vaultId);
    if (envelope.length != 100) throw ArgumentError('Envelope bounds');
    _begin(authentication: true);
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
      _authenticating = false;
    }
  }

  @override
  Future<void> publishEnrollment(Uint8List encoded) async {
    if (!createEnrollment || encoded.length != 223 || _enrollmentId == null) {
      throw StateError('No bounded enrollment to publish');
    }
    _begin();
    final generation = _generation;
    try {
      await _channel.invokeMethod<void>('publishEnrollment', {
        'enrollment': _enrollmentId,
        'record': Uint8List.fromList(encoded),
      });
      _fresh(generation);
    } finally {
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<Uint8List> loadEnrollment(String locator) async {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(locator)) {
      throw ArgumentError('Invalid enrollment locator');
    }
    _begin();
    final generation = _generation;
    // A rejected new selection must not leave a previous wallet's store binding
    // available as an implicit fallback. Native published data is untouched.
    _enrollmentId = null;
    _storeId = null;
    backing = null;
    try {
      final reply = await _channel.invokeMapMethod<String, dynamic>(
        'loadEnrollment',
        {'enrollment': locator},
      );
      _fresh(generation);
      final record = reply?['record'],
          store = reply?['store'],
          security = reply?['backing'];
      if (record is! Uint8List ||
          record.length != 223 ||
          store is! Uint8List ||
          store.length != 16 ||
          store.every((b) => b == 0) ||
          !const ['TEE', 'StrongBox', 'hardware'].contains(security)) {
        throw const FormatException('Invalid loaded enrollment');
      }
      await _waitForForeground?.call();
      _fresh(generation);
      _enrollmentId = locator;
      _storeId = Uint8List.fromList(store);
      backing = security as String;
      return Uint8List.fromList(record);
    } on PlatformException catch (error) {
      _fresh(generation);
      if (error.code == 'storage_format_unsupported') {
        throw const ExperimentalUnsupportedStorageFormat(
          ExperimentalStorageComponent.enrollment,
        );
      }
      rethrow;
    } finally {
      _busy = false;
      _authenticating = false;
    }
  }

  @override
  Future<ExperimentalAndroidCiphertextStore> openStore({required bool create}) {
    _check();
    final enrollment = _enrollmentId, store = _storeId;
    if (_busy ||
        enrollment == null ||
        store == null ||
        (create && !createEnrollment)) {
      throw StateError('No active enrolled store binding');
    }
    return ExperimentalAndroidCiphertextStore.openEnrolled(
      enrollment: enrollment,
      storeId: store,
      create: create,
    );
  }

  /// Uses this already-created root reservation only; never publishes/adopts it.
  Future<ExperimentalAndroidCiphertextStore> openMigrationStore(
    ExperimentalAndroidCiphertextStore source,
  ) {
    _check();
    final enrollment = _enrollmentId, store = _storeId;
    if (_busy || !createEnrollment || enrollment == null || store == null) {
      throw StateError('No fresh enrolled migration reservation');
    }
    return source.openMigrationTarget(enrollment: enrollment, storeId: store);
  }

  @override
  Future<void> cancel() {
    _generation++;
    _authenticating = false;
    _pendingPlaintext?.fillRange(0, _pendingPlaintext!.length, 0);
    return _cancelling ??= _cancelNative();
  }

  Future<void> _cancelNative() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } finally {
      _cancelling = null;
    }
  }

  @override
  Future<void> close() {
    _closed = true;
    return _closing ??= _release();
  }

  Future<void> _release() async {
    try {
      await cancel();
      await _channel.invokeMethod<void>('cleanup');
    } catch (_) {
      _closing = null;
      rethrow;
    }
  }
}
