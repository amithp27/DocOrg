import dev.docorg.docorg.source.ExperimentalDetachedSourceCleanup;
import dev.docorg.docorg.storage.ExperimentalJoinedInvalidation;
import java.io.IOException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicReference;

public final class DetachedSourceCleanupProof {
    private static void check(boolean value) { if (!value) throw new AssertionError("Detached source invariant"); }
    public static void main(String[] args) throws Exception {
        ExperimentalDetachedSourceCleanup registry = new ExperimentalDetachedSourceCleanup();
        AtomicInteger replies = new AtomicInteger();
        registry.retry(error -> { check(error == null); replies.incrementAndGet(); });
        check(replies.get() == 1 && !registry.hasPending());

        Object first = new Object();
        Object second = new Object();
        check(registry.admit(first) && registry.admit(first) && !registry.admit(second));
        AtomicInteger attempts = new AtomicInteger();
        ExperimentalJoinedInvalidation.Group retained = done -> {
            check(registry.hasPending());
            done.complete(attempts.incrementAndGet() == 1 ? new IOException("Controlled close fault") : null);
        };
        registry.retain(first, retained); registry.retain(first, retained);
        try { registry.retain(first, done -> done.complete(null)); throw new AssertionError("Replaced owner"); }
        catch (IllegalStateException expected) { }
        registry.retry(error -> check(error != null));
        check(registry.hasPending() && attempts.get() == 1);
        check(!registry.admit(first) && !registry.admit(second));
        registry.retry(error -> check(error == null));
        check(!registry.hasPending() && attempts.get() == 2);
        check(registry.admit(second));
        registry.retain(second, done -> done.complete(null));
        registry.retry(error -> check(error == null));

        AtomicReference<ExperimentalJoinedInvalidation.Completion> held = new AtomicReference<>();
        AtomicInteger closes = new AtomicInteger(), joined = new AtomicInteger();
        registry.retain(new Object(), done -> { closes.incrementAndGet(); held.set(done); });
        var threads = Executors.newFixedThreadPool(8);
        CountDownLatch entered = new CountDownLatch(100);
        try {
            for (int i = 0; i < 100; i++) threads.execute(() -> {
                registry.retry(error -> { check(error == null); joined.incrementAndGet(); });
                entered.countDown();
            });
            check(entered.await(10, TimeUnit.SECONDS));
            check(closes.get() == 1 && joined.get() == 0 && registry.hasPending());
            held.get().complete(null);
            check(joined.get() == 100 && !registry.hasPending());
        } finally { threads.shutdownNow(); }

        Object late = new Object();
        registry.retain(new Object(), done -> held.set(done));
        registry.retry(error -> check(error == null));
        AtomicInteger lateCloses = new AtomicInteger();
        registry.retain(late, done -> { lateCloses.incrementAndGet(); done.complete(null); });
        held.get().complete(null);
        check(registry.hasPending() && lateCloses.get() == 0);
        registry.retry(error -> check(error == null));
        check(!registry.hasPending() && lateCloses.get() == 1);

        AtomicInteger duplicateCalls = new AtomicInteger();
        registry.retain(new Object(), done -> {
            if (duplicateCalls.incrementAndGet() == 1) {
                done.complete(new IOException("First acknowledgement failed")); done.complete(null);
            } else done.complete(null);
        });
        registry.retry(error -> check(error != null));
        check(registry.hasPending());
        registry.retry(error -> check(error == null));
        check(!registry.hasPending() && duplicateCalls.get() == 2);

        registry.retain(new Object(), done -> { throw new IOException("Controlled callback failure"); });
        registry.retry(error -> check(error != null));
        check(registry.hasPending());

        ExperimentalDetachedSourceCleanup observers = new ExperimentalDetachedSourceCleanup();
        observers.retain(new Object(), done -> held.set(done));
        observers.retry(error -> { throw new IllegalStateException("Lost caller"); });
        observers.retry(error -> replies.incrementAndGet());
        held.get().complete(null);
        check(replies.get() == 2 && !observers.hasPending());
        System.out.println("PASS detached source registry: exact failed owners/retry, no replacement, 100 joined callers, late owners, duplicate acknowledgements, callback failure and observer isolation");
    }
}
