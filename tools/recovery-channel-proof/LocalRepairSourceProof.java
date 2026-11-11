import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import dev.docorg.docorg.storage.ExperimentalLocalRepairSource;
import java.io.IOException;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import java.util.Comparator;
import java.util.Map;
import java.util.TreeMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicReference;

/** Actual regular files/process locks; placeholder AEAD bytes are untrusted.
 * There is deliberately no KeyStore/platform/provider dependency in this proof.
 */
public final class LocalRepairSourceProof {
    interface Attempt {void run()throws Exception;}
    static void rejects(Attempt operation)throws Exception {
        try{operation.run();}catch(IOException expected){return;}
        throw new AssertionError("Expected source refusal");
    }
    static void require(boolean yes){if(!yes)throw new AssertionError("Source proof failed");}
    static byte[] id(int n){byte[] out=new byte[16];out[15]=(byte)n;return out;}
    static String hex(int n){return String.format("%032x",n);}
    static void sync(Path root)throws IOException{try(FileChannel file=FileChannel.open(root,StandardOpenOption.READ)){file.force(true);}}
    static final class Fixture {
        final Path app,registry,store;
        final byte[] payload=new byte[131073],head=new byte[129],record=new byte[223];
        Fixture(Path parent,String name)throws Exception {
            app=Files.createDirectory(parent.resolve(name));
            registry=Files.createDirectory(app.resolve("docsafe-enrollment-proof-"+hex(1)));
            store=Files.createDirectory(app.resolve("docsafe-enrolled-store-"+hex(4)));
            for(int i=0;i<payload.length;i++)payload[i]=(byte)(i*31);
            Arrays.fill(head,(byte)27);
            System.arraycopy(new byte[]{'D','S','E','R',1,1,1},0,record,0,7);
            System.arraycopy(id(2),0,record,7,16);System.arraycopy(id(1),0,record,23,16);System.arraycopy(id(3),0,record,39,16);
            System.arraycopy(new byte[]{'D','S','L','R','O','O','T',1},0,record,55,8);
            System.arraycopy(id(2),0,record,63,16);System.arraycopy(id(3),0,record,79,16);
            try(ExperimentalEnrollmentRegistry journal=ExperimentalEnrollmentRegistry.open(registry,LocalRepairSourceProof::sync)) {
                var reservation=journal.reserve(id(1),id(2),id(3),id(4),s->{});
                journal.claimKeyCreation(reservation,s->{});journal.publish(record,()->{},s->{});
            }
            try(var lease=ExperimentalStorageCoordinator.acquire(store,LocalRepairSourceProof::sync)) {
                lease.publish(hex(8),new ByteArrayInputStream(payload),null,head,()->{},s->{});
            }
        }
        ExperimentalLocalRepairSource source(){return new ExperimentalLocalRepairSource(app,LocalRepairSourceProof::sync,()->{});}
    }
    static Map<String,byte[]> tree(Path root)throws Exception {
        Map<String,byte[]> out=new TreeMap<>();
        try(var paths=Files.walk(root)){for(Path path:paths.filter(Files::isRegularFile).toList())out.put(root.relativize(path).toString(),Files.readAllBytes(path));}
        return out;
    }
    static void unchanged(Map<String,byte[]> before,Path root)throws Exception {
        Map<String,byte[]> after=tree(root);require(before.keySet().equals(after.keySet()));
        for(String name:before.keySet())require(Arrays.equals(before.get(name),after.get(name)));
    }
    static byte[] consume(ExperimentalLocalRepairSource source)throws Exception {
        ByteArrayOutputStream out=new ByteArrayOutputStream();byte[] part;
        while((part=source.read())!=null){require(part.length>0 && part.length<=65536);out.write(part);}
        return out.toByteArray();
    }
    public static void main(String[] args)throws Exception {
        if(args.length==2 && args[0].equals("child")) {
            rejects(()->{try(var lease=ExperimentalStorageCoordinator.acquire(Path.of(args[1]),LocalRepairSourceProof::sync)){lease.readHead();throw new AssertionError("Cross-process admission");}});
            return;
        }
        Path temp=Files.createTempDirectory("docsafe-local-repair-proof-").toRealPath();int cases=0;
        try {
            Fixture normal=new Fixture(temp,"normal");var before=tree(normal.app);
            try(var source=normal.source()) {
                var state=source.begin(hex(1));require(Arrays.equals(state.record(),normal.record));require(Arrays.equals(state.storeId(),id(4)));
                byte[] copied=state.head();copied[0]^=1;require(Arrays.equals(state.head(),normal.head));
                copied=source.head();copied[0]^=1;require(Arrays.equals(source.head(),normal.head));
                copied=state.record();copied[0]^=1;require(Arrays.equals(state.record(),normal.record));
                source.beginObject(hex(8));require(Arrays.equals(consume(source),normal.payload));
                source.beginObject(hex(8));source.read();source.closeObject();
                source.beginObject(hex(8));require(Arrays.equals(consume(source),normal.payload));
                rejects(()->source.begin(hex(1)));
            }
            unchanged(before,normal.app);cases++;

            try(var source=normal.source()) {
                source.begin(hex(1));
                rejects(()->ExperimentalStorageCoordinator.acquire(normal.store,LocalRepairSourceProof::sync));
                rejects(()->ExperimentalEnrollmentRegistry.open(normal.registry,LocalRepairSourceProof::sync));
                for(Path path:new Path[]{normal.store,normal.registry}) {
                    Process child=new ProcessBuilder(Path.of(System.getProperty("java.home"),"bin","java").toString(),"-cp",System.getProperty("java.class.path"),"LocalRepairSourceProof","child",path.toString()).inheritIO().start();
                    require(child.waitFor(10,TimeUnit.SECONDS) && child.exitValue()==0);
                }
            }
            try(var store=ExperimentalStorageCoordinator.acquire(normal.store,LocalRepairSourceProof::sync);
                    var registry=ExperimentalEnrollmentRegistry.open(normal.registry,LocalRepairSourceProof::sync)){require(registry.load().record()!=null);store.readHead();}
            cases++;

            for(String bad:new String[]{"../escape",hex(0),"ABCDEF",hex(1)+"/x"}) {
                try(var source=normal.source()){rejects(()->source.begin(bad));}
            }
            unchanged(before,normal.app);cases++;

            try(var source=normal.source()){rejects(()->source.begin(hex(9)));}
            require(!Files.exists(normal.app.resolve("docsafe-enrollment-proof-"+hex(9))));cases++;

            Path alias=temp.resolve("alias-app");Files.createSymbolicLink(alias,normal.app);
            try(var source=new ExperimentalLocalRepairSource(alias,LocalRepairSourceProof::sync,()->{})){rejects(()->source.begin(hex(1)));}
            Files.delete(alias);cases++;

            Fixture aliasStore=new Fixture(temp,"alias-store");Path held=temp.resolve("held-store");Files.move(aliasStore.store,held);Files.createSymbolicLink(aliasStore.store,held);
            try(var source=aliasStore.source()){rejects(()->source.begin(hex(1)));}
            Files.delete(aliasStore.store);Files.move(held,aliasStore.store);cases++;

            Fixture missing=new Fixture(temp,"incomplete");Files.delete(missing.registry.resolve("head.enc"));var incomplete=tree(missing.app);
            try(var source=missing.source()){rejects(()->source.begin(hex(1)));}
            unchanged(incomplete,missing.app);cases++;

            Fixture mismatched=new Fixture(temp,"mismatched");Path wrong=mismatched.app.resolve("docsafe-enrollment-proof-"+hex(9));Files.move(mismatched.registry,wrong);
            try(var source=mismatched.source()){rejects(()->source.begin(hex(9)));}
            Fixture future=new Fixture(temp,"future");byte[] newer=future.record.clone();newer[4]=2;Files.write(future.registry.resolve("head.enc"),newer);var futureBytes=tree(future.app);
            try(var source=future.source()){rejects(()->source.begin(hex(1)));}
            unchanged(futureBytes,future.app);cases++;

            Fixture head=new Fixture(temp,"bad-head");Files.write(head.store.resolve("head.enc"),new byte[130]);var unsupported=tree(head.app);
            try(var source=head.source()){rejects(()->source.begin(hex(1)));}
            unchanged(unsupported,head.app);cases++;

            try(var busy=ExperimentalStorageCoordinator.acquire(normal.store,LocalRepairSourceProof::sync);var source=normal.source()) {
                rejects(()->source.begin(hex(1)));
                // Partial acquisition remains owned until exact close.
                rejects(()->ExperimentalEnrollmentRegistry.open(normal.registry,LocalRepairSourceProof::sync));busy.readHead();
            }
            try(var journal=ExperimentalEnrollmentRegistry.open(normal.registry,LocalRepairSourceProof::sync)){journal.load();}cases++;

            AtomicBoolean foreground=new AtomicBoolean(true);
            try(var source=new ExperimentalLocalRepairSource(normal.app,LocalRepairSourceProof::sync,()->{if(!foreground.get())throw new IllegalStateException();})) {
                source.begin(hex(1));source.beginObject(hex(8));foreground.set(false);rejects(source::read);
            }
            cases++;

            CountDownLatch entered=new CountDownLatch(1),release=new CountDownLatch(1);AtomicReference<Throwable> outcome=new AtomicReference<>();
            var late=new ExperimentalLocalRepairSource(normal.app,path->{sync(path);if(path.equals(normal.store)){entered.countDown();try{if(!release.await(10,TimeUnit.SECONDS))throw new IOException("Test release timeout");}catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException(error);}}},()->{});
            Thread opening=new Thread(()->{try{late.begin(hex(1));outcome.set(new AssertionError("Late begin escaped cancellation"));}catch(IOException expected){}catch(Throwable error){outcome.set(error);}});
            opening.start();require(entered.await(10,TimeUnit.SECONDS));late.requestCancellation();release.countDown();opening.join(10000);require(!opening.isAlive() && outcome.get()==null);late.close();cases++;

            Fixture changed=new Fixture(temp,"changed-head");
            try(var source=changed.source()){source.begin(hex(1));source.beginObject(hex(8));byte[] next=changed.head.clone();next[5]^=1;Files.write(changed.store.resolve("head.enc"),next);rejects(source::read);}
            cases++;

            for(String bad:new String[]{"../head",hex(0),hex(9)})try(var source=normal.source()){source.begin(hex(1));rejects(()->source.beginObject(bad));}
            Files.createSymbolicLink(normal.store.resolve(hex(9)+".enc"),normal.store.resolve(hex(8)+".enc"));
            try(var source=normal.source()){source.begin(hex(1));rejects(()->source.beginObject(hex(9)));}
            Files.delete(normal.store.resolve(hex(9)+".enc"));unchanged(before,normal.app);cases++;

            Fixture cleanup=new Fixture(temp,"cleanup");var owner=cleanup.source();owner.begin(hex(1));owner.beginObject(hex(8));owner.read();
            Path lock=cleanup.store.resolve("coordinator.lock"),originalLock=cleanup.store.resolve("held.lock");Files.move(lock,originalLock);Files.write(lock,new byte[0]);
            rejects(owner::close);rejects(()->ExperimentalStorageCoordinator.acquire(cleanup.store,LocalRepairSourceProof::sync));rejects(owner::read);
            Files.delete(lock);Files.move(originalLock,lock);owner.close();owner.close();
            try(var lease=ExperimentalStorageCoordinator.acquire(cleanup.store,LocalRepairSourceProof::sync)){require(Arrays.equals(lease.readHead(),cleanup.head));}
            cases++;
            System.out.println("PASS_LOCAL_REPAIR_SOURCE cases="+cases+"; actual generated host files/process leases; no AEAD/Android admission");
        } finally {
            try(var paths=Files.walk(temp)){for(Path path:paths.sorted(Comparator.reverseOrder()).toList())Files.delete(path);}
        }
    }
}
