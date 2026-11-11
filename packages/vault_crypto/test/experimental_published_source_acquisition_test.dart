import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_archive_handoff.dart';
import 'package:vault_crypto/experimental_published_source_acquisition.dart';

class Source implements ExperimentalPublishedArchiveSource {
  int stops = 0, closes = 0;
  bool failInterrupt = false, failClose = false;
  Completer<void>? allowStop, stopping;
  @override
  Stream<Uint8List> read() async* {
    yield Uint8List.fromList([7, 8, 9]);
  }

  @override
  Future<void> interrupt() async {
    stops++;
    if (stopping?.isCompleted == false) stopping!.complete();
    await allowStop?.future;
    if (failInterrupt) throw StateError('Generated source interrupt failure');
  }

  @override
  Future<void> close() async {
    closes++;
    if (failClose) throw StateError('Generated source close failure');
  }
}

final class EqualSource extends Source {
  @override
  bool operator ==(Object other) => other is Source;
  @override
  int get hashCode => 0;
}

void main() {
  late Source source;
  ExperimentalAcquiredPublishedSource? acquired;
  var current = true;
  setUp(() {
    source = Source();
    acquired = null;
    current = true;
  });
  tearDown(() async {
    source.failClose = false;
    source.failInterrupt = false;
    if (source.allowStop?.isCompleted == false) source.allowStop!.complete();
    try {
      await acquired?.close();
    } catch (_) {
      /* Deliberate permanent factory-contract failure retains admission. */
    }
  });
  ExperimentalAcquiredPublishedSource create({
    ExperimentalPublishedArchiveSourceFactory? factory,
  }) => acquired = ExperimentalAcquiredPublishedSource(
    isCurrent: () => current,
    create:
        factory ??
        ({required isCurrent, required registerOwner}) async {
          registerOwner(source);
          expect(isCurrent(), isTrue);
          return source;
        },
  );

  test(
    'registered exact source acquires, streams and releases without deletion',
    () async {
      final job = create();
      await job.acquire();
      expect((await job.read().toList()).single, [7, 8, 9]);
      await job.close();
      await job.close();
      expect(source.stops, 1);
      expect(source.closes, 1);
      expect(job.isClosed, isTrue);
    },
  );
  test(
    'interrupt requests known open before joining held acquisition',
    () async {
      final opening = Completer<void>(), released = Completer<void>();
      final job = create(
        factory: ({required isCurrent, required registerOwner}) async {
          registerOwner(source);
          opening.complete();
          await released.future;
          return source;
        },
      );
      final pending = job.acquire();
      expect(() => job.acquire(), throwsStateError);
      final rejected = expectLater(pending, throwsStateError);
      await opening.future;
      final closing = job.close();
      await Future<void>.delayed(Duration.zero);
      expect(source.stops, 1);
      expect(source.closes, 0);
      released.complete();
      await rejected;
      await closing;
      expect(job.isClosed, isTrue);
    },
  );
  test(
    'late registered owner is interrupted and joined after early cancellation',
    () async {
      final opening = Completer<void>(), released = Completer<void>();
      final job = create(
        factory: ({required isCurrent, required registerOwner}) async {
          opening.complete();
          await released.future;
          registerOwner(source);
          return source;
        },
      );
      final pending = job.acquire(),
          rejected = expectLater(job.read().toList(), throwsStateError);
      final failed = expectLater(pending, throwsStateError);
      await opening.future;
      final closing = job.close();
      released.complete();
      await failed;
      await rejected;
      await closing;
      expect(source.stops, 1);
      expect(source.closes, 1);
    },
  );
  test(
    'factory throws after registration but known owner still closes',
    () async {
      final job = create(
        factory: ({required isCurrent, required registerOwner}) async {
          registerOwner(source);
          throw StateError('Generated create failure');
        },
      );
      await expectLater(job.acquire(), throwsStateError);
      await job.close();
      expect(source.stops, 1);
      expect(source.closes, 1);
    },
  );
  test('unregistered returned owner remains retained and interrupted, no false release', () async {
    final job = create(
      factory: ({required isCurrent, required registerOwner}) async => source,
    );
    await expectLater(job.acquire(), throwsStateError);
    await expectLater(job.close(), throwsStateError);
    expect(source.stops, 1);
    expect(source.closes, 0);
    expect(job.isClosed, isFalse);
  });
  test(
    'mismatched distinct owners both stop even with custom equality',
    () async {
      source = EqualSource();
      final unexpected = EqualSource();
      final job = create(
        factory: ({required isCurrent, required registerOwner}) async {
          registerOwner(source);
          return unexpected;
        },
      );
      await expectLater(job.acquire(), throwsStateError);
      await expectLater(job.close(), throwsStateError);
      expect(source.stops, 1);
      expect(unexpected.stops, 1);
      expect(job.isClosed, isFalse);
    },
  );
  test('duplicate registration keeps distinct known owner and signals both before joining', () async {
    source = EqualSource();
    source.allowStop = Completer<void>();
    source.stopping = Completer<void>();
    final extra = EqualSource()..stopping = Completer<void>();
    final job = create(
      factory: ({required isCurrent, required registerOwner}) async {
        registerOwner(source);
        registerOwner(extra);
        return source;
      },
    );
    await expectLater(job.acquire(), throwsStateError);
    final closing = job.close(),
        failed = expectLater(closing, throwsStateError);
    await source.stopping!.future;
    await extra.stopping!.future;
    source.allowStop!.complete();
    await failed;
    expect(extra.stops, 1);
    expect(job.isClosed, isFalse);
  });
  test(
    'failed interrupt retains owner for explicit exact cleanup retry',
    () async {
      final job = create();
      await job.acquire();
      source.failInterrupt = true;
      await expectLater(job.close(), throwsStateError);
      expect(source.closes, 0);
      expect(job.isClosed, isFalse);
      source.failInterrupt = false;
      await job.close();
      expect(source.stops, 2);
      expect(source.closes, 1);
    },
  );
  test(
    'failed close retries close only after successful joined interruption',
    () async {
      final job = create();
      await job.acquire();
      source.failClose = true;
      await expectLater(job.close(), throwsStateError);
      expect(job.isClosed, isFalse);
      source.failClose = false;
      await job.close();
      expect(source.stops, 1);
      expect(source.closes, 2);
    },
  );
  test('revoked before acquire never invokes factory', () async {
    var called = false;
    final job = create(
      factory: ({required isCurrent, required registerOwner}) async {
        called = true;
        registerOwner(source);
        return source;
      },
    );
    current = false;
    await expectLater(job.acquire(), throwsStateError);
    await job.close();
    expect(called, isFalse);
  });
  test('queued stream and EOF cannot survive caller revocation', () async {
    final job = create();
    await job.acquire();
    final iterator = StreamIterator(job.read());
    expect(await iterator.moveNext(), isTrue);
    current = false;
    await expectLater(iterator.moveNext(), throwsStateError);
    await iterator.cancel();
    await job.close();
  });
}
