import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_isolated_restore.dart';
import 'package:vault_crypto/experimental_recovery_envelope.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';
import 'package:vault_crypto/experimental_wallet_catalog.dart';

import 'support/catalog_archive_fixture.dart';

final class Store implements ExperimentalSyntheticCiphertextStore {
  final files = <String, Uint8List>{};
  Uint8List? head;
  int commits = 0;
  bool cleaned = false,
      complete = false,
      failCommit = false,
      failClose = false,
      corrupt = false,
      corruptEnvelope = false,
      failEnvelopeInstall = false,
      revokeOnEnvelopeInstall = false,
      revokeOnInstall = false;
  @override
  String get fixtureId => 'isolated-generated';
  @override
  void Function()? onRevoked;
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    final builder = BytesBuilder();
    await for (final part in ciphertext) {
      builder.add(part);
    }
    final bytes = builder.takeBytes();
    if (files.containsKey(hex(id))) throw StateError('Immutable object exists');
    if (id.last == 1 && failEnvelopeInstall)
      throw StateError('Envelope create failed');
    if (id.last == 1 && corruptEnvelope) bytes[bytes.length - 1] ^= 1;
    if (corrupt && id.last == 3) bytes[bytes.length - 1] ^= 1;
    files[hex(id)] = bytes;
    if (revokeOnInstall) onRevoked?.call();
    if (id.last == 1 && revokeOnEnvelopeInstall) onRevoked?.call();
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    yield files[hex(id)] ?? (throw StateError('Missing ciphertext'));
  }

  @override
  Future<Uint8List?> readHead() async => head;
  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    expect(
      complete,
      isTrue,
      reason: 'Must accept archive EOF before publication',
    );
    expect(expected, isNull);
    expect(head, isNull);
    commits++;
    head = Uint8List.fromList(next);
    if (failCommit) throw StateError('Simulated post-publication failure');
  }

  @override
  Future<void> cancel() async {
    onRevoked?.call();
  }

  @override
  Future<void> close() async {
    if (failClose) throw StateError('Close failed');
  }
}

