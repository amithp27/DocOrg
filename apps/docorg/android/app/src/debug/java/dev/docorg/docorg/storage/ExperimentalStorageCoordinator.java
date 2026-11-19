package dev.docorg.docorg.storage;

import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.channels.FileLock;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.Iterator;

/**
 * Debug-only opaque-byte storage candidate, Android API 26+. Synthetic data only.
 * Owns one process-wide admission slot and one lock descriptor per directory.
 * Does not authenticate ciphertext/catalogs, protect against hostile same-UID
 * code, supply a durable anti-rollback anchor, or admit a production format.
 */
public final class ExperimentalStorageCoordinator {
    private static final Map<Path, Boolean> BUSY = new HashMap<>();
    public static final int MAX_HEAD_BYTES = 65536;
    public static final int MAX_LAYOUT_CONTROL_BYTES = 65536;
    public static final long MAX_OBJECT_BYTES = 252L * 1024 * 1024;
    // Matches the portable candidate's 250MiB + bounded secretstream framing.
    public static final long MAX_PRESERVATION_OBJECT_BYTES = 262228106L;
    public static final int MAX_PRESERVATION_OBJECTS = 4096;
    public static final int MAX_TEMPORARY_FILES = 4096;
    public static final long MAX_PRESERVATION_BYTES = 8L * 1024 * 1024 * 1024;

    public static final class PreservationObject {
        private final String objectId;
        private final long length;
        private PreservationObject(String objectId, long length) {
            this.objectId = objectId; this.length = length;
        }
        public String objectId() { return objectId; }
        public long length() { return length; }
    }

    /** Opaque namespace inventory: at most128rows per call under one pinned lease.
     * Includes unknown/zero-byte canonical objects; no authentication/publication or
     * file deletion. Caller registers this owner BEFORE start, and retries close.
     * A failed page is terminal and never returns a successful partial inventory. */
    public static final class ExperimentalPagedObjectInventory implements AutoCloseable {
        public static final int MAX_OBJECTS = 100000;
        public static final int PAGE_SIZE = 128;
        private final ExperimentalStorageCoordinator.Lease lease;
        private final Path root;
        private final ExperimentalStorageCoordinator.ActiveSession active;
        private AutoCloseable pin;
        private DirectoryStream<Path> directory;
        private Iterator<Path> iterator;
        private byte[] expected;
        private int objects, entries;
        private long total;
        private boolean started, failed, done, closed;
        ExperimentalPagedObjectInventory(ExperimentalStorageCoordinator.Lease lease,
                Path root, ExperimentalStorageCoordinator.ActiveSession active) {
            this.lease=lease;this.root=root;this.active=active;
        }
        private void check() throws IOException {
            if(closed || failed)throw new IOException("Inventory unavailable");
            lease.checkSession(active);lease.checkOwnership();
            if(started && !Arrays.equals(expected,lease.readHead()))throw new IOException("Inventory head changed");
        }
        public synchronized void start(byte[] reviewedHead) throws Exception {
            if(started || closed || failed)throw new IOException("Inventory is one-shot");
            expected=reviewedHead==null?null:reviewedHead.clone();
            try {
                lease.checkSession(active);lease.checkOwnership();
                pin=lease.pinSnapshot(expected);started=true;
                directory=Files.newDirectoryStream(root);iterator=directory.iterator();
                check();
            } catch(Exception error) { failed=true;throw error; }
        }
        public static final class Page {
            public final List<Map<String,Object>> rows;
            public final boolean done;
            private Page(List<Map<String,Object>> rows,boolean done) {
                this.rows=Collections.unmodifiableList(rows);this.done=done;
            }
        }
        public synchronized Page next() throws IOException {
            if(!started || done)throw new IOException("Inventory page unavailable");
            try {
                check();List<Map<String,Object>> result=new ArrayList<>();
                while(result.size()<PAGE_SIZE && iterator.hasNext()) {
                    lease.checkSession(active);lease.checkOwnership();
                    Path entry=iterator.next();
                    if(++entries>MAX_OBJECTS+2)throw new IOException("Inventory entry budget");
                    BasicFileAttributes attributes=Files.readAttributes(entry,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
                    if(!attributes.isRegularFile() || attributes.fileKey()==null || !entry.equals(entry.toRealPath()))
                        throw new IOException("Unsupported inventory identity");
                    String name=entry.getFileName().toString();
                    if(name.equals("head.enc") || name.equals("coordinator.lock"))continue;
                    if(!name.matches("[0-9a-f]{32}\\.enc") || name.matches("0{32}\\.enc"))
                        throw new IOException("Unsupported inventory artifact");
                    long length=attributes.size();
                    if(++objects>MAX_OBJECTS || length<0 || length>ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECT_BYTES ||
                        length>ExperimentalStorageCoordinator.MAX_PRESERVATION_BYTES-total)
                        throw new IOException("Inventory byte/object budget");
                    total+=length;
                    Map<String,Object> row=new HashMap<>();row.put("id",name.substring(0,32));row.put("length",length);result.add(row);
                }
                check();done=!iterator.hasNext();
                return new Page(result,done);
            } catch(IOException | RuntimeException error) {failed=true;throw error;}
        }
        @Override public synchronized void close() throws Exception {
            // Revoke first. Retain each exact resource until its close succeeds.
            closed=true;
            if(directory!=null){directory.close();directory=null;iterator=null;}
            if(pin!=null){pin.close();pin=null;}
        }
    }

    public interface DirectorySync { void sync(Path directory) throws IOException; }
    public interface Checkpoint { void reach(String step) throws IOException; }
    public interface ActiveSession { void check() throws IOException; }

