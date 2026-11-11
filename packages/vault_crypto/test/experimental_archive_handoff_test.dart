import 'dart:async';
import 'dart:typed_data';

import 'package:sodium/sodium_sumo.dart';
import 'package:test/test.dart';
import 'package:vault_crypto/experimental_archive_export.dart';
import 'package:vault_crypto/experimental_archive_handoff.dart';

import 'experimental_archive_export_test.dart' show Destination;
import 'support/catalog_archive_fixture.dart' show fixture;

final class ArchiveSource implements ExperimentalPublishedArchiveSource {
  ArchiveSource(this.bytes);
  final Uint8List bytes;
  int closes = 0, interrupts = 0;
  bool closed = false, failClose = false, failInterrupt = false;
  Stream<Uint8List> Function()? stream;
  Completer<void>? entered, allow;
  @override
  Stream<Uint8List> read() async* {
    entered?.complete();
    await allow?.future;
    if (closed) throw StateError('Generated source closed');
    if (stream != null) {
      yield* stream!();
      return;
    }
    for (var offset = 0; offset < bytes.length; offset += 71) {
      yield Uint8List.fromList(
        bytes.sublist(offset, (offset + 71).clamp(0, bytes.length)),
      );
    }
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    if (failInterrupt) throw StateError('Generated source interrupt failure');
    if (allow?.isCompleted == false) allow!.complete();
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Generated source close failure');
    closed = true;
  }
}

final class ArchiveTarget implements ExperimentalEncryptedArchiveTarget {
  final parts = <Uint8List>[];
  final previous = Uint8List.fromList([
    7,
    8,
    9,
  ]); // Older backup cannot be changed/deleted by this port.
  int appends = 0, closes = 0, interrupts = 0;
  bool finished = false,
      closed = false,
      failClose = false,
      failInterrupt = false,
      failFinish = false;
  String? corrupt;
  Completer<void>? entered, allow;
  Stream<Uint8List> Function()? stream;
  Uint8List get bytes => Uint8List.fromList(parts.expand((b) => b).toList());
  @override
  Future<void> append(Uint8List bytes) async {
    appends++;
    parts.add(Uint8List.fromList(bytes));
    if (entered?.isCompleted == false) entered!.complete();
    await allow?.future;
    if (closed) throw StateError('Generated target closed');
  }

  @override
  Future<void> finishWrites() async {
    if (failFinish) throw StateError('Generated flush failure');
    finished = true;
  }

  @override
  Stream<Uint8List> readback() async* {
    expect(finished, isTrue);
    if (stream != null) {
      yield* stream!();
      return;
    }
    var value = bytes;
    if (corrupt == 'changed') value[0] ^= 1;
    if (corrupt == 'truncated')
      value = Uint8List.fromList(value.sublist(0, value.length - 1));
    if (corrupt == 'trailing') value = Uint8List.fromList([...value, 0]);
    yield value;
  }

  @override
  Future<void> interrupt() async {
    interrupts++;
    if (failInterrupt) throw StateError('Generated target interrupt failure');
    if (allow?.isCompleted == false) allow!.complete();
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Generated target close failure');
    closed = true;
  }
}

