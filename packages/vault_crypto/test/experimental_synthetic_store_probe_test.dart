import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_synthetic_store_probe.dart';

String _hex(Uint8List id) =>
    id.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

final class _Fixture {
  final files = <String, Uint8List>{};
  Uint8List? head;
  int commits = 0;
  bool corrupt = false, removed = false;
}

final class _MemoryStore implements ExperimentalSyntheticCiphertextStore {
  _MemoryStore(this.fixture);
  final _Fixture fixture;
  bool closed = false, cancelled = false;
  @override
  String get fixtureId => 'synthetic';
  @override
  void Function()? onRevoked;
  void check() {
    if (closed || cancelled) throw StateError('Store closed');
  }

  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> ciphertext) async {
    check();
    final bytes = BytesBuilder();
    await for (final chunk in ciphertext) {
      check();
      bytes.add(chunk);
    }
    check();
    var output = bytes.takeBytes();
    if (fixture.corrupt && id.last == 3)
      output = Uint8List.fromList(output.sublist(0, output.length - 1));
    fixture.files[_hex(id)] = output;
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    check();
    final bytes =
        fixture.files[_hex(id)] ?? (throw StateError('Missing object'));
    for (var offset = 0; offset < bytes.length; offset += 65536) {
      check();
      yield Uint8List.fromList(
        bytes.sublist(offset, (offset + 65536).clamp(0, bytes.length)),
      );
    }
  }

  @override
  Future<Uint8List?> readHead() async {
    check();
    return fixture.head == null ? null : Uint8List.fromList(fixture.head!);
  }

  @override
  Future<void> commitHead(Uint8List? expected, Uint8List next) async {
    check();
    final current = fixture.head;
    if (current == null
        ? expected != null
        : expected == null || _hex(current) != _hex(expected))
      throw StateError('Stale head');
    fixture.head = Uint8List.fromList(next);
    fixture.commits++;
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

final class _TestCustody implements ExperimentalSyntheticRootCustody {
  Uint8List? temporary, secret, recovered;
  bool wrong = false;
  void Function()? onUnwrap;
  @override
  Future<Uint8List> wrap(Uint8List root, Uint8List vault) async {
    temporary = root;
    secret = Uint8List.fromList(root);
    return Uint8List(100)..[0] = 1;
  }

  @override
  Future<Uint8List> unwrap(Uint8List envelope, Uint8List vault) async {
    expect(temporary!.every((b) => b == 0), isTrue);
    expect(envelope.length, 100);
    expect(envelope.first, 1);
    recovered = Uint8List.fromList(secret!);
    if (wrong) recovered![0] ^= 1;
    onUnwrap?.call();
    return recovered!;
  }

  void close() {
    secret?.fillRange(0, secret!.length, 0);
  }
}

void main() {
  test('protected root reopen uses installed envelope and wipes temporary root transfers', () async {
    final fixture = _Fixture();
    final custody = _TestCustody();
    try {
      await runSyntheticCatalogStoreProbe(
        rootCustody: custody,
        create: () async => _MemoryStore(fixture),
        reopen: (_) async => _MemoryStore(fixture),
        cleanup: (_) async {
          fixture.removed = true;
        },
      );
      expect(fixture.commits, 1);
      expect(fixture.removed, isTrue);
      expect(custody.recovered!.every((b) => b == 0), isTrue);
    } finally {
      custody.close();
    }
  });
  test(
    'wrong recovered root cannot reopen the authenticated catalog',
    () async {
      final fixture = _Fixture();
      final custody = _TestCustody()..wrong = true;
      try {
        await expectLater(
          runSyntheticCatalogStoreProbe(
            rootCustody: custody,
            create: () async => _MemoryStore(fixture),
            reopen: (_) async => _MemoryStore(fixture),
            cleanup: (_) async {
              fixture.removed = true;
            },
          ),
          throwsA(anything),
        );
        expect(fixture.commits, 1);
        expect(fixture.removed, isTrue);
        expect(custody.recovered!.every((b) => b == 0), isTrue);
      } finally {
        custody.close();
      }
    },
  );
  test('revocation while unwrapping discards recovered bytes instead of reviving keys', () async {
    final fixture = _Fixture();
    final custody = _TestCustody();
    void Function()? revoke;
    custody.onUnwrap = () => revoke!();
    try {
      await expectLater(
        runSyntheticCatalogStoreProbe(
          rootCustody: custody,
          registerKeyRevocation: (callback) => revoke = callback,
          create: () async => _MemoryStore(fixture),
          reopen: (_) async => _MemoryStore(fixture),
          cleanup: (_) async {
            fixture.removed = true;
          },
        ),
        throwsStateError,
      );
      expect(fixture.removed, isTrue);
      expect(custody.recovered!.every((b) => b == 0), isTrue);
    } finally {
      custody.close();
    }
  });
  test(
    'probe supports a non-aligned source tail and rejects unsafe size requests',
    () async {
      final fixture = _Fixture();
      await runSyntheticCatalogStoreProbe(
        plaintextBytes: 65536 + 37,
        create: () async => _MemoryStore(fixture),
        reopen: (_) async => _MemoryStore(fixture),
        cleanup: (_) async {
          fixture.removed = true;
        },
      );
      expect(fixture.commits, 1);
      expect(fixture.removed, isTrue);
      var opened = false;
      for (final size in [0, 100 * 1024 * 1024 + 1]) {
        await expectLater(
          runSyntheticCatalogStoreProbe(
            plaintextBytes: size,
            create: () async {
              opened = true;
              return _MemoryStore(_Fixture());
            },
            reopen: (_) async => _MemoryStore(_Fixture()),
            cleanup: (_) async {},
          ),
          throwsArgumentError,
        );
      }
      expect(opened, isFalse);
    },
  );
  test('background revokes keys rejects a stale commit and preserves authenticated head bytes', () async {
    final fixture = _Fixture();
    _MemoryStore? active;
    void Function()? revoke;
    await runSyntheticCatalogStoreProbe(
      create: () async => active = _MemoryStore(fixture),
      reopen: (_) async => active = _MemoryStore(fixture),
      cleanup: (_) async {
        fixture.removed = true;
      },
      registerKeyRevocation: (callback) => revoke = callback,
      waitForBackgroundAndResume: () async {
        revoke!();
        await active!.cancel();
      },
      nativeRejectsStaleCommit: (store, expected, next) async {
        try {
          await store.commitHead(expected, next);
          return false;
        } on StateError {
          return true;
        }
      },
    );
    expect(fixture.commits, 1);
    expect(fixture.removed, isTrue);
  });
  test('background test cannot pass without observed key revocation', () async {
    final fixture = _Fixture();
    var nativeAttempted = false;
    await expectLater(
      runSyntheticCatalogStoreProbe(
        create: () async => _MemoryStore(fixture),
        reopen: (_) async => _MemoryStore(fixture),
        cleanup: (_) async {
          fixture.removed = true;
        },
        waitForBackgroundAndResume: () async {},
        nativeRejectsStaleCommit: (_, _, _) async {
          nativeAttempted = true;
          return true;
        },
      ),
      throwsStateError,
    );
    expect(nativeAttempted, isFalse);
    expect(fixture.commits, 1);
    expect(fixture.removed, isTrue);
  });
  test('store probe saves verifies reopens and cancels with no original content-key handle', () async {
    final fixture = _Fixture();
    var opened = 0, cleared = false;
    await runSyntheticCatalogStoreProbe(
      create: () async {
        opened++;
        return _MemoryStore(fixture);
      },
      reopen: (id) async {
        expect(id, 'synthetic');
        opened++;
        return _MemoryStore(fixture);
      },
      cleanup: (id) async {
        fixture.removed = true;
      },
      registerKeyRevocation: (callback) {
        if (callback == null) cleared = true;
      },
    );
    expect(opened, 3);
    expect(fixture.commits, 1);
    expect(fixture.removed, isTrue);
    expect(cleared, isTrue);
  });
  test('corrupt installed bytes never commit and still release the synthetic fixture', () async {
    final fixture = _Fixture()..corrupt = true;
    await expectLater(
      runSyntheticCatalogStoreProbe(
        create: () async => _MemoryStore(fixture),
        reopen: (_) async => _MemoryStore(fixture),
        cleanup: (_) async {
          fixture.removed = true;
        },
      ),
      throwsA(anything),
    );
    expect(fixture.commits, 0);
    expect(fixture.head, isNull);
    expect(fixture.removed, isTrue);
  });
  test(
    'key revocation before native create prevents any storage operation',
    () async {
      var created = false;
      await expectLater(
        runSyntheticCatalogStoreProbe(
          create: () async {
            created = true;
            return _MemoryStore(_Fixture());
          },
          reopen: (_) async => _MemoryStore(_Fixture()),
          cleanup: (_) async {},
          registerKeyRevocation: (callback) => callback?.call(),
        ),
        throwsStateError,
      );
      expect(created, isFalse);
    },
  );
}
