import dev.docorg.docorg.storage.ExperimentalOriginalTargetTokens;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;

public final class OriginalTargetTokensProof {
    private static String id(int n) { return String.format("%032x", n); }
    private static void check(boolean ok) { if (!ok) throw new AssertionError("Token admission"); }
    private static void invalid(Runnable body) {
        try { body.run(); throw new AssertionError("Invalid token accepted"); }
        catch (IllegalArgumentException expected) { }
    }
    public static void main(String[] args) throws Exception {
        invalid(() -> new ExperimentalOriginalTargetTokens(0));
        invalid(() -> new ExperimentalOriginalTargetTokens(4097));
        var tokens = new ExperimentalOriginalTargetTokens(3);
        invalid(() -> tokens.admit(id(0)));
        invalid(() -> tokens.admit("../file"));
        invalid(() -> tokens.retire(null));
        check(tokens.admit(id(1)));
        check(!tokens.admit(id(1)) && !tokens.admit(id(2)));
        tokens.retire(id(9)); // Late/unknown cleanup cannot displace active1.
        check(!tokens.admit(id(2)));
        tokens.retire(id(1));
        check(!tokens.admit(id(1)) && !tokens.admit(id(9)));
        check(tokens.admit(id(2)));
        tokens.retire(id(10)); // Exact capacity retains all tombstones.
        tokens.retire(id(10)); // Idempotent cleanup consumes no more capacity.
        tokens.retire(id(11)); // Overflow permanently blocks future allocation.
        tokens.retire(id(2)); // Existing owner can still clean up at exhaustion.
        check(!tokens.admit(id(12)) && !tokens.admit(id(1)));
        var ordered = new ExperimentalOriginalTargetTokens(1);
        ordered.retire(id(1)); // Cleanup beats an earlier queued selection.
        check(!ordered.admit(id(1)));
        check(ordered.admit(id(2)));
        ordered.retire(id(2));
        check(!ordered.admit(id(3)));
        var concurrent = new ExperimentalOriginalTargetTokens(100);
        var ready = new CountDownLatch(20);
        var go = new CountDownLatch(1);
        var done = new CountDownLatch(20);
        var admitted = new AtomicInteger();
        for (int i=1;i<=20;i++) {
            final int n=i;
            new Thread(() -> {
                ready.countDown();
                try { go.await(); if (concurrent.admit(id(n))) admitted.incrementAndGet(); }
                catch (InterruptedException error) { Thread.currentThread().interrupt(); }
                finally { done.countDown(); }
            }).start();
        }
        ready.await();go.countDown();done.await();
        check(admitted.get()==1);
        System.out.println("PASS_ORIGINAL_TARGET_TOKENS groups=8 runtime_provider_and_auth=false");
    }
}
