import dev.docorg.docorg.ExperimentalRootKeyBridge;
import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import dev.docorg.docorg.keys.ExperimentalWalletSelectionJournal;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import android.os.Looper;
import kotlin.Unit;
import java.io.IOException;
import java.lang.reflect.*;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.*;

/** Actual compiled RootKeyBridge/journal/coordinator with generated host files.
 * Android/authentication/codec/foreground scope is explicitly shimmed. Private
 * trusted Owned entries are injected to test binding checks, never Keystore. */
public final class RootSelectionChannelProof {
    private static int cases;
    private static void check(boolean value) { if(!value)throw new AssertionError();cases++; }
    private static Object field(Object owner,String name)throws Exception {
        Field f=owner.getClass().getDeclaredField(name);f.setAccessible(true);return f.get(owner);
    }
    private static Object retained()throws Exception {
        Field f=ExperimentalRootKeyBridge.class.getDeclaredField("retainedSelection");
        f.setAccessible(true);return f.get(null);
    }
    private static Object invoke(Object owner,String name,Object...arguments)throws Exception {
        Method chosen=null;
        for(Method m:owner.getClass().getDeclaredMethods()) if(m.getName().equals(name)&&m.getParameterCount()==arguments.length)chosen=m;
        if(chosen==null)throw new NoSuchMethodException(name);
        chosen.setAccessible(true);
        try{return chosen.invoke(owner,arguments);}catch(InvocationTargetException e){throw (Exception)e.getCause();}
    }
    private static byte[] id(int n){byte[] b=new byte[16];b[15]=(byte)n;return b;}
    private static String hex(byte[] bytes){StringBuilder out=new StringBuilder();for(byte b:bytes)out.append(String.format(Locale.ROOT,"%02x",b&255));return out.toString();}
    private static byte[] record(int operation){
        byte[] b=new byte[1716];System.arraycopy(new byte[]{68,83,87,83,1,1,1,0},0,b,0,8);b[8]=1;
        System.arraycopy(id(operation),0,b,20,16);System.arraycopy(id(2),0,b,68,16);
        System.arraycopy(id(3),0,b,84,16);System.arraycopy(id(4),0,b,100,16);b[147]=5;b[1715]=7;return b;
    }
    private static Map<String,Object> publication(byte[] expected,byte[] next){
        Map<String,Object> args=new HashMap<>();args.put("expected",expected);args.put("next",next);return args;
    }
    private static MethodChannel.Response call(MethodChannel channel,String method,Map<String,Object> args)throws Exception {
        return channel.call(method,args).get(10,TimeUnit.SECONDS);
    }
    @SuppressWarnings("unchecked") private static void authority(ExperimentalRootKeyBridge bridge,boolean published,long generation,int vault)throws Exception {
        Class<?> reservationClass=Class.forName("dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry$Reservation");
        Constructor<?> reservationCtor=reservationClass.getDeclaredConstructor(Object.class,byte[].class);reservationCtor.setAccessible(true);
        byte[] intent=new byte[72];System.arraycopy(id(2),0,intent,8,16);System.arraycopy(id(vault),0,intent,24,16);
        System.arraycopy(id(5),0,intent,40,16);System.arraycopy(id(4),0,intent,56,16);
        Object reservation=reservationCtor.newInstance(new Object(),intent);
        Class<?> owned=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$Owned");
        Constructor<?> ctor=Arrays.stream(owned.getDeclaredConstructors()).filter(c->c.getParameterCount()==10).findFirst().orElseThrow();ctor.setAccessible(true);
        Object item=ctor.newInstance(id(vault),id(5),"host-only-generated-alias","TEE",hex(id(2)),null,reservation,generation,published,0L);
        ((Map<String,Object>)field(bridge,"owned")).put(hex(id(5)),item);
    }
    private static Exception cancel(ExperimentalRootKeyBridge bridge)throws Exception {
        CompletableFuture<Exception> result=new CompletableFuture<>();
        bridge.cancel(error->{result.complete(error);return Unit.INSTANCE;});
        return result.get(10,TimeUnit.SECONDS);
    }
    public static void main(String[] ignored)throws Exception {
        Path root=Files.createTempDirectory("root-selection-channel-").toRealPath();
        FlutterActivity.testRoot=root.toFile();
        MethodChannel a=new MethodChannel(),b=new MethodChannel();
        ExperimentalRootKeyBridge first=new ExperimentalRootKeyBridge(new FlutterActivity(),a,
            done->{done.invoke(null);return Unit.INSTANCE;});
        ExperimentalRootKeyBridge replacement=new ExperimentalRootKeyBridge(new FlutterActivity(),b,
            done->{done.invoke(null);return Unit.INSTANCE;});
        first.resume();replacement.resume();
        Path directory=root.resolve("docsafe-wallet-selection"),originalLock=directory.resolve("retained-original-lock"),lock=directory.resolve("coordinator.lock");
        Set<Object> manualOwners=Collections.newSetFromMap(new IdentityHashMap<>());
        List<CountDownLatch> workerReleases=new ArrayList<>();
        try {
            MethodChannel.Response missing=call(a,"readWalletSelection",Map.of());
            check(missing.error==null&&missing.value==null&&!Files.exists(directory));
            byte[] one=record(1);
            check(call(a,"publishWalletSelection",publication(null,one)).error!=null&&!Files.exists(directory));
            authority(first,false,0,3);
            check(call(a,"publishWalletSelection",publication(null,one)).error!=null&&!Files.exists(directory));
            authority(first,true,-1,3);
            check(call(a,"publishWalletSelection",publication(null,one)).error!=null&&!Files.exists(directory));
            authority(first,true,0,9);
            check(call(a,"publishWalletSelection",publication(null,one)).error!=null&&!Files.exists(directory));
            authority(first,true,0,3);
            byte[] wrong=one.clone();System.arraycopy(id(9),0,wrong,100,16);
            check(call(a,"publishWalletSelection",publication(null,wrong)).error!=null&&!Files.exists(directory));
            check(call(a,"publishWalletSelection",publication(null,one)).error==null);
            check(retained()==null); // Descriptor is joined BEFORE publication reply.
            check(Arrays.equals((byte[])call(a,"readWalletSelection",Map.of()).value,one));
            byte[] two=record(7);System.arraycopy(MessageDigest.getInstance("SHA-256").digest(one),0,two,36,32);
            check(call(a,"publishWalletSelection",publication(one,two)).error==null);
            check(Arrays.equals((byte[])call(a,"readWalletSelection",Map.of()).value,two));
            check(Files.exists(directory.resolve(hex(id(1))+".enc")));
            check(call(a,"publishWalletSelection",publication(null,record(8))).error!=null);
            check(Arrays.equals((byte[])call(a,"readWalletSelection",Map.of()).value,two));
            byte[] future=two.clone();future[4]=2;Files.write(directory.resolve("head.enc"),future);
            check("selection_format_unsupported".equals(call(a,"readWalletSelection",Map.of()).error));
            check(retained()==null);
            check(Arrays.equals(Files.readAllBytes(directory.resolve("head.enc")),future));
            Files.write(directory.resolve("head.enc"),two);

            CountDownLatch workerEntered=new CountDownLatch(1),releaseWorker=new CountDownLatch(1);
            workerReleases.add(releaseWorker);
            ((ExecutorService)field(first,"worker")).execute(()->{
                workerEntered.countDown();
                try{releaseWorker.await();}catch(InterruptedException interrupted){Thread.currentThread().interrupt();}
            });
            check(workerEntered.await(10,TimeUnit.SECONDS));
            CompletableFuture<MethodChannel.Response> pendingRead=a.call("readWalletSelection",Map.of());
            Looper.MAIN.submit(()->{}).get(10,TimeUnit.SECONDS);
            check(retained()!=null);
            CompletableFuture<Exception> cancelled=new CompletableFuture<>();
            first.cancel(error->{cancelled.complete(error);return Unit.INSTANCE;});
            check("cancelled".equals(pendingRead.get(10,TimeUnit.SECONDS).error));
            check(!cancelled.isDone());
            releaseWorker.countDown();
            check(cancelled.get(10,TimeUnit.SECONDS)==null&&retained()==null);
            check(Arrays.equals((byte[])call(a,"readWalletSelection",Map.of()).value,two));

            Object owner=invoke(first,"reserveSelection");manualOwners.add(owner);
            ExperimentalWalletSelectionJournal journal=ExperimentalWalletSelectionJournal.open(directory,path->{});
            Field held=owner.getClass().getDeclaredField("journal");held.setAccessible(true);held.set(owner,journal);
            Files.move(lock,originalLock);Files.write(lock,new byte[0]); // Actual close identity failure.
            check(invoke(first,"finishSelection",owner) instanceof IOException);
            check(retained()==owner&&field(owner,"journal")==journal);
            check("selection_cleanup_pending".equals(call(b,"readWalletSelection",Map.of()).error));
            // Cleanup-only RPC may run while this replacement owns authentication.
            Class<?> pendingClass=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$Pending");
            Constructor<?> pendingCtor=pendingClass.getDeclaredConstructor(MethodChannel.Result.class,long.class,byte[].class);
            pendingCtor.setAccessible(true);
            long replacementGeneration=(Long)field(replacement,"generation");
            byte[] authInput=new byte[]{7,8,9};
            MethodChannel.Result authResult=new MethodChannel.Result(){
                public void success(Object value){throw new AssertionError("auth completed by cleanup");}
                public void error(String code,String message,Object detail){throw new AssertionError("auth cancelled by cleanup");}
                public void notImplemented(){throw new AssertionError();}
            };
            Object authentication=pendingCtor.newInstance(authResult,replacementGeneration,authInput);
            Field pendingField=ExperimentalRootKeyBridge.class.getDeclaredField("pending");pendingField.setAccessible(true);
            pendingField.set(replacement,authentication);
            check("selection_cleanup_pending".equals(call(b,"retryWalletSelectionCleanup",Map.of()).error));
            check(retained()==owner&&field(replacement,"pending")==authentication);
            check((Long)field(replacement,"generation")==replacementGeneration&&authInput[0]==7);

            // Snapshot old quiescent slot, then replace it before queued cleanup runs.
            CountDownLatch cleanupEntered=new CountDownLatch(1),releaseCleanup=new CountDownLatch(1);
            workerReleases.add(releaseCleanup);
            ((ExecutorService)field(replacement,"worker")).execute(()->{
                cleanupEntered.countDown();
                try{releaseCleanup.await();}catch(InterruptedException interrupted){Thread.currentThread().interrupt();}
            });
            check(cleanupEntered.await(10,TimeUnit.SECONDS));
            CompletableFuture<MethodChannel.Response> oldCleanup=b.call("retryWalletSelectionCleanup",Map.of());
            Looper.MAIN.submit(()->{}).get(10,TimeUnit.SECONDS);
            Files.delete(lock);Files.move(originalLock,lock); // Restore exact original inode.
            check(invoke(first,"retrySelectionClose",owner)==null&&retained()==null);
            Object newerSlot=invoke(first,"reserveSelection");manualOwners.add(newerSlot);
            releaseCleanup.countDown();
            check(oldCleanup.get(10,TimeUnit.SECONDS).error==null&&retained()==newerSlot);
            check(field(replacement,"pending")==authentication&&authInput[0]==7);
            check((Long)field(replacement,"generation")==replacementGeneration);
            check("selection_cleanup_pending".equals(call(b,"retryWalletSelectionCleanup",Map.of()).error));
            check(retained()==newerSlot&&field(replacement,"pending")==authentication);
            check(invoke(first,"finishSelection",newerSlot)==null);
            check(call(b,"retryWalletSelectionCleanup",Map.of()).error==null);
            check(field(replacement,"pending")==authentication&&authInput[0]==7);
            pendingField.set(replacement,null);Arrays.fill(authInput,(byte)0);
            check(Arrays.equals((byte[])call(b,"readWalletSelection",Map.of()).value,two));

            Object active=invoke(first,"reserveSelection");manualOwners.add(active);
            long before=(Long)field(first,"generation");
            check(cancel(replacement)==null);
            check(retained()==active&&(Boolean)field(active,"running"));
            check((Long)field(first,"generation")==before); // Never cancel another root's active op.
            check("selection_cleanup_pending".equals(call(b,"readWalletSelection",Map.of()).error));
            check(invoke(first,"finishSelection",active)==null);
            Object newer=invoke(replacement,"reserveSelection");manualOwners.add(newer);
            check(invoke(first,"retrySelectionClose",active)==null&&retained()==newer);
            check(invoke(replacement,"finishSelection",newer)==null);
        } finally {
            for(CountDownLatch release:workerReleases)release.countDown();
            if(Files.exists(originalLock)){Files.deleteIfExists(lock);Files.move(originalLock,lock);}
            Object pending=retained();
            if(pending!=null&&manualOwners.contains(pending)) {
                if((Boolean)field(pending,"running"))invoke(replacement,"finishSelection",pending);
                else invoke(replacement,"retrySelectionClose",pending);
            }
            first.destroy();replacement.destroy();
            check(((ExecutorService)field(first,"worker")).awaitTermination(10,TimeUnit.SECONDS));
            check(((ExecutorService)field(replacement,"worker")).awaitTermination(10,TimeUnit.SECONDS));
            Looper.MAIN.shutdown();check(Looper.MAIN.awaitTermination(10,TimeUnit.SECONDS));
            check(retained()==null);
            try(java.util.stream.Stream<Path> paths=Files.walk(root)) {
                for(Path path:paths.sorted(Comparator.reverseOrder()).toList())Files.delete(path);
            }
        }
        System.out.println("PASS_ROOT_SELECTION_CHANNEL cases="+cases+" scope=compiled-root-journal-host-shims");
    }
}
