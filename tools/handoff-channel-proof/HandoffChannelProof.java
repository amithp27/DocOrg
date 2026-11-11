import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.system.Os;
import dev.docorg.docorg.ExperimentalArchiveDestinationBridge;
import dev.docorg.docorg.ExperimentalArchiveHandoffBridge;
import dev.docorg.docorg.ExperimentalRootKeyBridge;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import java.io.ByteArrayOutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Actual compiled handoff/private-publisher/capability code with real generated
 * host files. Android/provider/auth/codec are explicit tools-only shims.
 */
public final class HandoffChannelProof {
    static int sequence,cases;
    static final byte[] DATA=new byte[100003];
    static {for(int i=0;i<DATA.length;i++)DATA[i]=(byte)(i%251);}
    static final String LOCAL="content://com.android.externalstorage.documents/document/generated";
    static void check(boolean value,String message){if(!value)throw new AssertionError(message);}
    static void mainThread(Runnable action)throws Exception{Looper.MAIN.submit(action).get(5,TimeUnit.SECONDS);}
    static MethodChannel.Response joined(CompletableFuture<MethodChannel.Response> future)throws Exception{return future.get(6,TimeUnit.SECONDS);}
    static MethodChannel.Response ok(CompletableFuture<MethodChannel.Response> future)throws Exception {
        MethodChannel.Response reply=joined(future);check(reply.error==null,"Expected native success: "+reply.error);return reply;
    }
    static void denied(CompletableFuture<MethodChannel.Response> future)throws Exception{check(joined(future).error!=null,"Expected native refusal");}
    static String token(){return String.format("%032x",++sequence);}
    static final class Fixture {
        final Path root,output;
        final FlutterActivity activity;
        final MethodChannel channel=new MethodChannel(),privateChannel=new MethodChannel();
        final ExperimentalRootKeyBridge roots=new ExperimentalRootKeyBridge();
        final ExperimentalArchiveDestinationBridge publisher;
        final ExperimentalArchiveHandoffBridge bridge;
        final List<String> owned=new ArrayList<>();
        Fixture(Path base,boolean admitted)throws Exception {
            root=Files.createDirectory(base.resolve("fixture-"+(++sequence)),PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
            output=Files.createFile(root.resolve("generated-backup.dsafe"));activity=new FlutterActivity(root.toFile());activity.resolver.path=output;
            publisher=new ExperimentalArchiveDestinationBridge(activity,privateChannel,roots);
            bridge=new ExperimentalArchiveHandoffBridge(activity,channel,roots,(enrollment,store,generation,archive)->{
                publisher.authorizePublishedRead(enrollment,store,generation,archive);return kotlin.Unit.INSTANCE;},admitted);
            mainThread(bridge::resume);
        }
        Map<String,Object> args(String capability){return new HashMap<>(Map.of("capability",capability));}
        Map<String,Object> scope(String capability) {
            Map<String,Object> args=args(capability);args.put("enrollment",ExperimentalRootKeyBridge.ENROLLMENT);args.put("store",ExperimentalRootKeyBridge.store());return args;
        }
        CompletableFuture<MethodChannel.Response> call(String method,String capability){return channel.call(method,args(capability));}
        CompletableFuture<MethodChannel.Response> choose(String capability){owned.add(capability);return call("chooseTarget",capability);}
        void result(String uri)throws Exception{mainThread(()->bridge.activityResult(activity.request,Activity.RESULT_OK,new Intent().setData(Uri.parse(uri))));}
        String target()throws Exception {
            String target=token();CompletableFuture<MethodChannel.Response> selecting=choose(target);mainThread(()->{});
            check(activity.request>=0x6000&&activity.request<=0x6fff,"Chooser request collided with other channel");
            result(LOCAL);Map<?,?> reply=(Map<?,?>)ok(selecting).value;check(target.equals(reply.get("capability"))&&Boolean.TRUE.equals(reply.get("selected")),"Wrong target reply");return target;
        }
        void bind(String target)throws Exception{ok(channel.call("bindTarget",scope(target)));}
        CompletableFuture<MethodChannel.Response> source(String capability,String archive,Object bytes) {
            owned.add(capability);Map<String,Object> args=scope(capability);args.put("archive",archive);args.put("length",bytes);return channel.call("createSource",args);
        }
        CompletableFuture<MethodChannel.Response> append(String target,byte[] bytes) {
            Map<String,Object> args=args(target);args.put("bytes",bytes);return channel.call("append",args);
        }
        Path publishedFile(String archive){return root.resolve("docsafe-archive-candidates/00000000000000000000000000000002/"+archive+".dsafe");}
        String publish()throws Exception {
            String request=token();Map<String,Object> args=Map.of("destination",request,"enrollment",ExperimentalRootKeyBridge.ENROLLMENT,"store",ExperimentalRootKeyBridge.store());
            String archive=(String)((Map<?,?>)ok(privateChannel.call("create",args)).value).get("archive");
            for(int i=0;i<DATA.length;i+=65536)ok(privateChannel.call("append",Map.of("destination",request,"bytes",Arrays.copyOfRange(DATA,i,Math.min(i+65536,DATA.length)))));
            Map<String,Object> capability=Map.of("destination",request);
            ok(privateChannel.call("seal",capability));ok(privateChannel.call("openRead",capability));
            while(ok(privateChannel.call("read",capability)).value!=null){}
            ok(privateChannel.call("closeRead",capability));ok(privateChannel.call("publish",capability));ok(privateChannel.call("release",capability));return archive;
        }
        void close()throws Exception {
            for(String capability:owned)ok(call("close",capability));
            mainThread(bridge::destroy);mainThread(publisher::destroy);
        }
    }
    public static void main(String[] arguments)throws Exception {
        try {
            Path directory=Path.of(arguments[0]);
            Fixture gated=new Fixture(directory,false);String cap=token();denied(gated.choose(cap));
            check(gated.activity.launched==null,"Default gate allocated picker");gated.close();cases++;

            Fixture normal=new Fixture(directory,true);String target=normal.target();normal.bind(target);String archive=normal.publish();
            normal.roots.fresh=false;ok(normal.call("beginWrite",target));String source=token();ok(normal.source(source,archive,DATA.length));
            ByteArrayOutputStream collected=new ByteArrayOutputStream();Object value;
            while((value=ok(normal.call("read",source)).value)!=null) {
                byte[] part=(byte[])value;collected.write(part,0,part.length);ok(normal.append(target,part));
            }
            check(Arrays.equals(collected.toByteArray(),DATA),"Private source differs");
            ok(normal.call("seal",target));ok(normal.call("openRead",target));collected.reset();
            while((value=ok(normal.call("read",target)).value)!=null){byte[] part=(byte[])value;collected.write(part,0,part.length);}
            check(Arrays.equals(collected.toByteArray(),DATA),"Independent external readback differs");
            ok(normal.call("closeRead",target));ok(normal.call("close",source));ok(normal.call("close",target));ok(normal.call("closeRead",target));
            denied(normal.source(token(),archive,DATA.length));normal.close();
            check(Arrays.equals(Files.readAllBytes(normal.output),DATA)&&Arrays.equals(Files.readAllBytes(normal.publishedFile(archive)),DATA),"Copy deleted/replaced source");cases++;

            Fixture old=new Fixture(directory,true);Files.write(old.output,new byte[]{7,8,9});target=old.target();old.bind(target);
            denied(old.call("beginWrite",target));old.close();check(Arrays.equals(Files.readAllBytes(old.output),new byte[]{7,8,9}),"Old file truncated");cases++;

            Fixture expired=new Fixture(directory,true);target=expired.target();expired.roots.fresh=false;
            denied(expired.channel.call("bindTarget",expired.scope(target)));check(!expired.activity.resolver.opened,"Expired scope opened target");expired.close();cases++;

            Fixture missing=new Fixture(directory,true);denied(missing.source(token(),"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",100));
            check(!Files.exists(missing.root.resolve("docsafe-archive-candidates")),"Missing source directory was recreated");missing.close();cases++;

            Fixture length=new Fixture(directory,true);archive=length.publish();denied(length.source(token(),archive,DATA.length-1));
            length.close();check(Arrays.equals(Files.readAllBytes(length.publishedFile(archive)),DATA),"Wrong expected length changed source");cases++;

            Fixture malformed=new Fixture(directory,true);denied(malformed.source(token(),"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",1.5));
            check(!Files.exists(malformed.root.resolve("docsafe-archive-candidates")),"Fractional length allocated source");malformed.close();cases++;

            Fixture cloud=new Fixture(directory,true);cap=token();CompletableFuture<MethodChannel.Response> selecting=cloud.choose(cap);mainThread(()->{});
            cloud.result("content://untrusted.cloud/document/generated");denied(selecting);check(!cloud.activity.resolver.opened,"Cloud provider opened");cloud.close();cases++;

            Fixture cancel=new Fixture(directory,true);cap=token();selecting=cancel.choose(cap);mainThread(()->{});
            int request=cancel.activity.request;ok(cancel.call("interrupt",cap));denied(selecting);cancel.result(LOCAL);
            check(!cancel.activity.resolver.opened,"Cancelled picker opened late source");cancel.close();cases++;

            Fixture late=new Fixture(directory,true);target=late.target();late.bind(target);late.activity.resolver.holdOpen=true;
            late.activity.resolver.entered=new CountDownLatch(1);late.activity.resolver.release=new CountDownLatch(1);
            CompletableFuture<MethodChannel.Response> beginning=late.call("beginWrite",target);
            check(late.activity.resolver.entered.await(5,TimeUnit.SECONDS),"Target open not held");
            CompletableFuture<MethodChannel.Response> interrupted=late.call("interrupt",target);
            check(late.activity.resolver.signal.cancellation.await(5,TimeUnit.SECONDS),"Late open not signalled");
            check(!interrupted.isDone(),"Late descriptor not joined");late.activity.resolver.release.countDown();ok(interrupted);denied(beginning);
            late.close();check(Files.size(late.output)==0,"Late open wrote after cancellation");cases++;

            Fixture held=new Fixture(directory,true);target=held.target();held.bind(target);ok(held.call("beginWrite",target));
            ParcelFileDescriptor.writeEntered=new CountDownLatch(1);ParcelFileDescriptor.allowWrite=new CountDownLatch(1);ParcelFileDescriptor.HOLD_WRITE.set(true);
            CompletableFuture<MethodChannel.Response> writing=held.append(target,new byte[]{7,8,9});
            check(ParcelFileDescriptor.writeEntered.await(5,TimeUnit.SECONDS),"Write not held");denied(held.append(target,new byte[]{1}));
            interrupted=held.call("interrupt",target);check(held.activity.resolver.descriptor.closedSignal.await(5,TimeUnit.SECONDS),"Descriptor close did not precede IO join");
            check(!interrupted.isDone(),"Held write not joined");ParcelFileDescriptor.allowWrite.countDown();ok(interrupted);denied(writing);held.close();cases++;

            Fixture bounds=new Fixture(directory,true);target=bounds.target();bounds.bind(target);ok(bounds.call("beginWrite",target));
            denied(bounds.append(target,new byte[0]));denied(bounds.append(target,new byte[65537]));check(Files.size(bounds.output)==0,"Malformed append wrote data");bounds.close();cases++;

            Fixture lost=new Fixture(directory,true);archive=lost.publish();lost.channel.holdMethod="createSource";lost.channel.replyHeld=new CountDownLatch(1);
            source=token();CompletableFuture<MethodChannel.Response> creating=lost.source(source,archive,DATA.length);
            check(lost.channel.replyHeld.await(5,TimeUnit.SECONDS),"Create reply not held");ok(lost.call("interrupt",source));ok(lost.call("close",source));
            lost.channel.deliverHeld();ok(creating);denied(lost.call("read",source));lost.close();cases++;

            Fixture revoke=new Fixture(directory,true);archive=revoke.publish();source=token();ok(revoke.source(source,archive,DATA.length));
            revoke.roots.generation.incrementAndGet();denied(revoke.call("read",source));CompletableFuture<Exception> rootJoined=new CompletableFuture<>();
            mainThread(()->revoke.bridge.revokeAll(error->{rootJoined.complete(error);return kotlin.Unit.INSTANCE;}));
            check(rootJoined.get(5,TimeUnit.SECONDS)==null,"Root cancellation did not join");revoke.close();
            check(Arrays.equals(Files.readAllBytes(revoke.publishedFile(archive)),DATA),"Root cancellation removed source");cases++;

            Fixture badClose=new Fixture(directory,true);target=badClose.target();badClose.bind(target);ok(badClose.call("beginWrite",target));
            ok(badClose.append(target,new byte[]{7}));badClose.activity.resolver.descriptor.failClose=true;
            denied(badClose.call("seal",target));denied(badClose.call("close",target));denied(badClose.choose(token()));
            badClose.activity.resolver.descriptor.failClose=false;badClose.activity.resolver.descriptor.close();mainThread(badClose.bridge::destroy);mainThread(badClose.publisher::destroy);cases++;

            Fixture badDirectory=new Fixture(directory,true);archive=badDirectory.publish();Os.FAIL_NEXT_CLOSE.set(true);
            source=token();denied(badDirectory.source(source,archive,DATA.length));denied(badDirectory.call("close",source));
            check(Os.count()>0,"Uncertain directory descriptor forgotten");
            // Test knows injected close failure occurred BEFORE raw close; only
            // fixture releases it. Native owner remains reconciliation-required.
            Os.close(Os.lastDirectory);mainThread(badDirectory.bridge::destroy);mainThread(badDirectory.publisher::destroy);cases++;

            Fixture suppressed=new Fixture(directory,true);archive=suppressed.publish();Os.FAIL_SYNC_WITH_SUPPRESSED.set(true);
            source=token();denied(suppressed.source(source,archive,DATA.length));denied(suppressed.call("close",source));
            denied(suppressed.source(token(),archive,DATA.length));
            check(Arrays.equals(Files.readAllBytes(suppressed.publishedFile(archive)),DATA),"Uncertain acquisition changed source");
            mainThread(suppressed.bridge::destroy);mainThread(suppressed.publisher::destroy);cases++;

            check(Os.count()==0,"Generated provider/directory descriptor leak");
            System.out.println("PASS_COMPILED_HANDOFF_CHANNEL cases="+cases+" android_auth_provider_shims=true");
            Looper.MAIN.shutdownNow();System.exit(0);
        }catch(Throwable error){error.printStackTrace();System.exit(1);}
    }
}
