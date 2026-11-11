// UI REVIEW ONLY. Fictional samples, RAM only, no hardware/provider assertion.
// This library is imported only by ui_review_main.dart, never real launchers.
import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:vault_core/experimental_account_session.dart';
import 'package:vault_core/experimental_document_media.dart';
import 'package:vault_crypto/experimental_synthetic_enrollment_probe.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_user_original_download.dart';
import 'package:vault_crypto/experimental_wallet_controller.dart';
import 'package:vault_crypto/experimental_wallet_intake.dart';

import 'private_document_view_adapter.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
Uint8List _id(int last) => Uint8List(16)..[15] = last;

/// Deliberately simulated custody: the sample root is ordinary RAM, not a
/// Keystore/Keychain key. Nothing survives a page refresh. No real inputs.
final class UiReviewRootPort implements ExperimentalEnrollmentRootPort {
  UiReviewRootPort({required this.confirmUnlock, required this.cancelUnlock}) {
    if (!kDebugMode) throw StateError('UI review requires a debug build');
  }
  final Future<bool> Function() confirmUnlock;
  final Future<void> Function() cancelUnlock;
  Uint8List? _root, _record, _head;
  final _files = <String, Uint8List>{};
  bool authenticate = false, authenticating = false, destroyed = false;
  int _epoch = 0;
  @override
  String get enrollmentId => '00000000000000000000000000000002';
  @override
  Uint8List get storeId => _id(4);
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) async {
    if (destroyed || _root != null) {
      throw StateError('Preview enrollment already exists');
    }
    _root = Uint8List.fromList(root);
    // Existing synthetic envelope ABI; NOT real key wrapping/protection.
    return Uint8List(100)
      ..setRange(0, 8, [0x44, 0x53, 0x4c, 0x52, 0x4f, 0x4f, 0x54, 1])
      ..setRange(8, 24, vault)
      ..setRange(24, 40, _id(3));
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) async {
    if (destroyed || _root == null || authenticating) {
      throw StateError('Preview unlock unavailable');
    }
    final epoch = _epoch;
    if (authenticate) {
      authenticating = true;
      try {
        if (!await confirmUnlock()) {
          throw StateError('Preview unlock cancelled');
        }
      } finally {
        authenticating = false;
      }
    }
    if (destroyed || epoch != _epoch) {
      throw StateError('Preview unlock revoked');
    }
    return Uint8List.fromList(_root!);
  }

  @override
  Future<void> publishEnrollment(Uint8List encoded) async {
    if (_record != null || _head == null) {
      throw StateError('Preview enrollment publication');
    }
    _record = Uint8List.fromList(encoded);
  }

  @override
  Future<Uint8List> loadEnrollment(String locator) async {
    if (destroyed || locator != enrollmentId || _record == null) {
      throw StateError('Preview enrollment missing');
    }
    return Uint8List.fromList(_record!);
  }

  @override
  Future<ExperimentalSyntheticCiphertextStore> openStore({
    required bool create,
  }) async {
    if (destroyed || (create ? _head != null : _head == null)) {
      throw StateError('Preview store state');
    }
    return _UiReviewStore(this);
  }

  @override
  Future<void> cancel() async {
    _epoch++;
    await cancelUnlock();
  }

  @override
  Future<void> close() => cancel();
  void destroy() {
    destroyed = true;
    _epoch++;
    _root?.fillRange(0, _root!.length, 0);
    _record?.fillRange(0, _record!.length, 0);
    for (final bytes in _files.values) {
      bytes.fillRange(0, bytes.length, 0);
    }
    _files.clear();
    _head = null;
  }
}

final class _UiReviewStore implements ExperimentalSyntheticCiphertextStore {
  _UiReviewStore(this.port);
  final UiReviewRootPort port;
  bool _closed = false, _cancelled = false;
  @override
  String get fixtureId => 'ui-review-only';
  @override
  void Function()? onRevoked;
  void _check() {
    if (_closed || _cancelled || port.destroyed) {
      throw StateError('Preview store closed');
    }
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    _check();
    final name = _hex(id);
    if (port._files.containsKey(name)) {
      throw StateError('Preview immutable object exists');
    }
    final builder = BytesBuilder();
    await for (final part in ciphertext) {
      _check();
      if (builder.length + part.length > 2 * 1024 * 1024) {
        throw StateError('Preview sample size only');
      }
      builder.add(part);
    }
    _check();
    if (port._files.containsKey(name)) {
      throw StateError('Preview object changed');
    }
    port._files[name] = builder.takeBytes();
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) {
    final name = _hex(id);
    return _read(name);
  }

