package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** One bounded read-only key input. Actual kit authentication belongs to core.
 * Trusted opener supplies local regular seekable descriptor; no write API here.
 */
public final class ExperimentalRecoveryKitInput implements AutoCloseable {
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
                else if(closer==Thread.currentThread()&&!closing.isDone())throw new IOException("Reentrant input close");
                result=closing;
            }
            if(first) {
                IOException failure=null;
                try{handle.close();}catch(Exception error){failure=new IOException("Recovery input close needs reconciliation",error);}
                result.complete(failure);
            }
            IOException failure=result.join();if(failure!=null)throw failure;
        }
    }
    private final Opener opener;
    private final Runnable checkScope;
    private final Object io=new Object();
    private final AtomicBoolean revoked=new AtomicBoolean(),attempted=new AtomicBoolean();
    private final AtomicReference<byte[]> pending=new AtomicReference<>();
    private final AtomicReference<Owned> reader=new AtomicReference<>();
    public ExperimentalRecoveryKitInput(Opener opener,Runnable checkScope) {
        this.opener=Objects.requireNonNull(opener);this.checkScope=Objects.requireNonNull(checkScope);
    }
    private void active()throws IOException {
        if(revoked.get())throw new IOException("Recovery input revoked");
        try{checkScope.run();}catch(RuntimeException error){throw new IOException("Recovery input scope unavailable",error);}
    }
    private void closeReader()throws IOException {
        Owned owner=reader.get();if(owner==null)return;
        owner.close();reader.compareAndSet(owner,null);
    }
    public byte[] read()throws IOException {
        synchronized(io) {
            active();if(!attempted.compareAndSet(false,true))throw new IOException("Recovery input already read");
            byte[] bytes=new byte[ExperimentalRecoveryKitFile.KIT_BYTES+1];pending.set(bytes);
            try {
                Owned owner=new Owned(opener.openReader());reader.set(owner);active();
                String identity=owner.handle.identity();
                if(identity==null||identity.isEmpty()||owner.handle.size()!=ExperimentalRecoveryKitFile.KIT_BYTES)
                    throw new IOException("Recovery input bounds/identity");
                int count=0;
                while(count<bytes.length) {
                    active();int received=owner.handle.read(bytes,count,bytes.length-count);active();
                    if(received<0)break;
                    if(received==0||received>bytes.length-count)throw new IOException("Recovery input stalled/bounds");
                    count+=received;
                }
                if(count!=ExperimentalRecoveryKitFile.KIT_BYTES||
                    owner.handle.size()!=ExperimentalRecoveryKitFile.KIT_BYTES||!identity.equals(owner.handle.identity()))
                    throw new IOException("Recovery input changed/bounds");
                closeReader();active();
                return Arrays.copyOf(bytes,ExperimentalRecoveryKitFile.KIT_BYTES);
            } finally {
                Arrays.fill(bytes,(byte)0);pending.compareAndSet(bytes,null);closeReader();
            }
        }
    }
    public void interrupt()throws IOException {
        revoked.set(true);byte[] bytes=pending.getAndSet(null);if(bytes!=null)Arrays.fill(bytes,(byte)0);
        IOException failure=null;
        try{opener.interrupt();}catch(IOException error){failure=error;}
        try{closeReader();}catch(IOException error){failure=failure==null?error:failure;}
        synchronized(io){try{closeReader();}catch(IOException error){failure=failure==null?error:failure;}}
        if(failure!=null)throw failure;
    }
    @Override public void close()throws IOException {interrupt();}
}
