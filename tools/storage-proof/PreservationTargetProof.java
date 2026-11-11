import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;

/** Generated native staging-owner tests, no wallet/auth/publication admission. */
@SuppressWarnings("try")
public final class PreservationTargetProof {
    interface Work { void run() throws Exception; }
    static void require(boolean value) { if(!value) throw new AssertionError("Staging fixture"); }
    static void reject(Work work) throws Exception {
        try { work.run(); } catch(IOException expected) { return; }
        throw new AssertionError("Expected refusal");
    }
    static String id(int n) { return String.format("%032x",n); }
    static void sync(Path root) throws IOException {
        try(var dir=FileChannel.open(root,StandardOpenOption.READ)) { dir.force(true); }
    }
    static void clean(Path root) throws IOException {
        if(Files.isDirectory(root,LinkOption.NOFOLLOW_LINKS)) {
            try(var entries=Files.newDirectoryStream(root)) { for(var entry:entries)clean(entry); }
        }
        Files.deleteIfExists(root);
    }
    static final class Fixture implements AutoCloseable {
        final Path root=Files.createTempDirectory("docsafe-preservation-target-").toRealPath();
        final ExperimentalStorageCoordinator.Lease lease;
        Fixture() throws IOException { lease=ExperimentalStorageCoordinator.acquire(root,PreservationTargetProof::sync); }
        ExperimentalStorageCoordinator.Lease.PreservationTarget target() throws IOException {
            return lease.createPreservationTarget(()->{},step->{});
        }
        void headless() throws IOException { require(!Files.exists(root.resolve("head.enc"))); }
        @Override public void close() throws IOException { lease.close();clean(root); }
    }
    public static void main(String[] args) throws Exception {
        int cases=0;
        try(var f=new Fixture();var target=f.target()) {
            try(var write=target.beginObject(id(1))) { write.write(new byte[]{7,8,9});write.finish(); }
            try(var write=target.beginObject(id(2))) { write.finish(); }
            try(var read=target.readObject(id(1))) { require(Arrays.equals(read.readAllBytes(),new byte[]{7,8,9})); }
            try(var read=target.readObject(id(2))) { require(read.read()==-1); }
            reject(()->{try(var read=f.lease.readObject(id(2))) {}});f.headless();
        } cases++;
        for(String artifact:new String[]{"head.enc",id(1)+".enc",id(1)+".pending","unknown"}) {
            try(var f=new Fixture()) {
                Files.write(f.root.resolve(artifact),new byte[]{3});
                reject(()->{try(var target=f.target()) {}});
                require(Files.readAllBytes(f.root.resolve(artifact))[0]==3);
            } cases++;
        }
        try(var f=new Fixture()) {
            Files.createDirectory(f.root.resolve("unknown"));
            reject(()->{try(var target=f.target()) {}});
            require(Files.isDirectory(f.root.resolve("unknown")));
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            reject(()->{try(var duplicate=f.target()) {}});
            reject(()->{try(var normal=f.lease.beginObject(id(1),()->{},step->{})) {}});
            reject(()->f.lease.commitHead(null,new byte[]{1},()->{},()->{},step->{}));
            reject(()->{try(var pin=f.lease.pinSnapshot(null)) {}});
            reject(()->f.lease.recoverTemporary(()->{}));reject(f.lease::close);f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            try(var write=target.beginObject(id(1))) { write.write(new byte[]{7});write.finish(); }
            reject(()->{try(var write=target.beginObject(id(1))) {}});
            require(Files.readAllBytes(f.root.resolve(id(1)+".enc"))[0]==7);f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            var write=target.beginObject(id(1));write.write(new byte[]{7,8});
            reject(target::close);reject(()->{try(var read=target.readObject(id(1))) {}});
            write.close();write.close();
            require(Arrays.equals(Files.readAllBytes(f.root.resolve(id(1)+".enc")),new byte[]{7,8}));f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            try(var write=target.beginObject(id(1))) { write.finish(); }
            var read=target.readObject(id(1));
            reject(target::close);reject(()->{try(var write=target.beginObject(id(2))) {}});
            read.close();read.close();f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            for(int i=1;i<=4096;i++) { try(var write=target.beginObject(id(i))) { write.finish(); } }
            reject(()->{try(var write=target.beginObject(id(4097))) {}});
            require(!Files.exists(f.root.resolve(id(4097)+".enc")));f.headless();
        } cases++;
        for(String stop:new String[]{"object_created","object_chunk","object_synced","object_closed","object_directory_synced"}) {
            try(var f=new Fixture();var target=f.lease.createPreservationTarget(()->{},step->{if(step.equals(stop))throw new IOException("Generated interruption");})) {
                reject(()->{try(var write=target.beginObject(id(1))) {write.write(new byte[]{7});write.finish();}});
                require(Files.isRegularFile(f.root.resolve(id(1)+".enc")));
                reject(()->{try(var write=target.beginObject(id(1))) {}});f.headless();
            } cases++;
        }
        try(var f=new Fixture();var target=f.target()) {
            try(var write=target.beginObject(id(1))) {
                reject(()->write.write(new byte[0]));reject(write::finish);
            }
            require(Files.size(f.root.resolve(id(1)+".enc"))==0);f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            try(var write=target.beginObject(id(1))) {reject(()->write.write(new byte[65537]));}
            require(Files.size(f.root.resolve(id(1)+".enc"))==0);f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            var write=target.beginObject(id(1));write.write(new byte[]{7});
            f.lease.requestCancellation();reject(write::finish);reject(()->write.write(new byte[]{8}));
            reject(target::close);write.close();f.headless();
        } cases++;
        try(var f=new Fixture()) {
            boolean[] active={true};
            try(var target=f.lease.createPreservationTarget(()->{if(!active[0])throw new IOException("Scope revoked");},step->{})) {
                try(var write=target.beginObject(id(1))) {write.write(new byte[]{7});write.finish();}
                try(var read=target.readObject(id(1))) {active[0]=false;reject(read::read);reject(()->read.skip(1));}
                reject(()->{try(var write=target.beginObject(id(2))) {}});f.headless();
            }
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            try(var write=target.beginObject(id(1))) {
                Files.write(f.root.resolve("head.enc"),new byte[]{44});
                reject(()->write.write(new byte[]{7}));reject(write::finish);
            }
            require(Files.readAllBytes(f.root.resolve("head.enc"))[0]==44);
        } cases++;
        try(var f=new Fixture()) {
            var target=f.target();
            try(var write=target.beginObject(id(1))) {write.finish();}
            target.close();target.close();
            reject(()->{try(var next=f.target()) {}});
            reject(()->{try(var write=target.beginObject(id(2))) {}});
            require(Files.exists(f.root.resolve(id(1)+".enc")));f.headless();
        } cases++;
        try(var f=new Fixture();var target=f.target()) {
            for(String bad:new String[]{"../escape",id(0),"ABC",id(1)+"/x"}) {
                reject(()->{try(var write=target.beginObject(bad)) {}});
            }
            f.headless();
        } cases++;
        System.out.println("PASS_PRESERVATION_TARGET cases="+cases);
    }
}
