import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_original_document_copy.dart';

final class Source implements ExperimentalOriginalDocumentSource {
  final data = Uint8List.fromList(List.generate(100003, (i) => i % 251));
  final borrowed = <Uint8List>[];
  int? declared;
  int uses = 0, closes = 0, interrupts = 0;
  bool revoked = false, failClose = false, failInterrupt = false;
  bool failReplay = false, truncate = false, extra = false;
  Completer<void>? entered, allow;
  @override
  int get plaintextBytes => declared ?? data.length;
  @override
  Future<void> replay(Future<void> Function(Uint8List) append) async {
    if (++uses != 1) throw StateError('Generated replay already used');
    entered?.complete();
    await allow?.future;
    if (revoked) throw StateError('Generated source revoked');
    final length = data.length - (truncate ? 1 : 0);
    for (var offset = 0; offset < length; offset += 8192) {
      final part = Uint8List.fromList(
        data.sublist(offset, (offset + 8192).clamp(0, length)),
      );
      borrowed.add(part);
      try {
        await append(part);
      } finally {
        part.fillRange(0, part.length, 0);
      }
      if (failReplay)
        throw StateError('Generated replay error after authentic prefix');
    }
    if (extra) await append(Uint8List(1));
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    revoked = true;
    if (failInterrupt)
      throw StateError('Generated source interruption failure');
    if (allow?.isCompleted == false) allow!.complete();
  }

  @override
  Future<void> close() async {
    closes++;
    revoked = true;
    if (failClose) throw StateError('Generated source close failure');
  }
}

final class Target implements ExperimentalOriginalDocumentTarget {
  final parts = <Uint8List>[],
      borrowed = <Uint8List>[],
      returned = <Uint8List>[];
  final previous = Uint8List.fromList([3, 5, 7]);
  int opens = 0, closes = 0, interrupts = 0, writes = 0;
  int? expected;
  bool revoked = false,
      finished = false,
      failClose = false,
      failInterrupt = false;
  String? fail, corrupt, hold;
  Completer<void>? entered, allow;
  void Function()? afterClose;
  Uint8List get bytes => Uint8List.fromList(parts.expand((b) => b).toList());
  Future<void> stage(String name) async {
    if (hold == name) {
      entered?.complete();
      await allow?.future;
    }
    if (revoked || fail == name)
      throw StateError('Generated target $name failure');
  }

  @override
  Future<void> begin(int length) async {
    opens++;
    expected = length;
    await stage('begin');
  }

  @override
  Future<void> append(Uint8List part) async {
    borrowed.add(part);
    writes++;
    parts.add(Uint8List.fromList(part));
    await stage('append');
  }

  @override
  Future<void> finishWrites() async {
    await stage('finish');
    finished = true;
  }

  @override
  Future<void> readback(Future<void> Function(Uint8List) consume) async {
    expect(finished, isTrue);
    await stage('readback');
    var actual = bytes;
    if (corrupt == 'changed') actual[0] ^= 1;
    if (corrupt == 'truncated')
      actual = Uint8List.fromList(actual.sublist(0, actual.length - 1));
    if (corrupt == 'trailing') actual = Uint8List.fromList([...actual, 0]);
    if (corrupt == 'empty' || corrupt == 'oversized') {
      final part = Uint8List(corrupt == 'empty' ? 0 : 65537);
      returned.add(part);
      await consume(part);
      return;
    }
    for (var offset = 0; offset < actual.length; offset += 8192) {
      final part = Uint8List.fromList(
        actual.sublist(offset, (offset + 8192).clamp(0, actual.length)),
      );
      returned.add(part);
      await consume(part);
    }
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    revoked = true;
    if (failInterrupt)
      throw StateError('Generated target interruption failure');
    if (allow?.isCompleted == false) allow!.complete();
  }

  @override
  Future<void> close() async {
    closes++;
    revoked = true;
    if (failClose) throw StateError('Generated target close failure');
    afterClose?.call();
  }
}