    /** Root must already be an isolated application-owned, non-symlink directory. */
    public static Lease acquire(Path requestedRoot, DirectorySync sync) throws IOException {
        Path root = requestedRoot.toAbsolutePath().normalize();
        if (!root.equals(root.toRealPath())) throw new IOException("Aliased storage root");
        Object rootKey = identity(root, true);
        synchronized (BUSY) {
            if (Boolean.TRUE.equals(BUSY.get(root))) throw new IOException("Storage busy");
            BUSY.put(root, true); // Reserve before opening ANY other lock descriptor.
        }
        FileChannel channel = null;
        FileLock lock = null;
        try {
            Path path = root.resolve("coordinator.lock");
            channel = FileChannel.open(path, StandardOpenOption.CREATE,
                    StandardOpenOption.READ, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS);
            Object lockKey = identity(path, false);
            lock = channel.tryLock();
            if (lock == null) throw new IOException("Another process owns storage");
            if (!rootKey.equals(identity(root, true)) || !lockKey.equals(identity(path, false)))
                throw new IOException("Storage identity changed");
            sync.sync(root);
            return new Lease(root, rootKey, lockKey, channel, lock, sync);
        } catch (Throwable failure) {
            boolean closed = false;
            try {
                if (lock != null) lock.release();
                if (channel != null) channel.close();
                closed = true;
            } catch (Throwable cleanup) { failure.addSuppressed(cleanup); }
            if (closed) synchronized (BUSY) { BUSY.put(root, false); }
            if (failure instanceof IOException) throw (IOException) failure;
            if (failure instanceof RuntimeException) throw (RuntimeException) failure;
            if (failure instanceof Error) throw (Error) failure;
            throw new IOException(failure);
        }
    }

    private static Object identity(Path path, boolean directory) throws IOException {
        BasicFileAttributes attrs = Files.readAttributes(path, BasicFileAttributes.class,
                LinkOption.NOFOLLOW_LINKS);
        if ((directory ? !attrs.isDirectory() : !attrs.isRegularFile()) || attrs.fileKey() == null)
            throw new IOException("Unsupported storage identity");
        return attrs.fileKey();
    }

    private static void id(String value) throws IOException {
        if (value == null || !value.matches("[0-9a-f]{32}")) throw new IOException("Invalid object ID");
    }

    public static final class Lease implements AutoCloseable {
        private final Path root;
        private final Object rootKey, lockKey;
        private final FileChannel channel;
        private final FileLock lock;
        private final DirectorySync sync;
        private boolean closed,rawControlReading;
        private FileChannel rawControlInput;
        /** Private debug-host fault seam; never a scope/authentication substitute. */
        private interface RawControlIo {
            void finalMetadataIo() throws IOException;
            void close(FileChannel exact) throws IOException;
        }
        private RawControlIo rawControlIo=new RawControlIo(){
            public void finalMetadataIo()throws IOException{}
            public void close(FileChannel exact)throws IOException{exact.close();}
        };
        private void closeRawControlInput()throws IOException {
            if(rawControlInput!=null){
                rawControlIo.close(rawControlInput);
                if(rawControlInput.isOpen())throw new IOException("Raw control close did not join exact channel");
                rawControlInput=null;
            }
        }
        private Object packedBarrier;
        private Object packedSession;
        private boolean packedMutating;
        private final java.util.Set<Object> packedPins = new java.util.HashSet<>();
        private int readers;
        private int snapshots;
        private ObjectWrite activeWriter;
        private PreservationTarget preservationTarget;
        private final java.util.concurrent.atomic.AtomicBoolean cancelled =
                new java.util.concurrent.atomic.AtomicBoolean();

        private Lease(Path root, Object rootKey, Object lockKey, FileChannel channel,
                FileLock lock, DirectorySync sync) {
            this.root = root; this.rootKey = rootKey; this.lockKey = lockKey;
            this.channel = channel; this.lock = lock; this.sync = sync;
        }

        private void checkIdentity() throws IOException {
            if (closed || !lock.isValid() || !rootKey.equals(identity(root, true)) ||
                    !lockKey.equals(identity(root.resolve("coordinator.lock"), false)))
                throw new IOException("Storage lease invalid");
        }

