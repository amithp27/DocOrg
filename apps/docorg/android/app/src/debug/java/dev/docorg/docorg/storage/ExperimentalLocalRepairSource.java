package dev.docorg.docorg.storage;

import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;

/** Debug-only read capability for recovery after OLD device-key loss. No key,
 * plaintext, arbitrary filename, write, reset, deletion or enumeration API.
 * Construct BEFORE begin and retain this exact owner after any failed open or
 * cleanup. Public syntax/locked bytes are untrusted until portable root/history
 * authentication. Not an authorization to publish/adopt another enrollment.
 */
public final class ExperimentalLocalRepairSource implements AutoCloseable {
    public static final int CHUNK_BYTES = 65536, HEAD_BYTES = 129;
    private final Path appRoot;
    private final ExperimentalStorageCoordinator.DirectorySync sync;
    private final Runnable checkScope;
    private final AtomicBoolean revoked = new AtomicBoolean();
    private final Object io = new Object();
    private volatile ExperimentalStorageCoordinator.Lease store;
    private ExperimentalEnrollmentRegistry registry;
    private AutoCloseable pin;
    private InputStream reader;
    private long received;
    private byte[] selectedHead;
    private boolean attempted, opened, failed, closed;

    public static final class Snapshot {
        private final byte[] record, vault, enrollment, key, store, head;
        private Snapshot(ExperimentalEnrollmentRegistry.Snapshot state, byte[] head) {
            record=state.record();vault=state.reservation.vaultId();
            enrollment=state.reservation.enrollmentId();key=state.reservation.keyId();
            store=state.reservation.storeId();this.head=head.clone();
        }
        public byte[] record(){return record.clone();}
        public byte[] vaultId(){return vault.clone();}
        public byte[] enrollmentId(){return enrollment.clone();}
        public byte[] keyId(){return key.clone();}
        public byte[] storeId(){return store.clone();}
        public byte[] head(){return head.clone();}
    }

    /** appRoot is supplied by the native app, NEVER a channel argument. */
    public ExperimentalLocalRepairSource(Path appRoot,
            ExperimentalStorageCoordinator.DirectorySync sync, Runnable checkScope) {
        this.appRoot=Objects.requireNonNull(appRoot).toAbsolutePath().normalize();
        this.sync=Objects.requireNonNull(sync);this.checkScope=Objects.requireNonNull(checkScope);
    }
    private static byte[] id(String value)throws IOException {
        if(value==null || !value.matches("[0-9a-f]{32}") || value.matches("0{32}"))
            throw new IOException("Repair identity bounds");
        byte[] bytes=new byte[16];
        for(int i=0;i<16;i++)bytes[i]=(byte)Integer.parseInt(value.substring(i*2,i*2+2),16);
        return bytes;
    }
    private static String hex(byte[] value) {
        StringBuilder out=new StringBuilder();for(byte b:value)out.append(String.format("%02x",b&255));
        return out.toString();
    }
    private void active()throws IOException {
        if(revoked.get() || failed || closed)throw new IOException("Repair source revoked");
        try{checkScope.run();}catch(RuntimeException error){throw new IOException("Repair source scope unavailable",error);}
        if(revoked.get() || failed || closed)throw new IOException("Repair source revoked");
    }
    private void reading()throws IOException {
        active();if(!opened)throw new IOException("Repair source not open");
        store.checkOwnership();
        if(!Arrays.equals(selectedHead,store.readHead()))throw new IOException("Repair source head changed");
        active();
    }
    private Path existing(String name)throws IOException {
        if(!appRoot.equals(appRoot.toRealPath()) || !Files.isDirectory(appRoot,LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Repair app root identity");
        Path path=appRoot.resolve(name);
        if(!Files.isDirectory(path,LinkOption.NOFOLLOW_LINKS) || !path.equals(path.toRealPath()))
            throw new IOException("Repair directory missing or aliased; preserve state");
        return path;
    }
    /** Own both process leases and pin the exact head; never consult Keystore.
     * Coordination lock files may be created/synced; vault data is read-only.
     */
    public Snapshot begin(String locator)throws IOException {
        synchronized(io) {
            active();if(attempted)throw new IOException("Repair source already attempted");
            attempted=true;
            try {
                byte[] enrollment=id(locator);
                registry=ExperimentalEnrollmentRegistry.open(existing("docsafe-enrollment-proof-"+locator),sync);
                active();
                ExperimentalEnrollmentRegistry.Snapshot state=registry.load();
                if(!state.generationStarted || state.record()==null ||
                        !Arrays.equals(enrollment,state.reservation.enrollmentId()))
                    throw new IOException("Repair enrollment incomplete or mismatched");
                store=ExperimentalStorageCoordinator.acquire(existing("docsafe-enrolled-store-"+hex(state.reservation.storeId())),sync);
                active();selectedHead=store.readHead();
                if(selectedHead==null || selectedHead.length!=HEAD_BYTES)
                    throw new IOException("Repair head missing or unsupported");
                pin=store.pinSnapshot(selectedHead);active();
                Snapshot result=new Snapshot(state,selectedHead);opened=true;return result;
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public void beginObject(String objectId)throws IOException {
        synchronized(io) {
            try {
                reading();id(objectId);
                if(reader!=null)throw new IOException("Repair reader already owned");
                reader=store.readObject(objectId);received=0;active();
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    public byte[] head()throws IOException {
        synchronized(io) {
            try{reading();return selectedHead.clone();}
            catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    /** At most64KiB. Caller must authenticate expected length/digest/AEAD/EOF;
     * null is exact stream EOF, not a proof of complete wallet recovery.
     */
    public byte[] read()throws IOException {
        synchronized(io) {
            try {
                reading();if(reader==null)throw new IOException("No repair reader");
                byte[] bytes=new byte[CHUNK_BYTES];int count=reader.read(bytes);
                reading();
                if(count<0){closeObject();return null;}
                if(count==0 || count>CHUNK_BYTES || received+count>ExperimentalStorageCoordinator.MAX_OBJECT_BYTES)
                    throw new IOException("Repair object bounds");
                received+=count;return Arrays.copyOf(bytes,count);
            } catch(IOException|RuntimeException error){failed=true;throw error;}
        }
    }
    /** Explicit early reader close; does not advance to another object. */
    public void closeObject()throws IOException {
        synchronized(io) {if(reader!=null){reader.close();reader=null;}}
    }
    /** Immediate revocation before a worker joins regular-file IO/lease cleanup. */
    public void requestCancellation() {
        revoked.set(true);ExperimentalStorageCoordinator.Lease lease=store;
        if(lease!=null)lease.requestCancellation();
    }
    /** Worker only: may wait for regular-file IO. A failed handle/lease remains
     * owned; callers must not drop this object or admit replacement as success.
     */
    @Override public void close()throws IOException {
        requestCancellation();
        synchronized(io) {
            if(closed)return;
            IOException failure=null;
            try{closeObject();}catch(Exception error){failure=new IOException("Repair reader cleanup failed",error);}
            if(pin!=null)try{pin.close();pin=null;}catch(Exception error){if(failure==null)failure=new IOException("Repair pin cleanup failed",error);}
            if(store!=null)try{store.close();store=null;}catch(Exception error){if(failure==null)failure=new IOException("Repair store cleanup failed",error);}
            if(registry!=null)try{registry.close();registry=null;}catch(Exception error){if(failure==null)failure=new IOException("Repair enrollment cleanup failed",error);}
            if(failure!=null)throw failure;
            opened=false;closed=true;
        }
    }
}
