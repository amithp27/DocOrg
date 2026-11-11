import 'package:test/test.dart';
import 'package:vault_crypto/experimental_session_cleanup.dart';

void main() {
  test('overlapping registrations revoke and release both children without losing either owner', () {
    var roots = 0, first = 0, second = 0;
    final owner = ExperimentalSessionCleanup(disposeRoot: () => roots++);
    owner.register(() => first++);
    expect(() => owner.register(() => second++), throwsStateError);
    expect(first, 1);
    expect(second, 1);
    expect(roots, 1);
    expect(owner.checkActive, throwsStateError);
    owner.revoke();
    expect(first, 1);
    expect(second, 1);
    expect(roots, 1);
  });
  test('successful completion cannot clear a previously failed release', () {
    var fail = true, calls = 0;
    final owner = ExperimentalSessionCleanup(disposeRoot: () {});
    owner.register(() {
      calls++;
      if (fail) throw StateError('Generated failure');
    });
    expect(() => owner.finishOperation(completed: false), throwsStateError);
    expect(() => owner.finishOperation(completed: true), throwsStateError);
    expect(owner.cleanupRequired, isTrue);
    fail = false;
    owner.revoke();
    expect(calls, 3);
  });
  test('successful operation detaches child without destroying a transferred candidate', () {
    var root = 0, child = 0;
    final owner = ExperimentalSessionCleanup(disposeRoot: () => root++);
    owner.register(() => child++);
    owner.finishOperation(completed: true);
    owner.checkActive();
    owner.revoke();
    expect(child, 0);
    expect(root, 1);
  });
  test('failed operation releases child but leaves root usable after successful cleanup', () {
    var root = 0, child = 0;
    final owner = ExperimentalSessionCleanup(disposeRoot: () => root++);
    owner.register(() => child++);
    owner.finishOperation(completed: false);
    owner.checkActive();
    expect(child, 1);
    expect(root, 0);
    owner.revoke();
    expect(child, 1);
    expect(root, 1);
  });
  test('failed child survives unregister and prevents operation admission until revoked cleanup joins', () {
    var root = 0, calls = 0, fail = true;
    final owner = ExperimentalSessionCleanup(disposeRoot: () => root++);
    owner.register(() {
      calls++;
      if (fail) throw StateError('Generated disposal failure');
    });
    expect(() => owner.finishOperation(completed: false), throwsStateError);
    owner.register(null);
    expect(owner.cleanupRequired, isTrue);
    expect(owner.checkActive, throwsStateError);
    expect(owner.revoke, throwsStateError);
    expect(root, 1);
    fail = false;
    owner.revoke();
    owner.revoke();
    expect(calls, 3);
    expect(root, 1);
    expect(owner.cleanupRequired, isFalse);
    expect(owner.checkActive, throwsStateError);
  });
  test('failed root disposal retries while successful child disposal is never repeated', () {
    var roots = 0, children = 0;
    final owner = ExperimentalSessionCleanup(
      disposeRoot: () {
        roots++;
        if (roots == 1) throw StateError('Generated root failure');
      },
    );
    owner.register(() => children++);
    expect(owner.revoke, throwsStateError);
    expect(owner.cleanupRequired, isTrue);
    owner.revoke();
    owner.revoke();
    expect(roots, 2);
    expect(children, 1);
    expect(owner.cleanupRequired, isFalse);
  });
  test(
    'independent root and child failures are both attempted and retained',
    () {
      var roots = 0, children = 0, failRoot = true, failChild = true;
      final owner = ExperimentalSessionCleanup(
        disposeRoot: () {
          roots++;
          if (failRoot) throw StateError('Generated root failure');
        },
      );
      owner.register(() {
        children++;
        if (failChild) throw StateError('Generated child failure');
      });
      expect(owner.revoke, throwsStateError);
      expect(roots, 1);
      expect(children, 1);
      failRoot = false;
      expect(owner.revoke, throwsStateError);
      expect(roots, 2);
      expect(children, 2);
      failChild = false;
      owner.revoke();
      expect(roots, 2);
      expect(children, 3);
    },
  );
  test('late child after revocation is released synchronously without root redisposal', () {
    var roots = 0, children = 0;
    final owner = ExperimentalSessionCleanup(disposeRoot: () => roots++);
    owner.revoke();
    owner.register(() => children++);
    expect(children, 1);
    expect(roots, 1);
    expect(owner.checkActive, throwsStateError);
  });
  test('multiple failed late children remain reachable without overwriting earlier owners', () {
    var fail = true, first = 0, second = 0;
    final owner = ExperimentalSessionCleanup(disposeRoot: () {});
    owner.revoke();
    expect(
      () => owner.register(() {
        first++;
        if (fail) throw StateError('First');
      }),
      throwsStateError,
    );
    expect(
      () => owner.register(() {
        second++;
        if (fail) throw StateError('Second');
      }),
      throwsStateError,
    );
    owner.register(null);
    fail = false;
    owner.revoke();
    expect(first, 3);
    expect(second, 2);
    expect(owner.cleanupRequired, isFalse);
  });
  test(
    'reentrant late registration is retained for another joined cleanup pass',
    () {
      var roots = 0, late = 0;
      final owner = ExperimentalSessionCleanup(disposeRoot: () => roots++);
      owner.register(() => owner.register(() => late++));
      expect(owner.revoke, throwsStateError);
      expect(late, 0);
      expect(owner.cleanupRequired, isTrue);
      owner.revoke();
      expect(late, 1);
      expect(roots, 1);
    },
  );
  test(
    'reentrant revoke cannot recursively dispose root or successful child',
    () {
      var roots = 0, children = 0;
      final owner = ExperimentalSessionCleanup(disposeRoot: () => roots++);
      owner.register(() {
        children++;
        owner.revoke();
      });
      owner.revoke();
      owner.revoke();
      expect(children, 1);
      expect(roots, 1);
    },
  );
}
