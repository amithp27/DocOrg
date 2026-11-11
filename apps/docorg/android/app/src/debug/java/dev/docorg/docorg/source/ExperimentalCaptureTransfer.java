package dev.docorg.docorg.source;

import java.io.IOException;

/** Single main-thread capture-result owner. Activity results contain a ticket,
 * never a file descriptor. The caller must join capture cleanup before claim
 * or cancel. Failed close keeps the exact value/reservation for explicit retry.
 */
public final class ExperimentalCaptureTransfer<T extends AutoCloseable> {
    private String ticket;
    private T value;
    private long bytes;
    private boolean cancelled;

    public void reserve(String selected) throws IOException {
        if (ticket != null || selected == null || !selected.matches("[0-9a-f]{32}")
                || selected.matches("0{32}")) throw new IOException("Capture reservation unavailable");
        ticket = selected;
        cancelled = false;
    }

    public boolean matches(String selected) { return ticket != null && ticket.equals(selected); }
    public boolean accepts(String selected) { return matches(selected) && !cancelled; }

    /** Ownership moves only after this method succeeds. */
    public void publish(String selected, T owned, long length) throws IOException {
        if (!accepts(selected) || value != null || owned == null
                || length < 1 || length > 16L * 1024 * 1024)
            throw new IOException("Capture result unavailable");
        value = owned;
        bytes = length;
    }

    /** One use, exact ticket/size, only after the camera worker is joined. */
    public T claim(String selected, long expected) throws IOException {
        if (!accepts(selected) || value == null || expected != bytes)
            throw new IOException("Capture result mismatch");
        T claimed = value;
        value = null;
        ticket = null;
        bytes = 0;
        return claimed;
    }

    /** A stale cancellation cannot revoke a replacement reservation. */
    public void cancel(String selected) throws Exception {
        if (!matches(selected)) return;
        cancelled = true; // Failed close must never restore release authority.
        if (value != null) value.close();
        value = null;
        ticket = null;
        bytes = 0;
    }
}
