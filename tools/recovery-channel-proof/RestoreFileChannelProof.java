import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.system.Os;
import dev.docorg.docorg.ExperimentalRestoreFileBridge;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import java.io.ByteArrayOutputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Actual Android-compiled broker + local capability/Java helpers. Android,
 * system provider and transport scheduling are HOST SHIMS, not device evidence.
 */
public final class RestoreFileChannelProof {
    private static int sequence,cases;
    private static final String KEY_URI="content://com.android.externalstorage.documents/document/key";
    private static final String ARCHIVE_URI="content://com.android.externalstorage.documents/document/archive";
    private static final byte[] KEY=new byte[159],DATA=new byte[100003];
    static {for(int i=0;i<KEY.length;i++)KEY[i]=(byte)(i+1);for(int i=0;i<DATA.length;i++)DATA[i]=(byte)(i%251);}
    private static void require(boolean value){if(!value)throw new AssertionError("Generated restore-channel assertion");}
    private static void mainThread(Runnable action)throws Exception{Looper.MAIN.submit(action).get(5,TimeUnit.SECONDS);}
    private static MethodChannel.Response response(CompletableFuture<MethodChannel.Response> future)throws Exception{return future.get(5,TimeUnit.SECONDS);}
    private static Object ok(CompletableFuture<MethodChannel.Response> future)throws Exception{MethodChannel.Response reply=response(future);require(reply.error==null);return reply.value;}
    private static void denied(CompletableFuture<MethodChannel.Response> future)throws Exception{require(response(future).error!=null);}
    private static final class Fixture {
        final FlutterActivity activity=new FlutterActivity();final MethodChannel channel=new MethodChannel();
        final ExperimentalRestoreFileBridge bridge;
        final String key=String.format("%032x",++sequence),archive=String.format("%032x",++sequence);
        final Path keyFile,archiveFile;
        Fixture(Path directory,boolean admitted)throws Exception {
            keyFile=directory.resolve("generated-key-"+sequence);archiveFile=directory.resolve("generated-archive-"+sequence);
            Files.write(keyFile,KEY);Files.write(archiveFile,DATA);activity.resolver.path=keyFile;
            activity.resolver.paths.put(KEY_URI,keyFile);activity.resolver.paths.put(ARCHIVE_URI,archiveFile);
            bridge=new ExperimentalRestoreFileBridge(activity,channel,admitted);mainThread(bridge::resume);
        }
        Map<String,Object> args(String token){return new HashMap<>(Map.of("capability",token));}
        CompletableFuture<MethodChannel.Response> choose(boolean isKey){return channel.call(isKey?"chooseKey":"chooseArchive",args(isKey?key:archive));}
        void result(int request,String uri,int status)throws Exception{mainThread(()->bridge.activityResult(request,status,uri==null?null:new Intent().setData(Uri.parse(uri))));}
        void select(boolean isKey)throws Exception {
            CompletableFuture<MethodChannel.Response> future=choose(isKey);mainThread(()->{});
            require(activity.launched!=null&&activity.launched.local);
            result(activity.request,isKey?KEY_URI:ARCHIVE_URI,Activity.RESULT_OK);ok(future);
        }
        void pair()throws Exception{select(true);select(false);require(activity.resolver.modes.isEmpty());}
        void bind()throws Exception{ok(channel.call("bindInputs",Map.of("key",key,"archive",archive)));}
        CompletableFuture<MethodChannel.Response> keyRead(){return channel.call("readKey",args(key));}
        CompletableFuture<MethodChannel.Response> open(){return channel.call("openArchive",args(archive));}
        CompletableFuture<MethodChannel.Response> read(){return channel.call("readArchive",args(archive));}
        void close()throws Exception {
            ok(channel.call("close",args(key)));ok(channel.call("close",args(archive)));mainThread(bridge::destroy);
        }
    }
    public static void main(String[] args)throws Exception {
        try {
            Path directory=Path.of(args[0]);
            Fixture gated=new Fixture(directory,false);denied(gated.choose(true));require(gated.activity.launched==null);gated.close();cases++;

            Fixture normal=new Fixture(directory,true);normal.pair();normal.bind();
            require(Arrays.equals((byte[])ok(normal.keyRead()),KEY));require(((Number)ok(normal.open())).longValue()==DATA.length);
            ByteArrayOutputStream received=new ByteArrayOutputStream();byte[] part;
            while((part=(byte[])ok(normal.read()))!=null){require(part.length>0&&part.length<=65536);received.write(part);}
            require(Arrays.equals(received.toByteArray(),DATA));require(normal.activity.resolver.modes.stream().allMatch("r"::equals));
            normal.close();require(Arrays.equals(Files.readAllBytes(normal.keyFile),KEY)&&Arrays.equals(Files.readAllBytes(normal.archiveFile),DATA));cases++;

            Fixture unbound=new Fixture(directory,true);unbound.pair();denied(unbound.keyRead());denied(unbound.open());
            require(unbound.activity.resolver.modes.isEmpty());unbound.close();cases++;

            Fixture missing=new Fixture(directory,true);missing.select(true);
            denied(missing.channel.call("bindInputs",Map.of("key",missing.key,"archive",missing.archive)));
            denied(missing.channel.call("bindInputs",Map.of("key",missing.key,"archive",missing.key)));missing.close();cases++;

            Fixture cancelled=new Fixture(directory,true);CompletableFuture<MethodChannel.Response> choosing=cancelled.choose(true);mainThread(()->{});
            int request=cancelled.activity.request;cancelled.result(request,null,0); // Android RESULT_CANCELED.
            Object result=ok(choosing);require(result instanceof Map&&!((Boolean)((Map<?,?>)result).get("selected")));
            cancelled.result(request,KEY_URI,Activity.RESULT_OK);require(cancelled.activity.resolver.modes.isEmpty());cancelled.close();cases++;

            Fixture picker=new Fixture(directory,true);choosing=picker.choose(true);mainThread(()->{});request=picker.activity.request;
            mainThread(picker.bridge::pause);mainThread(picker.bridge::resume);picker.result(request,KEY_URI,Activity.RESULT_OK);ok(choosing);
            picker.select(false);picker.bind();require(Arrays.equals((byte[])ok(picker.keyRead()),KEY));picker.close();cases++;

            Fixture background=new Fixture(directory,true);background.pair();background.bind();mainThread(background.bridge::pause);
            denied(background.keyRead());denied(background.open());background.close();cases++;

            Fixture cloud=new Fixture(directory,true);choosing=cloud.choose(true);mainThread(()->{});
            cloud.result(cloud.activity.request,"content://untrusted.cloud/document/key",Activity.RESULT_OK);denied(choosing);
            require(cloud.activity.resolver.modes.isEmpty());cloud.close();cases++;

            for(int size:new int[]{158,160}) {
                Fixture malformed=new Fixture(directory,true);Files.write(malformed.keyFile,new byte[size]);malformed.pair();malformed.bind();
                denied(malformed.keyRead());malformed.close();require(Files.size(malformed.keyFile)==size);
            }cases++;

            Fixture shortArchive=new Fixture(directory,true);Files.write(shortArchive.archiveFile,new byte[58]);shortArchive.pair();shortArchive.bind();
            denied(shortArchive.open());shortArchive.close();require(Files.size(shortArchive.archiveFile)==58);cases++;

            Fixture binding=new Fixture(directory,true);binding.pair();binding.bind();
            denied(binding.channel.call("bindInputs",Map.of("key",binding.key,"archive",binding.archive)));
            CompletableFuture<Exception> joined=new CompletableFuture<>();mainThread(()->binding.bridge.revokeAll(error->{joined.complete(error);return kotlin.Unit.INSTANCE;}));
            require(joined.get(5,TimeUnit.SECONDS)==null);denied(binding.keyRead());binding.close();cases++;

            Fixture late=new Fixture(directory,true);late.pair();late.bind();late.activity.resolver.holdOpen=true;
            late.activity.resolver.entered=new CountDownLatch(1);late.activity.resolver.release=new CountDownLatch(1);
            CompletableFuture<MethodChannel.Response> reading=late.keyRead();require(late.activity.resolver.entered.await(5,TimeUnit.SECONDS));
            CompletableFuture<MethodChannel.Response> stopping=late.channel.call("interrupt",late.args(late.key));
            require(late.activity.resolver.signal.cancellation.await(5,TimeUnit.SECONDS));require(!stopping.isDone());
            late.activity.resolver.release.countDown();ok(stopping);denied(reading);late.close();cases++;

            Fixture held=new Fixture(directory,true);held.pair();held.bind();
            ParcelFileDescriptor.HOLD_READ.set(true);ParcelFileDescriptor.readEntered=new CountDownLatch(1);ParcelFileDescriptor.allowRead=new CountDownLatch(1);
            reading=held.keyRead();require(ParcelFileDescriptor.readEntered.await(5,TimeUnit.SECONDS));
            stopping=held.channel.call("interrupt",held.args(held.key));
            // A main-worker barrier alone is not proof of cleanup execution.
            require(held.activity.resolver.descriptor.closedSignal.await(5,TimeUnit.SECONDS));
            long deadline=System.nanoTime()+TimeUnit.SECONDS.toNanos(3);
            while(!Arrays.equals(ParcelFileDescriptor.readBuffer,new byte[160])&&System.nanoTime()<deadline)Thread.yield();
            require(Arrays.equals(ParcelFileDescriptor.readBuffer,new byte[160])&&!stopping.isDone());
            ParcelFileDescriptor.allowRead.countDown();ok(stopping);denied(reading);held.close();cases++;

            Fixture lost=new Fixture(directory,true);lost.pair();lost.bind();lost.channel.holdMethod="readKey";lost.channel.replyHeld=new CountDownLatch(1);
            reading=lost.keyRead();require(lost.channel.replyHeld.await(5,TimeUnit.SECONDS));
            ok(lost.channel.call("interrupt",lost.args(lost.key)));require(!reading.isDone());
            lost.channel.deliverHeld();ok(reading);lost.close();cases++; // Dart must reject/copy/wipe stale codec frames.

            Fixture unknown=new Fixture(directory,true);unknown.pair();unknown.bind();unknown.activity.resolver.failClose=true;
            denied(unknown.keyRead());denied(unknown.channel.call("close",unknown.args(unknown.key)));
            denied(unknown.channel.call("chooseKey",Map.of("capability",String.format("%032x",++sequence))));
            unknown.activity.resolver.descriptor.failClose=false;unknown.activity.resolver.descriptor.close();
            ok(unknown.channel.call("close",unknown.args(unknown.archive)));mainThread(unknown.bridge::destroy);cases++;

            Fixture single=new Fixture(directory,true);single.pair();single.bind();ok(single.keyRead());denied(single.keyRead());
            ok(single.open());denied(single.open());single.close();cases++;

            Fixture keyOnly=new Fixture(directory,true);keyOnly.select(true);
            require(((Map<?,?>)ok(keyOnly.channel.call("bindKey",Map.of("key",keyOnly.key)))).size()==1);
            require(Arrays.equals((byte[])ok(keyOnly.keyRead()),KEY));denied(keyOnly.open());denied(keyOnly.choose(false));keyOnly.close();cases++;

            Fixture paired=new Fixture(directory,true);paired.pair();denied(paired.channel.call("bindKey",Map.of("key",paired.key)));
            paired.bind();require(Arrays.equals((byte[])ok(paired.keyRead()),KEY));paired.close();cases++;

            Fixture singlePause=new Fixture(directory,true);singlePause.select(true);ok(singlePause.channel.call("bindKey",Map.of("key",singlePause.key)));
            mainThread(singlePause.bridge::pause);mainThread(singlePause.bridge::resume);denied(singlePause.keyRead());singlePause.close();cases++;

            Fixture beforeChoose=new Fixture(directory,true);ok(beforeChoose.channel.call("interrupt",beforeChoose.args(beforeChoose.key)));
            denied(beforeChoose.choose(true));require(beforeChoose.activity.launched==null);beforeChoose.close();cases++;

            require(Os.count()==0);require(cases==20);
            System.out.println("PASS_RESTORE_FILE_CHANNEL cases="+cases+" scope=actual-compiled-handler-host-shims");
            Looper.MAIN.shutdownNow();System.exit(0);
        }catch(Throwable failure){failure.printStackTrace();System.exit(1);}
    }
}
