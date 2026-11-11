import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import java.util.concurrent.TimeUnit;

/** Actual host filesystem/lease tests; generated opaque bytes, NOT wallet AEAD,
 * Android/native channel admission, hostile-same-UID or power-loss evidence. */
@SuppressWarnings("try") // Resources intentionally hold ownership without body access.
public final class PreservationSourceProof {
    interface Work { void run() throws Exception; }
    static void require(boolean value) { if (!value) throw new AssertionError("Preservation fixture"); }
    static void reject(Work work) throws Exception {
        try { work.run(); } catch (IOException expected) { return; }
        throw new AssertionError("Expected preservation refusal");
    }
    static String id(int n) { return String.format("%032x", n); }
    static void sync(Path root) throws IOException {
        try (FileChannel dir = FileChannel.open(root, StandardOpenOption.READ)) { dir.force(true); }
    }
    static void clean(Path path) throws IOException {
        if (Files.isDirectory(path, LinkOption.NOFOLLOW_LINKS)) {
            try (var entries = Files.newDirectoryStream(path)) { for (Path entry : entries) clean(entry); }
        }
        Files.deleteIfExists(path);
    }
    static final class Fixture implements AutoCloseable {
        final Path root = Files.createTempDirectory("docsafe-preservation-").toRealPath();
        final byte[] head = new byte[129];
        final ExperimentalStorageCoordinator.Lease lease;
        Fixture() throws IOException {
            head[128] = 1;
            Files.write(root.resolve("head.enc"), head);
            Files.write(root.resolve(id(1) + ".enc"), new byte[]{7,8,9});
            lease = ExperimentalStorageCoordinator.acquire(root, PreservationSourceProof::sync);
        }
        AutoCloseable pin() throws IOException { return lease.pinSnapshot(head); }
        void original() throws IOException {
            require(Arrays.equals(head, Files.readAllBytes(root.resolve("head.enc"))));
            require(Arrays.equals(new byte[]{7,8,9}, Files.readAllBytes(root.resolve(id(1)+".enc"))));
        }
        @Override public void close() throws IOException { lease.close(); clean(root); }
    }
    public static void main(String[] args) throws Exception {
        if (args.length == 1) {
            reject(() -> { try (var lease = ExperimentalStorageCoordinator.acquire(Path.of(args[0]), PreservationSourceProof::sync)) {} });
            System.out.println("CHILD_EXCLUDED"); return;
        }
        int cases = 0;
        require(ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECT_BYTES ==
            250L*1024*1024 + (250L*1024*1024/65536 + 2)*21 + 64);
        try (var f = new Fixture()) {
            Files.write(f.root.resolve(id(2)+".enc"), new byte[0]);
            Files.write(f.root.resolve(id(3)+".enc"), new byte[]{4,5});
            try (var pin = f.pin()) {
                var objects = f.lease.preservationObjects(f.head, () -> {});
                require(objects.size()==3 && objects.get(0).objectId().equals(id(1)) &&
                    objects.get(1).length()==0 && objects.get(2).length()==2);
                try { objects.clear(); throw new AssertionError(); } catch (UnsupportedOperationException expected) {}
                try (var empty = f.lease.readPreservationObject(id(2), f.head, () -> {})) { require(empty.read()==-1); }
                reject(() -> { try(var empty=f.lease.readObject(id(2))) {} });
                try (var input=f.lease.readPreservationObject(id(1), f.head, () -> {})) {
                    require(Arrays.equals(input.readAllBytes(),new byte[]{7,8,9}));
                }
                f.original();
            }
        } cases++;
        try (var f = new Fixture()) {
            reject(() -> f.lease.preservationObjects(f.head, () -> {}));
            reject(() -> { try(var input=f.lease.readPreservationObject(id(1),f.head,()->{})) {} });
            f.original();
        } cases++;
        try (var f = new Fixture(); var pin=f.pin()) {
            byte[] stale=f.head.clone(); stale[0]^=1;
            reject(() -> f.lease.preservationObjects(stale, () -> {}));
            reject(() -> f.lease.preservationObjects(new byte[128], () -> {}));
            reject(() -> f.lease.preservationObjects(null, () -> {}));
            reject(() -> {try(var input=f.lease.readPreservationObject(id(1),stale,()->{})) {}});
            f.original();
        } cases++;
        for (String name : new String[]{"unknown", id(2)+".stage", id(2)+".pending", id(0)+".enc", "ABC.enc"}) {
            try (var f=new Fixture()) {
                Path artifact=f.root.resolve(name); Files.write(artifact,new byte[]{44});
                try(var pin=f.pin()) { reject(()->f.lease.preservationObjects(f.head,()->{})); }
                require(Files.readAllBytes(artifact)[0]==44); f.original();
            } cases++;
        }
        try(var f=new Fixture()) {
            Path directory=Files.createDirectory(f.root.resolve(id(2)+".enc"));
            try(var pin=f.pin()) { reject(()->f.lease.preservationObjects(f.head,()->{})); }
            require(Files.isDirectory(directory));f.original();
        } cases++;
        try(var f=new Fixture()) {
            Path link=f.root.resolve(id(2)+".enc");Files.createSymbolicLink(link,f.root.resolve(id(1)+".enc"));
            try(var pin=f.pin()) {
                reject(()->f.lease.preservationObjects(f.head,()->{}));
                reject(()->{try(var input=f.lease.readPreservationObject(id(2),f.head,()->{})) {}});
            }
            require(Files.isSymbolicLink(link));f.original();
        } cases++;
        try(var f=new Fixture()) {
            for(int i=2;i<=4096;i++)Files.write(f.root.resolve(id(i)+".enc"),new byte[0]);
            try(var pin=f.pin()) { require(f.lease.preservationObjects(f.head,()->{}).size()==4096); }
            f.original();
        } cases++;
        try(var f=new Fixture()) {
            for(int i=2;i<=4097;i++)Files.write(f.root.resolve(id(i)+".enc"),new byte[0]);
            try(var pin=f.pin()) { reject(()->f.lease.preservationObjects(f.head,()->{})); }
            require(Files.exists(f.root.resolve(id(4097)+".enc")));f.original();
        } cases++;
        try(var f=new Fixture()) {
            Path large=f.root.resolve(id(2)+".enc");
            try(var sparse=new RandomAccessFile(large.toFile(),"rw")) { sparse.setLength(ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECT_BYTES+1); }
            try(var pin=f.pin()) {
                reject(()->f.lease.preservationObjects(f.head,()->{}));
                reject(()->{try(var input=f.lease.readPreservationObject(id(2),f.head,()->{})) {}});
            }
            require(Files.size(large)==ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECT_BYTES+1);f.original();
        } cases++;
        try(var f=new Fixture()) {
            for(int i=2;i<=35;i++) {
                try(var sparse=new RandomAccessFile(f.root.resolve(id(i)+".enc").toFile(),"rw")) { sparse.setLength(ExperimentalStorageCoordinator.MAX_PRESERVATION_OBJECT_BYTES); }
            }
            try(var pin=f.pin()) { reject(()->f.lease.preservationObjects(f.head,()->{})); }
            f.original(); // Sparse lengths only, NOT an actual 8GiB byte-read proof.
        } cases++;
        try(var f=new Fixture();var pin=f.pin()) {
            f.lease.requestCancellation();
            reject(()->f.lease.preservationObjects(f.head,()->{}));
            reject(()->{try(var input=f.lease.readPreservationObject(id(1),f.head,()->{})) {}});
            f.original();
        } cases++;
        try(var f=new Fixture();var pin=f.pin()) {
            reject(()->f.lease.preservationObjects(f.head,()->{throw new IOException("Scope revoked");}));
            int[] checks={0};
            reject(()->f.lease.preservationObjects(f.head,()->{if(++checks[0]>=3)throw new IOException("Scope revoked during enumeration");}));
            f.original();
        } cases++;
        try(var f=new Fixture();var pin=f.pin()) {
            reject(()->f.lease.installObject(id(2),new java.io.ByteArrayInputStream(new byte[]{1}),()->{},step->{}));
            reject(()->f.lease.commitHead(f.head,new byte[]{2},()->{},()->{},step->{}));
            f.original();
        } cases++;
        try(var f=new Fixture();var pin=f.pin();var input=f.lease.readPreservationObject(id(1),f.head,()->{})) {
            reject(()->f.lease.preservationObjects(f.head,()->{}));
            require(input.read()==7);
            f.lease.requestCancellation();
            reject(()->input.read(new byte[4]));reject(()->input.skip(1));
        } cases++;
        try(var f=new Fixture()) {
            var pin=f.pin();var input=f.lease.readPreservationObject(id(1),f.head,()->{});
            pin.close();reject(()->input.read());reject(f.lease::close);
            input.close();f.original();
        } cases++;
        try(var f=new Fixture();var pin=f.pin()) {
            byte[] reviewed=f.head.clone();
            try(var input=f.lease.readPreservationObject(id(1),reviewed,()->{})) {
                reviewed[0]^=1;require(input.read()==7);
                byte[] changed=f.head.clone();changed[0]^=1;Files.write(f.root.resolve("head.enc"),changed);
                reject(()->input.read());reject(()->f.lease.preservationObjects(f.head,()->{}));
                Files.write(f.root.resolve("head.enc"),f.head); // Generated fixture cleanup only.
            }
        } cases++;
        try(var f=new Fixture();var pin=f.pin()) {
            for(String bad:new String[]{"../escape",id(0),"ABC",id(1)+"/x"}) {
                reject(()->{try(var input=f.lease.readPreservationObject(bad,f.head,()->{})) {}});
            }
            String java=Path.of(System.getProperty("java.home"),"bin","java").toString();
            Process child=new ProcessBuilder(java,"-Xmx64m","-cp",System.getProperty("java.class.path"),"PreservationSourceProof",f.root.toString()).inheritIO().start();
            require(child.waitFor(10,TimeUnit.SECONDS) && child.exitValue()==0);f.original();
        } cases++;
        System.out.println("PASS_PRESERVATION_SOURCE cases="+cases);
    }
}