void main() {
  late SodiumSumo sodium;
  late Source source;
  late Target target;
  late ExperimentalOriginalDocumentCopy copy;
  late bool current;
  void Function()? observer;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() {
    source = Source();
    target = Target();
    current = true;
    observer = null;
    copy = ExperimentalOriginalDocumentCopy(
      sodium: sodium,
      source: source,
      target: target,
      isCurrent: () => current,
      onChanged: () => observer?.call(),
    );
  });
  Matcher failure({bool? written, bool? verified, bool? cleanup}) =>
      isA<ExperimentalOriginalCopyFailure>()
          .having(
            (e) => e.writeAttempted,
            'write attempted',
            written ?? anything,
          )
          .having(
            (e) => e.readbackVerified,
            'readback verified',
            verified ?? anything,
          )
          .having(
            (e) => e.cleanupRequired,
            'cleanup required',
            cleanup ?? anything,
          );
  void cleared() {
    for (final part in [
      ...source.borrowed,
      ...target.borrowed,
      ...target.returned,
    ])
      expect(part.every((b) => b == 0), isTrue);
    expect(target.previous, [3, 5, 7]);
  }

  test('exact original copy verifies independent readback and clears borrowed buffers', () async {
    final result = await copy.start();
    expect(result.bytes, source.data.length);
    expect(target.bytes, source.data);
    expect(target.expected, source.data.length);
    expect(copy.phase, ExperimentalOriginalCopyPhase.complete);
    expect(source.closes, 1);
    expect(target.closes, 1);
    expect(copy.start, throwsStateError);
    await copy.cancel();
    cleared();
  });
  test(
    'stale action refuses before opening target and still releases both owners',
    () async {
      current = false;
      await expectLater(
        copy.start(),
        throwsA(failure(written: false, cleanup: false)),
      );
      expect(target.opens, 0);
      expect(source.uses, 0);
      expect(source.closes, 1);
      expect(target.closes, 1);
    },
  );
  for (final length in [0, -1, ExperimentalOriginalDocumentCopy.maxBytes + 1]) {
    test(
      'invalid prepared length $length refuses before destination open',
      () async {
        source.declared = length;
        await expectLater(
          copy.start(),
          throwsA(failure(written: false, cleanup: false)),
        );
        expect(target.opens, 0);
        expect(source.closes, 1);
        expect(target.closes, 1);
      },
    );
  }
  for (final stage in ['begin', 'append', 'finish', 'readback']) {
    test(
      '$stage failure keeps partial target and never reports completion',
      () async {
        target.fail = stage;
        await expectLater(
          copy.start(),
          throwsA(failure(written: true, verified: false, cleanup: false)),
        );
        expect(copy.phase, ExperimentalOriginalCopyPhase.failed);
        expect(source.closes, 1);
        expect(target.closes, 1);
        cleared();
      },
    );
  }
  for (final corrupt in [
    'changed',
    'truncated',
    'trailing',
    'empty',
    'oversized',
  ]) {
    test(
      '$corrupt independent readback is refused and buffers are cleared',
      () async {
        target.corrupt = corrupt;
        await expectLater(
          copy.start(),
          throwsA(failure(written: true, verified: false, cleanup: false)),
        );
        expect(target.bytes, source.data);
        cleared();
      },
    );
  }
  for (final kind in ['failure', 'truncated', 'extra']) {
    test(
      '$kind replay cannot finish or hide an authentic partial copy',
      () async {
        source.failReplay = kind == 'failure';
        source.truncate = kind == 'truncated';
        source.extra = kind == 'extra';
        await expectLater(
          copy.start(),
          throwsA(failure(written: true, verified: false, cleanup: false)),
        );
        expect(target.parts, isNotEmpty);
        expect(target.finished, isFalse);
        cleared();
      },
    );
  }
  for (final stage in ['begin', 'append', 'finish', 'readback', 'source']) {
    test(
      'cancel during held $stage joins exact owners and clears late buffers',
      () async {
        final entered = Completer<void>(), allow = Completer<void>();
        if (stage == 'source') {
          source.entered = entered;
          source.allow = allow;
        } else {
          target.hold = stage;
          target.entered = entered;
          target.allow = allow;
        }
        final result = copy.start();
        final rejected = expectLater(
          result,
          throwsA(failure(written: true, cleanup: false)),
        );
        await entered.future;
        await copy.cancel();
        await rejected;
        expect(copy.phase, ExperimentalOriginalCopyPhase.cancelled);
        expect(source.closes, 1);
        expect(target.closes, 1);
        cleared();
      },
    );
  }
  test(
    'cancel before start closes both owners without an external write',
    () async {
      await copy.cancel();
      expect(copy.start, throwsStateError);
      expect(target.opens, 0);
      expect(source.closes, 1);
      expect(target.closes, 1);
      await copy.cancel();
      expect(target.closes, 1);
    },
  );
  test('failed interrupt of held IO retains retry without deadlocking cancellation', () async {
    source.entered = Completer<void>();
    source.allow = Completer<void>();
    source.failInterrupt = true;
    final operation = copy.start();
    final rejected = expectLater(
      operation,
      throwsA(failure(written: true, cleanup: false)),
    );
    await source.entered!.future;
    await expectLater(
      copy.cancel().timeout(const Duration(seconds: 2)),
      throwsA(failure(cleanup: true)),
    );
    expect(copy.isBusy, isTrue);
    expect(copy.phase, ExperimentalOriginalCopyPhase.cleanupRequired);
    source.failInterrupt = false;
    await copy.retryCleanup();
    await rejected;
    expect(copy.isBusy, isFalse);
    expect(source.closes, 1);
    expect(target.closes, 1);
    cleared();
  });
  test(
    'both failed closes stay owned and retry only failed release work',
    () async {
      source.failClose = true;
      target.failClose = true;
      await expectLater(
        copy.start(),
        throwsA(failure(written: true, verified: true, cleanup: true)),
      );
      expect(source.closes, 1);
      expect(target.closes, 1);
      cleared();
      source.failClose = false;
      await expectLater(copy.retryCleanup(), throwsA(failure(cleanup: true)));
      expect(source.closes, 2);
      expect(target.closes, 2);
      target.failClose = false;
      await copy.retryCleanup();
      expect(source.closes, 2);
      expect(target.closes, 3);
      expect(copy.phase, ExperimentalOriginalCopyPhase.failed);
      expect(copy.start, throwsStateError);
    },
  );
  test(
    'failed interruption still independently closes keys and destination',
    () async {
      source.failInterrupt = true;
      target.failInterrupt = true;
      target.fail = 'append';
      await expectLater(copy.start(), throwsA(failure(cleanup: true)));
      expect(source.closes, 1);
      expect(target.closes, 1);
      source.failInterrupt = false;
      target.failInterrupt = false;
      await copy.retryCleanup();
      expect(source.closes, 1);
      expect(target.closes, 1);
      expect(source.interrupts, 2);
      expect(target.interrupts, 2);
      cleared();
    },
  );
  test(
    'revocation during close refuses a verified copy completion receipt',
    () async {
      target.afterClose = () => current = false;
      await expectLater(
        copy.start(),
        throwsA(failure(written: true, verified: true, cleanup: false)),
      );
      expect(copy.phase, ExperimentalOriginalCopyPhase.failed);
      cleared();
    },
  );
  test('throwing and reentrant observers cannot duplicate start or prevent cleanup', () async {
    var checked = false;
    observer = () {
      if (!checked) {
        checked = true;
        expect(copy.start, throwsStateError);
      }
      throw StateError('Generated observer');
    };
    await copy.start();
    expect(source.uses, 1);
    expect(source.closes, 1);
    expect(target.closes, 1);
    cleared();
  });
  test('reentrant cancellation at completion refuses the receipt', () async {
    Future<void>? cancelled;
    observer = () {
      if (copy.phase == ExperimentalOriginalCopyPhase.complete)
        cancelled = copy.cancel();
    };
    await expectLater(
      copy.start(),
      throwsA(failure(written: true, verified: true, cleanup: false)),
    );
    await cancelled;
    expect(copy.phase, ExperimentalOriginalCopyPhase.cancelled);
    cleared();
  });
}
