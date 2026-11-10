package dev.docorg.docorg.source;

import java.io.IOException;
import java.io.InputStream;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Owns the single input produced by one source open. Cancellation before a
 * provider returns cannot leave that late input alive. Failed close keeps the
 * exact input for retry. The caller admits at most one provider open.
 */
public final class ExperimentalSourceInput implements AutoCloseable {
    private final AtomicBoolean revoked = new AtomicBoolean();
    private final AtomicReference<InputStream> input = new AtomicReference<>();
    public InputStream get() { return input.get(); }
    public void install(InputStream value) throws IOException {
        if (!input.compareAndSet(null, value)) {
            value.close();
            throw new IOException("Source already owns an input");
        }
        if (revoked.get()) {
            close();
            throw new IOException("Late source input rejected");
        }
    }
    @Override public synchronized void close() throws IOException {
        revoked.set(true);
        InputStream owned = input.get();
        if (owned != null) {
            owned.close(); // Keep ownership if close throws.
            input.compareAndSet(owned, null);
        }
    }
}