void main() {
  late SodiumSumo sodium;
  late ArchiveSource source;
  late ArchiveTarget target;
  late ExperimentalExportReceipt receipt;
  ExperimentalArchiveHandoff? job;
  var current = true;
  setUpAll(() async => sodium = await SodiumSumoInit.init());
  setUp(() async {
    final generated = await fixture(sodium), destination = Destination();
    try {
      receipt = await ExperimentalArchiveExport(
        sodium: sodium,
        destination: destination,
        openArchive: () => Stream.fromIterable(generated.archive),
        cancelSource: () async {},
        releaseSource: () async {},
      ).start();
    } finally {
      generated.recovery.dispose();
    }
    source = ArchiveSource(destination.bytes);
    target = ArchiveTarget();
    current = true;
    job = null;
  });
  tearDown(() async {
    source.failClose = false;
    source.failInterrupt = false;
    target.failClose = false;
    target.failInterrupt = false;
    await job?.cancel();
  });
  ExperimentalArchiveHandoff create({void Function()? changed}) =>
      job = ExperimentalArchiveHandoff(
        sodium: sodium,
        source: source,
        target: target,
        expected: receipt,
        isCurrent: () => current,
        onChanged: changed,
      );
  Matcher failed({bool? attempted, bool? verified, bool cleanup = false}) =>
      isA<ExperimentalArchiveHandoffFailure>()
          .having((e) => e.cleanupRequired, 'cleanup', cleanup)
          .having(
            (e) => attempted == null || e.writeAttempted == attempted,
            'write state',
            true,
          )
          .having(
            (e) => verified == null || e.readbackVerified == verified,
            'readback state',
            true,
          );

  test('copies only ciphertext, verifies exact independent readback and joins both closes', () async {
    final original = Uint8List.fromList(source.bytes), handoff = create();
    final result = await handoff.start();
    expect(result.bytes, receipt.bytes);
    expect(result.digest, receipt.digest);
    expect(target.bytes, original);
    expect(source.bytes, original);
    expect(target.previous, [7, 8, 9]);
    expect(source.closed, isTrue);
    expect(target.closed, isTrue);
    expect(handoff.phase, ExperimentalArchiveHandoffPhase.complete);
    expect(handoff.isBusy, isFalse);
    result.digest[0] ^= 1;
    expect(result.digest, receipt.digest);
  });
  for (final corrupt in ['changed', 'truncated', 'trailing']) {
    test(
      'external $corrupt readback refuses receipt and preserves source/older backup',
      () async {
        target.corrupt = corrupt;
        final original = Uint8List.fromList(source.bytes);
        await expectLater(
          create().start(),
          throwsA(failed(attempted: true, verified: false)),
        );
        expect(source.bytes, original);
        expect(target.previous, [7, 8, 9]);
        expect(source.closed, isTrue);
        expect(target.closed, isTrue);
      },
    );
  }
  test(
    'changed private source refuses before flushing and keeps both files',
    () async {
      source.bytes[0] ^= 1;
      await expectLater(
        create().start(),
        throwsA(failed(attempted: true, verified: false)),
      );
      expect(target.finished, isFalse);
      expect(target.bytes, isNotEmpty);
      expect(target.previous, [7, 8, 9]);
    },
  );
  for (final kind in ['empty', 'oversized', 'too-long']) {
    test('$kind source is bounded before external append', () async {
      source.stream = () => Stream.value(
        Uint8List(
          kind == 'empty'
              ? 0
              : kind == 'oversized'
              ? 65537
              : receipt.bytes + 1,
        ),
      );
      await expectLater(
        create().start(),
        throwsA(failed(attempted: false, verified: false)),
      );
      expect(target.appends, 0);
      expect(target.previous, [7, 8, 9]);
    });
  }
  test('flush failure never reads back or reports completion', () async {
    target.failFinish = true;
    await expectLater(
      create().start(),
      throwsA(failed(attempted: true, verified: false)),
    );
    expect(target.finished, isFalse);
    expect(source.closed, isTrue);
    expect(target.closed, isTrue);
  });
  test('failed destination close retains source until explicit cleanup retry without copying again', () async {
    target.failClose = true;
    final handoff = create();
    await expectLater(
      handoff.start(),
      throwsA(failed(attempted: true, verified: true, cleanup: true)),
    );
    expect(handoff.isBusy, isTrue);
    expect(source.closes, 0);
    final count = target.appends;
    target.failClose = false;
    await handoff.cancel();
    expect(source.closed, isTrue);
    expect(target.closed, isTrue);
    expect(target.appends, count);
    expect(handoff.isBusy, isFalse);
  });
  test(
    'failed source close retains exact owner after destination already joined',
    () async {
      source.failClose = true;
      final handoff = create();
      await expectLater(
        handoff.start(),
        throwsA(failed(verified: true, cleanup: true)),
      );
      expect(target.closed, isTrue);
      final count = target.closes;
      source.failClose = false;
      await handoff.cancel();
      expect(target.closes, count);
      expect(source.closed, isTrue);
    },
  );
  test(
    'held copy cancellation interrupts before joining and never rewrites',
    () async {
      target.entered = Completer<void>();
      target.allow = Completer<void>();
      final handoff = create(), running = handoff.start();
      final rejected = expectLater(
        running,
        throwsA(failed(attempted: true, verified: false)),
      );
      await target.entered!.future;
      await handoff.cancel();
      await rejected;
      expect(target.closed, isTrue);
      expect(source.closed, isTrue);
      expect(target.appends, 1);
    },
  );
  test(
    'failed interrupt retains cleanup and cannot release source until retry',
    () async {
      target.corrupt = 'changed';
      target.failInterrupt = true;
      final handoff = create();
      await expectLater(handoff.start(), throwsA(failed(cleanup: true)));
      expect(handoff.isBusy, isTrue);
      expect(source.closes, 0);
      target.failInterrupt = false;
      await handoff.cancel();
      expect(handoff.isBusy, isFalse);
      expect(source.closed, isTrue);
    },
  );
  test(
    'held source cancellation signals before stream cancellation joins',
    () async {
      source.entered = Completer<void>();
      source.allow = Completer<void>();
      final handoff = create(), running = handoff.start();
      final rejected = expectLater(running, throwsA(failed(attempted: false)));
      await source.entered!.future;
      await handoff.cancel();
      await rejected;
      expect(source.interrupts, greaterThan(0));
      expect(source.closed, isTrue);
      expect(target.appends, 0);
    },
  );
  test('revocation at final observer refuses stale success and preserves verified-file state', () async {
    final handoff = create(
      changed: () {
        if (job?.phase == ExperimentalArchiveHandoffPhase.complete)
          current = false;
      },
    );
    await expectLater(
      handoff.start(),
      throwsA(failed(attempted: true, verified: true)),
    );
    expect(target.bytes, source.bytes);
    expect(target.previous, [7, 8, 9]);
  });
  test('observer failures cannot defeat complete handoff/cleanup', () async {
    expect(
      (await create(
        changed: () => throw StateError('Generated observer'),
      ).start()).digest,
      receipt.digest,
    );
    expect(source.closed, isTrue);
    expect(target.closed, isTrue);
  });
}
