import 'package:test/test.dart';
import 'package:vault_core/experimental_isolate_admission.dart';

void main() {
  test('cancellation keeps shared admission held until cleanup completes', () {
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
      first.releaseAfterCleanup();
    }
    final second = secondManager.acquire();
    try {
      first.releaseAfterCleanup(); // A stale release must not free the new lease.
      expect(second.isActive, isTrue);
      expect(firstManager.acquire, throwsStateError);
    } finally {
      second.releaseAfterCleanup();
    }
  });
}
