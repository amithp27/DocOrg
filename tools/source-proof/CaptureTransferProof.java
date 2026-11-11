import dev.docorg.docorg.source.ExperimentalCaptureTransfer;
import java.io.IOException;

/** Actual generic broker implementation, injectable close failures; no Android
 * lifecycle/FD proof (the separate emulator run exercises that boundary).
 */
public final class CaptureTransferProof {
    private static final String FIRST = "11111111111111111111111111111111";
    private static final String SECOND = "22222222222222222222222222222222";
    private static final class Handle implements AutoCloseable {
        int closes;
        boolean fail;
        public void close() throws IOException {
            closes++;
            if (fail) throw new IOException("controlled close failure");
        }
    }
    private interface Checked { void run() throws Exception; }
    private static void reject(Checked operation) throws Exception {
        try { operation.run(); throw new AssertionError("Unexpected acceptance"); }
        catch (IOException expected) { }
    }
    public static void main(String[] args) throws Exception {
        ExperimentalCaptureTransfer<Handle> owner = new ExperimentalCaptureTransfer<>();
        reject(() -> owner.reserve(null));
        reject(() -> owner.reserve("0".repeat(32)));
        reject(() -> owner.reserve("../other"));
        owner.reserve(FIRST);
        reject(() -> owner.reserve(SECOND));
        reject(() -> owner.claim(FIRST, 1));
        Handle first = new Handle();
        reject(() -> owner.publish(SECOND, first, 3));
        reject(() -> owner.publish(FIRST, first, 0));
        reject(() -> owner.publish(FIRST, first, 16L * 1024 * 1024 + 1));
        if (first.closes != 0) throw new AssertionError("Failed publication stole ownership");
        owner.publish(FIRST, first, 3);
        reject(() -> owner.publish(FIRST, new Handle(), 3));
        reject(() -> owner.claim(SECOND, 3));
        reject(() -> owner.claim(FIRST, 2));
        owner.cancel(SECOND);
        if (owner.claim(FIRST, 3) != first || first.closes != 0)
            throw new AssertionError("Wrong claim/close ownership");
        reject(() -> owner.claim(FIRST, 3));
        owner.cancel(FIRST);
        first.close();
        if (first.closes != 1) throw new AssertionError("Claim not exclusive");
        owner.reserve(SECOND);
        owner.cancel(FIRST);
        Handle second = new Handle();
        second.fail = true;
        owner.publish(SECOND, second, 16L * 1024 * 1024);
        reject(() -> owner.cancel(SECOND));
        reject(() -> owner.reserve(FIRST));
        reject(() -> owner.claim(SECOND, 16L * 1024 * 1024));
        reject(() -> owner.publish(SECOND, new Handle(), 3));
        if (owner.accepts(SECOND)) throw new AssertionError("Cancelled handle became usable");
        if (!owner.matches(SECOND) || second.closes != 1)
            throw new AssertionError("Failed close lost its reservation");
        second.fail = false;
        owner.cancel(SECOND);
        owner.cancel(SECOND);
        if (second.closes != 2 || owner.matches(SECOND))
            throw new AssertionError("Retry/idempotence failure");
        owner.reserve(FIRST);
        owner.cancel(FIRST);
        owner.reserve(SECOND);
        owner.cancel(SECOND);
        System.out.println("PASS capture ticket broker: exact one-use ownership, stale cancellation, bounds, failed-close retention/retry and reuse");
    }
}
