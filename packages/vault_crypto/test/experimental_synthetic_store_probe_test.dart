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

void main() {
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
