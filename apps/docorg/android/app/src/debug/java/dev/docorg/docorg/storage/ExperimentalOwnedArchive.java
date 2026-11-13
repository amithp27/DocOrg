package dev.docorg.docorg.storage;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.nio.file.attribute.PosixFilePermission;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.Arrays;
import java.util.EnumSet;
import java.util.concurrent.atomic.AtomicBoolean;

/** Debug-only opaque encrypted archive destination, API26+. No keys, plaintext,
 * provider paths/URIs or production/SAF admission. Root MUST be an isolated
 * application-private archive directory, separate from the wallet store.
 * Caller owns this lease even when begin/seal/readback/publish/cleanup fails.
 * Readback digest/whole-history authentication is a trusted caller obligation.
 */
public final class ExperimentalOwnedArchive implements AutoCloseable {
    /** Install verified bytes atomically without replacing any destination.
     * Return true iff the primitive consumed the stage. Never throw after
     * consuming it unless publication must be treated as uncertain. */
    public interface NoReplacePublication {
        boolean publish(Path stage, Path output) throws IOException;
    }
    public static final int CHUNK_BYTES = 65536;
    public static final long MAX_BYTES = 8L * 1024 * 1024 * 1024 + 1024 * 1024;
    private final Path root, stage, output;
    private final Object rootKey;
    private final ExperimentalStorageCoordinator.Lease lease;
    private final ExperimentalStorageCoordinator.DirectorySync sync;
    private final ExperimentalStorageCoordinator.Checkpoint checkpoint;
    private final ExperimentalStorageCoordinator.ActiveSession session;
    private final NoReplacePublication publication;
    private final AtomicBoolean revoked = new AtomicBoolean();
    private volatile FileChannel writer, reader;
    private Object stageKey;
    private long bytes, readBytes;
    private boolean created, sealed, readbackComplete, publicationAttempted,
            stageRemoved, aborted, published, failed, closed;

    private static Object identity(Path path, boolean directory) throws IOException {
        BasicFileAttributes attrs = Files.readAttributes(path, BasicFileAttributes.class,
                LinkOption.NOFOLLOW_LINKS);
        if ((directory ? !attrs.isDirectory() : !attrs.isRegularFile()) || attrs.fileKey() == null)
            throw new IOException("Archive identity unavailable");
        return attrs.fileKey();
    }

    /** Does not create a stage yet. Keep the returned owner before begin(). */
    public static ExperimentalOwnedArchive acquire(Path root, String id,
            ExperimentalStorageCoordinator.DirectorySync sync,
            ExperimentalStorageCoordinator.Checkpoint checkpoint,
            ExperimentalStorageCoordinator.ActiveSession session) throws IOException {
        // Existing host proofs retain their explicit link-based primitive.
        // Android must inject its rename primitive: app hardlinks are forbidden.
        return acquire(root, id, sync, checkpoint, session, (stage, output) -> {
            Files.createLink(output, stage); return false;
        });
    }

    public static ExperimentalOwnedArchive acquire(Path root, String id,
            ExperimentalStorageCoordinator.DirectorySync sync,
            ExperimentalStorageCoordinator.Checkpoint checkpoint,
            ExperimentalStorageCoordinator.ActiveSession session,
            NoReplacePublication publication) throws IOException {
        if (id == null || !id.matches("[0-9a-f]{32}") || id.matches("0{32}"))
            throw new IOException("Invalid archive ID");
        if (sync == null || checkpoint == null || session == null || publication == null)
            throw new IOException("Missing archive ownership contract");
        ExperimentalStorageCoordinator.Lease lease = ExperimentalStorageCoordinator.acquire(root, sync);
        try { return new ExperimentalOwnedArchive(root.toRealPath(), id, lease, sync, checkpoint, session, publication); }
        catch (IOException | RuntimeException failure) {
            try { lease.close(); } catch (IOException cleanup) { failure.addSuppressed(cleanup); }
            throw failure;
        }
    }

