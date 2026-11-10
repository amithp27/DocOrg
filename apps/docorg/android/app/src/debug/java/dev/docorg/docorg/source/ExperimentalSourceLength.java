package dev.docorg.docorg.source;

import java.io.IOException;

/** Actual-byte accounting for one source stream, with optional OS descriptor
 * length. Provider metadata remains a hint; known descriptor truncation cannot
 * be silently accepted. Independent of encryption and Android classes.
 */
public final class ExperimentalSourceLength {
    private final long maximum;
    private final long expected;
    private long bytes;
    private boolean finished;
    public ExperimentalSourceLength(long maximum, long expected) throws IOException {
        if (maximum < 1 || maximum > Integer.MAX_VALUE || expected < -1 || expected > maximum)
            throw new IOException("Source length declaration rejected");
        this.maximum = maximum;
        this.expected = expected;
    }
    public void accept(int count) throws IOException {
        if (finished || count < 1 || count > 65536 || bytes > maximum-count ||
                (expected >= 0 && bytes > expected-count)) throw new IOException("Source byte bound");
        bytes += count;
    }
    public void finish() throws IOException {
        finished = true;
        if (expected >= 0 && bytes != expected) throw new IOException("Source truncated or changed");
    }
}
