import 'dart:async';

import 'package:test/test.dart';
import 'package:vault_core/experimental_isolate_admission.dart';

void main() {
  test(
    'concurrent release calls share cleanup while admission stays closed',
    () async {
      final manager = ExperimentalIsolateAdmission();
      final lease = manager.acquire();
      final gate = Completer<void>();
      var calls = 0;
      final first = lease.releaseAfterCleanup(() {
        calls++;
        return gate.future;
      });
      final second = lease.releaseAfterCleanup(() {
        calls++;
        return Future.value();
      });
      expect(lease.isActive, isFalse);
      expect(manager.acquire, throwsStateError);
      expect(calls, 1);
      gate.complete();
      await Future.wait([first, second]);
      final next = manager.acquire();
      await next.releaseAfterCleanup(() async {});
    },
  );
  test(
    'cancellation keeps shared admission held until cleanup completes',
    () async {
      final firstManager = ExperimentalIsolateAdmission();
      final secondManager = ExperimentalIsolateAdmission();
      final first = firstManager.acquire();
      try {
        expect(first.isActive, isTrue);
        expect(secondManager.acquire, throwsStateError);
        first.cancel();
        expect(first.isActive, isFalse);
        expect(secondManager.acquire, throwsStateError);
      } finally {
        await first.releaseAfterCleanup(() async {});
      }
      final second = secondManager.acquire();
      try {
        await first.releaseAfterCleanup(
          () async {},
        ); // A stale release must not free the new lease.
        expect(second.isActive, isTrue);
        expect(firstManager.acquire, throwsStateError);
      } finally {
        await second.releaseAfterCleanup(() async {});
      }
    },
  );

  test(
    'failed cleanup keeps admission held until a successful retry',
    () async {
      final manager = ExperimentalIsolateAdmission();
      final lease = manager.acquire();
      lease.cancel();
      try {
        await expectLater(
          lease.releaseAfterCleanup(
            () async => throw StateError('cleanup failed'),
          ),
          throwsStateError,
        );
        expect(manager.acquire, throwsStateError);
      } finally {
        await lease.releaseAfterCleanup(() async {});
      }
      final next = manager.acquire();
      await next.releaseAfterCleanup(() async {});
    },
  );
}
