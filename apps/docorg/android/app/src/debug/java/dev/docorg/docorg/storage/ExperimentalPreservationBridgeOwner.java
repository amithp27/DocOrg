package dev.docorg.docorg.storage;

import java.io.IOException;
import java.io.InputStream;
import java.nio.file.*;
import java.util.*;

/** Exact lease-bound debug capability. No publication, paths from callers, or deletion. */
public final class ExperimentalPreservationBridgeOwner implements AutoCloseable {
    private final ExperimentalStorageCoordinator.Lease lease;
    private final ExperimentalStorageCoordinator.ActiveSession active;
    private final Path root;
    private AutoCloseable pin;
    private byte[] head;
    private ExperimentalStorageCoordinator.ExperimentalPagedObjectInventory inventory;
    private ExperimentalStorageCoordinator.Lease.PreservationTarget target;
    public ExperimentalPreservationBridgeOwner(ExperimentalStorageCoordinator.Lease lease,
            Path root, ExperimentalStorageCoordinator.ActiveSession active) {
        this.lease = lease; this.root = root; this.active = active;
    }
    public void pin(byte[] expected) throws Exception {
        active.check();
        if (pin != null || target != null || inventory != null || expected == null || expected.length != 129)
            throw new IOException("Preservation source admission");
        byte[] copy = expected.clone();
        pin = lease.pinSnapshot(copy);
        head = copy;
        active.check(); // Keep owner if revocation races the reply.
    }
    public List<Map<String, Object>> enumerateSource() throws IOException {
        active.check();
        if (pin == null) throw new IOException("Source pin required");
        List<Map<String, Object>> result = new ArrayList<>();
        for (ExperimentalStorageCoordinator.PreservationObject entry : lease.preservationObjects(head, active))
            result.add(row(entry.objectId(), entry.length()));
        return result;
    }
    private static Map<String, Object> row(String id, long length) {
        Map<String, Object> value = new HashMap<>();
        value.put("id", id); value.put("length", length); return value;
    }
    /** Namespace admission also handles an empty headless destination. */
    public List<Map<String, Object>> enumerateNamespace() throws Exception {
        active.check();
        if (pin != null || target != null) throw new IOException("Capability active");
        // Reuse the source pin owner so an uncertain release remains retryable.
        pin = lease.pinSnapshot(lease.readHead());
        try {
            List<Map<String, Object>> result = new ArrayList<>();
            long total = 0; int count = 0;
            try (DirectoryStream<Path> entries = Files.newDirectoryStream(root)) {
                for (Path entry : entries) {
                    active.check(); lease.checkOwnership();
                    if (++count > ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECTS + 2)
                        throw new IOException("Namespace bounds");
                    String name = entry.getFileName().toString();
                    if (!Files.isRegularFile(entry, LinkOption.NOFOLLOW_LINKS) || !entry.equals(entry.toRealPath()))
                        throw new IOException("Unsupported namespace identity");
                    if (name.equals("head.enc") || name.equals("coordinator.lock")) continue;
                    if (!name.matches("[0-9a-f]{32}\\.enc") || name.matches("0{32}\\.enc"))
                        throw new IOException("Unsupported namespace artifact");
                    long length = Files.size(entry);
                    total += length;
                    if (length < 0 || length > ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECT_BYTES ||
                            total > ExperimentalStorageCoordinator.MAX_PRESERVATION_BYTES ||
                            result.size() >= ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECTS)
                        throw new IOException("Namespace byte bounds");
                    result.add(row(name.substring(0, 32), length));
                }
            }
            active.check(); lease.checkOwnership();
            result.sort(Comparator.comparing(row -> (String) row.get("id")));
            return result;
        } finally { finishSource(); }
    }
    /** Channel v2: bounded pages instead of one potentially huge Binder reply. */
    public Map<String,Object> beginEnumeration(boolean source) throws Exception {
        active.check();
        if(inventory!=null || target!=null || (source ? pin==null : pin!=null))
            throw new IOException("Inventory capability active/absent");
        inventory=lease.newPagedInventory(active); // Own BEFORE start/anyIO.
        inventory.start(source?head:lease.readHead());
        return nextEnumeration();
    }
    public Map<String,Object> nextEnumeration() throws IOException {
        active.check();
        if(inventory==null)throw new IOException("Inventory absent");
        var page=inventory.next();Map<String,Object> value=new HashMap<>();
        value.put("rows",page.rows);value.put("done",page.done);return value;
    }
    public void closeEnumeration() throws Exception {
        if(inventory!=null){inventory.close();inventory=null;}
    }
    public InputStream readSource(String id) throws IOException {
        active.check();
        if (pin == null || head == null) throw new IOException("Source pin required");
        return lease.readPreservationObject(id, head, active);
    }
    public void beginTarget() throws IOException { beginTarget(ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECTS); }
    public void beginPagedTarget() throws IOException { beginTarget(ExperimentalStorageCoordinator.ExperimentalPagedObjectInventory.MAX_OBJECTS); }
    private void beginTarget(int limit) throws IOException {
        active.check();
        if (pin != null || target != null || inventory != null) throw new IOException("Capability active");
        target = lease.createPreservationTarget(active, step -> {}, limit);
        active.check();
    }
    public ExperimentalStorageCoordinator.Lease.ObjectWrite beginWrite(String id) throws IOException {
        active.check();
        if (target == null) throw new IOException("Target required");
        return target.beginObject(id);
    }
    public InputStream readTarget(String id) throws IOException {
        active.check();
        if (target == null) throw new IOException("Target required");
        return target.readObject(id);
    }
    public void finishSource() throws Exception {
        closeEnumeration();
        if (pin != null) { pin.close(); pin = null; head = null; }
    }
    public void finishTarget() throws IOException {
        if (target != null) { target.close(); target = null; }
    }
    public boolean hasCapability() { return pin != null || target != null || inventory != null; }
    @Override public void close() throws Exception {
        finishTarget(); finishSource();
    }
}
