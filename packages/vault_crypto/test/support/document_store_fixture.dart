import 'dart:typed_data';

import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

String _hex(Uint8List id) =>
    id.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

final class Store implements ExperimentalSyntheticCiphertextStore {
  final files = <String, Uint8List>{};
  Uint8List? head;
  int installs = 0, commits = 0;
  final reads = <String>[];
  bool corrupt = false, revokeDuringWrite = false, failAfterCommit = false;
  @override
  String get fixtureId => 'generated-document-store';
  @override
  void Function()? onRevoked;
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    installs++;
    final bytes = BytesBuilder();
    try {
      await for (final part in ciphertext) {
        bytes.add(part);
      }
    } finally {
      final value = bytes.takeBytes();
      if (corrupt && installs == 1 && value.isNotEmpty)
        value[value.length - 1] ^= 1;
      files[_hex(id)] = value;
    }
    if (revokeDuringWrite) onRevoked?.call();
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    reads.add(_hex(id));
    final bytes = files[_hex(id)] ?? (throw StateError('Missing object'));
    for (var i = 0; i < bytes.length; i += 65536)
      yield Uint8List.fromList(
        bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
      );
  }

  @override
  Future<Uint8List?> readHead() async =>
      head == null ? null : Uint8List.fromList(head!);
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    if (head == null || expected == null || _hex(head!) != _hex(expected))
      throw StateError('Stale expected head');
    commits++;
    head = Uint8List.fromList(next);
    if (failAfterCommit) throw StateError('Simulated post-publication error');
  }

  @override
  Future<void> cancel() async {
    onRevoked?.call();
  }

  @override
  Future<void> close() async {}
}
