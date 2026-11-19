import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_backup_inventory.dart';
import 'package:vault_crypto/experimental_preservation_copy.dart';

Uint8List id(int n) => Uint8List(16)
  ..[14] = n >> 8
  ..[15] = n & 255;
String hex(Uint8List value) =>
    value.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

// Memory ports prove byte/ownership behavior, not native enumeration, crypto
// authenticity, filesystem durability or admission of an actual migration.
final class Source implements ExperimentalPreservationSource {
  @override
  final Object storageScope = Object();
  @override
  void Function()? onRevoked;
  final files = <String, Uint8List>{};
  Uint8List head = Uint8List(129)..[128] = 1;
  int enumerations = 0, reads = 0;
  List<ExperimentalPreservationObject>? advertised;
  void Function()? onSecondEnumeration, onRead;
  List<Uint8List>? frames;
  @override
  Stream<ExperimentalPreservationObject> enumerateObjects() async* {
    if (++enumerations == 2) onSecondEnumeration?.call();
    if (advertised != null) {
      yield* Stream.fromIterable(advertised!);
      return;
    }
    for (final entry in files.entries.toList().reversed) {
      final bytes = Uint8List(16);
      for (var i = 0; i < 16; i++) {
        bytes[i] = int.parse(entry.key.substring(i * 2, i * 2 + 2), radix: 16);
      }
      yield ExperimentalPreservationObject(
        id: bytes,
        length: entry.value.length,
      );
    }
  }

  @override
  Future<Uint8List?> readHead() async => Uint8List.fromList(head);
  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    reads++;
    onRead?.call();
    if (frames != null) {
      yield* Stream.fromIterable(frames!);
      return;
    }
    final bytes = files[hex(id)]!;
    for (var i = 0; i < bytes.length; i += 65536) {
      yield Uint8List.fromList(
        bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
      );
    }
  }
}

final class Target implements ExperimentalPreservationTarget {
  Target({Object? scope}) : storageScope = scope ?? Object();
  @override
  final Object storageScope;
  final files = <String, Uint8List>{};
  int installs = 0;
  bool corrupt = false, stopEarly = false, failAfterWrite = false;
  Completer<void>? started, proceed;
  void Function()? onRead;
  List<Uint8List>? frames;
  @override
  Future<void> installObject(Uint8List id, Stream<Uint8List> bytes) async {
    installs++;
    if (files.containsKey(hex(id))) throw StateError('Immutable create only');
    started?.complete();
    if (proceed != null) await proceed!.future;
    final builder = BytesBuilder();
    try {
      await for (final part in bytes) {
        builder.add(part);
        if (stopEarly) break;
      }
    } finally {
      files[hex(id)] = builder.takeBytes();
    }
    if (failAfterWrite) throw StateError('Uncertain create acknowledgement');
  }

  @override
  Stream<Uint8List> readObject(Uint8List id) async* {
    onRead?.call();
    if (frames != null) {
      yield* Stream.fromIterable(frames!);
      return;
    }
    final bytes = Uint8List.fromList(files[hex(id)]!);
    if (corrupt && bytes.isNotEmpty) bytes[0] ^= 1;
    for (var i = 0; i < bytes.length; i += 65536) {
      yield Uint8List.fromList(
        bytes.sublist(i, (i + 65536).clamp(0, bytes.length)),
      );
    }
  }
}