        private void check() throws IOException {
            checkIdentity();
            if(rawControlReading || rawControlInput!=null)throw new IOException("Metadata control IO active/retained");
            if(packedBarrier!=null || packedSession!=null)throw new IOException("Explicit packed owner/session active");
            // Legacy APIs cannot enumerate/read an authenticated packed namespace.
            // Refuse it instead of silently omitting packed-only or orphan bytes.
            if(Files.exists(root.resolve("layout.enc"),LinkOption.NOFOLLOW_LINKS))
                throw new IOException("Packed layout requires its generation reader");
        }
        /** Explicit future packed-session admission check. Caller must already
         * authenticate the enrolled packed capability/layout in Core. This only
         * checks native lock/path/liveness and never enables ordinary old APIs. */
        public synchronized void checkPackedAdmission(ActiveSession session) throws IOException {
            checkIdentity();checkSession(session);checkIdentity();checkSession(session);
        }
        synchronized void beginPackedBarrier(Object owner,ActiveSession session) throws IOException {
            checkIdentity();checkSession(session);
            if(owner==null || rawControlReading || rawControlInput!=null || packedSession!=null || packedBarrier!=null || readers!=0 || snapshots!=0 || activeWriter!=null || preservationTarget!=null)
                throw new IOException("Packed-layout dependencies active");
            packedBarrier=owner;
        }
        synchronized void endPackedBarrier(Object owner) throws IOException {
            checkIdentity();if(packedBarrier!=owner)throw new IOException("Foreign packed-layout owner");packedBarrier=null;
        }
        synchronized void pinPackedGeneration(Object owner,ActiveSession session) throws IOException {
            checkIdentity();checkSession(session);
            if(owner==null || rawControlReading || rawControlInput!=null || packedMutating || packedBarrier!=null || activeWriter!=null || preservationTarget!=null || !packedPins.add(owner))
                throw new IOException("Packed generation unavailable");
            snapshots++;
        }
        synchronized void releasePackedGeneration(Object owner) throws IOException {
            checkIdentity();if(!packedPins.remove(owner))throw new IOException("Foreign generation pin");snapshots--;
        }
        synchronized void checkPackedScope(Object owner,ActiveSession session) throws IOException {
            checkIdentity();checkSession(session);
            if(packedBarrier!=owner && packedSession!=owner && !packedPins.contains(owner))throw new IOException("Packed scope revoked");
            checkIdentity();checkSession(session);
        }
        synchronized Path packedRoot(Object owner) throws IOException {
            checkIdentity();if(packedBarrier!=owner && packedSession!=owner && !packedPins.contains(owner))throw new IOException("Foreign packed scope");return root;
        }
        synchronized void syncPackedDirectory(Object owner,ActiveSession session) throws IOException {
            checkPackedScope(owner,session);sync.sync(root);checkPackedScope(owner,session);
        }
        // Native provenance is lease/capability identity, never a MAC assertion.
        synchronized void beginPackedSession(Object owner,ActiveSession session)throws IOException {
            checkPackedAdmission(session);
            if(owner==null || rawControlReading || rawControlInput!=null || packedSession!=null || packedBarrier!=null || readers!=0 || snapshots!=0 || activeWriter!=null || preservationTarget!=null)
                throw new IOException("Packed session dependencies active");
            packedSession=owner;
        }
        synchronized void endPackedSession(Object owner)throws IOException {
            checkIdentity();if(packedSession!=owner || packedMutating || snapshots!=0)throw new IOException("Packed session still pinned/foreign");
            packedSession=null;
        }
        synchronized void mutatePackedSession(Object owner,ActiveSession session,ActiveSession operation)throws IOException {
            checkPackedScope(owner,session);
            if(packedSession!=owner || packedMutating || packedBarrier!=null || readers!=0 || snapshots!=0 || activeWriter!=null || preservationTarget!=null)
                throw new IOException("Packed mutation requires joined readers");
            packedMutating=true;
            try{operation.check();checkPackedScope(owner,session);}finally{packedMutating=false;}
        }
        interface PackedLayoutControl {
            byte[] read(Path path) throws IOException;
            Path stagedPath() throws IOException;
            void renaming();
        }
        /** Native layout-only CAS. Core must first authenticate BOTH complete
         * representations with the identical logical head. No retirement here. */
        synchronized void commitPackedLayout(Object owner,byte[] expectedLayout,byte[] expectedHead,
                byte[] nextLayout,ActiveSession session,PackedLayoutControl control,Checkpoint checkpoint) throws IOException {
            checkPackedScope(owner,session);
            if(packedBarrier!=owner || expectedHead==null || expectedHead.length!=129 || nextLayout==null ||
                    nextLayout.length<1 || nextLayout.length>MAX_HEAD_BYTES ||
                    (expectedLayout!=null && (expectedLayout.length<1 || expectedLayout.length>MAX_HEAD_BYTES)))
                throw new IOException("Invalid packed layout CAS");
            if(!Arrays.equals(expectedLayout,control.read(root.resolve("layout.enc"))) ||
                    !Arrays.equals(expectedHead,control.read(root.resolve("head.enc"))))throw new IOException("Stale packed layout/head");
            Path pending=control.stagedPath();
            if(!root.equals(pending.getParent()) || !pending.getFileName().toString().matches("[0-9a-f]{32}\\.pending"))
                throw new IOException("Foreign layout staging");
            identity(pending,false);
            if(!Arrays.equals(nextLayout,control.read(pending)))throw new IOException("Layout staging differs");
            checkpoint.reach("layout_before_rename");checkPackedScope(owner,session);
            // Recheck BOTH under the SAME exclusive native monitor/barrier.
            if(!Arrays.equals(expectedLayout,control.read(root.resolve("layout.enc"))) ||
                    !Arrays.equals(expectedHead,control.read(root.resolve("head.enc"))))throw new IOException("Stale packed layout/head");
            control.renaming();
            Files.move(pending,root.resolve("layout.enc"),StandardCopyOption.ATOMIC_MOVE,StandardCopyOption.REPLACE_EXISTING);
            checkpoint.reach("layout_renamed");sync.sync(root);checkpoint.reach("layout_directory_synced");
            checkPackedScope(owner,session);
            if(!Arrays.equals(nextLayout,control.read(root.resolve("layout.enc"))) ||
                    !Arrays.equals(expectedHead,control.read(root.resolve("head.enc"))))throw new IOException("Layout CAS readback differs");
        }

        /** Validate descriptor/path identity for a sibling owner under this lease. */
        public synchronized void checkOwnership() throws IOException { check(); }

        /** Exact live lease check for asynchronous data replies. Cleanup reads
         * may still use readHead after cancellation; ordinary head replies may not. */
        public synchronized void checkActive(ActiveSession session) throws IOException {
            check(); checkSession(session); check();
        }

        /** Requests interruption at the next I/O boundary; does not stop a stalled source. */
        public void requestCancellation() { cancelled.set(true); }

        /**
         * Worker-thread barrier: after return, publication has either committed
         * before this barrier or been rejected. Never call on the Android UI
         * thread: an unresponsive input can delay it. Reopen/reconcile on error.
         */
        public void invalidateAndAwait() {
            requestCancellation();
            synchronized (this) { /* join an in-flight synchronized publication */ }
        }

        private void checkSession(ActiveSession session) throws IOException {
            if (cancelled.get()) throw new IOException("Storage session revoked");
            session.check();
            if (cancelled.get()) throw new IOException("Storage session revoked");
        }

