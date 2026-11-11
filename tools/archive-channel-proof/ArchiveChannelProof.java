import android.os.Looper;
import android.system.Os;
import dev.docorg.docorg.ExperimentalArchiveDestinationBridge;
import dev.docorg.docorg.ExperimentalRootKeyBridge;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import kotlin.Unit;

/** Runs the actual Android-compiled Kotlin bridge bytecode on host shims.
 * Authentication, Handler transport/codec and Android stat/UID are simulated;
 * native Java owner, real host files/locks/flush and bridge worker code are real.
 * No fixture class is an APK source and no device/key/user data is touched.
 */
public final class ArchiveChannelProof {
    private final MethodChannel channel=new MethodChannel();
    private final ExperimentalRootKeyBridge roots=new ExperimentalRootKeyBridge();
    private final ExperimentalArchiveDestinationBridge bridge;
    private final Path root;
    private int next=2;
    private ArchiveChannelProof(Path root){this.root=root;bridge=new ExperimentalArchiveDestinationBridge(new FlutterActivity(root.toFile()),channel,roots);}
    private static void require(boolean value){if(!value)throw new AssertionError("Generated bridge assertion");}
    private static <T>T await(CompletableFuture<T> future)throws Exception{return future.get(8,TimeUnit.SECONDS);}
    private String token(){return String.format("%032x",next++);}
    private Map<String,Object> args(String id){Map<String,Object> args=new HashMap<>();args.put("destination",id);return args;}
    private CompletableFuture<MethodChannel.Response> call(String method,String token){return channel.call(method,args(token));}
    private MethodChannel.Response ok(String method,String token)throws Exception{MethodChannel.Response response=await(call(method,token));require(response.error==null);return response;}
    private void denied(String method,String token)throws Exception{require(await(call(method,token)).error!=null);}
    private CompletableFuture<MethodChannel.Response> create(String token){
        Map<String,Object> args=args(token);args.put("enrollment",ExperimentalRootKeyBridge.ENROLLMENT);args.put("store",ExperimentalRootKeyBridge.store());
        return channel.call("create",args);
    }
    private String created(String token)throws Exception{
        MethodChannel.Response result=await(create(token));require(result.error==null);
        Map<?,?> reply=(Map<?,?>)result.value;require(token.equals(reply.get("destination")));return (String)reply.get("archive");
    }
    private CompletableFuture<MethodChannel.Response> append(String token,byte[] bytes){Map<String,Object> args=args(token);args.put("bytes",bytes);return channel.call("append",args);}
    private void prepared(String token)throws Exception{
        byte[] bytes=new byte[196625];for(int i=0;i<bytes.length;i++)bytes[i]=(byte)(i%251);
        for(int i=0;i<bytes.length;i+=65536)require(await(append(token,Arrays.copyOfRange(bytes,i,Math.min(bytes.length,i+65536)))).error==null);
        ok("seal",token);ok("openRead",token);int offset=0;
        for(Object part;(part=ok("read",token).value)!=null;){byte[] chunk=(byte[])part;for(byte value:chunk)require(value==bytes[offset++]);}
        require(offset==bytes.length);ok("closeRead",token);
    }
    private Path file(String archive,String suffix){return root.resolve("docsafe-archive-candidates/00000000000000000000000000000002/"+archive+suffix);}
    private CompletableFuture<Exception> revoke(){
        CompletableFuture<Exception> result=new CompletableFuture<>();
        Looper.MAIN.execute(()->bridge.revokeAll(error->{result.complete(error);return Unit.INSTANCE;}));return result;
    }
    private void run()throws Exception{
        Path sentinel=root.resolve("original-sentinel");Files.write(sentinel,new byte[]{1,2,3});

        roots.fresh=false;String expired=token();require(await(create(expired)).error!=null);
        require(!Files.exists(root.resolve("docsafe-archive-candidates")));ok("interrupt",expired);ok("abort",expired);ok("release",expired);
        roots.fresh=true;require(await(create(expired)).error!=null); // old cancelled capability cannot allocate

        String happy=token(),archive=created(happy);prepared(happy);ok("publish",happy);ok("release",happy);
        require(Files.size(file(archive,".dsafe"))==196625);require(!Files.exists(file(archive,".backup.pending")));denied("read",happy);

        roots.fresh=false;
        bridge.authorizePublishedRead(ExperimentalRootKeyBridge.ENROLLMENT,ExperimentalRootKeyBridge.store(),roots.generation.get(),archive);
        boolean consumed=false;
        try{bridge.authorizePublishedRead(ExperimentalRootKeyBridge.ENROLLMENT,ExperimentalRootKeyBridge.store(),roots.generation.get(),archive);}
        catch(IllegalStateException expected){consumed=true;}
        require(consumed);roots.fresh=true;

        String handoff=token(),handoffArchive=created(handoff);prepared(handoff);ok("publish",handoff);ok("release",handoff);
        require(await(revoke())==null);roots.fresh=false;
        boolean revokedPermit=false;
        try{bridge.authorizePublishedRead(ExperimentalRootKeyBridge.ENROLLMENT,ExperimentalRootKeyBridge.store(),roots.generation.get(),handoffArchive);}
        catch(IllegalStateException expected){revokedPermit=true;}
        require(revokedPermit);roots.fresh=true;
        bridge.authorizePublishedRead(ExperimentalRootKeyBridge.ENROLLMENT,ExperimentalRootKeyBridge.store(),roots.generation.get(),handoffArchive);

        String retained=token(),candidate=created(retained);prepared(retained);ok("interrupt",retained);ok("release",retained);
        require(Files.size(file(candidate,".backup.pending"))==196625);require(!Files.exists(file(candidate,".dsafe")));

        // Block actual native creation I/O; interrupt must wait for its barrier.
        Os.syncEntered=new CountDownLatch(1);Os.allowSync=new CountDownLatch(1);Os.BLOCK_NEXT_SYNC.set(true);
        String pending=token();CompletableFuture<MethodChannel.Response> creating=create(pending);
        require(Os.syncEntered.await(5,TimeUnit.SECONDS));CompletableFuture<MethodChannel.Response> interrupted=call("interrupt",pending);
        Thread.sleep(30);require(!interrupted.isDone());Os.allowSync.countDown();require(await(interrupted).error==null);
        require(await(creating).error!=null);ok("abort",pending);ok("release",pending);

        // Hold replies AFTER native I/O completed; cancellation must not depend
        // on those individual replies, only on its joined native acknowledgement.
        channel.replyHeld=new CountDownLatch(1);channel.holdMethod="create";
        String lostCreate=token();CompletableFuture<MethodChannel.Response> held=create(lostCreate);
        require(channel.replyHeld.await(5,TimeUnit.SECONDS));
        ok("interrupt",lostCreate);ok("abort",lostCreate);ok("release",lostCreate);
        channel.deliverHeld();require(await(held).error==null || held.isDone());
        String lostWrite=token();created(lostWrite);channel.replyHeld=new CountDownLatch(1);channel.holdMethod="append";
        CompletableFuture<MethodChannel.Response> heldWrite=append(lostWrite,new byte[]{7});
        require(channel.replyHeld.await(5,TimeUnit.SECONDS));ok("interrupt",lostWrite);ok("abort",lostWrite);ok("release",lostWrite);
        channel.deliverHeld();require(heldWrite.isDone());

        String revoked=token();created(revoked);roots.available=false;roots.generation.incrementAndGet();
        require(await(revoke())==null);denied("append",revoked);ok("release",revoked);require(channel.revocations.contains(revoked));roots.available=true;

        // A raw directory descriptor close failure cannot become successful
        // cleanup/lease admission. This proof exits the process to reconcile.
        Os.FAIL_NEXT_CLOSE.set(true);String failed=token();MethodChannel.Response failure=await(create(failed));
        require("cleanup_required".equals(failure.error));require(await(call("interrupt",failed)).error!=null);
        require(await(call("release",failed)).error!=null);require(await(revoke())!=null);require(Os.openCount()>0);
        require(Arrays.equals(Files.readAllBytes(sentinel),new byte[]{1,2,3}));
        System.out.println("PASS_COMPILED_ARCHIVE_BRIDGE cases=10 auth_and_android_shims=true");
    }
    public static void main(String[] args){
        try{new ArchiveChannelProof(Paths.get(args[0]).toRealPath()).run();System.exit(0);}
        catch(Throwable failure){failure.printStackTrace();System.exit(1);}
    }
}
