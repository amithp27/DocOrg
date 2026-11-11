import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_stream_decryption.dart';
import 'package:vault_crypto/experimental_stream_encryption.dart';

final class FaultKey implements SecureKey {
  FaultKey(this.delegate);
  final SecureKey delegate;
  bool failClose = false;
  int closes = 0;
  SecureKey Function()? createCopy;
  @override
  int get length => delegate.length;
  @override
  SecureKey copy() => createCopy?.call() ?? delegate.copy();
  @override
  Uint8List extractBytes() => delegate.extractBytes();
  @override
  T runUnlockedSync<T>(
    T Function(Uint8List) callback, {
    bool writable = false,
  }) => delegate.runUnlockedSync(callback, writable: writable);
  @override
  FutureOr<T> runUnlockedAsync<T>(
    FutureOr<T> Function(Uint8List) callback, {
    bool writable = false,
  }) => delegate.runUnlockedAsync(callback, writable: writable);
  @override
  void dispose() {
    closes++;
    if (failClose) throw StateError('Controlled protected-key cleanup failure');
    delegate.dispose();
  }
}

void main() {
  late SodiumSumo sodium;
  late SecureKey key;
  late List<Uint8List> frames;
  var originalDisposed = false;
  void Function()? registered;
  final context = Uint8List.fromList([8, 9, 10]);
  final plain = [
    Uint8List(4096)..fillRange(0, 4096, 7),
    Uint8List(65536)..fillRange(0, 65536, 8),
    Uint8List.fromList([9, 10, 11]),
  ];
  final expected = plain.expand((part) => part).toList();
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    originalDisposed = false;
    registered = null;
    key = sodium.secureRandom(32);
    frames = await ExperimentalStreamEncryption.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: Stream.fromIterable(plain),
    ).map(Uint8List.fromList).toList();
  });
  tearDown(() {
    registered?.call();
    if (!originalDisposed) key.dispose();
  });
  List<Uint8List> copies() => frames.map(Uint8List.fromList).toList();
  Future<ExperimentalVerifiedStreamReplay> prepare({
    List<Uint8List>? input,
    SecureKey? selectedKey,
    Uint8List? aad,
  }) => ExperimentalVerifiedStreamReplay.prepare(
    sodium: sodium,
    key: selectedKey ?? key,
    context: aad ?? context,
    frames: Stream.fromIterable(input ?? copies()),
    checkActive: () {},
    registerKeyRevocation: (callback) => registered = callback,
  );
  Future<void> replay(
    ExperimentalVerifiedStreamReplay proof,
    List<int> output, {
    List<Uint8List>? input,
  }) => proof.replayTo(
    frames: Stream.fromIterable(input ?? copies()),
    append: (bytes) async => output.addAll(bytes),
    checkActive: () {},
  );

  test(
    'complete authentication then exact replay with borrowed output clearing',
    () async {
      final proof = await prepare(), output = <int>[], borrowed = <Uint8List>[];
      try {
        expect(proof.plaintextBytes, expected.length);
        expect(proof.retainedDigestBytes, frames.length * 32);
        await proof.replayTo(
          frames: Stream.fromIterable(copies()),
          append: (bytes) async {
            borrowed.add(bytes);
            output.addAll(bytes);
          },
          checkActive: () {},
        );
        expect(output, expected);
        expect(borrowed.every((part) => part.every((b) => b == 0)), isTrue);
      } finally {
        proof.close();
      }
      expect(proof.retainedDigestBytes, 0);
      // The replay borrows the key; closing cannot dispose another owner's key.
      expect(
        await ExperimentalStreamEncryption.encrypt(
          sodium: sodium,
          key: key,
          context: context,
          plaintext: Stream.value(Uint8List.fromList([1])),
        ).length,
        greaterThan(1),
      );
    },
  );

  test(
    'every first-pass truncation and altered frame refuses preparation',
    () async {
      for (var i = 0; i < frames.length; i++) {
        await expectLater(
          prepare(input: copies().take(i).toList()),
          throwsA(anything),
        );
        final changed = copies();
        changed[i][changed[i].length - 1] ^= 1;
        await expectLater(prepare(input: changed), throwsA(anything));
      }
      await expectLater(
        prepare(input: [...copies(), Uint8List.fromList(frames.last)]),
        throwsA(anything),
      );
    },
  );

  test('wrong key or context cannot prepare a replay', () async {
    final wrong = sodium.secureRandom(32);
    try {
      await expectLater(prepare(selectedKey: wrong), throwsA(anything));
    } finally {
      wrong.dispose();
    }
    await expectLater(
      prepare(aad: Uint8List.fromList([11])),
      throwsA(anything),
    );
  });

  test(
    'each changed replay frame is rejected before its plaintext is released',
    () async {
      for (var i = 0; i < frames.length; i++) {
        final proof = await prepare(), output = <int>[], changed = copies();
        changed[i][changed[i].length - 1] ^= 1;
        try {
          await expectLater(
            replay(proof, output, input: changed),
            throwsFormatException,
          );
          expect(output, expected.take(output.length).toList());
          if (i <= 1) expect(output, isEmpty);
        } finally {
          proof.close();
        }
      }
    },
  );

  test('reordered frames fail without substituted output', () async {
    final proof = await prepare(), output = <int>[], changed = copies();
    final first = changed[1];
    changed[1] = changed[2];
    changed[2] = first;
    try {
      await expectLater(
        replay(proof, output, input: changed),
        throwsFormatException,
      );
      expect(output, isEmpty);
    } finally {
      proof.close();
    }
  });

  test(
    'truncated and extra second-pass input never report completion',
    () async {
      for (final changed in [
        copies().take(frames.length - 1).toList(),
        [...copies(), Uint8List.fromList(frames.last)],
      ]) {
        final proof = await prepare(), output = <int>[];
        try {
          await expectLater(
            replay(proof, output, input: changed),
            throwsFormatException,
          );
          expect(output, expected.take(output.length).toList());
        } finally {
          proof.close();
        }
      }
    },
  );

  test(
    'mutating original arrays after preparation cannot change the witness',
    () async {
      final original = copies(),
          stable = copies(),
          proof = await prepare(input: original);
      for (final part in original) {
        part.fillRange(0, part.length, 0);
      }
      final output = <int>[];
      try {
        await replay(proof, output, input: stable);
        expect(output, expected);
      } finally {
        proof.close();
      }
    },
  );

  test('closed or explicitly revoked proof cannot release output after original disposal', () async {
    final closed = await prepare();
    closed.close();
    closed.close();
    expect(() => replay(closed, []), throwsStateError);
    final disposed = await prepare();
    key.dispose();
    originalDisposed = true;
    registered!();
    final output = <int>[];
    try {
      expect(() => replay(disposed, output), throwsStateError);
      expect(output, isEmpty);
    } finally {
      disposed.close();
    }
  });

  test(
    'sink failure clears borrowed bytes and proof cannot be retried',
    () async {
      final proof = await prepare();
      Uint8List? borrowed;
      try {
        await expectLater(
          proof.replayTo(
            frames: Stream.fromIterable(copies()),
            append: (bytes) async {
              borrowed = bytes;
              throw StateError('Controlled destination failure');
            },
            checkActive: () {},
          ),
          throwsStateError,
        );
        expect(borrowed!.every((b) => b == 0), isTrue);
        expect(() => replay(proof, []), throwsStateError);
      } finally {
        proof.close();
      }
    },
  );

  test(
    'revocation joins an in-flight borrowed append and prevents later output',
    () async {
      final proof = await prepare(),
          entered = Completer<void>(),
          release = Completer<void>();
      var appends = 0;
      Uint8List? borrowed;
      final task = proof.replayTo(
        frames: Stream.fromIterable(copies()),
        append: (bytes) async {
          appends++;
          borrowed = bytes;
          entered.complete();
          await release.future;
        },
        checkActive: () {},
      );
      final rejected = expectLater(task, throwsStateError);
      await entered.future;
      proof.close();
      release.complete();
      await rejected;
      expect(appends, 1);
      expect(borrowed!.every((b) => b == 0), isTrue);
    },
  );

  test('slow append applies source backpressure', () async {
    final proof = await prepare(),
        entered = Completer<void>(),
        release = Completer<void>();
    var reads = 0, appends = 0;
    Stream<Uint8List> input() async* {
      for (final part in copies()) {
        reads++;
        yield part;
      }
    }

    final task = proof.replayTo(
      frames: input(),
      append: (_) async {
        if (appends++ == 0) {
          entered.complete();
          await release.future;
        }
      },
      checkActive: () {},
    );
    await entered.future;
    final bounded = reads < frames.length;
    release.complete();
    await task;
    proof.close();
    expect(bounded, isTrue);
  });

  test('reentrant admission cannot start another replay', () async {
    final proof = await prepare(), output = <int>[];
    var tried = false;
    try {
      await proof.replayTo(
        frames: Stream.fromIterable(copies()),
        append: (bytes) async => output.addAll(bytes),
        checkActive: () {
          if (!tried) {
            tried = true;
            expect(() => replay(proof, []), throwsStateError);
          }
        },
      );
      expect(output, expected);
    } finally {
      proof.close();
    }
  });

  test('invalid context refuses before source subscription', () async {
    var reads = 0;
    Stream<Uint8List> input() async* {
      reads++;
      yield frames.first;
    }

    for (final aad in [
      Uint8List(0),
      Uint8List(ExperimentalStreamEncryption.maxContextBytes + 1),
    ]) {
      await expectLater(
        ExperimentalVerifiedStreamReplay.prepare(
          sodium: sodium,
          key: key,
          context: aad,
          frames: input(),
          checkActive: () {},
          registerKeyRevocation: (callback) => registered = callback,
        ),
        throwsArgumentError,
      );
    }
    expect(reads, 0);
  });

  test(
    'protected owned copy survives disposal of the original handle',
    () async {
      final proof = await prepare(), output = <int>[];
      key.dispose();
      originalDisposed = true;
      try {
        await replay(proof, output);
        expect(output, expected);
      } finally {
        proof.close();
      }
    },
  );

  test('registration can revoke immediately before any source read', () async {
    var reads = 0;
    Stream<Uint8List> input() async* {
      reads++;
      yield frames.first;
    }

    await expectLater(
      ExperimentalVerifiedStreamReplay.prepare(
        sodium: sodium,
        key: key,
        context: context,
        frames: input(),
        checkActive: () {},
        registerKeyRevocation: (callback) {
          registered = callback;
          callback!();
        },
      ),
      throwsStateError,
    );
    expect(reads, 0);
  });

  test(
    'failed preparation retains a cleanup-only owner when key disposal fails',
    () async {
      late FaultKey copy;
      final original = FaultKey(key)
        ..createCopy = () {
          copy = FaultKey(key.copy())..failClose = true;
          return copy;
        };
      Object? failure;
      Stream<Uint8List> broken() async* {
        throw StateError('Controlled input failure');
      }

      try {
        await ExperimentalVerifiedStreamReplay.prepare(
          sodium: sodium,
          key: original,
          context: context,
          frames: broken(),
          checkActive: () {},
          registerKeyRevocation: (callback) => registered = callback,
        );
      } catch (error) {
        failure = error;
      }
      expect(failure, isA<ExperimentalReplayCleanupRequired>());
      final retained = failure! as ExperimentalReplayCleanupRequired;
      expect(retained.cause, isA<StateError>());
      expect(copy.closes, 1);
      copy.failClose = false;
      retained.cleanup.close();
      retained.cleanup.close();
      expect(copy.closes, 2);
    },
  );

  test(
    'failed key close revokes replay and retries only exact cleanup',
    () async {
      late FaultKey copy;
      final original = FaultKey(key)
        ..createCopy = () {
          copy = FaultKey(key.copy());
          return copy;
        };
      final proof = await ExperimentalVerifiedStreamReplay.prepare(
        sodium: sodium,
        key: original,
        context: context,
        frames: Stream.fromIterable(copies()),
        checkActive: () {},
        registerKeyRevocation: (callback) => registered = callback,
      );
      copy.failClose = true;
      expect(proof.close, throwsStateError);
      expect(() => replay(proof, []), throwsStateError);
      expect(proof.retainedDigestBytes, 0);
      copy.failClose = false;
      proof.close();
      proof.close();
      expect(copy.closes, 2);
    },
  );

  test('revocation during first pass returns no reusable proof', () async {
    var active = true;
    Stream<Uint8List> input() async* {
      for (final part in copies()) {
        yield part;
        active = false;
      }
    }

    await expectLater(
      ExperimentalVerifiedStreamReplay.prepare(
        sodium: sodium,
        key: key,
        context: context,
        frames: input(),
        checkActive: () {
          if (!active) throw StateError('Controlled revocation');
        },
        registerKeyRevocation: (callback) => registered = callback,
      ),
      throwsStateError,
    );
  });

  test('multi-megabyte replay keeps only per-frame digest data', () async {
    const length = 8 * 1024 * 1024;
    Stream<Uint8List> input() async* {
      for (var seen = 0; seen < length; seen += 65536) {
        yield Uint8List(65536)..fillRange(0, 65536, 19);
      }
    }

    final encrypted = await ExperimentalStreamEncryption.encrypt(
      sodium: sodium,
      key: key,
      context: context,
      plaintext: input(),
    ).map(Uint8List.fromList).toList();
    final proof = await prepare(input: encrypted);
    try {
      expect(proof.retainedDigestBytes, encrypted.length * 32);
      expect(proof.retainedDigestBytes, lessThan(8192));
      var count = 0;
      await proof.replayTo(
        frames: Stream.fromIterable(encrypted),
        append: (bytes) async {
          expect(bytes.every((b) => b == 19), isTrue);
          count += bytes.length;
        },
        checkActive: () {},
      );
      expect(count, length);
    } finally {
      proof.close();
    }
  });
}