        /** Allocate only; caller must retain before start/any IO. */
        public synchronized ExperimentalPagedObjectInventory newPagedInventory(ActiveSession session) throws IOException {
            check();checkSession(session);
            return new ExperimentalPagedObjectInventory(this,root,session);
        }

        /** Pins a cooperating snapshot across all its separately opened readers. */
        public synchronized AutoCloseable pinSnapshot(byte[] expectedHead) throws IOException {
            check();
            if (activeWriter != null || preservationTarget != null) throw new IOException("Object write/target active");
            if (!Arrays.equals(readHead(), expectedHead)) throw new IOException("Stale snapshot");
            snapshots++;
            return new AutoCloseable() {
                private boolean released;
                @Override public void close() {
                    synchronized (Lease.this) {
                        if (!released) { snapshots--; released = true; }
                    }
                }
            };
        }

        /** Opaque bounded head; its authenticity and schema are the caller's responsibility. */
        public synchronized byte[] readHead() throws IOException {
            check();
            Path head = root.resolve("head.enc");
            if (!Files.exists(head, LinkOption.NOFOLLOW_LINKS)) { check(); return null; }
            identity(head, false);
            try (FileChannel input = FileChannel.open(head, StandardOpenOption.READ,
                    LinkOption.NOFOLLOW_LINKS)) {
                long length = input.size();
                if (length < 1 || length > MAX_HEAD_BYTES) throw new IOException("Invalid head size");
                ByteBuffer bytes = ByteBuffer.allocate((int) length);
                while (bytes.hasRemaining()) {
                    if (input.read(bytes) < 0) throw new IOException("Truncated head");
                }
                if (input.read(ByteBuffer.allocate(1)) != -1) throw new IOException("Head grew");
                check();
                return bytes.array();
            }
        }

