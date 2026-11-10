import 'dart:async';
import 'dart:typed_data';

import 'package:test/test.dart';
import 'package:vault_crypto/experimental_archive_acquisition.dart';

import 'experimental_wallet_export_test.dart' show OwnedDestination;

void main() {
  test(
    'create success preserves one exact destination and independent readback',
    () async {
      final owner = OwnedDestination();
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          registerOwner(owner);
          return owner;
        },
      );
      await proxy.acquire();
      await proxy.append(Uint8List.fromList([1, 2, 3]));
      await proxy.finishWrites();
      expect(await proxy.openRead().expand((b) => b).toList(), [1, 2, 3]);
      await proxy.publish();
      await proxy.release();
      expect(owner.file.publications, 1);
      expect(owner.file.released, isTrue);
      expect(() => proxy.acquire(), throwsStateError);
    },
  );

  test(
    'cancel before producer creation cannot allocate or fabricate an owner',
    () async {
      var creates = 0;
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          creates++;
          throw StateError('Must not execute');
        },
      );
      await proxy.interrupt();
      await proxy.abort();
      await proxy.release();
      await expectLater(proxy.acquire(), throwsStateError);
      expect(creates, 0);
    },
  );

  test(
    'creation failure without allocation has no unknown cleanup authority',
    () async {
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          throw StateError('Generated preallocation failure');
        },
      );
      await expectLater(proxy.acquire(), throwsStateError);
      await proxy.interrupt();
      await proxy.abort();
      await proxy.release();
    },
  );

  test(
    'interruption joins creation after closing the early registered owner',
    () async {
      final owner = OwnedDestination()..allowCreation = Completer<void>();
      final registered = Completer<void>(), reply = Completer<void>();
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          registerOwner(owner);
          registered.complete();
          await owner.allowCreation!.future;
          await reply.future;
          return owner;
        },
      );
      final acquiring = expectLater(proxy.acquire(), throwsStateError);
      await registered.future;
      var settled = false;
      final interruption = proxy.interrupt().then((_) => settled = true);
      await owner.allowCreation!.future;
      expect(owner.cancellations, 1);
      expect(settled, isFalse, reason: 'Creation reply must be joined');
      reply.complete();
      await interruption;
      await acquiring;
      await proxy.abort();
      await proxy.release();
    },
  );

  test(
    'owner registered late after cancellation is still joined and interrupted',
    () async {
      // Deliberately delayed allocation models a faulty/late adapter callback.
      final owner = OwnedDestination(), allow = Completer<void>();
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          await allow.future;
          registerOwner(owner);
          return owner;
        },
      );
      final acquiring = expectLater(proxy.acquire(), throwsStateError);
      final interruption = proxy.interrupt();
      allow.complete();
      await interruption;
      await acquiring;
      expect(owner.cancellations, 1);
      await proxy.abort();
      await proxy.release();
    },
  );

  test(
    'failed interruption retries the same owner before cleanup can proceed',
    () async {
      final owner = OwnedDestination()..file.fail = 'interrupt';
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          registerOwner(owner);
          return owner;
        },
      );
      await proxy.acquire();
      await expectLater(proxy.interrupt(), throwsStateError);
      expect(owner.file.released, isFalse);
      owner.file.fail = null;
      await proxy.interrupt();
      await proxy.abort();
      await proxy.release();
      expect(owner.cancellations, 2);
    },
  );

  test('unregistered or duplicate owner retains admission and never guesses cleanup', () async {
    for (final duplicate in [false, true]) {
      final known = OwnedDestination(), foreign = OwnedDestination();
      final proxy = ExperimentalAcquiredArchiveDestination(
        isCurrent: () => true,
        create: ({required isCurrent, required registerOwner}) async {
          registerOwner(known);
          if (duplicate) registerOwner(foreign);
          return foreign;
        },
      );
      await expectLater(proxy.acquire(), throwsStateError);
      await expectLater(proxy.interrupt(), throwsStateError);
      await expectLater(proxy.abort(), throwsStateError);
      await expectLater(proxy.release(), throwsStateError);
      expect(known.cancellations, 1);
      expect(known.file.released, isFalse);
      expect(foreign.file.released, isFalse);
    }
  });
}
