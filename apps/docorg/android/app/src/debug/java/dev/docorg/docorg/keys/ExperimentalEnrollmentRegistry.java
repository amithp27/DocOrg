package dev.docorg.docorg.keys;

import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;

/** Candidate private enrollment journal. Never deletes/replaces a key or vault.
 * Public reservation/record headers are NOT trusted before root authentication.
 * Caller supplies newly owned app-private root; coordinator's path/lock limits apply.
 */
public final class ExperimentalEnrollmentRegistry implements AutoCloseable {
    public static final class UnsupportedFormat extends IOException {
        private static final long serialVersionUID = 1L;
        public UnsupportedFormat() { super("Unsupported enrollment format; preserve originals"); }
    }
    private static void rejectFuture(byte[] bytes, byte[] expected, int versionAt) throws IOException {
        if(bytes.length<=versionAt)return;
        for(int i=0;i<versionAt;i++)if(bytes[i]!=expected[i])return;
        if((bytes[versionAt]&255)>(expected[versionAt]&255))throw new UnsupportedFormat();
    }

    /** Read-only discovery. Unknown reserved namespaces must never look empty.
     * Stable family prefix is a compatibility boundary, not wallet authenticity.
     * Caller derives the private app root; no key access or creation occurs.
     */
    public static java.util.List<String> discoverExisting(Path appRoot) throws IOException {
        Path root=appRoot.toAbsolutePath().normalize();
        if(!Files.isDirectory(root,LinkOption.NOFOLLOW_LINKS) || !root.equals(root.toRealPath()))
            throw new IOException("Discovery root identity");
        java.util.List<String> found=new java.util.ArrayList<>();int scanned=0;
        String prefix="docsafe-enrollment-proof-";
        try(DirectoryStream<Path> entries=Files.newDirectoryStream(root)) {
            for(Path path:entries) {
                if(++scanned>512)throw new IOException("Discovery directory bounds");
                String name=path.getFileName().toString();
                if(!name.startsWith("docsafe-enrollment-"))continue;
                if(!name.matches("docsafe-enrollment-proof-[0-9a-f]{32}") || name.matches("docsafe-enrollment-proof-0{32}"))
                    throw new UnsupportedFormat();
                if(!Files.isDirectory(path,LinkOption.NOFOLLOW_LINKS) || !path.equals(path.toRealPath()))
                    throw new IOException("Discovery entry identity");
                found.add(name.substring(prefix.length()));
                if(found.size()>16)throw new IOException("Discovery wallet bounds");
            }
        }
        java.util.Collections.sort(found);
        return java.util.Collections.unmodifiableList(found);
    }
    public static final int RESERVATION_BYTES = 72, RECORD_BYTES = 223;
    private static final byte[] MAGIC = {'D','S','E','N','R','S','V',1};
    private static final byte[] START = {'D','S','E','N','G','E','N',1};
    private final Path root;
    private final ExperimentalStorageCoordinator.DirectorySync sync;
    private final ExperimentalStorageCoordinator.Lease lease;
    private final Object owner = new Object();
    private Reservation fresh;
    private boolean claimed, permitDurable, closed;