        /** Purpose-separated pre-authentication metadata bootstrap. Reads ONLY
         * opaque head.enc under the actual exclusive lease; no layout parsing,
         * PackedAdmission, object IO, keys or write capability. Returned bytes
         * remain untrusted until Core authenticates record/head/selection guards.
         * A failed channel close remains owned here and is retried by lease.close.
         */
        public synchronized byte[] readUntrustedHeadControl(ActiveSession metadataOwner)throws IOException {
            checkIdentity();
            if(metadataOwner==null || rawControlReading || rawControlInput!=null || packedBarrier!=null || packedSession!=null ||
                    packedMutating || readers!=0 || snapshots!=0 || !packedPins.isEmpty() || activeWriter!=null || preservationTarget!=null)
                throw new IOException("Metadata control owner/dependencies unavailable");
            rawControlReading=true;
            try {
                Throwable failure=null;byte[] result=null;
                try {
                    checkSession(metadataOwner);checkIdentity();Path path=root.resolve("head.enc");
                    if(!Files.exists(path,LinkOption.NOFOLLOW_LINKS)) {
                        checkSession(metadataOwner);checkIdentity();
                        if(Files.exists(path,LinkOption.NOFOLLOW_LINKS))throw new IOException("Metadata head appeared");
                    }else {
                        Object key=identity(path,false);
                        BasicFileAttributes before=Files.readAttributes(path,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
                        long length=before.size();if(length<1 || length>MAX_HEAD_BYTES)throw new IOException("Metadata head bounds");
                        rawControlInput=FileChannel.open(path,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS);
                        result=new byte[(int)length];ByteBuffer bytes=ByteBuffer.wrap(result);
                        if(rawControlInput.size()!=length)throw new IOException("Metadata head length changed");
                        while(bytes.hasRemaining()) {
                            checkSession(metadataOwner);checkIdentity();
                            if(rawControlInput.read(bytes)<=0)throw new IOException("Metadata head truncated/nonprogressing");
                        }
                        if(rawControlInput.read(ByteBuffer.allocate(1))!=-1)throw new IOException("Metadata head grew");
                        checkSession(metadataOwner);checkIdentity();
                        // Confirm the same descriptor and final path/size metadata.
                        rawControlInput.position(0);ByteBuffer confirm=ByteBuffer.allocate((int)length);
                        while(confirm.hasRemaining())if(rawControlInput.read(confirm)<=0)throw new IOException("Metadata head changed during confirmation");
                        if(!Arrays.equals(result,confirm.array()) || rawControlInput.read(ByteBuffer.allocate(1))!=-1)throw new IOException("Metadata head bytes changed");
                        checkSession(metadataOwner);checkIdentity();
                        BasicFileAttributes after=Files.readAttributes(path,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
                        if(!key.equals(identity(path,false)) || !key.equals(before.fileKey()) || after.size()!=length ||
                                !before.lastModifiedTime().equals(after.lastModifiedTime()) || rawControlInput.size()!=length)
                            throw new IOException("Metadata head identity/size changed");
                    }
                    rawControlIo.finalMetadataIo();
                }catch(IOException|RuntimeException|Error error){failure=error;throw error;}
                finally {
                    try{closeRawControlInput();}
                    catch(IOException|RuntimeException cleanup){if(failure!=null)failure.addSuppressed(cleanup);else throw cleanup;}
                }
                // Successful delivery is AFTER actual descriptor cleanup and all
                // native metadata IO. checkSession checks cancellation after its
                // callback too; no bytes escape if final IO/close revoked ownership.
                checkIdentity();checkSession(metadataOwner);return result;
            }finally{rawControlReading=false;}
        }

        /** Opaque pre-authentication copies only; no layout/MAC validity claim. */
        public static final class UntrustedPackedControls {
            private final byte[] head,layout;
            private UntrustedPackedControls(byte[] head,byte[] layout){this.head=copy(head);this.layout=copy(layout);}
            private static byte[] copy(byte[] value){return value==null?null:value.clone();}
            public byte[] head(){return copy(head);}
            public byte[] layout(){return copy(layout);}
        }
        private enum ControlKind {HEAD,LAYOUT}
        private static final class ControlSnapshot {
            final byte[] bytes;final Object key;final java.nio.file.attribute.FileTime modified;
            ControlSnapshot(byte[] bytes,Object key,java.nio.file.attribute.FileTime modified){this.bytes=bytes;this.key=key;this.modified=modified;}
        }
        private Path controlPath(ControlKind kind){return root.resolve(kind==ControlKind.HEAD?"head.enc":"layout.enc");}
        private void requireControlSnapshot(ControlKind kind,ControlSnapshot expected)throws IOException {
            Path path=controlPath(kind);
            if(expected.bytes==null){if(Files.exists(path,LinkOption.NOFOLLOW_LINKS))throw new IOException("Control appeared");return;}
            BasicFileAttributes attributes=Files.readAttributes(path,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
            if(!expected.key.equals(identity(path,false)) || attributes.size()!=expected.bytes.length || !expected.modified.equals(attributes.lastModifiedTime()))
                throw new IOException("Packed control identity/size changed");
        }
        private ControlSnapshot readFixedControl(ControlKind kind,ActiveSession metadataOwner)throws IOException {
            checkIdentity();checkSession(metadataOwner);Path path=controlPath(kind);Throwable failure=null;
            ControlSnapshot snapshot;
            try {
                if(!Files.exists(path,LinkOption.NOFOLLOW_LINKS))snapshot=new ControlSnapshot(null,null,null);
                else {
                    Object key=identity(path,false);BasicFileAttributes attributes=Files.readAttributes(path,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
                    long length=attributes.size();int maximum=kind==ControlKind.HEAD?MAX_HEAD_BYTES:MAX_LAYOUT_CONTROL_BYTES;
                    if(length<1 || length>maximum)throw new IOException("Packed control bounds");
                    rawControlInput=FileChannel.open(path,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS);
                    if(rawControlInput.size()!=length)throw new IOException("Packed control length changed");
                    byte[] bytes=new byte[(int)length];ByteBuffer buffer=ByteBuffer.wrap(bytes);
                    while(buffer.hasRemaining()){
                        checkIdentity();checkSession(metadataOwner);
                        if(rawControlInput.read(buffer)<=0)throw new IOException("Packed control truncated/nonprogressing");
                    }
                    if(rawControlInput.read(ByteBuffer.allocate(1))!=-1)throw new IOException("Packed control grew");
                    snapshot=new ControlSnapshot(bytes,key,attributes.lastModifiedTime());
                }
            }catch(IOException|RuntimeException|Error error){failure=error;throw error;}
            finally{
                try{closeRawControlInput();}
                catch(IOException|RuntimeException cleanup){if(failure!=null)failure.addSuppressed(cleanup);else throw cleanup;}
            }
            requireControlSnapshot(kind,snapshot);checkIdentity();checkSession(metadataOwner);return snapshot;
        }
        /** Fixed head.enc/layout.enc pair bootstrap under one exclusive lease.
         * No caller path, object IO, layout parsing or packed-session admission.
         * Re-read both controls and validate identities after every descriptor
         * close. A failed close remains in the same ledger for lease.close retry.
         */
        public synchronized UntrustedPackedControls readUntrustedPackedControls(ActiveSession metadataOwner)throws IOException {
            checkIdentity();
            if(metadataOwner==null || rawControlReading || rawControlInput!=null || packedBarrier!=null || packedSession!=null ||
                    packedMutating || readers!=0 || snapshots!=0 || !packedPins.isEmpty() || activeWriter!=null || preservationTarget!=null)
                throw new IOException("Packed metadata owner/dependencies unavailable");
            rawControlReading=true;
            try {
                ControlSnapshot head=readFixedControl(ControlKind.HEAD,metadataOwner),layout=readFixedControl(ControlKind.LAYOUT,metadataOwner);
                ControlSnapshot repeatedHead=readFixedControl(ControlKind.HEAD,metadataOwner),repeatedLayout=readFixedControl(ControlKind.LAYOUT,metadataOwner);
                if(!Arrays.equals(head.bytes,repeatedHead.bytes) || !Arrays.equals(layout.bytes,repeatedLayout.bytes))throw new IOException("Packed controls changed across pair readback");
                requireControlSnapshot(ControlKind.HEAD,head);requireControlSnapshot(ControlKind.LAYOUT,layout);
                rawControlIo.finalMetadataIo();
                // All descriptor cleanup precedes successful delivery/liveness.
                checkIdentity();checkSession(metadataOwner);return new UntrustedPackedControls(head.bytes,layout.bytes);
            }finally{rawControlReading=false;}
        }

        /**
         * Synthetic publication primitive: create/fsync an unreferenced object
         * without overwrite, fsync directory, stage/fsync head, atomically replace head,
         * fsync directory. Expected-head CAS prevents cooperating stale writers.
         * Caller must authenticate/verify ALL proposed bytes and references.
         * A failure after head rename is ambiguous: reopen/reconcile, never retry
         * blindly. Checkpoint is fault injection, not a production callback.
         */
        public synchronized void publish(String objectId, InputStream ciphertext,
                byte[] expectedHead, byte[] nextHead, ActiveSession session,
                Checkpoint checkpoint) throws IOException {
            check(); id(objectId);
            if (readers != 0 || snapshots != 0 || activeWriter != null || preservationTarget != null) throw new IOException("Snapshot readers/target active");
            if (nextHead == null || nextHead.length < 1 || nextHead.length > MAX_HEAD_BYTES)
                throw new IOException("Invalid proposed head");
            byte[] next = nextHead.clone();
            byte[] expected = expectedHead == null ? null : expectedHead.clone();
            if (!Arrays.equals(readHead(), expected)) throw new IOException("Stale head");
            installObject(objectId, ciphertext, session, checkpoint);
            commitHead(expected, next, session, () -> {}, checkpoint);
        }

        /** Installs immutable ciphertext without changing document visibility. */
        public synchronized void installObject(String objectId, InputStream ciphertext,
                ActiveSession session, Checkpoint checkpoint) throws IOException {
            try (ObjectWrite writer = beginObject(objectId, session, checkpoint)) {
                byte[] buffer = new byte[65536];
                for (int count; (count = ciphertext.read(buffer)) != -1;) {
                    if (count == 0) throw new IOException("Nonprogressing source");
                    writer.write(java.util.Arrays.copyOf(buffer, count));
                }
                writer.finish();
            }
        }

        /** Incremental channel API; one owned write, <=64 KiB per call. */
        public synchronized ObjectWrite beginObject(String objectId,
                ActiveSession session, Checkpoint checkpoint) throws IOException {
            if (preservationTarget != null) throw new IOException("Preservation target active");
            return beginObjectInternal(objectId, session, checkpoint, null);
        }

        private ObjectWrite beginObjectInternal(String objectId, ActiveSession session,
                Checkpoint checkpoint, PreservationTarget preservation) throws IOException {
            check(); id(objectId); checkSession(session);
            if (readers != 0 || snapshots != 0 || activeWriter != null)
                throw new IOException("Storage readers/writer active");
            FileChannel output = FileChannel.open(root.resolve(objectId + ".enc"),
                    StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS);
            ObjectWrite writer = new ObjectWrite(output, session, checkpoint, preservation);
            activeWriter = writer;
            try { checkpoint.reach("object_created"); return writer; }
            catch (IOException | RuntimeException failure) {
                try { writer.close(); } catch (IOException cleanup) { failure.addSuppressed(cleanup); }
                throw failure;
            }
        }

        public final class ObjectWrite implements AutoCloseable {
            private final FileChannel output;
            private final ActiveSession session;
            private final Checkpoint checkpoint;
            private final PreservationTarget preservation;
            private long bytes;
            private boolean closed, failed;
            private ObjectWrite(FileChannel output, ActiveSession session, Checkpoint checkpoint,
                    PreservationTarget preservation) {
                this.output = output; this.session = session; this.checkpoint = checkpoint;
                this.preservation = preservation;
            }
            private void checkWriting() throws IOException {
                check(); checkSession(session);
                if (closed || failed || activeWriter != this) throw new IOException("Object writer invalid");
                if (preservation != null) {
                    try { preservation.checkTarget(); }
                    catch (IOException failure) { failed = true; throw failure; }
                }
            }
            public void write(byte[] chunk) throws IOException {
                synchronized (Lease.this) {
                    checkWriting();
                    try {
                        if (chunk.length < 1 || chunk.length > 65536 || bytes + chunk.length >
                                (preservation == null ? MAX_OBJECT_BYTES : MAX_PRESERVATION_OBJECT_BYTES))
                            throw new IOException("Object write bounds");
                        if (preservation != null) preservation.reserveBytes(chunk.length);
                        bytes += chunk.length;
                        ByteBuffer buffer = ByteBuffer.wrap(chunk);
                        while (buffer.hasRemaining()) output.write(buffer);
                        checkpoint.reach("object_chunk");
                    } catch (IOException failure) { failed = true; throw failure; }
                }
            }
            public void finish() throws IOException {
                synchronized (Lease.this) {
                    checkWriting();
                    try {
                        if (bytes == 0 && preservation == null) throw new IOException("Empty object");
                        output.force(true);
                        checkpoint.reach("object_synced");
                        output.close(); closed = true; activeWriter = null;
                        check(); checkSession(session);
                        if (preservation != null) preservation.checkTarget();
                        // Complete ciphertext is still invisible until the head switch.
                        checkpoint.reach("object_closed");
                        sync.sync(root);
                        checkpoint.reach("object_directory_synced");
                        if (preservation != null) preservation.checkTarget();
                    } catch (IOException failure) { failed = true; throw failure; }
                }
            }
            /** Abort closes only its owned handle; unreferenced bytes are retained. */
            @Override public void close() throws IOException {
                synchronized (Lease.this) {
                    if (closed) return;
                    output.close(); closed = true;
                    if (activeWriter == this) activeWriter = null;
                }
            }
        }

        /**
         * One head switch can publish a fully verified multi-object restore or
         * metadata-only edit. Caller must authenticate the proposed catalog and
         * verify every mandatory dependency under this lease. Callback failure
         * preserves the old head; a callback is not a cryptographic proof.
         */
        public synchronized void commitHead(byte[] expectedHead, byte[] nextHead,
                ActiveSession session, ActiveSession verifyDependencies,
                Checkpoint checkpoint) throws IOException {
            check(); checkSession(session);
            if (readers != 0 || snapshots != 0 || activeWriter != null || preservationTarget != null) throw new IOException("Snapshot readers/target active");
            if (nextHead == null || nextHead.length < 1 || nextHead.length > MAX_HEAD_BYTES)
                throw new IOException("Invalid proposed head");
            byte[] next = nextHead.clone();
            byte[] expected = expectedHead == null ? null : expectedHead.clone();
            if (!Arrays.equals(readHead(), expected)) throw new IOException("Stale head");
            verifyDependencies.check();
            check(); checkSession(session);
            if (readers != 0 || snapshots != 0 || activeWriter != null || preservationTarget != null) throw new IOException("Unclosed dependency readers/target");
            String temporary = UUID.randomUUID().toString().replace("-", "");
            Path pending = root.resolve(temporary + ".pending");
            try (FileChannel output = FileChannel.open(pending, StandardOpenOption.CREATE_NEW,
                    StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS)) {
                ByteBuffer bytes = ByteBuffer.wrap(next);
                while (bytes.hasRemaining()) output.write(bytes);
                output.force(true);
            }
            checkpoint.reach("head_synced");
            check(); checkSession(session);
            if (!Arrays.equals(readHead(), expected)) throw new IOException("Stale head");
            Files.move(pending, root.resolve("head.enc"), StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING);
            checkpoint.reach("head_renamed");
            sync.sync(root);
            checkpoint.reach("head_directory_synced");
        }

        /** No arbitrary filenames/paths. Returns an owned read handle, which caller must close. */
        public synchronized InputStream readObject(String objectId) throws IOException {
            return readBoundedObject(objectId, false);
        }

        /** Internal exact-byte preservation reader, including empty interrupted
         * objects. Requires a pinned reviewed head; grants no format validity.
         * Not registered on any Android channel or migration UI.
         */
        public synchronized InputStream readPreservationObject(String objectId,
                byte[] expectedHead, ActiveSession scope) throws IOException {
            byte[] expected = expectedHead == null ? null : expectedHead.clone();
            checkPreservation(expected, scope);
            if (objectId == null || objectId.matches("0{32}"))
                throw new IOException("Preservation object identity");
            return guardedRead(readBoundedObject(objectId, true),
                    () -> checkPreservation(expected, scope));
        }

        private InputStream guardedRead(InputStream input, ActiveSession guard) {
            return new java.io.FilterInputStream(input) {
                @Override public int read() throws IOException {
                    synchronized (Lease.this) {
                        guard.check();
                        int value = in.read();
                        guard.check();
                        return value;
                    }
                }
                @Override public int read(byte[] buffer, int offset, int length) throws IOException {
                    synchronized (Lease.this) {
                        guard.check();
                        int count = in.read(buffer, offset, length);
                        guard.check();
                        return count;
                    }
                }
                @Override public long skip(long count) throws IOException {
                    synchronized (Lease.this) {
                        guard.check();
                        long skipped = in.skip(count);
                        guard.check();
                        return skipped;
                    }
                }
            };
        }

        /** Reserve a genuinely fresh private namespace, without any head or
         * pre-existing artifacts. This owner has no publication/reset/delete API.
         * Native channel/UI admission and eventual version migration are separate.
         */
        public synchronized PreservationTarget createPreservationTarget(
                ActiveSession scope, Checkpoint checkpoint) throws IOException {
            return createPreservationTarget(scope, checkpoint, MAX_PRESERVATION_OBJECTS);
        }
        public synchronized PreservationTarget createPreservationTarget(
                ActiveSession scope, Checkpoint checkpoint, int objectLimit) throws IOException {
            if(objectLimit<1 || objectLimit>ExperimentalPagedObjectInventory.MAX_OBJECTS)
                throw new IOException("Preservation resource budget");
            check(); checkSession(scope);
            if (preservationTarget != null || readers != 0 || snapshots != 0 ||
                    activeWriter != null || readHead() != null)
                throw new IOException("Fresh preservation destination required");
            try (DirectoryStream<Path> entries = Files.newDirectoryStream(root)) {
                for (Path entry : entries) {
                    check(); checkSession(scope);
                    if (!entry.getFileName().toString().equals("coordinator.lock"))
                        throw new IOException("Existing preservation destination artifact");
                    identity(entry, false);
                }
            }
            check(); checkSession(scope);
            PreservationTarget target = new PreservationTarget(scope, checkpoint, objectLimit);
            preservationTarget = target;
            return target;
        }

        public final class PreservationTarget implements AutoCloseable {
            private final ActiveSession scope;
            private final Checkpoint checkpoint;
            private long reservedBytes;
            private int createdObjects;
            private final int objectLimit;
            private boolean closed;
            private PreservationTarget(ActiveSession scope, Checkpoint checkpoint, int objectLimit) {
                this.objectLimit = objectLimit;
                this.scope = java.util.Objects.requireNonNull(scope);
                this.checkpoint = java.util.Objects.requireNonNull(checkpoint);
            }
            private void checkTarget() throws IOException {
                check(); checkSession(scope);
                if (closed || preservationTarget != this || snapshots != 0 || readHead() != null)
                    throw new IOException("Preservation target unavailable");
            }
            private void reserveBytes(int bytes) throws IOException {
                checkTarget();
                if (reservedBytes + bytes > MAX_PRESERVATION_BYTES)
                    throw new IOException("Preservation target byte budget");
                reservedBytes += bytes; // Failed writes remain conservatively reserved.
            }
            public ObjectWrite beginObject(String objectId) throws IOException {
                synchronized (Lease.this) {
                    checkTarget(); id(objectId);
                    if (objectId.matches("0{32}") || createdObjects >= objectLimit)
                        throw new IOException("Preservation target object budget");
                    // CREATE_NEW below is the only creation authority. A failed
                    // checkpoint retains both its file and lifetime reservation.
                    ObjectWrite writer = beginObjectInternal(objectId, scope, step -> {
                        if (step.equals("object_created")) createdObjects++;
                        checkpoint.reach(step);
                    }, this);
                    return writer;
                }
            }
            public InputStream readObject(String objectId) throws IOException {
                synchronized (Lease.this) {
                    checkTarget();
                    return guardedRead(readBoundedObject(objectId, true), this::checkTarget);
                }
            }
            @Override public void close() throws IOException {
                synchronized (Lease.this) {
                    if (closed) return;
                    check(); // Cancellation does not prevent owned cleanup.
                    if (preservationTarget != this || activeWriter != null || readers != 0)
                        throw new IOException("Preservation target IO still owned");
                    preservationTarget = null;
                    closed = true;
                }
            }
        }

        private InputStream readBoundedObject(String objectId, boolean allowEmpty) throws IOException {
            check(); id(objectId);
            if (activeWriter != null) throw new IOException("Object write active");
            Path path = root.resolve(objectId + ".enc");
            identity(path, false);
            FileChannel file = FileChannel.open(path, StandardOpenOption.READ, LinkOption.NOFOLLOW_LINKS);
            if (file.size() < (allowEmpty ? 0 : 1) ||
                    file.size() > (allowEmpty ? MAX_PRESERVATION_OBJECT_BYTES : MAX_OBJECT_BYTES)) {
                file.close();
                throw new IOException("Object size out of bounds");
            }
            InputStream input = java.nio.channels.Channels.newInputStream(file);
            readers++;
            return new java.io.FilterInputStream(input) {
                private boolean released;
                @Override public void close() throws IOException {
                    synchronized (Lease.this) {
                        if (released) return;
                        super.close();
                        readers--;
                        released = true;
                    }
                }
            };
        }

        private void checkPreservation(byte[] expectedHead, ActiveSession scope) throws IOException {
            check(); checkSession(scope);
            if (snapshots < 1 || activeWriter != null || expectedHead == null ||
                    expectedHead.length != 129 || !Arrays.equals(readHead(), expectedHead))
                throw new IOException("Preservation needs exact pinned head");
            check(); checkSession(scope);
        }

        /** Enumerate EVERY canonical opaque object under this private lease.
         * Unknown names, staging, links, directories or out-of-policy objects
         * refuse the entire operation without deleting/skipping their bytes.
         * Only checked coordinator.lock/head.enc control files are excluded.
         * The caller still authenticates the head and owns the snapshot pin.
         */
        public synchronized java.util.List<PreservationObject> preservationObjects(
                byte[] expectedHead, ActiveSession scope) throws IOException {
            byte[] expected = expectedHead == null ? null : expectedHead.clone();
            checkPreservation(expected, scope);
            if (readers != 0) throw new IOException("Preservation reader active");
            java.util.List<PreservationObject> objects = new java.util.ArrayList<>();
            int count = 0; long total = 0;
            try (DirectoryStream<Path> entries = Files.newDirectoryStream(root)) {
                for (Path entry : entries) {
                    check(); checkSession(scope);
                    if (++count > MAX_PRESERVATION_OBJECTS + 2)
                        throw new IOException("Preservation directory limit");
                    String name = entry.getFileName().toString();
                    if (name.equals("coordinator.lock") || name.equals("head.enc")) {
                        identity(entry, false); continue;
                    }
                    if (!name.matches("[0-9a-f]{32}\\.enc") || name.matches("0{32}\\.enc"))
                        throw new IOException("Unsupported preservation artifact");
                    Object key = identity(entry, false);
                    long length = Files.size(entry);
                    if (!key.equals(identity(entry, false)) || length < 0 ||
                            length > MAX_PRESERVATION_OBJECT_BYTES ||
                            objects.size() >= MAX_PRESERVATION_OBJECTS)
                        throw new IOException("Preservation object bounds");
                    total += length;
                    if (total > MAX_PRESERVATION_BYTES)
                        throw new IOException("Preservation aggregate bounds");
                    objects.add(new PreservationObject(name.substring(0, 32), length));
                }
            }
            if (objects.isEmpty()) throw new IOException("Missing preservation objects");
            checkPreservation(expected, scope);
            objects.sort(java.util.Comparator.comparing(PreservationObject::objectId));
            return java.util.Collections.unmodifiableList(objects);
        }

        /**
         * Only reclaim temporary files AFTER caller authenticates the current
         * head and verifies every committed dependency under this same lease.
         * Does not delete .enc or lock files. Bounds directory work; checks ALL
         * candidate identities before deleting any. Proof callback can lie.
         */
        public synchronized int recoverTemporary(ActiveSession verifyCommitted) throws IOException {
            check();
            if(cancelled.get())throw new IOException("Recovery session cancelled");
            verifyCommitted.check(); check();
            if(cancelled.get())throw new IOException("Recovery session cancelled");
            if (readers != 0 || snapshots != 0 || activeWriter != null || preservationTarget != null) throw new IOException("Snapshot readers/target active");
            java.util.List<Path> candidates = new java.util.ArrayList<>();
            int count = 0;
            try (DirectoryStream<Path> entries = Files.newDirectoryStream(root)) {
                for (Path entry : entries) {
                    check();
                    if(cancelled.get())throw new IOException("Recovery session cancelled");
                    if (++count > ExperimentalPagedObjectInventory.MAX_OBJECTS + MAX_TEMPORARY_FILES + 2)
                        throw new IOException("Recovery directory limit");
                    String name = entry.getFileName().toString();
                    if(name.equals("layout.enc") || name.matches("[0-9a-f]{32}\\.pack"))
                        throw new IOException("Packed candidates require explicit reconciliation");
                    if (name.matches("[0-9a-f]{32}\\.(stage|pending)")) {
                        if(candidates.size() >= MAX_TEMPORARY_FILES)throw new IOException("Recovery temporary-file budget");
                        identity(entry, false);
                        candidates.add(entry);
                    }
                }
            }
            for (Path entry : candidates) {
                check();if(cancelled.get())throw new IOException("Recovery session cancelled");
                Files.delete(entry);
            }
            sync.sync(root);
            return candidates.size();
        }

        @Override public synchronized void close() throws IOException {
            if (closed) return;
            // Retain process admission if identity/close fails. Restart required.
            checkIdentity();
            if(rawControlReading)throw new IOException("Metadata control read still active");
            closeRawControlInput();
            if(packedBarrier!=null || packedSession!=null)throw new IOException("Packed-layout owner/session still active");
            if (readers != 0 || snapshots != 0 || activeWriter != null || preservationTarget != null) throw new IOException("Snapshot readers/target active");
            lock.release();
            channel.close();
            closed = true;
            synchronized (BUSY) { BUSY.put(root, false); }
        }
    }
}