    private ExperimentalOwnedArchive(Path root, String id, ExperimentalStorageCoordinator.Lease lease,
            ExperimentalStorageCoordinator.DirectorySync sync,
            ExperimentalStorageCoordinator.Checkpoint checkpoint,
            ExperimentalStorageCoordinator.ActiveSession session,
            NoReplacePublication publication) throws IOException {
        this.root = root; this.rootKey = identity(root, true); this.lease = lease;
        this.sync = sync; this.checkpoint = checkpoint; this.session = session;
        this.publication = publication;
        stage = root.resolve(id + ".backup.pending"); output = root.resolve(id + ".dsafe");
    }

    private void owned() throws IOException {
        lease.checkOwnership();
        if (closed || !rootKey.equals(identity(root, true))) throw new IOException("Archive owner changed");
        if (created && !stageRemoved && (stageKey == null || !stageKey.equals(identity(stage, false))))
            throw new IOException("Archive stage changed");
    }
    private void active() throws IOException {
        owned();
        if (revoked.get() || failed) throw new IOException("Archive operation revoked");
        session.check();
        if (revoked.get()) throw new IOException("Archive operation revoked");
    }

    public synchronized void begin() throws IOException {
        active();
        if (created || aborted || publicationAttempted || Files.exists(output, LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Archive destination already exists");
        writer = FileChannel.open(stage, EnumSet.of(StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE),
                PosixFilePermissions.asFileAttribute(EnumSet.of(PosixFilePermission.OWNER_READ,
                        PosixFilePermission.OWNER_WRITE)));
        // CREATE_NEW atomically refuses even a dangling symlink. Mark ownership
        // before fallible readback/checkpoint; failure must retain this owner.
        created = true;
        try { stageKey = identity(stage, false); active(); checkpoint.reach("archive_created"); active(); }
        catch (IOException | RuntimeException failure) { failed = true; throw failure; }
    }

    public synchronized void append(byte[] chunk) throws IOException {
        active();
        if (writer == null || sealed || chunk == null || chunk.length < 1 ||
                chunk.length > CHUNK_BYTES || bytes + chunk.length > MAX_BYTES)
            throw new IOException("Archive write bounds/state");
        try {
            ByteBuffer buffer = ByteBuffer.wrap(Arrays.copyOf(chunk, chunk.length));
            while (buffer.hasRemaining()) {
                active();
                if (writer.write(buffer) <= 0) throw new IOException("Archive write made no progress");
            }
            bytes += chunk.length;
            checkpoint.reach("archive_chunk_written");
            active();
        } catch (IOException | RuntimeException failure) { failed = true; throw failure; }
    }

    public synchronized void seal() throws IOException {
        active();
        if (writer == null || sealed || bytes < 1) throw new IOException("Archive cannot seal");
        try {
            writer.force(true); checkpoint.reach("archive_data_synced");
            writer.close(); writer = null;
            sync.sync(root); active();
            sealed = true; checkpoint.reach("archive_sealed");
        } catch (IOException | RuntimeException failure) { failed = true; throw failure; }
    }

    public synchronized void openReadback() throws IOException {
        active();
        if (!sealed || reader != null || publicationAttempted || aborted)
            throw new IOException("Archive readback state");
        readbackComplete = false; readBytes = 0;
        reader = FileChannel.open(stage, StandardOpenOption.READ, LinkOption.NOFOLLOW_LINKS);
        if (reader.size() != bytes) { failed = true; throw new IOException("Archive sealed length changed"); }
        active();
    }

    /** null means complete EOF AND successful reader close, not just one read. */
    public synchronized byte[] read() throws IOException {
        active();
        if (reader == null || !sealed) throw new IOException("No archive readback");
        try {
            byte[] chunk = new byte[CHUNK_BYTES];
            int count = reader.read(ByteBuffer.wrap(chunk));
            active();
            if (count == -1) {
                if (readBytes != bytes || reader.size() != bytes)
                    throw new IOException("Archive readback length changed");
                reader.close(); reader = null; readbackComplete = true;
                return null;
            }
            if (count <= 0 || readBytes + count > bytes) throw new IOException("Archive readback bounds");
            readBytes += count;
            return Arrays.copyOf(chunk, count);
        } catch (IOException | RuntimeException failure) { failed = true; throw failure; }
    }

    public synchronized void closeReadback() throws IOException {
        if (reader != null) { reader.close(); reader = null; readbackComplete = false; }
    }

    /** Caller proof binds exact byte digest/full archive completion. It is NOT
     * an authentication boundary. No overwrite/rename fallback is permitted.
     */
    public synchronized void publish(ExperimentalStorageCoordinator.ActiveSession verifyReadback)
            throws IOException {
        active();
        if (!sealed || !readbackComplete || reader != null || writer != null ||
                publicationAttempted || aborted || Files.size(stage) != bytes)
            throw new IOException("Archive publication state");
        verifyReadback.check(); active();
        publicationAttempted = true; // Before any fallible visibility action.
        checkpoint.reach("archive_before_link");
        stageRemoved = publication.publish(stage, output);
        checkpoint.reach("archive_linked"); // Historical name: output installed.
        // Make the new link durable even if cancellation arrived after linking.
        sync.sync(root); checkpoint.reach("archive_link_synced"); active();
        if (!stageKey.equals(identity(output, false))) throw new IOException("Archive output changed");
        if (!stageRemoved) { Files.delete(stage); stageRemoved = true; }
        checkpoint.reach("archive_stage_removed");
        sync.sync(root); published = true; checkpoint.reach("archive_published"); active();
    }

    /** Revoke before closing channels without their monitor, to interrupt I/O;
     * the final monitor barrier joins any append/read/publish. Failed close
     * keeps exact channel references and lease admission for explicit retry.
     */
    public void interrupt() throws IOException {
        revoked.set(true);
        IOException failure = null;
        FileChannel currentWriter = writer, currentReader = reader;
        try { if (currentWriter != null) currentWriter.close(); }
        catch (IOException error) { failure = error; }
        try { if (currentReader != null) currentReader.close(); }
        catch (IOException error) { if (failure == null) failure = error; else failure.addSuppressed(error); }
        synchronized (this) {
            failed = true;
            // begin/open may have passed their first check before revocation;
            // close any exact channel they installed after our first snapshot.
            try { if (writer != null && writer != currentWriter) writer.close(); }
            catch (IOException error) { if (failure == null) failure = error; else failure.addSuppressed(error); }
            try { if (reader != null && reader != currentReader) reader.close(); }
            catch (IOException error) { if (failure == null) failure = error; else failure.addSuppressed(error); }
        }
        if (failure != null) throw failure;
    }

    /** Only this in-memory owner's incomplete stage; never published/foreign
     * names, old backups, directory scans or recursive deletion.
     */
    public synchronized void abort() throws IOException {
        owned();
        if (publicationAttempted) throw new IOException("Archive requires publication reconciliation");
        closeReadback();
        if (writer != null) { writer.close(); writer = null; }
        if (created && !stageRemoved) { Files.delete(stage); stageRemoved = true; }
        sync.sync(root); aborted = true;
    }

    public synchronized boolean publicationAttempted() { return publicationAttempted; }
    public synchronized boolean published() { return published; }

    @Override public synchronized void close() throws IOException {
        if (closed) return;
        owned();
        // A queued call can be revoked after the caller crossed publication.
        // Retain a sealed/read-back candidate without claiming publication.
        // Failed abort/unlink flush still must finish before lease release.
        boolean retainVerifiedCandidate = sealed && readbackComplete && !stageRemoved &&
                writer == null && reader == null;
        if (created && !publicationAttempted && !aborted && !retainVerifiedCandidate)
            throw new IOException("Abort incomplete archive before release");
        closeReadback();
        if (writer != null) { writer.close(); writer = null; }
        lease.close(); closed = true;
    }
}
