package dev.docorg.docorg.storage;

/** Exact-owner monotonic deadline; no keys, IO, timer or authentication grant. */
public final class ExperimentalIdleSessionGrace {
    public static final long GRACE_MILLIS = 120_000L;
    private final Object owner;
    private final long started;
    private ExperimentalIdleSessionGrace(Object owner, long started) {
        this.owner = owner;
        this.started = started;
    }
    public static ExperimentalIdleSessionGrace begin(Object owner, long now) {
        if (owner == null || now < 0 || now > Long.MAX_VALUE - GRACE_MILLIS) {
            throw new IllegalArgumentException("Invalid idle session deadline");
        }
        return new ExperimentalIdleSessionGrace(owner, now);
    }
    public boolean canResume(Object candidate, long now) {
        return candidate == owner && now >= started && now - started < GRACE_MILLIS;
    }
    public boolean owns(Object candidate) { return candidate == owner; }
}
