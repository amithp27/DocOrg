import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.system.Os;
import dev.docorg.docorg.ExperimentalOriginalTargetBridge;
import dev.docorg.docorg.ExperimentalRootKeyBridge;
import dev.docorg.docorg.source.ExperimentalDetachedSourceCleanup;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Actual compiled bridge/capability and Java file owner. Android, provider,
 * presence and codec are explicit host shims, not device admission. */
public final class OriginalTargetChannelProof {
    private static int cases,sequence;
    private static final String LOCAL="content://com.android.externalstorage.documents/document/generated";
    private static void check(boolean value,String message){if(!value)throw new AssertionError(message);}
    private static void mainThread(Runnable action)throws Exception{Looper.MAIN.submit(action).get(5,TimeUnit.SECONDS);}
    private static MethodChannel.Response joined(CompletableFuture<MethodChannel.Response> value)throws Exception{
        var response=value.get(5,TimeUnit.SECONDS);
        // The host response future can wake this thread inside Result.error,
        // before the native main-thread handler's finally block has returned.
        mainThread(()->{});
        return response;
    }
    private static void ok(CompletableFuture<MethodChannel.Response> value)throws Exception{
        var response=joined(value);
        check(response.error==null&&Boolean.TRUE.equals(response.value),"Expected exact true native acknowledgment");
    }
    private static void denied(CompletableFuture<MethodChannel.Response> value)throws Exception{check(joined(value).error!=null,"Expected native refusal");}
    private static void detachedJoined()throws Exception {
        var field=ExperimentalOriginalTargetBridge.class.getDeclaredField("detached");
        field.setAccessible(true);
        var ledger=(ExperimentalDetachedSourceCleanup)field.get(null);
        long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(5);
        while(ledger.hasPending()&&System.nanoTime()<end)Thread.sleep(2);
        check(!ledger.hasPending(),"Detached cleanup did not join");
    }
    private static final class Fixture {
        final FlutterActivity activity=new FlutterActivity();
        final MethodChannel channel=new MethodChannel();
        final ExperimentalRootKeyBridge roots=new ExperimentalRootKeyBridge();
        final ExperimentalOriginalTargetBridge bridge;
        final String token=String.format("%032x",++sequence);
        final Path path;
        Fixture(Path directory,boolean admitted)throws Exception {
            path=Files.createFile(directory.resolve("generated-original-"+sequence));
            activity.resolver.path=path;
            bridge=new ExperimentalOriginalTargetBridge(activity,channel,roots,admitted);
            mainThread(bridge::resume);
        }
        Map<String,Object> args(){return new HashMap<>(Map.of("destination",token));}
        CompletableFuture<MethodChannel.Response> call(String method){return channel.call(method,args());}
        CompletableFuture<MethodChannel.Response> choose(){
            var args=args();args.put("displayName","DocSafe-document.bin");args.put("mediaType","application/octet-stream");
            return channel.call("select",args);
        }
        void result(String uri,int result)throws Exception {
            mainThread(()->bridge.activityResult(activity.request,result,
                uri==null?null:new Intent().setData(Uri.parse(uri))));
        }
        void select()throws Exception {
            var pending=choose();mainThread(()->{});
            check(activity.launched!=null&&activity.launched.local,"Local chooser hint missing");
            check("DocSafe-document.bin".equals(activity.launched.title),"Filename suggestion changed");
            check("application/octet-stream".equals(activity.launched.type),"MIME suggestion changed");
            result(LOCAL,Activity.RESULT_OK);ok(pending);
        }
        CompletableFuture<MethodChannel.Response> authorize(){
            var args=args();args.put("enrollment",ExperimentalRootKeyBridge.ENROLLMENT);args.put("store",ExperimentalRootKeyBridge.store());
            return channel.call("authorize",args);
        }
        CompletableFuture<MethodChannel.Response> begin(long size){var args=args();args.put("length",size);return channel.call("begin",args);}
        CompletableFuture<MethodChannel.Response> append(byte[] bytes){var args=args();args.put("bytes",bytes);return channel.call("append",args);}
        void write()throws Exception {
            ok(begin(3));byte[] decoded={1,2,3};ok(append(decoded));
            check(Arrays.equals(decoded,new byte[3]),"Decoded append not cleared");ok(call("seal"));
        }
        void close()throws Exception {
            ok(call("close"));mainThread(bridge::destroy);detachedJoined();
            check(Os.count()==0,"Generated descriptor remains after acknowledged cleanup");
        }
    }
    private static void failedClose(Path directory)throws Exception {
        var failed=new Fixture(directory,true);failed.select();ok(failed.authorize());
        failed.activity.resolver.failClose=true;ok(failed.begin(3));ok(failed.append(new byte[]{1,2,3}));
        denied(failed.call("seal"));
        check("cleanup_required".equals(joined(failed.call("close")).error),"Uncertain close was acknowledged");
        check("cleanup_required".equals(joined(failed.call("close")).error),"Retry displaced uncertain owner");
        mainThread(failed.bridge::destroy);
        var replacement=new Fixture(directory,true);denied(replacement.choose());
        check(replacement.activity.launched==null,"Activity replacement admitted after uncertain close");
        check(Arrays.equals(Files.readAllBytes(failed.path),new byte[]{1,2,3}),"Failed cleanup deleted/truncated output");
        var field=ExperimentalOriginalTargetBridge.class.getDeclaredField("detached");field.setAccessible(true);
        check(((ExperimentalDetachedSourceCleanup)field.get(null)).hasPending(),"Failed owner silently evicted");
        check(Os.count()==1,"Uncertain exact descriptor was dropped or replaced");
        // Deliberately no successful close/FD-zero assertion: this disposable
        // process must terminate. The parent joins it; no real app is touched.
        System.out.println("PASS_ORIGINAL_TARGET_RETAINED_FAILURE cases=1 pending_owner=true release=disposable-process-exit device_admission=false");
        System.exit(0);
    }
    public static void main(String[] args)throws Exception {
        try {
            Path directory=Path.of(args[0]);
            if(args.length==2&&args[1].equals("failed-close")){failedClose(directory);return;}
            var gated=new Fixture(directory,false);denied(gated.choose());
            byte[] refused={1,2,3};denied(gated.append(refused));
            check(Arrays.equals(refused,new byte[3]),"Admission refusal retained decoded bytes");
            check(gated.activity.launched==null,"Closed gate launched chooser");gated.close();cases++;

            var normal=new Fixture(directory,true);normal.select();ok(normal.authorize());normal.write();
            check(Arrays.equals(Files.readAllBytes(normal.path),new byte[]{1,2,3}),"Original bytes differ");
            ok(normal.call("openRead"));
            check(Arrays.equals((byte[])joined(normal.call("read")).value,new byte[]{1,2,3}),"Independent readback differs");
            check(joined(normal.call("read")).value==null,"Readback omitted EOF");
            ok(normal.call("closeRead"));normal.close();cases++;

            var malformed=new Fixture(directory,true);var invalid=malformed.args();
            invalid.put("displayName","../document.pdf");invalid.put("mediaType","application/pdf");
            denied(malformed.channel.call("select",invalid));check(malformed.activity.launched==null,"Unsafe filename allocated chooser");
            byte[] raw={4,5};invalid=malformed.args();invalid.put("destination","../token");invalid.put("bytes",raw);
            denied(malformed.channel.call("append",invalid));check(Arrays.equals(raw,new byte[2]),"Bad token retained decoded bytes");
            malformed.close();cases++;

            var unauthenticated=new Fixture(directory,true);unauthenticated.select();denied(unauthenticated.begin(3));
            check(!unauthenticated.activity.resolver.opened,"Unauthenticated destination opened");unauthenticated.close();cases++;

            var stale=new Fixture(directory,true);stale.select();stale.roots.fresh=false;denied(stale.authorize());
            denied(stale.begin(3));check(!stale.activity.resolver.opened,"Expired presence opened destination");stale.close();cases++;

            var wrong=new Fixture(directory,true);wrong.select();var binding=wrong.args();
            binding.put("enrollment",ExperimentalRootKeyBridge.ENROLLMENT);binding.put("store",new byte[16]);
            denied(wrong.channel.call("authorize",binding));check(!wrong.activity.resolver.opened,"Wrong binding opened destination");wrong.close();cases++;

            var old=new Fixture(directory,true);Files.write(old.path,new byte[]{9,8,7});old.select();ok(old.authorize());denied(old.begin(3));
            check(Arrays.equals(Files.readAllBytes(old.path),new byte[]{9,8,7}),"Existing file overwritten/truncated");old.close();cases++;

            var cancelled=new Fixture(directory,true);var choosing=cancelled.choose();mainThread(()->{});
            cancelled.result(null,0);check(Boolean.FALSE.equals(joined(choosing).value),"Picker cancellation changed meaning");cancelled.close();cases++;

            var retired=new Fixture(directory,true);ok(retired.call("close"));denied(retired.choose());
            check(retired.activity.launched==null,"Cleanup-before-select allocated chooser");retired.close();cases++;

            var cloud=new Fixture(directory,true);choosing=cloud.choose();mainThread(()->{});
            cloud.result("content://untrusted.cloud/document/generated",Activity.RESULT_OK);denied(choosing);
            check(!cloud.activity.resolver.opened,"Untrusted provider opened");cloud.close();cases++;

            var system=new Fixture(directory,true);system.activity.packages.provider.applicationInfo.flags=0;
            choosing=system.choose();mainThread(()->{});system.result(LOCAL,Activity.RESULT_OK);denied(choosing);
            check(!system.activity.resolver.opened,"Non-system provider opened");system.close();cases++;

            var bounds=new Fixture(directory,true);bounds.select();ok(bounds.authorize());denied(bounds.begin(250L*1024*1024+1));
            check(!bounds.activity.resolver.opened,"Oversize output opened provider");bounds.close();cases++;

            var oversized=new Fixture(directory,true);oversized.select();ok(oversized.authorize());ok(oversized.begin(3));
            byte[] over=new byte[65537];Arrays.fill(over,(byte)7);denied(oversized.append(over));
            check(Arrays.equals(over,new byte[over.length]),"Oversize append retained decoded bytes");
            check(Files.size(oversized.path)==0,"Rejected append wrote output");oversized.close();cases++;

            var changed=new Fixture(directory,true);changed.select();ok(changed.authorize());changed.write();
            Files.write(changed.path,new byte[]{9,8,7});ok(changed.call("openRead"));
            check(Arrays.equals((byte[])joined(changed.call("read")).value,new byte[]{9,8,7}),"Native readback echoed original instead of changed file");
            changed.close();cases++;

            var replaced=new Fixture(directory,true);replaced.select();ok(replaced.authorize());replaced.write();
            Path retained=replaced.path.resolveSibling(replaced.path.getFileName()+"-retained");
            Files.move(replaced.path,retained);Files.write(replaced.path,new byte[]{6,5,4});
            denied(replaced.call("openRead"));
            check(Arrays.equals(Files.readAllBytes(retained),new byte[]{1,2,3}),"Replacement changed retained original");
            check(Arrays.equals(Files.readAllBytes(replaced.path),new byte[]{6,5,4}),"Replacement was modified");replaced.close();cases++;

            var held=new Fixture(directory,true);held.select();ok(held.authorize());
            held.activity.resolver.holdOpen=true;held.activity.resolver.entered=new CountDownLatch(1);held.activity.resolver.release=new CountDownLatch(1);
            var opening=held.begin(3);check(held.activity.resolver.entered.await(5,TimeUnit.SECONDS),"Provider open not entered");
            var interrupt=held.call("interrupt");
            check(held.activity.resolver.signal.cancellation.await(5,TimeUnit.SECONDS),"Provider interruption not entered");
            mainThread(()->{});
            // Negative observation at an established cleanup entry, not proof
            // against every possible scheduler. Final ACK/FD checks follow.
            check(!interrupt.isDone(),"Interruption acknowledged before late provider owner joined");
            held.activity.resolver.release.countDown();ok(interrupt);denied(opening);held.close();cases++;

            var destroyed=new Fixture(directory,true);destroyed.select();ok(destroyed.authorize());
            destroyed.activity.resolver.holdOpen=true;destroyed.activity.resolver.entered=new CountDownLatch(1);destroyed.activity.resolver.release=new CountDownLatch(1);
            var detachedOpen=destroyed.begin(3);
            check(destroyed.activity.resolver.entered.await(5,TimeUnit.SECONDS),"Detached provider open not entered");
            mainThread(destroyed.bridge::destroy);
            check(destroyed.activity.resolver.signal.cancellation.await(5,TimeUnit.SECONDS),"Detached interruption not entered");
            var replacement=new Fixture(directory,true);denied(replacement.choose());
            check(replacement.activity.launched==null,"Replacement admitted while old IO remains");
            destroyed.activity.resolver.release.countDown();denied(detachedOpen);detachedJoined();replacement.close();
            var afterJoin=new Fixture(directory,true);afterJoin.select();afterJoin.close();cases++;

            var generation=new Fixture(directory,true);generation.select();ok(generation.authorize());generation.write();
            generation.roots.generation.incrementAndGet();denied(generation.call("openRead"));generation.close();cases++;

            var background=new Fixture(directory,true);background.select();ok(background.authorize());
            mainThread(background.bridge::pause);mainThread(background.bridge::resume);denied(background.begin(3));background.close();cases++;

            var reader=new Fixture(directory,true);reader.select();ok(reader.authorize());reader.write();ok(reader.call("openRead"));
            ParcelFileDescriptor.readEntered=new CountDownLatch(1);ParcelFileDescriptor.allowRead=new CountDownLatch(1);ParcelFileDescriptor.HOLD_READ.set(true);
            var reading=reader.call("read");check(ParcelFileDescriptor.readEntered.await(5,TimeUnit.SECONDS),"Reader not entered");
            var closing=reader.call("close");
            check(reader.activity.resolver.descriptor.closedSignal.await(5,TimeUnit.SECONDS),"Read cleanup not entered");
            mainThread(()->{});check(!closing.isDone(),"Held reader was not joined");
            ParcelFileDescriptor.allowRead.countDown();denied(reading);ok(closing);
            check(Arrays.equals(ParcelFileDescriptor.readBuffer,new byte[ParcelFileDescriptor.readBuffer.length]),"Revoked read retained bytes");
            reader.close();cases++;

            check(Os.count()==0,"Generated host descriptor leak");
            System.out.println("PASS_ORIGINAL_TARGET_CHANNEL cases="+cases+" scope=compiled-bridge-host-shims device_admission=false");
            Looper.MAIN.shutdownNow();System.exit(0);
        } catch(Throwable failure) {failure.printStackTrace();System.exit(1);}
    }
}
