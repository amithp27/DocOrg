package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Explicit original-document destination, NOT an encrypted archive or private
 * quarantine. Trusted opener must select a new local file without truncation.
 * Caller supplies verified length, consent/presence/scope and content readback
 * verification. No delete, replacement, publication or implicit retry API.
 */
public final class ExperimentalPlaintextDocumentFile implements AutoCloseable {
    public static final int CHUNK_BYTES=65536;
    public static final long MAX_BYTES=250L*1024*1024;
    public interface Handle extends AutoCloseable {
        String identity() throws IOException;
        long size() throws IOException;
        @Override void close() throws IOException;
    }
    public interface Writer extends Handle {
        /** Borrows bytes only until this call settles. */
        void write(byte[] bytes) throws IOException;
        void sync() throws IOException;
    }
    public interface Reader extends Handle {
        int read(byte[] bytes,int offset,int length) throws IOException;
    }
    public interface Opener {
        Writer openWriter() throws IOException;
        Reader openReader() throws IOException;
        /** Signal blocked open/IO before waiting for its owned late result. */
        void interrupt() throws IOException;
    }
    private static final class Owned<T extends Handle> {
        final T handle;
        CompletableFuture<IOException> closing;
        Thread closer;
        Owned(T handle){this.handle=Objects.requireNonNull(handle);}
        void close()throws IOException {
            CompletableFuture<IOException> result;boolean first;
            synchronized(this) {
                first=closing==null;
                if(first){closing=new CompletableFuture<>();closer=Thread.currentThread();}
                else if(closer==Thread.currentThread()&&!closing.isDone())
                    throw new IOException("Reentrant document destination close");
                result=closing;
            }
            if(first) {
                IOException failure=null;
                try{handle.close();}catch(Exception error){failure=new IOException("Document destination close needs reconciliation",error);}
                result.complete(failure);
            }
            // A thrown raw close can be ambiguous. Retain it; never blindly
            // close a possibly reused descriptor or report successful cleanup.
            IOException failure=result.join();if(failure!=null)throw failure;
        }
    }
    private final Opener opener;
    private final Runnable checkScope;
    private final long expectedBytes;
    private final Object io=new Object();
    private final AtomicBoolean revoked=new AtomicBoolean(),attempted=new AtomicBoolean();
    private final AtomicReference<Owned<Writer>> writer=new AtomicReference<>();
    private final AtomicReference<Owned<Reader>> reader=new AtomicReference<>();
    private String identity;
    private long bytes,readBytes;
    private boolean failed,sealed,reading,readbackComplete;
    public ExperimentalPlaintextDocumentFile(Opener opener,long expectedBytes,Runnable checkScope) {
        if(expectedBytes<1||expectedBytes>MAX_BYTES)throw new IllegalArgumentException("Document destination length bounds");
        this.opener=Objects.requireNonNull(opener);this.expectedBytes=expectedBytes;
        this.checkScope=Objects.requireNonNull(checkScope);
    }
    private void active()throws IOException {
        if(revoked.get()||failed)throw new IOException("Document destination revoked");
        try{checkScope.run();}catch(RuntimeException error){throw new IOException("Document destination scope unavailable",error);}
        if(revoked.get()||failed)throw new IOException("Document destination revoked");
    }
    private static <T extends Handle> void close(AtomicReference<Owned<T>> slot)throws IOException {
        Owned<T> owner=slot.get();if(owner==null)return;owner.close();slot.compareAndSet(owner,null);
    }
    private void unchanged(Handle handle,long length)throws IOException {
        if(handle.size()!=length||!identity.equals(handle.identity()))
            throw new IOException("Document destination changed");
    }
    public void begin()throws IOException {
        synchronized(io) {
            active();if(!attempted.compareAndSet(false,true))throw new IOException("Document destination already started");
            try {
                Owned<Writer> owner=new Owned<>(opener.openWriter());writer.set(owner);active();
                identity=owner.handle.identity();
                if(identity==null||identity.isEmpty()||owner.handle.size()!=0)
                    throw new IOException("Document destination is not new/empty");
                active();
            }catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void append(byte[] plaintext)throws IOException {
        if(plaintext==null||plaintext.length<1||plaintext.length>CHUNK_BYTES)
            throw new IOException("Document destination chunk bounds");
        // Own before waiting for IO. Never mutate a caller's borrowed chunk.
        byte[] copy=Arrays.copyOf(plaintext,plaintext.length);
        try {
            synchronized(io) {
                active();Owned<Writer> owner=writer.get();
                if(owner==null||sealed||bytes+copy.length>expectedBytes)
                    throw new IOException("Document destination write state/bounds");
                try{owner.handle.write(copy);active();bytes+=copy.length;}
                catch(IOException|RuntimeException error){failed=true;throw error;}
            }
        }finally{Arrays.fill(copy,(byte)0);}
    }
    public void finishWrites()throws IOException {
        synchronized(io) {
            active();Owned<Writer> owner=writer.get();
            if(owner==null||sealed)throw new IOException("Document destination finish state");
            try {
                if(bytes!=expectedBytes)throw new IOException("Document destination incomplete");
                unchanged(owner.handle,expectedBytes);owner.handle.sync();active();
                unchanged(owner.handle,expectedBytes);close(writer);active();sealed=true;
            }catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void openReadback()throws IOException {
        synchronized(io) {
            active();if(!sealed||reading)throw new IOException("Document destination readback state");reading=true;
            try {
                Owned<Reader> owner=new Owned<>(opener.openReader());reader.set(owner);active();
                unchanged(owner.handle,expectedBytes);active();
            }catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    /** Returned bounded plaintext belongs to caller and must be cleared there.
     * null requires exact EOF/identity/length AND joined close. This structural
     * result is not a content-digest match or an export-success receipt.
     */
    public byte[] read()throws IOException {
        synchronized(io) {
            active();Owned<Reader> owner=reader.get();
            if(owner==null||!sealed||!reading)throw new IOException("Document destination reader unavailable");
            byte[] scratch=new byte[CHUNK_BYTES];
            try {
                int count=owner.handle.read(scratch,0,scratch.length);active();
                if(count<0) {
                    if(readBytes!=expectedBytes)throw new IOException("Document destination readback incomplete");
                    unchanged(owner.handle,expectedBytes);close(reader);active();readbackComplete=true;return null;
                }
                if(count==0||count>scratch.length||readBytes+count>expectedBytes)
                    throw new IOException("Document destination readback bounds");
                readBytes+=count;return Arrays.copyOf(scratch,count);
            }catch(IOException|RuntimeException error){failed=true;throw error;}
            finally{Arrays.fill(scratch,(byte)0);}
        }
    }
    public boolean readbackComplete(){synchronized(io){return readbackComplete;}}
    public void interrupt()throws IOException {
        revoked.set(true);IOException failure=null;
        try{opener.interrupt();}catch(Exception error){failure=new IOException("Document destination interruption failed",error);}
        try{close(writer);}catch(IOException error){failure=failure==null?error:failure;}
        try{close(reader);}catch(IOException error){failure=failure==null?error:failure;}
        synchronized(io) {
            // Join in-flight copies/opens/reads, including handles acquired late.
            try{close(writer);}catch(IOException error){failure=failure==null?error:failure;}
            try{close(reader);}catch(IOException error){failure=failure==null?error:failure;}
        }
        if(failure!=null)throw failure;
    }
    @Override public void close()throws IOException {interrupt();}
}