void main() {
  late SodiumSumo sodium;
  late Fixture source;
  late Store store;
  setUp(() async {
    sodium = await SodiumSumoInit.init();
    source = await fixture(sodium);
    store = Store();
  });
  tearDown(() => source.recovery.dispose());
  Future<String> restore({
    List<Uint8List>? chunks,
    SecureKey? recovery,
    void Function()? check,
    Future<void> Function(String)? cleanup,
  }) {
    Stream<Uint8List> archive() async* {
      for (final chunk in chunks ?? source.archive) {
        yield chunk;
      }
      store.complete = true;
    }

    return restoreExperimentalCatalogArchive(
      sodium: sodium,
      recoveryKey: recovery ?? source.recovery,
      expectedVaultId: id(20),
      expectedSnapshotId: id(21),
      expectedEnvelopeId: id(1),
      archive: archive(),
      createIsolated: () async => store,
      cleanupIncomplete:
          cleanup ??
          (_) async {
            store.cleaned = true;
            store.files.clear();
          },
      checkActive: check ?? () {},
    );
  }

  test('restores actual encrypted multi-document catalog only after complete verification', () async {
    expect(await restore(), store.fixtureId);
    expect(store.commits, 1);
    expect(store.cleaned, isFalse);
    expect(store.head, source.head);
    expect(
      store.files[hex(id(1))],
      source.envelope,
      reason: 'Standalone restore retains its authenticated outer wrapper',
    );
    for (final entry in source.payloads.entries) {
      expect(store.files[entry.key], entry.value);
    }
    final root = ExperimentalRecoveryEnvelope.unwrap(
      sodium: sodium,
      recoveryKey: source.recovery,
      expectedVaultId: id(20),
      expectedEnvelopeId: id(1),
      encoded: source.envelope,
    );
    final keys = ExperimentalWalletCatalogSession.open(
      sodium: sodium,
      rootKey: root,
      vaultId: id(20),
    );
    root.dispose();
    try {
      final opened = keys.openCatalog(
        keys.openHead(store.head!),
        store.files[hex(id(2))]!,
      );
      expect(keys.documents(opened).map((d) => d.name), [
        'Synthetic shared policy',
        'Synthetic passport',
      ]);
      expect(keys.documents(opened).first.personIds, {'self', 'family'});
      expect(
        keys.recovery(opened),
        isNull,
        reason: 'Caching a wrapper must not invent a registration or timestamp',
      );
    } finally {
      keys.close();
    }
  });
  test('truncated footer and trailing bytes discard incomplete destination without publication', () async {
    for (final trailing in [false, true]) {
      store = Store();
      final chunks = source.archive.map(Uint8List.fromList).toList();
      if (trailing) {
        chunks.add(Uint8List.fromList([1]));
      } else {
        chunks[chunks.length - 1] = Uint8List.fromList(
          chunks.last.sublist(0, chunks.last.length - 1),
        );
      }
      await expectLater(restore(chunks: chunks), throwsFormatException);
      expect(store.commits, 0);
      expect(store.cleaned, isTrue);
    }
  });
  test('wrong recovery key never creates or cleans a destination', () async {
    final wrong = sodium.secureRandom(32);
    try {
      await expectLater(restore(recovery: wrong), throwsA(anything));
    } finally {
      wrong.dispose();
    }
    expect(store.files, isEmpty);
    expect(store.cleaned, isFalse);
    expect(store.commits, 0);
  });
  test(
    'missing or extra inventory payload rejects exact dependency closure',
    () async {
      for (final extra in [false, true]) {
        final changed = await fixture(sodium, extra: extra, omit: !extra);
        try {
          await expectLater(
            restore(chunks: changed.archive, recovery: changed.recovery),
            throwsA(anything),
          );
        } finally {
          changed.recovery.dispose();
        }
        expect(store.commits, 0);
        expect(store.cleaned, isTrue);
        store = Store();
      }
    },
  );
  test(
    'corrupt installed ciphertext and lifecycle revocation never publish',
    () async {
      for (final corrupt in [false, true]) {
        store = Store()
          ..corrupt = corrupt
          ..revokeOnInstall = !corrupt;
        await expectLater(restore(), throwsA(anything));
        expect(store.commits, 0);
        expect(store.cleaned, isTrue);
      }
    },
  );
  test(
    'nonempty destination is retained without cleanup or overwrite',
    () async {
      store.head = Uint8List.fromList([9]);
      await expectLater(
        restore(),
        throwsA(isA<ExperimentalRestoreCleanupRequired>()),
      );
      expect(store.head, [9]);
      expect(store.files, isEmpty);
      expect(store.cleaned, isFalse);
    },
  );
  test(
    'ambiguous commit retains destination for authenticated reconciliation',
    () async {
      store.failCommit = true;
      await expectLater(
        restore(),
        throwsA(isA<ExperimentalRestoreNeedsReconciliation>()),
      );
      expect(store.commits, 1);
      expect(store.head, source.head);
      expect(store.cleaned, isFalse);
    },
  );
  test(
    'failed release or cleanup reports repair instead of claiming discard',
    () async {
      store.corrupt = true;
      store.failClose = true;
      await expectLater(
        restore(),
        throwsA(isA<ExperimentalRestoreCleanupRequired>()),
      );
      expect(store.cleaned, isFalse);
      expect(store.files, isNotEmpty);
      store = Store()..corrupt = true;
      await expectLater(
        restore(cleanup: (_) async => throw StateError('Cleanup failed')),
        throwsA(isA<ExperimentalRestoreCleanupRequired>()),
      );
      expect(store.cleaned, isFalse);
      expect(store.commits, 0);
    },
  );
  for (final fault in ['corrupt', 'install', 'revoke']) {
    test(
      'standalone outer cache $fault prevents publication and keeps source',
      () async {
        final original = Uint8List.fromList(source.envelope);
        store.corruptEnvelope = fault == 'corrupt';
        store.failEnvelopeInstall = fault == 'install';
        store.revokeOnEnvelopeInstall = fault == 'revoke';
        await expectLater(restore(), throwsA(anything));
        expect(store.commits, 0);
        expect(store.head, isNull);
        expect(store.cleaned, isTrue);
        expect(source.envelope, original);
        expect(source.payloads, isNotEmpty);
      },
    );
  }
}
