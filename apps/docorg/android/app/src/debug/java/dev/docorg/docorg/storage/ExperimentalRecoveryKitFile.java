package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Bounded plaintext KIT saving to a trusted, newly user-selected empty file.
 * No root key, cipher, path, URI, deletion or overwrite API. Platform opener must
 * supply regular seekable non-truncating handles and close its own late opens.
 * File/provider durability and actual fresh authentication remain adapter gates.
 */
public final class ExperimentalRecoveryKitFile {
    public static final int KIT_BYTES = 159;
    public interface Handle extends AutoCloseable {
        String identity() throws IOException;
        long size() throws IOException;
        @Override void close() throws IOException;
    }
    public interface Writer extends Handle {
        void write(byte[] bytes) throws IOException;
        void sync() throws IOException;
    }
    public interface Reader extends Handle {
        int read(byte[] bytes, int offset, int length) throws IOException;
    }
    public interface Opener {
        Writer openWriter() throws IOException;
        Reader openReader() throws IOException;
        /** Signal pending provider open BEFORE joining worker/late handles. */
        void interrupt() throws IOException;
    }
    private static final class Owned<T extends Handle> {
        final T handle;
        CompletableFuture<IOException> closing;
        Thread closer;
        Owned(T handle) { this.handle=Objects.requireNonNull(handle); }
        void close() throws IOException {
            CompletableFuture<IOException> pending; boolean first;
            synchronized(this) {
                first=closing==null;
                if(first){closing=new CompletableFuture<>();closer=Thread.currentThread();}
                else if(closer==Thread.currentThread()&&!closing.isDone())
                    throw new IOException("Reentrant recovery descriptor close");
                pending=closing;
            }
            if(first) {
                IOException failure=null;
                try{handle.close();}catch(Exception error){failure=new IOException("Recovery descriptor close requires reconciliation",error);}
                // A failed raw close is NEVER guessed/retried by numeric fd.
                pending.complete(failure);
            }
            IOException failure=pending.join();if(failure!=null)throw failure;
        }
    }
    private final Opener opener;
    private final Runnable checkScope;
    private final Object io=new Object();
    private final AtomicBoolean revoked=new AtomicBoolean(), writeAttempted=new AtomicBoolean();
    private final AtomicReference<byte[]> secret=new AtomicReference<>();
    private final AtomicReference<byte[]> readBuffer=new AtomicReference<>();
    private final AtomicReference<Owned<Writer>> writer=new AtomicReference<>();
    private final AtomicReference<Owned<Reader>> reader=new AtomicReference<>();
    private volatile boolean written,readback;
    private String identity;
    public ExperimentalRecoveryKitFile(Opener opener,Runnable checkScope) {
        this.opener=Objects.requireNonNull(opener);this.checkScope=Objects.requireNonNull(checkScope);
    }
    private void active() throws IOException {
        if(revoked.get())throw new IOException("Recovery file revoked");
        try{checkScope.run();}catch(RuntimeException error){throw new IOException("Recovery scope unavailable",error);}
    }
    private static <T extends Handle> void close(AtomicReference<Owned<T>> slot) throws IOException {
        Owned<T> owner=slot.get();if(owner==null)return;
        owner.close();slot.compareAndSet(owner,null);
    }
    private void wipe() {
        byte[] bytes=secret.getAndSet(null);if(bytes!=null)Arrays.fill(bytes,(byte)0);
        bytes=readBuffer.getAndSet(null);if(bytes!=null)Arrays.fill(bytes,(byte)0);
    }
    /** Takes ownership of this argument and clears it on every result. */
    public void save(byte[] bytes) throws IOException {
        if(bytes==null)throw new IOException("Recovery kit bounds");
        try {
            if(bytes.length!=KIT_BYTES||!writeAttempted.compareAndSet(false,true))throw new IOException("Recovery file write state");
            secret.set(bytes);
            synchronized(io) {
                active();
                try {
                    Owned<Writer> owner=new Owned<>(opener.openWriter());writer.set(owner);
                    active();
                    // Opener MUST NOT truncate on open. An old nonempty key file
                    // is rejected without writing, even if a provider misroutes.
                    if(owner.handle.size()!=0)throw new IOException("Recovery destination is not empty");
                    identity=owner.handle.identity();
                    if(identity==null||identity.isEmpty())throw new IOException("Recovery identity unavailable");
                    active();owner.handle.write(bytes);active();owner.handle.sync();active();
                    if(owner.handle.size()!=KIT_BYTES)throw new IOException("Recovery saved length mismatch");
                    close(writer);active();written=true;
                } finally {close(writer);}
            }
        } finally {
            Arrays.fill(bytes,(byte)0);secret.compareAndSet(bytes,null);
        }
    }
    /** Independently opens the SAME file, requires exact EOF, closes before reply.
     * Caller owns/clears returned secret bytes; no original-input echo shortcut.
     */
    public byte[] readback() throws IOException {
        synchronized(io) {
            active();if(!written||readback)throw new IOException("Recovery readback state");
            byte[] bytes=new byte[KIT_BYTES+1];
            readBuffer.set(bytes);
            try {
                Owned<Reader> owner=new Owned<>(opener.openReader());reader.set(owner);active();
                if(!identity.equals(owner.handle.identity())||owner.handle.size()!=KIT_BYTES)
                    throw new IOException("Recovery file changed before readback");
                int count=0;
                while(count<bytes.length) {
                    active();int got=owner.handle.read(bytes,count,bytes.length-count);active();
                    if(got<0)break;
                    if(got==0||got>bytes.length-count)throw new IOException("Recovery reader made no bounded progress");
                    count+=got;
                }
                if(count!=KIT_BYTES)throw new IOException("Recovery readback length mismatch");
                close(reader);active();readback=true;
                return Arrays.copyOf(bytes,KIT_BYTES);
            } finally {Arrays.fill(bytes,(byte)0);readBuffer.compareAndSet(bytes,null);close(reader);}
        }
    }
    /** Revokes and wipes BEFORE requesting close or waiting for IO. Failed raw
     * descriptor close stays retained; late-created handles are joined as well.
     */
    public void interrupt() throws IOException {
        revoked.set(true);wipe();IOException failure=null;
        try{opener.interrupt();}catch(Exception error){failure=new IOException("Recovery provider interruption failed",error);}
        try{close(writer);}catch(IOException error){if(failure==null)failure=error;}
        try{close(reader);}catch(IOException error){if(failure==null)failure=error;}
        synchronized(io) {
            try{close(writer);}catch(IOException error){if(failure==null)failure=error;}
            try{close(reader);}catch(IOException error){if(failure==null)failure=error;}
        }
        if(failure!=null)throw failure;
    }
    public void close() throws IOException {interrupt();}
}