    public static final class Reservation {
        private final Object owner;
        private final byte[] bytes;
        private Reservation(Object owner, byte[] bytes) { this.owner=owner; this.bytes=bytes.clone(); }
        public byte[] enrollmentId() { return Arrays.copyOfRange(bytes,8,24); }
        public byte[] vaultId() { return Arrays.copyOfRange(bytes,24,40); }
        public byte[] keyId() { return Arrays.copyOfRange(bytes,40,56); }
        public byte[] storeId() { return Arrays.copyOfRange(bytes,56,72); }
        public String alias() {
            StringBuilder name = new StringBuilder("docsafe.synthetic.enrolled.");
            for (byte value : keyId()) name.append(String.format("%02x",value & 255));
            return name.toString();
        }
    }
    public static final class Snapshot {
        public final Reservation reservation;
        public final boolean generationStarted;
        private final byte[] record;
        private Snapshot(Reservation reservation,boolean generationStarted,byte[] record) {
            this.reservation=reservation;this.generationStarted=generationStarted;this.record=record == null ? null : record.clone();
        }
        public byte[] record() { return record == null ? null : record.clone(); }
    }
    public static ExperimentalEnrollmentRegistry open(Path root, ExperimentalStorageCoordinator.DirectorySync sync) throws IOException {
        return new ExperimentalEnrollmentRegistry(root,sync,ExperimentalStorageCoordinator.acquire(root,sync));
    }
    private ExperimentalEnrollmentRegistry(Path root, ExperimentalStorageCoordinator.DirectorySync sync,
            ExperimentalStorageCoordinator.Lease lease) {
        this.root=root.toAbsolutePath().normalize();this.sync=sync;this.lease=lease;
    }
    private void check() throws IOException { if (closed) throw new IOException("Enrollment registry closed"); }
    /** Exact-directory borrow check; never transfers/closes the existing lease. */
    public void checkDirectory(Path expected) throws IOException {
        check();
        if(!root.equals(expected.toAbsolutePath().normalize()))throw new IOException("Enrollment directory mismatch");
        lease.checkOwnership();
    }