  Stream<Uint8List> _read(String name) async* {
    _check();
    final bytes = port._files[name];
    if (bytes == null) throw StateError('Preview object missing');
    for (var offset = 0; offset < bytes.length; offset += 65536) {
      _check();
      yield Uint8List.fromList(
        bytes.sublist(offset, (offset + 65536).clamp(0, bytes.length)),
      );
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    _check();
    return port._head == null ? null : Uint8List.fromList(port._head!);
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    _check();
    final actual = port._head;
    if (actual == null
        ? expected != null
        : expected == null || _hex(actual) != _hex(expected)) {
      throw StateError('Preview head changed');
    }
    port._head = Uint8List.fromList(next);
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
    onRevoked?.call();
  }

  @override
  Future<void> close() async {
    _closed = true;
  }
}

final class UiReviewAccountAdapter implements ExperimentalAccountAdapter {
  UiReviewAccountAdapter(this.provider, this.confirm);
  @override
  final ExperimentalAccountProvider provider;
  final Future<bool> Function(ExperimentalAccountProvider) confirm;
  @override
  Future<ExperimentalAccountIdentity?> signIn() async => await confirm(provider)
      ? ExperimentalAccountIdentity(
          provider: provider,
          subject: 'fictional-ui-review-${provider.name}',
        )
      : null;
}

final class UiReviewIntakeSource implements ExperimentalIntakeMediaSource {
  UiReviewIntakeSource(this.displayName, Uint8List bytes)
    : _bytes = Uint8List.fromList(bytes);
  @override
  final String displayName;
  final Uint8List _bytes;
  bool _closed = false, _used = false;
  @override
  int get sizeHint => _bytes.length;
  @override
  ExperimentalDocumentMedia get declaredMedia => ExperimentalDocumentMedia.png;
  @override
  Stream<Uint8List> read() async* {
    if (_closed || _used) throw StateError('Preview sample unavailable');
    _used = true;
    for (var offset = 0; offset < _bytes.length; offset += 65536) {
      if (_closed) throw StateError('Preview sample closed');
      yield Uint8List.fromList(
        _bytes.sublist(offset, (offset + 65536).clamp(0, _bytes.length)),
      );
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    _bytes.fillRange(0, _bytes.length, 0);
  }
}

final class UiReviewOriginalTarget implements ExperimentalUserOriginalTarget {
  UiReviewOriginalTarget(this.wallet);
  final ExperimentalWalletController wallet;
  final _pending = BytesBuilder();
  Uint8List? _sampleCopy;
  bool _authorized = false,
      _began = false,
      _sealed = false,
      _closed = false,
      _revoked = false;
  int _expected = 0;
  void _check() {
    if (_closed || _revoked) throw StateError('Preview destination closed');
  }

  @override
  Future<void> authorize() async {
    _check();
    if (wallet.phase != ExperimentalWalletPhase.ready) {
      throw StateError('Preview wallet locked');
    }
    _authorized = true;
  }

  @override
  Future<void> begin(int expectedBytes) async {
    _check();
    if (!_authorized ||
        _began ||
        expectedBytes < 1 ||
        expectedBytes > 2 * 1024 * 1024) {
      throw StateError('Preview destination bounds');
    }
    _began = true;
    _expected = expectedBytes;
  }

  @override
  Future<void> append(Uint8List bytes) async {
    _check();
    if (!_began ||
        _sealed ||
        bytes.isEmpty ||
        bytes.length > 65536 ||
        _pending.length + bytes.length > _expected) {
      throw StateError('Preview write state');
    }
    _pending.add(bytes);
  }

  @override
  Future<void> finishWrites() async {
    _check();
    if (!_began || _sealed || _pending.length != _expected) {
      throw StateError('Preview incomplete copy');
    }
    _sampleCopy = _pending.takeBytes();
    _sealed = true;
  }

  @override
  Future<void> readback(Future<void> Function(Uint8List) consume) async {
    _check();
    if (!_sealed) throw StateError('Preview copy not finished');
    for (var offset = 0; offset < _sampleCopy!.length; offset += 65536) {
      _check();
      final part = Uint8List.fromList(
        _sampleCopy!.sublist(
          offset,
          (offset + 65536).clamp(0, _sampleCopy!.length),
        ),
      );
      try {
        await consume(part);
      } finally {
        part.fillRange(0, part.length, 0);
      }
    }
  }

  @override
  Future<void> interrupt() async {
    _revoked = true;
  }

  @override
  Future<void> close() async {
    _closed = true;
    _revoked = true;
  }
}

/// Preview-only PNG renderer. No platform-private-view or memory-erasure claim.
final class UiReviewPrivateView implements ExperimentalPrivateDocumentView {
  final _pending = BytesBuilder();
  Uint8List? _bytes;
  bool _revoked = false, _sealed = false;
  Timer? _expiry;
  @override
  void Function()? onRevoked;
  void _check() {
    if (_revoked) throw StateError('Preview view closed');
  }

  @override
  Future<void> append(Uint8List bytes) async {
    _check();
    if (_sealed ||
        bytes.isEmpty ||
        bytes.length > 65536 ||
        _pending.length + bytes.length > 2 * 1024 * 1024) {
      throw StateError('Preview image bounds');
    }
    _pending.add(bytes);
  }

  @override
  Future<void> seal() async {
    _check();
    if (_sealed) throw StateError('Preview already sealed');
    _bytes = _pending.takeBytes();
    _sealed = true;
    _expiry = Timer(const Duration(seconds: 30), revoke);
  }

  @override
  Future<ExperimentalPrivateFrame> render({
    required String kind,
    int page = 0,
  }) async {
    _check();
    if (!_sealed || page != 0) throw StateError('Preview image only');
    final buffer = await ui.ImmutableBuffer.fromUint8List(_bytes!);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    try {
      _check();
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      _check();
      if (descriptor.width <= 0 ||
          descriptor.height <= 0 ||
          descriptor.width * descriptor.height > 2000000) {
        throw StateError('Preview frame bounds');
      }
      codec = await descriptor.instantiateCodec();
      image = (await codec.getNextFrame()).image;
      _check();
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      _check();
      if (data == null || image.width * image.height > 2000000) {
        throw StateError('Preview frame bounds');
      }
      return ExperimentalPrivateFrame(
        image.width,
        image.height,
        1,
        0,
        Uint8List.fromList(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        ),
      );
    } finally {
      image?.dispose();
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  @override
  void revoke() {
    if (_revoked) return;
    _revoked = true;
    _expiry?.cancel();
    final pending = _pending.takeBytes();
    pending.fillRange(0, pending.length, 0);
    _bytes?.fillRange(0, _bytes!.length, 0);
    onRevoked?.call();
  }

  @override
  Future<void> discard() async {
    revoke();
  }
}
