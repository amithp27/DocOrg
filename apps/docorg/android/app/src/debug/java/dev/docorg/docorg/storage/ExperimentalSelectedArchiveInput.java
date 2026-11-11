package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Selected local ciphertext, read-only and single-pass. No creation, write,
 * deletion or decryption API. Size/identity checks do not authenticate content;
 * portable restore must authenticate every object and the complete archive.
 */
public final class ExperimentalSelectedArchiveInput implements AutoCloseable {
    public interface Opener {
        ExperimentalRecoveryKitFile.Reader openReader() throws IOException;
        void interrupt() throws IOException;
    }
    private static final class Owned {
        final ExperimentalRecoveryKitFile.Reader handle;
        CompletableFuture<IOException> closing;
        Thread closer;
        Owned(ExperimentalRecoveryKitFile.Reader handle){this.handle=Objects.requireNonNull(handle);}
        void close()throws IOException {
            CompletableFuture<IOException> result;boolean first;
            synchronized(this) {
                first=closing==null;
                if(first){closing=new CompletableFuture<>();closer=Thread.currentThread();}
                else if(closer==Thread.currentThread()&&!closing.isDone())throw new IOException("Reentrant archive input close");
                result=closing;
            }
            if(first) {
                IOException failure=null;
                try{handle.close();}catch(Exception error){failure=new IOException("Archive input close needs reconciliation",error);}
                result.complete(failure);
            }
            IOException failure=result.join();if(failure!=null)throw failure;
        }
    }
    private final Opener opener;
    private final Runnable checkScope;
    private final Object io=new Object();
    private final AtomicBoolean revoked=new AtomicBoolean(),attempted=new AtomicBoolean();
    private final AtomicReference<Owned> reader=new AtomicReference<>();
    private String identity;
    private long expected,received;
    private boolean failed,complete;
    public ExperimentalSelectedArchiveInput(Opener opener,Runnable checkScope) {
        this.opener=Objects.requireNonNull(opener);this.checkScope=Objects.requireNonNull(checkScope);
    }
    private void active()throws IOException {
        if(revoked.get()||failed)throw new IOException("Archive input revoked");
        try{checkScope.run();}catch(RuntimeException error){throw new IOException("Archive input scope unavailable",error);}
    }
    private void closeReader()throws IOException {
        Owned owner=reader.get();if(owner==null)return;
        owner.close();reader.compareAndSet(owner,null);
    }
    private void unchanged(Owned owner)throws IOException {
        if(owner.handle.size()!=expected||!identity.equals(owner.handle.identity()))
            throw new IOException("Archive input changed");
    }
    public long begin()throws IOException {
        synchronized(io) {
            active();if(!attempted.compareAndSet(false,true))throw new IOException("Archive input already started");
            try {
                Owned owner=new Owned(opener.openReader());reader.set(owner);active();
                identity=owner.handle.identity();expected=owner.handle.size();
                if(identity==null||identity.isEmpty()||expected<59||expected>ExperimentalEncryptedArchiveFile.MAX_BYTES)
                    throw new IOException("Archive input bounds/identity");
                active();return expected;
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public byte[] read()throws IOException {
        synchronized(io) {
            active();if(complete)return null;
            Owned owner=reader.get();if(owner==null)throw new IOException("Archive input not started");
            try {
                unchanged(owner);
                int maximum=(int)Math.min(ExperimentalEncryptedArchiveFile.CHUNK_BYTES,expected-received+1);
                byte[] bytes=new byte[maximum];
                int count=owner.handle.read(bytes,0,maximum);active();unchanged(owner);
                if(count<0) {
                    if(received!=expected)throw new IOException("Archive input truncated");
                    closeReader();active();complete=true;return null;
                }
                if(count==0||count>maximum||count>expected-received)throw new IOException("Archive input stalled/trailing/bounds");
                received+=count;return Arrays.copyOf(bytes,count);
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void interrupt()throws IOException {
        revoked.set(true);IOException failure=null;
        try{opener.interrupt();}catch(Exception error){failure=new IOException("Archive input interrupt failed",error);}
        try{closeReader();}catch(IOException error){failure=failure==null?error:failure;}
        synchronized(io){try{closeReader();}catch(IOException error){failure=failure==null?error:failure;}}
        if(failure!=null)throw failure;
    }
    @Override public void close()throws IOException {interrupt();}
}
