import android.os.Build;
import android.os.Looper;
import dev.docorg.docorg.ExperimentalLocalRepairBridge;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import java.io.ByteArrayOutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Actual compiled broker/helper, explicit Android/codec scheduling shims. */
public final class LocalRepairChannelProof {
    static int sequence,cases;
    static void require(boolean yes){if(!yes)throw new AssertionError("Generated local repair channel assertion");}
    static void mainThread(Runnable action)throws Exception{Looper.MAIN.submit(action).get(5,TimeUnit.SECONDS);}
    static Object ok(CompletableFuture<MethodChannel.Response> future)throws Exception{var reply=future.get(5,TimeUnit.SECONDS);require(reply.error==null);return reply.value;}
    static void denied(CompletableFuture<MethodChannel.Response> future)throws Exception{require(future.get(5,TimeUnit.SECONDS).error!=null);}
    static String token(){return String.format("%032x",1000+(++sequence));}
    static final class Fixture {
        final LocalRepairSourceProof.Fixture data;
        final MethodChannel channel=new MethodChannel();
        final ExperimentalLocalRepairBridge bridge;
        final String token=token();
        Fixture(Path root,boolean admitted)throws Exception{this(root,admitted,LocalRepairSourceProof::sync);}
        Fixture(Path root,boolean admitted,ExperimentalStorageCoordinator.DirectorySync sync)throws Exception {
            data=new LocalRepairSourceProof.Fixture(root,"channel-"+sequence);
            bridge=new ExperimentalLocalRepairBridge(new FlutterActivity(data.app.toFile()),channel,admitted,sync);
            mainThread(bridge::resume);
        }
        Map<String,Object> args(){return Map.of("capability",token);}
        CompletableFuture<MethodChannel.Response> open(){return open(token);}
        CompletableFuture<MethodChannel.Response> open(String value){return channel.call("open",Map.of("capability",value,"enrollment",LocalRepairSourceProof.hex(1)));}
        void object()throws Exception{ok(channel.call("openObject",Map.of("capability",token,"id",LocalRepairSourceProof.hex(8))));}
        CompletableFuture<MethodChannel.Response> read(){return channel.call("read",args());}
        void close()throws Exception{ok(channel.call("close",args()));mainThread(bridge::destroy);}
    }
    public static void main(String[] args)throws Exception {
        Path root=Path.of(args[0]);
        try {
            Fixture gated=new Fixture(root,false);var original=LocalRepairSourceProof.tree(gated.data.app);denied(gated.open());gated.close();LocalRepairSourceProof.unchanged(original,gated.data.app);cases++;

            Fixture normal=new Fixture(root,true);original=LocalRepairSourceProof.tree(normal.data.app);
            var selected=(Map<?,?>)ok(normal.open());require(selected.size()==7&&normal.token.equals(selected.get("capability")));
            require(Arrays.equals((byte[])selected.get("record"),normal.data.record));require(Arrays.equals((byte[])selected.get("head"),normal.data.head));
            require(Arrays.equals((byte[])ok(normal.channel.call("head",normal.args())),normal.data.head));
            normal.object();ByteArrayOutputStream bytes=new ByteArrayOutputStream();byte[] part;
            while((part=(byte[])ok(normal.read()))!=null){require(part.length>0&&part.length<=65536);bytes.write(part);}
            require(Arrays.equals(bytes.toByteArray(),normal.data.payload));normal.close();LocalRepairSourceProof.unchanged(original,normal.data.app);cases++;

            Fixture exclusive=new Fixture(root,true);ok(exclusive.open());String other=token();denied(exclusive.open(other));
            LocalRepairSourceProof.rejects(()->ExperimentalStorageCoordinator.acquire(exclusive.data.store,LocalRepairSourceProof::sync));
            LocalRepairSourceProof.rejects(()->ExperimentalEnrollmentRegistry.open(exclusive.data.registry,LocalRepairSourceProof::sync));exclusive.close();cases++;

            Fixture tombstone=new Fixture(root,true);ok(tombstone.channel.call("interrupt",tombstone.args()));denied(tombstone.open());tombstone.close();cases++;

            Fixture reuse=new Fixture(root,true);ok(reuse.open());ok(reuse.channel.call("close",reuse.args()));denied(reuse.open());
            other=token();ok(reuse.open(other));ok(reuse.channel.call("close",Map.of("capability",other)));reuse.close();cases++;

            Fixture foreign=new Fixture(root,true);ok(foreign.open());ok(foreign.channel.call("close",Map.of("capability",token())));foreign.object();require(((byte[])ok(foreign.read())).length==65536);foreign.close();cases++;

            Fixture background=new Fixture(root,true);ok(background.open());background.object();mainThread(background.bridge::pause);denied(background.read());mainThread(background.bridge::resume);denied(background.read());background.close();cases++;

            Fixture revoked=new Fixture(root,true);ok(revoked.open());var joined=new CompletableFuture<Exception>();mainThread(()->revoked.bridge.revokeAll(error->{joined.complete(error);return kotlin.Unit.INSTANCE;}));require(joined.get(5,TimeUnit.SECONDS)==null);denied(revoked.read());revoked.close();cases++;

            CountDownLatch entered=new CountDownLatch(1),release=new CountDownLatch(1);
            Fixture late=new Fixture(root,true,path->{LocalRepairSourceProof.sync(path);entered.countDown();try{if(!release.await(5,TimeUnit.SECONDS))throw new java.io.IOException("Generated release timeout");}catch(InterruptedException error){Thread.currentThread().interrupt();throw new java.io.IOException(error);}});
            var opening=late.open();require(entered.await(5,TimeUnit.SECONDS));var closing=late.channel.call("close",late.args());mainThread(()->{});require(!closing.isDone());release.countDown();ok(closing);denied(opening);late.close();cases++;

            Fixture missing=new Fixture(root,true);Files.delete(missing.data.registry.resolve("head.enc"));denied(missing.open());denied(missing.open(token()));missing.close();cases++;

            Fixture busy=new Fixture(root,true);
            try(var lease=ExperimentalStorageCoordinator.acquire(busy.data.store,LocalRepairSourceProof::sync)) {
                denied(busy.open());LocalRepairSourceProof.rejects(()->ExperimentalEnrollmentRegistry.open(busy.data.registry,LocalRepairSourceProof::sync));lease.readHead();
            }
            busy.close();try(var registry=ExperimentalEnrollmentRegistry.open(busy.data.registry,LocalRepairSourceProof::sync)){registry.load();}cases++;

            Fixture cleanup=new Fixture(root,true);ok(cleanup.open());cleanup.object();ok(cleanup.read());Path lock=cleanup.data.store.resolve("coordinator.lock"),held=cleanup.data.store.resolve("held.lock");Files.move(lock,held);Files.write(lock,new byte[0]);
            denied(cleanup.channel.call("close",cleanup.args()));denied(cleanup.open(token()));Files.delete(lock);Files.move(held,lock);cleanup.close();cases++;

            Fixture lost=new Fixture(root,true);ok(lost.open());lost.object();lost.channel.holdMethod="read";lost.channel.replyHeld=new CountDownLatch(1);var reading=lost.read();require(lost.channel.replyHeld.await(5,TimeUnit.SECONDS));ok(lost.channel.call("close",lost.args()));require(!reading.isDone());lost.channel.deliverHeld();require(((byte[])ok(reading)).length==65536);lost.close();cases++; // Dart must reject stale codec result.

            Fixture invalid=new Fixture(root,true);denied(invalid.channel.call("open",Map.of("capability",invalid.token,"enrollment","../escape")));denied(invalid.channel.call("open",Map.of("capability","0".repeat(32),"enrollment",LocalRepairSourceProof.hex(1))));invalid.close();cases++;

            Fixture badObject=new Fixture(root,true);ok(badObject.open());denied(badObject.channel.call("openObject",Map.of("capability",badObject.token,"id","../head")));denied(badObject.read());badObject.close();cases++;

            Fixture oldApi=new Fixture(root,true);Build.VERSION.SDK_INT=25;denied(oldApi.open());Build.VERSION.SDK_INT=36;oldApi.close();cases++;
            Fixture changed=new Fixture(root,true);ok(changed.open());byte[] newHead=changed.data.head.clone();newHead[1]^=1;Files.write(changed.data.store.resolve("head.enc"),newHead);
            denied(changed.channel.call("head",changed.args()));changed.close();require(Arrays.equals(Files.readAllBytes(changed.data.store.resolve("head.enc")),newHead));cases++;
            require(cases==17);System.out.println("PASS_LOCAL_REPAIR_CHANNEL cases="+cases+" actual-compiled-broker Android/codec-host-shims");
            Looper.MAIN.shutdownNow();System.exit(0);
        } catch(Throwable failure){failure.printStackTrace();System.exit(1);}
    }
}
