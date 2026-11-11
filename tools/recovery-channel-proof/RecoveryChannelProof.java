import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Looper;
import android.system.Os;
import dev.docorg.docorg.ExperimentalRecoveryFileBridge;
import dev.docorg.docorg.ExperimentalRootKeyBridge;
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

/** Actual compiled handler + Java owner, real generated host files. Android,
 * authentication, provider and message scheduling are explicit test shims only.
 */
public final class RecoveryChannelProof {
    private static int cases, sequence;
    private static void check(boolean value,String message){if(!value)throw new AssertionError(message);}
    private static void mainThread(Runnable action)throws Exception{Looper.MAIN.submit(action).get(5,TimeUnit.SECONDS);}
    private static MethodChannel.Response joined(CompletableFuture<MethodChannel.Response> value)throws Exception{return value.get(5,TimeUnit.SECONDS);}
    private static void ok(CompletableFuture<MethodChannel.Response> value)throws Exception{check(joined(value).error==null,"Expected native acknowledgment");}
    private static void denied(CompletableFuture<MethodChannel.Response> value)throws Exception{check(joined(value).error!=null,"Expected native refusal");}
    private static final String LOCAL="content://com.android.externalstorage.documents/document/generated";
    private static final class Fixture {
        final FlutterActivity activity=new FlutterActivity();
        final MethodChannel channel=new MethodChannel();
        final ExperimentalRootKeyBridge roots=new ExperimentalRootKeyBridge();
        final ExperimentalRecoveryFileBridge bridge;
        final String token=String.format("%032x",++sequence);
        final Path path;final boolean readOnly;
        Fixture(Path directory,boolean admitted)throws Exception {this(directory,admitted,false);}
        Fixture(Path directory,boolean admitted,boolean readOnly)throws Exception {
            this.readOnly=readOnly;
            path=Files.createFile(directory.resolve("generated-kit-"+sequence));
            activity.resolver.path=path;
            bridge=new ExperimentalRecoveryFileBridge(activity,channel,roots,admitted);
            mainThread(bridge::resume);
        }
        Map<String,Object> args(){return new HashMap<>(Map.of("destination",token));}
        CompletableFuture<MethodChannel.Response> choose(){return channel.call(readOnly?"chooseKitSource":"chooseKitDestination",args());}
        void result(String uri,int result)throws Exception {
            mainThread(()->bridge.activityResult(activity.request,result,
                uri==null?null:new Intent().setData(Uri.parse(uri))));
        }
        void select()throws Exception {
            CompletableFuture<MethodChannel.Response> pending=choose();mainThread(()->{});
            check(activity.launched!=null&&activity.launched.local,"Explicit local chooser hint missing");
            result(LOCAL,Activity.RESULT_OK);ok(pending);
        }
        CompletableFuture<MethodChannel.Response> save(byte[] input) {
            Map<String,Object> args=args();args.put("enrollment",ExperimentalRootKeyBridge.ENROLLMENT);
            args.put("store",ExperimentalRootKeyBridge.store());args.put("bytes",input);
            return channel.call("saveKit",args);
        }
        CompletableFuture<MethodChannel.Response> read(){
            Map<String,Object> args=args();
            if(readOnly){args.put("enrollment",ExperimentalRootKeyBridge.ENROLLMENT);args.put("store",ExperimentalRootKeyBridge.store());}
            return channel.call(readOnly?"readKit":"readKitBack",args);
        }
        void close()throws Exception {ok(channel.call("close",args()));mainThread(bridge::destroy);}
    }
    private static byte[] bytes(){byte[] value=new byte[159];for(int i=0;i<value.length;i++)value[i]=(byte)(i+1);return value;}
    public static void main(String[] arguments)throws Exception {
        try {
            Path directory=Path.of(arguments[0]);
            Fixture gated=new Fixture(directory,false);
            denied(gated.choose());check(gated.activity.launched==null,"Gate launched a chooser");gated.close();cases++;

            Fixture normal=new Fixture(directory,true);normal.select();byte[] input=bytes(),expected=input.clone();
            ok(normal.save(input));check(Arrays.equals(input,new byte[159]),"Decoded secret not cleared");
            check(Arrays.equals(Files.readAllBytes(normal.path),expected),"Saved bytes differ");
            byte[] read=(byte[])joined(normal.read()).value;
            check(Arrays.equals(read,expected),"Independent readback differs/was cleared after encoding");
            Arrays.fill(read,(byte)0);normal.close();cases++;

            Fixture old=new Fixture(directory,true);Files.write(old.path,new byte[]{9,8,7});old.select();
            byte[] rejected=bytes();denied(old.save(rejected));check(Arrays.equals(rejected,new byte[159]),"Refused input not cleared");
            check(Arrays.equals(Files.readAllBytes(old.path),new byte[]{9,8,7}),"Old file was overwritten/truncated");old.close();cases++;

            Fixture corrupt=new Fixture(directory,true);corrupt.select();ok(corrupt.save(bytes()));
            byte[] changed=bytes();changed[0]=99;Files.write(corrupt.path,changed);
            check(Arrays.equals((byte[])joined(corrupt.read()).value,changed),"Handler echoed original instead of actual file");corrupt.close();cases++;

            Fixture cloud=new Fixture(directory,true);CompletableFuture<MethodChannel.Response> choosing=cloud.choose();mainThread(()->{});
            cloud.result("content://untrusted.cloud/document/generated",Activity.RESULT_OK);denied(choosing);
            denied(cloud.save(bytes()));check(!cloud.activity.resolver.opened,"Untrusted provider was opened");cloud.close();cases++;

            Fixture nonSystem=new Fixture(directory,true);nonSystem.activity.packages.provider.applicationInfo.flags=0;
            choosing=nonSystem.choose();mainThread(()->{});nonSystem.result(LOCAL,Activity.RESULT_OK);denied(choosing);
            check(!nonSystem.activity.resolver.opened,"Non-system provider was opened");nonSystem.close();cases++;

            Fixture expired=new Fixture(directory,true);expired.select();expired.roots.fresh=false;
            byte[] stale=bytes();denied(expired.save(stale));check(Arrays.equals(stale,new byte[159]),"Stale-auth input survived");
            check(!expired.activity.resolver.opened,"Stale auth opened destination");expired.close();cases++;

            Fixture generation=new Fixture(directory,true);generation.select();ok(generation.save(bytes()));
            generation.roots.generation.incrementAndGet();denied(generation.read());generation.close();cases++;

            Fixture picker=new Fixture(directory,true);choosing=picker.choose();mainThread(()->{});
            int staleRequest=picker.activity.request;
            mainThread(picker.bridge::pause);mainThread(picker.bridge::resume);
            picker.result(LOCAL,Activity.RESULT_OK);ok(choosing); // No secret scope existed while choosing.
            ok(picker.save(bytes()));ok(picker.channel.call("close",picker.args()));
            mainThread(()->check(picker.bridge.activityResult(staleRequest,Activity.RESULT_OK,new Intent().setData(Uri.parse(LOCAL))),"Late result not consumed"));
            check(Files.size(picker.path)==159,"Late result modified saved file");picker.close();cases++;

            Fixture cancel=new Fixture(directory,true);choosing=cancel.choose();mainThread(()->{});
            ok(cancel.channel.call("interrupt",cancel.args()));denied(choosing);
            cancel.result(LOCAL,Activity.RESULT_OK);check(!cancel.activity.resolver.opened,"Late cancelled selection opened a file");
            cancel.close();cases++;

            Fixture late=new Fixture(directory,true);late.select();late.activity.resolver.holdOpen=true;
            late.activity.resolver.entered=new CountDownLatch(1);late.activity.resolver.release=new CountDownLatch(1);
            input=bytes();CompletableFuture<MethodChannel.Response> saving=late.save(input);
            check(late.activity.resolver.entered.await(5,TimeUnit.SECONDS),"Open not held");
            check(Arrays.equals(input,new byte[159]),"Input not cleared before worker wait");
            CompletableFuture<MethodChannel.Response> interrupt=late.channel.call("interrupt",late.args());
            mainThread(()->{});check(!interrupt.isDone(),"Cancellation acknowledged before late descriptor joined");
            check(late.activity.resolver.signal.cancellation.await(5,TimeUnit.SECONDS),"Pending provider open not signalled");
            late.activity.resolver.release.countDown();ok(interrupt);denied(saving);
            check(Files.size(late.path)==0,"Late open wrote secret after revocation");late.close();cases++;

            Fixture freshUnlock=new Fixture(directory,true);freshUnlock.select();
            CompletableFuture<Exception> revoked=new CompletableFuture<>();
            mainThread(()->freshUnlock.bridge.revokeAll(error->{revoked.complete(error);return kotlin.Unit.INSTANCE;}));
            check(revoked.get(5,TimeUnit.SECONDS)==null,"Empty selected target blocked fresh unlock");
            ok(freshUnlock.save(bytes()));freshUnlock.close();cases++;

            Fixture rootLock=new Fixture(directory,true);rootLock.select();ok(rootLock.save(bytes()));
            CompletableFuture<Exception> rootJoined=new CompletableFuture<>();
            mainThread(()->rootLock.bridge.revokeAll(error->{rootJoined.complete(error);return kotlin.Unit.INSTANCE;}));
            check(rootJoined.get(5,TimeUnit.SECONDS)==null,"Root cancellation did not join");
            denied(rootLock.read());check(rootLock.channel.revocations.contains(rootLock.token),"Root lock did not signal Dart");
            rootLock.close();cases++;

            Fixture destroyed=new Fixture(directory,true);choosing=destroyed.choose();mainThread(()->{});
            mainThread(destroyed.bridge::destroy);denied(choosing);
            check(!destroyed.activity.resolver.opened,"Destroy opened a recovery file");cases++;

            Fixture bounds=new Fixture(directory,true);bounds.select();byte[] tooLong=new byte[160];Arrays.fill(tooLong,(byte)7);
            denied(bounds.save(tooLong));check(Arrays.equals(tooLong,new byte[160]),"Malformed input was not cleared");
            check(!bounds.activity.resolver.opened,"Malformed input opened destination");
            ok(bounds.save(bytes()));byte[] first=Files.readAllBytes(bounds.path);
            denied(bounds.save(bytes()));check(Arrays.equals(first,Files.readAllBytes(bounds.path)),"Repeated save changed file");
            bounds.close();cases++;

            Fixture unknownClose=new Fixture(directory,true);unknownClose.select();unknownClose.activity.resolver.failClose=true;
            denied(unknownClose.save(bytes()));denied(unknownClose.channel.call("close",unknownClose.args()));
            Map<String,Object> next=Map.of("destination","ffffffffffffffffffffffffffffffff");
            denied(unknownClose.channel.call("chooseKitDestination",next));
            check(unknownClose.activity.resolver.descriptor.failClose,"Production retried/forgot uncertain raw close");
            // Fixture knows the injected failure happened BEFORE close. Only the
            // test may release it; production retains this owner for reconciliation.
            unknownClose.activity.resolver.descriptor.failClose=false;
            unknownClose.activity.resolver.descriptor.close();mainThread(unknownClose.bridge::destroy);cases++;

            Fixture source=new Fixture(directory,true,true);Files.write(source.path,bytes());source.select();
            byte[] original=Files.readAllBytes(source.path);
            byte[] actual=(byte[])joined(source.read()).value;
            check(Arrays.equals(actual,original),"Read-only source returned wrong bytes");Arrays.fill(actual,(byte)0);
            denied(source.read());denied(source.save(bytes()));
            check(Arrays.equals(original,Files.readAllBytes(source.path)),"Read-only source modified original");
            check(source.activity.resolver.modes.equals(java.util.List.of("r")),"Source requested write permission/mode");source.close();cases++;

            for(int length:new int[]{0,158,160}) {
                Fixture invalid=new Fixture(directory,true,true);Files.write(invalid.path,new byte[length]);invalid.select();
                denied(invalid.read());check(Files.size(invalid.path)==length,"Input bounds modified original");invalid.close();cases++;
            }
            Fixture noPresence=new Fixture(directory,true,true);Files.write(noPresence.path,bytes());noPresence.select();
            noPresence.roots.fresh=false;denied(noPresence.read());check(!noPresence.activity.resolver.opened,"Expired source opened before authentication");noPresence.close();cases++;

            Fixture lateSource=new Fixture(directory,true,true);Files.write(lateSource.path,bytes());lateSource.select();
            lateSource.activity.resolver.holdOpen=true;lateSource.activity.resolver.entered=new CountDownLatch(1);lateSource.activity.resolver.release=new CountDownLatch(1);
            CompletableFuture<MethodChannel.Response> pendingRead=lateSource.read();
            check(lateSource.activity.resolver.entered.await(5,TimeUnit.SECONDS),"Source open not held");
            CompletableFuture<MethodChannel.Response> sourceCancel=lateSource.channel.call("interrupt",lateSource.args());
            check(lateSource.activity.resolver.signal.cancellation.await(5,TimeUnit.SECONDS),"Source open not cancelled");
            check(!sourceCancel.isDone(),"Source cancellation forgot late open");lateSource.activity.resolver.release.countDown();
            ok(sourceCancel);denied(pendingRead);check(Arrays.equals(Files.readAllBytes(lateSource.path),bytes()),"Cancelled source changed original");lateSource.close();cases++;

            Fixture heldRead=new Fixture(directory,true,true);Files.write(heldRead.path,bytes());heldRead.select();
            android.os.ParcelFileDescriptor.readEntered=new CountDownLatch(1);android.os.ParcelFileDescriptor.allowRead=new CountDownLatch(1);
            android.os.ParcelFileDescriptor.HOLD_READ.set(true);pendingRead=heldRead.read();
            check(android.os.ParcelFileDescriptor.readEntered.await(5,TimeUnit.SECONDS),"Source read not held");
            check(android.os.ParcelFileDescriptor.readBuffer[0]!=0,"Held read had no generated secret");
            sourceCancel=heldRead.channel.call("interrupt",heldRead.args());
            check(heldRead.activity.resolver.descriptor.closedSignal.await(5,TimeUnit.SECONDS),"Source close did not precede join");
            check(Arrays.equals(android.os.ParcelFileDescriptor.readBuffer,new byte[160]),"Active input buffer not wiped before cancellation wait");
            check(!sourceCancel.isDone(),"Source read not joined");android.os.ParcelFileDescriptor.allowRead.countDown();
            ok(sourceCancel);denied(pendingRead);heldRead.close();cases++;

            Fixture failedInputClose=new Fixture(directory,true,true);Files.write(failedInputClose.path,bytes());failedInputClose.select();
            failedInputClose.activity.resolver.failClose=true;denied(failedInputClose.read());denied(failedInputClose.channel.call("close",failedInputClose.args()));
            check(Arrays.equals(Files.readAllBytes(failedInputClose.path),bytes()),"Failed source cleanup changed original");
            failedInputClose.activity.resolver.descriptor.failClose=false;failedInputClose.activity.resolver.descriptor.close();mainThread(failedInputClose.bridge::destroy);cases++;

            check(Os.count()==0,"Generated host descriptor leak");
            System.out.println("PASS_RECOVERY_CHANNEL cases="+cases+" scope=compiled-handler-host-shims");
            Looper.MAIN.shutdownNow();System.exit(0);
        } catch(Throwable failure) {failure.printStackTrace();System.exit(1);}
    }
}
