package dev.docorg.docorg.view;

import android.os.Build;
import android.os.ParcelFileDescriptor;
import android.system.Os;
import android.system.OsConstants;
import java.io.Closeable;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;
import java.util.Arrays;

/** Debug feasibility owner only. Anonymous seekable plaintext, never a path.
 * No descriptor can leave this owner before complete crypto verification calls
 * seal(). Remote decoder copies require a separate joined process owner; this
 * class alone cannot revoke a descriptor already copied to another process.
 * Closing releases owned references, not a guarantee of physical RAM erasure.
 */
public final class ExperimentalPrivateViewBuffer implements Closeable {
    public static final long MAX_BYTES = 16L * 1024 * 1024;
    // Linux UAPI memfd.h/fcntl.h from the pinned Android NDK. Public Os APIs
    // expose memfd_create/fcntlInt on API30; no hidden APIs or disk fallback.
    private static final int ALLOW_SEALING = 2, ADD_SEALS = 1033, GET_SEALS = 1034;
    private static final int ALL_SEALS = 1 | 2 | 4 | 8;
    private enum State { RECEIVING, SEALED, REVOKED, CLOSED }
    private final long expected;
    private ParcelFileDescriptor descriptor;
    private final List<ParcelFileDescriptor> readers = new ArrayList<>();
    private State state = State.RECEIVING;
    private long written;

    public ExperimentalPrivateViewBuffer(long expected) throws Exception {
        if (Build.VERSION.SDK_INT < 30) throw new IOException("Anonymous view unsupported");
        if (expected != -1 && (expected < 1 || expected > MAX_BYTES)) throw new IOException("Private view size limit");
        this.expected = expected;
        java.io.FileDescriptor raw = Os.memfd_create("docsafe-view", OsConstants.MFD_CLOEXEC | ALLOW_SEALING);
        ParcelFileDescriptor owned = null;
        try { owned = ParcelFileDescriptor.dup(raw); }
        finally {
            try { Os.close(raw); }
            catch (Exception error) { if (owned != null) owned.close(); throw error; }
        }
        descriptor = owned;
    }

    public synchronized void append(byte[] bytes) throws Exception {
        require(State.RECEIVING);
        long limit = expected == -1 ? MAX_BYTES : expected;
        if (bytes == null || bytes.length < 1 || bytes.length > 65536 || bytes.length > limit - written)
            throw new IOException("Private view chunk bounds");
        try {
            int offset = 0;
            while (offset < bytes.length) {
                int count = Os.write(descriptor.getFileDescriptor(), bytes, offset, bytes.length - offset);
                if (count <= 0) throw new IOException("No private view progress");
                offset += count;
                written += count;
            }
        } catch (Exception failure) { state = State.REVOKED; throw failure; }
    }

    /** Caller must validate complete bytes. A decrypting caller MUST first verify
     * the complete AEAD stream, final tag and digest; a fresh capture is a new
     * source rather than an authenticated existing vault document. */
    public synchronized void seal() throws Exception {
        require(State.RECEIVING);
        if (written < 1 || (expected != -1 && written != expected)) throw new IOException("Incomplete private view");
        try {
            if (Os.fstat(descriptor.getFileDescriptor()).st_size != written)
                throw new IOException("Private view length changed");
            Os.fcntlInt(descriptor.getFileDescriptor(), ADD_SEALS, ALL_SEALS);
            if ((Os.fcntlInt(descriptor.getFileDescriptor(), GET_SEALS, 0) & ALL_SEALS) != ALL_SEALS)
                throw new IOException("Private view not immutable");
            state = State.SEALED;
        } catch (Exception failure) { state = State.REVOKED; throw failure; }
    }

    /** No more than two local leases; owner closes these exact objects on close.
     * A Binder-created remote copy is outside this local ownership boundary. */
    public synchronized ParcelFileDescriptor duplicateForRender() throws Exception {
        require(State.SEALED);
        if (readers.size() >= 2) throw new IOException("Close existing view lease");
        ParcelFileDescriptor reader = ParcelFileDescriptor.dup(descriptor.getFileDescriptor());
        readers.add(reader);
        return reader;
    }

    public synchronized void releaseReader(ParcelFileDescriptor reader) throws IOException {
        if (!readers.contains(reader)) throw new IOException("Unknown view lease");
        reader.close();
        readers.remove(reader);
    }

    /** Synchronously deny new appends/seals/leases; close joins owned FD release. */
    public synchronized void revoke() { if (state != State.CLOSED) state = State.REVOKED; }

    public synchronized long size() throws IOException { require(State.SEALED); return written; }

    /** Candidate sharing adapter: bounded positional reads from a verified
     * sealed buffer, never an external descriptor or shared seek position.
     * Caller owns/clears bytes after consuming the returned prefix. */
    public synchronized int readAt(long offset,byte[] bytes,int count)throws IOException {
        require(State.SEALED);
        if(bytes==null||count<1||count>bytes.length||count>65536||offset<0||offset>written-count)
            throw new IOException("Private share read bounds");
        try {
            int read=Os.pread(descriptor.getFileDescriptor(),bytes,0,count,offset);
            if(read<1||read>count)throw new IOException("Private share read progress");
            return read;
        }catch(Exception error) {
            Arrays.fill(bytes,0,count,(byte)0);state=State.REVOKED;
            throw new IOException("Private share read unavailable");
        }
    }

    @Override public synchronized void close() throws IOException {
        if (state == State.CLOSED) return;
        state = State.REVOKED;
        IOException failure = null;
        for (ParcelFileDescriptor reader : new ArrayList<>(readers)) {
            try { reader.close(); readers.remove(reader); }
            catch (IOException error) { if (failure == null) failure = error; }
        }
        if (descriptor != null) {
            try { descriptor.close(); descriptor = null; }
            catch (IOException error) { if (failure == null) failure = error; }
        }
        if (failure != null) throw failure; // retain failed ownership for retry
        state = State.CLOSED;
    }

    private void require(State wanted) throws IOException {
        if (state != wanted) throw new IOException("Private view unavailable");
    }
}