void main() {
  late SodiumSumo sodium;
  late Source source;
  late Target target;
  var active = true;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    source = Source();
    target = Target();
    active = true;
    source.files[hex(id(1))] = Uint8List.fromList([1, 2, 3]);
    source.files[hex(id(2))] = Uint8List(131079)..fillRange(0, 131079, 7);
    source.files[hex(id(3))] = Uint8List(0); // Unknown interrupted object.
  });
  Future<ExperimentalPreservationCopyReceipt> copy({Uint8List? head}) =>
      copyExperimentalPreservationObjects(
        sodium: sodium,
        source: source,
        target: target,
        expectedHead: head ?? source.head,
        checkActive: () {
          if (!active) throw StateError('Revoked');
        },
      );
  void originals(Map<String, Uint8List> before, Uint8List head) {
    expect(source.files, before);
    expect(source.head, head);
  }

  test('explicit paged budget preserves10000opaque objects including zero-byte files', () async {
    final source = Source(), target = Target();
    for (var i = 1; i <= 10000; i++)
      source.files[hex(id(i))] = Uint8List.fromList(
        List.filled(i % 4, i % 251),
      );
    final sodium = await SodiumSumoInit.init();
    final receipt = await copyExperimentalPreservationObjects(
      sodium: sodium,
      source: source,
      target: target,
      expectedHead: source.head,
      checkActive: () {},
      objectLimit: 100000,
    );
    expect(receipt.objects, hasLength(10000));
    expect(target.files, source.files);
    expect(source.enumerations, 2);
    expect(source.reads, 10000);
  });
  test('copies all opaque unreferenced and zero-byte objects with bounded readback and immutable receipt', () async {
    final head = Uint8List.fromList(source.head), before = Map.of(source.files);
    final receipt = await copy();
    expect(target.files, before);
    originals(before, head);
    expect(receipt.objects.length, 3);
    expect(receipt.bytes, 131082);
    expect(receipt.sourceHead, head);
    receipt.sourceHead.fillRange(0, 129, 0);
    expect(receipt.sourceHead, head);
    for (final entry in receipt.objects) {
      expect(
        entry.digest,
        sodium.crypto.genericHash(
          message: before[hex(entry.object.id)]!,
          outLen: 32,
        ),
      );
      final digest = entry.digest, object = entry.object.id;
      digest.fillRange(0, digest.length, 0);
      object.fillRange(0, 16, 0);
      expect(entry.object.id, isNot(Uint8List(16)));
    }
    expect(() => receipt.objects.clear(), throwsUnsupportedError);
    expect(source.enumerations, 2);
    expect(source.onRevoked, isNull);
  });
  test('rejects same namespace before any reads or writes', () async {
    target = Target(scope: source.storageScope);
    await expectLater(copy(), throwsArgumentError);
    expect(source.reads, 0);
    expect(source.enumerations, 0);
    expect(target.installs, 0);
  });
  test('stale or malformed reviewed head rejects before copying', () async {
    final head = Uint8List.fromList(source.head)..[0] ^= 1;
    await expectLater(copy(head: head), throwsStateError);
    await expectLater(copy(head: Uint8List(128)), throwsArgumentError);
    expect(target.installs, 0);
  });
  test(
    'missing namespace refuses rather than inventing an empty wallet',
    () async {
      source.files.clear();
      await expectLater(copy(), throwsFormatException);
      expect(target.installs, 0);
    },
  );
  test('duplicate enumeration refuses before staging', () async {
    final entry = ExperimentalPreservationObject(id: id(1), length: 3);
    source.advertised = [entry, entry];
    await expectLater(copy(), throwsFormatException);
    expect(target.installs, 0);
  });
  test(
    '4097-object namespace refuses before staging instead of truncating',
    () async {
      source.advertised = [
        for (var i = 1; i <= 4097; i++)
          ExperimentalPreservationObject(id: id(i), length: 0),
      ];
      await expectLater(copy(), throwsFormatException);
      expect(source.reads, 0);
      expect(target.installs, 0);
    },
  );
  test('declared aggregate above 8 GiB refuses before any object IO', () async {
    source.advertised = [
      for (var i = 1; i <= 34; i++)
        ExperimentalPreservationObject(
          id: id(i),
          length: ExperimentalBackupInventory.maxObjectBytes,
        ),
    ];
    await expectLater(copy(), throwsFormatException);
    expect(source.reads, 0);
    expect(target.installs, 0);
  });
  test(
    '4096 zero-byte objects preserve the entire bounded namespace',
    () async {
      source.files.clear();
      for (var i = 1; i <= 4096; i++) {
        source.files[hex(id(i))] = Uint8List(0);
      }
      final receipt = await copy();
      expect(receipt.objects.length, 4096);
      expect(receipt.bytes, 0);
      expect(target.files.length, 4096);
    },
  );
  test('same IDs with changed lengths refuse completion', () async {
    source.onSecondEnumeration = () => source.files[hex(id(1))] = Uint8List(9);
    await expectLater(copy(), throwsStateError);
  });
  for (final bytes in [0, 2, 4, 65537]) {
    test(
      'destination invalid frame or EOF $bytes cannot finish preservation',
      () async {
        target.frames = [Uint8List(bytes)];
        await expectLater(copy(), throwsFormatException);
        expect(target.files, isNotEmpty);
      },
    );
  }
  for (final bytes in [0, 2, 4, 65537]) {
    test(
      'source invalid frame or EOF $bytes leaves originals and partial target intact',
      () async {
        source.files.remove(hex(id(2)));
        source.files.remove(hex(id(3)));
        source.frames = [Uint8List(bytes)];
        final head = Uint8List.fromList(source.head),
            before = Map.of(source.files);
        await expectLater(copy(), throwsFormatException);
        originals(before, head);
        expect(target.files.containsKey(hex(id(1))), isTrue);
      },
    );
  }
  test(
    'corrupt destination readback cannot return a successful receipt',
    () async {
      target.corrupt = true;
      final head = Uint8List.fromList(source.head),
          before = Map.of(source.files);
      await expectLater(copy(), throwsFormatException);
      originals(before, head);
      expect(target.files, isNotEmpty);
    },
  );
  test('early destination completion rejects even if written prefix matches its claimed length', () async {
    target.stopEarly = true;
    await expectLater(copy(), throwsStateError);
    expect(target.files, isNotEmpty);
  });
  test(
    'uncertain create never retries overwrites or removes copied bytes',
    () async {
      target.failAfterWrite = true;
      final before = Map.of(source.files),
          head = Uint8List.fromList(source.head);
      await expectLater(copy(), throwsStateError);
      originals(before, head);
      expect(target.installs, 1);
      expect(target.files, isNotEmpty);
    },
  );
  test('preexisting destination objects are not overwritten', () async {
    target.files[hex(id(1))] = Uint8List.fromList([99]);
    await expectLater(copy(), throwsStateError);
    expect(target.files[hex(id(1))], [99]);
  });
  test('changed source head during copy refuses completion', () async {
    source.onRead = () => source.head[0] ^= 1;
    await expectLater(copy(), throwsStateError);
    expect(target.files, isNotEmpty);
  });
  test(
    'new unknown object during copy refuses rather than silently omitting it',
    () async {
      source.onSecondEnumeration = () =>
          source.files[hex(id(9))] = Uint8List(1);
      await expectLater(copy(), throwsStateError);
      expect(source.files.containsKey(hex(id(9))), isTrue);
    },
  );
  test(
    'same-count namespace replacement or length change refuses completion',
    () async {
      source.onSecondEnumeration = () {
        source.files.remove(hex(id(3)));
        source.files[hex(id(9))] = Uint8List(0);
      };
      await expectLater(copy(), throwsStateError);
    },
  );
  test('external cancellation during held destination rejects late source and restores prior listener', () async {
    var priorCalls = 0;
    void prior() => priorCalls++;
    source.onRevoked = prior;
    target.started = Completer<void>();
    target.proceed = Completer<void>();
    final pending = copy(), rejected = expectLater(pending, throwsStateError);
    await target.started!.future;
    source.onRevoked!();
    target.proceed!.complete();
    await rejected;
    expect(priorCalls, 1);
    expect(source.onRevoked, same(prior));
    expect(source.reads, 0);
  });
  test('revocation during readback refuses late completion', () async {
    target.onRead = () => active = false;
    await expectLater(copy(), throwsStateError);
    expect(target.files, isNotEmpty);
  });
  test('invalid descriptors reject zero IDs oversized objects and negative lengths', () {
    for (final size in [-1, ExperimentalBackupInventory.maxObjectBytes + 1]) {
      expect(
        () => ExperimentalPreservationObject(id: id(1), length: size),
        throwsArgumentError,
      );
    }
    expect(
      () => ExperimentalPreservationObject(id: Uint8List(16), length: 1),
      throwsArgumentError,
    );
  });
}
