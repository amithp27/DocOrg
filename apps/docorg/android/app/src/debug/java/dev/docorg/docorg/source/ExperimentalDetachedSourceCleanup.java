package dev.docorg.docorg.source;

import dev.docorg.docorg.storage.ExperimentalJoinedInvalidation;
import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;

/** Process-owned detached cleanup only. Never evict an already-owned failure.
 * New source admission must remain blocked while hasPending is true. Cleanup
 * groups retain their exact handles/worker queues and only acknowledge success
 * after their IO barrier. No file/path/key/read/publication capability.
 */
public final class ExperimentalDetachedSourceCleanup {
    private static final class Entry {
        final ExperimentalJoinedInvalidation.Group cleanup;
        Entry(ExperimentalJoinedInvalidation.Group cleanup) { this.cleanup = cleanup; }
    }
    private final IdentityHashMap<Object, Entry> owners = new IdentityHashMap<>();
    private final List<ExperimentalJoinedInvalidation.Completion> waiters = new ArrayList<>();
    private boolean running;
    private Object activeOwner;

    /** Reserve before any asynchronous allocation, including before an older
     * Activity's onDestroy runs. One live bridge owns intake at a time. */
    public synchronized boolean admit(Object owner) {
        Objects.requireNonNull(owner);
        if (running || !owners.isEmpty()) return false;
        if (activeOwner == null) activeOwner = owner;
        return activeOwner == owner;
    }

    public synchronized boolean hasPending() { return running || !owners.isEmpty(); }

    public synchronized void retain(Object owner, ExperimentalJoinedInvalidation.Group cleanup) {
        Objects.requireNonNull(owner);
        Objects.requireNonNull(cleanup);
        Entry existing = owners.get(owner);
        if (existing != null) {
            if (existing.cleanup != cleanup) throw new IllegalStateException("Detached owner already retained");
            return;
        }
        owners.put(owner, new Entry(cleanup));
    }

    /** Concurrent retries join one batch. Owners arriving after its snapshot
     * remain pending; a successful batch does not imply the registry is empty.
     */
    public void retry(ExperimentalJoinedInvalidation.Completion complete) {
        Objects.requireNonNull(complete);
        List<ExperimentalJoinedInvalidation.Group> groups = new ArrayList<>();
        synchronized (this) {
            waiters.add(complete);
            if (running) return;
            running = true;
            owners.forEach((owner, entry) -> groups.add(done -> {
                AtomicBoolean acknowledged = new AtomicBoolean();
                entry.cleanup.revoke(error -> {
                    if (!acknowledged.compareAndSet(false, true)) return;
                    if (error == null) {
                        synchronized (this) {
                            if (owners.get(owner) == entry) {
                                owners.remove(owner);
                                if (activeOwner == owner) activeOwner = null;
                            }
                        }
                    }
                    done.complete(error);
                });
            }));
        }
        ExperimentalJoinedInvalidation.join(groups, this::finish);
    }

    private void finish(Exception error) {
        List<ExperimentalJoinedInvalidation.Completion> callbacks;
        synchronized (this) {
            running = false;
            callbacks = new ArrayList<>(waiters);
            waiters.clear();
        }
        for (ExperimentalJoinedInvalidation.Completion callback : callbacks) {
            try { callback.complete(error); } catch (RuntimeException ignored) { }
        }
    }
}
