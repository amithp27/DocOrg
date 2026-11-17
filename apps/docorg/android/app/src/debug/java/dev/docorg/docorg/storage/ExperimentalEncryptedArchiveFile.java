package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** New selected external CIPHERTEXT file. No immutable publication, replacement,
 * delete or key/plaintext API. Trusted local opener must never truncate on open.
 * The small Reader/Writer/Opener interfaces are shared with the kit-file owner;
 * this helper does not use kit encoding/keys or its159-byte file size policy.
 */
public final class ExperimentalEncryptedArchiveFile implements AutoCloseable {
    public static final int CHUNK_BYTES=65536;
    public static final long MAX_BYTES=8L*1024*1024*1024+1024*1024+465; // Bounded DSPB v1 recovery header; archive-body budget unchanged.
    private static final class Owned<T extends ExperimentalRecoveryKitFile.Handle> {
        final T handle;
        CompletableFuture<IOException> closing;
        Thread closer;
        Owned(T handle){this.handle=Objects.requireNonNull(handle);}
        void close()throws IOException {
            CompletableFuture<IOException> result;boolean first;
            synchronized(this) {
                first=closing==null;
                if(first){closing=new CompletableFuture<>();closer=Thread.currentThread();}
                else if(closer==Thread.currentThread()&&!closing.isDone())throw new IOException("Reentrant archive file close");
                result=closing;
            }
            if(first) {
                IOException failure=null;
                try{handle.close();}catch(Exception error){failure=new IOException("Archive file close needs reconciliation",error);}
                result.complete(failure);
            }
            IOException failure=result.join();if(failure!=null)throw failure;
        }
    }
    private final ExperimentalRecoveryKitFile.Opener opener;
    private final Runnable checkScope;
    private final Object io=new Object();
    private final AtomicBoolean revoked=new AtomicBoolean(),attempted=new AtomicBoolean();
    private final AtomicReference<Owned<ExperimentalRecoveryKitFile.Writer>> writer=new AtomicReference<>();
    private final AtomicReference<Owned<ExperimentalRecoveryKitFile.Reader>> reader=new AtomicReference<>();
    private String identity;
    private long bytes,readBytes;
    private boolean failed,sealed,reading,readbackComplete;
    public ExperimentalEncryptedArchiveFile(ExperimentalRecoveryKitFile.Opener opener,Runnable checkScope) {
        this.opener=Objects.requireNonNull(opener);this.checkScope=Objects.requireNonNull(checkScope);
    }
    private void active()throws IOException {
        if(revoked.get()||failed)throw new IOException("Archive file revoked");
        try{checkScope.run();}catch(RuntimeException error){throw new IOException("Archive file scope unavailable",error);}
    }
    private static <T extends ExperimentalRecoveryKitFile.Handle> void close(AtomicReference<Owned<T>> slot)throws IOException {
        Owned<T> owner=slot.get();if(owner==null)return;owner.close();slot.compareAndSet(owner,null);
    }
    public void begin()throws IOException {
        synchronized(io) {
            active();if(!attempted.compareAndSet(false,true))throw new IOException("Archive file already started");
            try {
                Owned<ExperimentalRecoveryKitFile.Writer> owner=new Owned<>(opener.openWriter());writer.set(owner);active();
                identity=owner.handle.identity();
                if(identity==null||identity.isEmpty()||owner.handle.size()!=0)throw new IOException("Archive destination is not new/empty");
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void append(byte[] ciphertext)throws IOException {
        if(ciphertext==null||ciphertext.length<1||ciphertext.length>CHUNK_BYTES)throw new IOException("Archive file chunk bounds");
        byte[] copy=Arrays.copyOf(ciphertext,ciphertext.length);
        synchronized(io) {
            active();Owned<ExperimentalRecoveryKitFile.Writer> owner=writer.get();
            if(owner==null||sealed||bytes+copy.length>MAX_BYTES)throw new IOException("Archive file write state/bounds");
            try {owner.handle.write(copy);active();bytes+=copy.length;}
            catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void finishWrites()throws IOException {
        synchronized(io) {
            active();Owned<ExperimentalRecoveryKitFile.Writer> owner=writer.get();
            if(owner==null||sealed||bytes<1)throw new IOException("Archive file seal state");
            try {
                if(owner.handle.size()!=bytes||!identity.equals(owner.handle.identity()))throw new IOException("Archive destination changed");
                owner.handle.sync();active();close(writer);active();sealed=true;
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void openReadback()throws IOException {
        synchronized(io) {
            active();if(!sealed||reading)throw new IOException("Archive readback state");reading=true;
            try {
                Owned<ExperimentalRecoveryKitFile.Reader> owner=new Owned<>(opener.openReader());reader.set(owner);active();
                if(owner.handle.size()!=bytes||!identity.equals(owner.handle.identity()))throw new IOException("Archive readback identity/bounds");
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    /** null only after exact EOF, size/identity check AND joined reader close. */
    public byte[] read()throws IOException {
        synchronized(io) {
            active();Owned<ExperimentalRecoveryKitFile.Reader> owner=reader.get();
            if(owner==null||!sealed||!reading)throw new IOException("Archive reader unavailable");
            try {
                byte[] output=new byte[CHUNK_BYTES];int count=owner.handle.read(output,0,output.length);active();
                if(count<0) {
                    if(readBytes!=bytes||owner.handle.size()!=bytes||!identity.equals(owner.handle.identity()))throw new IOException("Archive readback changed");
                    close(reader);active();readbackComplete=true;return null;
                }
                if(count==0||count>output.length||readBytes+count>bytes)throw new IOException("Archive readback bounds");
                readBytes+=count;return Arrays.copyOf(output,count);
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void closeReadback()throws IOException {
        synchronized(io){if(reader.get()!=null){close(reader);readbackComplete=false;}}
    }
    public boolean readbackComplete(){synchronized(io){return readbackComplete;}}
    public long bytes(){synchronized(io){return bytes;}}
    public void interrupt()throws IOException {
        revoked.set(true);IOException failure=null;
        try{opener.interrupt();}catch(IOException error){failure=error;}
        try{close(writer);}catch(IOException error){failure=failure==null?error:failure;}
        try{close(reader);}catch(IOException error){failure=failure==null?error:failure;}
        synchronized(io) {
            try{close(writer);}catch(IOException error){failure=failure==null?error:failure;}
            try{close(reader);}catch(IOException error){failure=failure==null?error:failure;}
        }
        if(failure!=null)throw failure;
    }
    @Override public void close()throws IOException {interrupt();}
}