    private static void id(byte[] id) throws IOException {
        if (id == null || id.length != 16) throw new IOException("Identity bounds");
        int value=0;for(byte b:id)value |= b;
        if(value==0)throw new IOException("Zero identity");
    }
    private byte[] read(Path path,int length) throws IOException {
        if (!Files.isRegularFile(path,LinkOption.NOFOLLOW_LINKS) || Files.size(path)!=length) throw new IOException("Enrollment file bounds/type");
        // Bound allocation even if another same-UID writer changes file size.
        byte[] result=new byte[length];
        try(FileChannel file=FileChannel.open(path,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS)) {
            ByteBuffer bytes=ByteBuffer.wrap(result);
            while(bytes.hasRemaining()) { if(file.read(bytes)<0)throw new IOException("Truncated enrollment"); }
            if(file.read(ByteBuffer.allocate(1))!=-1)throw new IOException("Enrollment trailing bytes");
        }
        return result;
    }
    private void create(Path path,byte[] bytes,String stage,ExperimentalStorageCoordinator.Checkpoint checkpoint) throws IOException {
        try(FileChannel file=FileChannel.open(path,StandardOpenOption.CREATE_NEW,StandardOpenOption.WRITE,LinkOption.NOFOLLOW_LINKS)) {
            checkpoint.reach(stage+"_created");
            ByteBuffer data=ByteBuffer.wrap(bytes);while(data.hasRemaining())file.write(data);
            checkpoint.reach(stage+"_written");file.force(true);
        }
        sync.sync(root);checkpoint.reach(stage+"_durable");
    }
    /** Only a completely new directory may reserve. Unknown/partial data blocks reset. */
    public Reservation reserve(byte[] enrollment,byte[] vault,byte[] key,byte[] store,
            ExperimentalStorageCoordinator.Checkpoint checkpoint) throws IOException {
        check();id(enrollment);id(vault);id(key);id(store);
        try(DirectoryStream<Path> files=Files.newDirectoryStream(root)) {
            for(Path path:files) if(!path.getFileName().toString().equals("coordinator.lock")) throw new IOException("Existing enrollment data; preserve/recover");
        }
        byte[] bytes=new byte[RESERVATION_BYTES];System.arraycopy(MAGIC,0,bytes,0,8);
        System.arraycopy(enrollment,0,bytes,8,16);System.arraycopy(vault,0,bytes,24,16);
        System.arraycopy(key,0,bytes,40,16);System.arraycopy(store,0,bytes,56,16);
        create(root.resolve("enrollment.intent"),bytes,"reservation",checkpoint);
        fresh=new Reservation(owner,bytes);return fresh;
    }
    /** A one-use, process-local permit. Reopening a pending journal never gives one. */
    public String claimKeyCreation(Reservation reservation,ExperimentalStorageCoordinator.Checkpoint checkpoint) throws IOException {
        check();
        if(claimed || reservation == null || reservation != fresh || reservation.owner != owner) throw new IOException("No fresh key-creation permit");
        claimed=true; // Consume before I/O, including failure paths.
        byte[] marker=new byte[24];System.arraycopy(START,0,marker,0,8);System.arraycopy(reservation.keyId(),0,marker,8,16);
        create(root.resolve("generation.started"),marker,"generation",checkpoint);
        permitDurable=true;return reservation.alias();
    }
    public Snapshot load() throws IOException {
        check();
        Path intent=root.resolve("enrollment.intent"), started=root.resolve("generation.started");
        byte[] record=lease.readHead();
        if(!Files.exists(intent,LinkOption.NOFOLLOW_LINKS)) throw new IOException("Missing enrollment intent; preserve existing data");
        byte[] bytes=read(intent,RESERVATION_BYTES);
        rejectFuture(bytes,MAGIC,7);
        if(!Arrays.equals(Arrays.copyOf(bytes,8),MAGIC)) throw new IOException("Unsupported enrollment reservation; preserve bytes");
        Reservation reservation=new Reservation(owner,bytes);
        id(reservation.enrollmentId());id(reservation.vaultId());id(reservation.keyId());id(reservation.storeId());
        boolean generated=Files.exists(started,LinkOption.NOFOLLOW_LINKS);
        if(generated) {
            byte[] marker=read(started,24);
            rejectFuture(marker,START,7);
            if(!Arrays.equals(Arrays.copyOf(marker,8),START) || !Arrays.equals(Arrays.copyOfRange(marker,8,24),reservation.keyId()))
                throw new IOException("Generation context mismatch");
        }
        if(record!=null) {
            if(!generated)throw new IOException("Published enrollment lacks generation evidence");
            validateRecord(record,reservation);
        }
        return new Snapshot(reservation,generated,record);
    }
    private static void validateRecord(byte[] record,Reservation reservation) throws IOException {
        // DSER v1/v2 share ONLY this public 223-byte transport/wrapper shape.
        // The encrypted body, version semantics and Root authentication remain
        // Core-only; accepting syntax here does not upgrade any Core v1 decoder.
        byte[] domain={'D','S','E','R',2,1,1};
        rejectFuture(record,domain,4);
        if(record.length>4 && (record[4]==1 || record[4]==2))domain[4]=record[4];
        for(int versionAt=5;versionAt<=6;versionAt++)rejectFuture(record,domain,versionAt);
        if(record.length!=RECORD_BYTES || (record[4]!=1 && record[4]!=2) || !Arrays.equals(Arrays.copyOf(record,7),domain) ||
            !Arrays.equals(Arrays.copyOfRange(record,7,23),reservation.vaultId()) ||
            !Arrays.equals(Arrays.copyOfRange(record,23,39),reservation.enrollmentId()) ||
            !Arrays.equals(Arrays.copyOfRange(record,39,55),reservation.keyId())) throw new IOException("Unsupported/mismatched enrollment; preserve data");
        byte[] wrapper={'D','S','L','R','O','O','T',1};
        rejectFuture(Arrays.copyOfRange(record,55,63),wrapper,7);
        if(!Arrays.equals(Arrays.copyOfRange(record,55,63),wrapper) ||
            !Arrays.equals(Arrays.copyOfRange(record,63,79),reservation.vaultId()) ||
            !Arrays.equals(Arrays.copyOfRange(record,79,95),reservation.keyId())) throw new IOException("Wrapped root context mismatch");
    }
    /** Native syntax/CAS only. Caller must authenticate the exact record and live
     * session before publishing; this method is not a cryptographic verifier.
     */
    public void publish(byte[] record,ExperimentalStorageCoordinator.ActiveSession active,
            ExperimentalStorageCoordinator.Checkpoint checkpoint) throws IOException {
        check();if(!claimed || !permitDurable || fresh==null)throw new IOException("No live enrollment permit");
        byte[] copy=record.clone();validateRecord(copy,fresh);
        Snapshot snapshot=load();
        if(!snapshot.generationStarted || !Arrays.equals(snapshot.reservation.bytes,fresh.bytes)) throw new IOException("Reservation changed; preserve data");
        lease.commitHead(null,copy,active,active,checkpoint);
    }
    @Override public void close() throws IOException { if(!closed) {lease.close();closed=true;} }
}
