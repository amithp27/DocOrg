import 'package:test/test.dart';
import 'package:vault_core/vault_core.dart';

void main() {
  test(
    'late decrypt result cannot publish after lock, even after reopening',
    () async {
      final epoch = OperationEpoch();
      final old = epoch.capture();
      final completion = Future<void>.delayed(Duration.zero);
      epoch.invalidate(); // Lock.
      epoch.invalidate(); // A later session must not revive old tickets.
      await completion;
      expect(epoch.accepts(old), isFalse);
      expect(epoch.accepts(epoch.capture()), isTrue);
    },
  );

  test('another workflow cannot borrow a valid ticket', () {
    final left = OperationEpoch();
    final right = OperationEpoch();
    expect(right.accepts(left.capture()), isFalse);
  });

  test('invalidation revokes all concurrent operations, not just the last', () {
    final epoch = OperationEpoch();
    final tickets = List.generate(8, (_) => epoch.capture());
    expect(tickets.every(epoch.accepts), isTrue);
    epoch.invalidate();
    expect(tickets.any(epoch.accepts), isFalse);
  });
}
