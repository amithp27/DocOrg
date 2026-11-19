import dev.docorg.docorg.ExperimentalRootKeyBridge;
import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import dev.docorg.docorg.keys.ExperimentalRetainedWalletStateReader;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import android.os.Looper;
import kotlin.Unit;
import java.lang.reflect.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;

/** Actual bridge/registry/reader, explicit Android/authentication/message shims.
 * Injected trusted Owned entries are fixture setup, not hardware authentication. */
public final class RootRetainedStateChannelProof {
    static int cases;
    static void check(boolean b){if(!b)throw new AssertionError();cases++;}
    static Object field(Object o,String n)throws Exception{Field f=o.getClass().getDeclaredField(n);f.setAccessible(true);return f.get(o);}
    static void set(Object o,String n,Object value)throws Exception{Field f=o.getClass().getDeclaredField(n);f.setAccessible(true);f.set(o,value);}
    static Object invoke(Object o,String n,Object...args)throws Exception {
        Method m=Arrays.stream(o.getClass().getDeclaredMethods()).filter(v->v.getName().equals(n)&&v.getParameterCount()==args.length).findFirst().orElseThrow();m.setAccessible(true);return m.invoke(o,args);
    }
    static MethodChannel.Response call(MethodChannel c,String method,Map<String,Object> args)throws Exception{return c.call(method,args).get(10,TimeUnit.SECONDS);}
    @SuppressWarnings("unchecked") static void authority(ExperimentalRootKeyBridge bridge,
            ExperimentalEnrollmentRegistry registry,ExperimentalEnrollmentRegistry.Reservation reservation,long generation)throws Exception {
        Class<?> owned=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$Owned");
        Constructor<?> ctor=Arrays.stream(owned.getDeclaredConstructors()).filter(c->c.getParameterCount()==10).findFirst().orElseThrow();ctor.setAccessible(true);
        Object item=ctor.newInstance(RetainedWalletStateProof.id(3),RetainedWalletStateProof.id(5),"host-fixture","TEE",
            RetainedWalletStateProof.hex(2),registry,reservation,generation,false,0L);
        ((Map<String,Object>)field(bridge,"owned")).put(RetainedWalletStateProof.hex(5),item);
    }
    public static void main(String[] ignored)throws Exception {
        Path root=Files.createTempDirectory("root-retained-channel-").toRealPath();FlutterActivity.testRoot=root.toFile();
        MethodChannel channel=new MethodChannel();
        ExperimentalRootKeyBridge bridge=new ExperimentalRootKeyBridge(new FlutterActivity(),channel,done->{done.invoke(null);return Unit.INSTANCE;});bridge.resume();
        Path enrollment=Files.createDirectory(root.resolve("docsafe-enrollment-proof-"+RetainedWalletStateProof.hex(2)));
        Path store=Files.createDirectory(root.resolve("docsafe-enrolled-store-"+RetainedWalletStateProof.hex(4)));
        ExperimentalEnrollmentRegistry registry=ExperimentalEnrollmentRegistry.open(enrollment,p->{});
        MethodChannel replacementChannel=new MethodChannel();
        ExperimentalRootKeyBridge replacement=new ExperimentalRootKeyBridge(new FlutterActivity(),replacementChannel,done->{done.invoke(null);return Unit.INSTANCE;});replacement.resume();
        Path lock=store.resolve("coordinator.lock"),saved=store.resolve("retained-original-lock");
        Object manualOwner=null;
        try {
            var reservation=registry.reserve(RetainedWalletStateProof.id(2),RetainedWalletStateProof.id(3),RetainedWalletStateProof.id(5),RetainedWalletStateProof.id(4),s->{});
            registry.claimKeyCreation(reservation,s->{});
            try(var lease=ExperimentalStorageCoordinator.acquire(store,p->{})){
                lease.commitHead(null,RetainedWalletStateProof.head(),()->{},()->{},s->{});
            }
            var publication=Map.<String,Object>of("enrollment",RetainedWalletStateProof.hex(2),"record",RetainedWalletStateProof.record());
            var metadata=Map.<String,Object>of("enrollment",RetainedWalletStateProof.hex(2),"store",RetainedWalletStateProof.id(4));
            var reconcile=Map.<String,Object>of("enrollment",RetainedWalletStateProof.hex(2),"expected",RetainedWalletStateProof.record());
            authority(bridge,registry,reservation,-1);
            check(call(channel,"publishEnrollment",publication).error!=null&&registry.load().record()==null);
            check(((Map<?,?>)field(bridge,"enrollmentAttempts")).isEmpty()); // Rejected BEFORE publication IO/intent.
            authority(bridge,registry,reservation,0);
            // Inject a registered attempt with missing head to prove false is read-only.
            Class<?> attemptClass=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$EnrollmentAttempt");
            Constructor<?> ac=attemptClass.getDeclaredConstructor(ExperimentalEnrollmentRegistry.class,long.class,byte[].class);ac.setAccessible(true);
            @SuppressWarnings("unchecked") Map<String,Object> attempts=(Map<String,Object>)field(bridge,"enrollmentAttempts");
            attempts.put(RetainedWalletStateProof.hex(5),ac.newInstance(registry,0L,RetainedWalletStateProof.record()));
            var missing=call(channel,"reconcileEnrollmentPublication",reconcile);
            check(missing.error==null&&Boolean.FALSE.equals(missing.value)&&registry.load().record()==null);
            attempts.clear(); // Fixture-only reset, never production fallback.
            channel.holdMethod="publishEnrollment";channel.replyHeld=new CountDownLatch(1);
            var lost=channel.call("publishEnrollment",publication);
            check(channel.replyHeld.await(10,TimeUnit.SECONDS)&&!lost.isDone());
            check(Arrays.equals(registry.load().record(),RetainedWalletStateProof.record()));
            var state=call(channel,"readRetainedWalletState",metadata);
            check(state.error==null&&state.value instanceof Map);
            check(Arrays.equals((byte[])((Map<?,?>)state.value).get("record"),RetainedWalletStateProof.record()));
            check(Arrays.equals((byte[])((Map<?,?>)state.value).get("head"),RetainedWalletStateProof.head()));
            // Opaque v2 packed metadata delivery through the actual bridge; the
            // Android/key/auth shims do not authenticate these generated bytes.
            byte[] v2=RetainedWalletStateProof.record();v2[4]=2;byte[] layout={7,6,5};
            Files.write(enrollment.resolve("head.enc"),v2);Files.write(store.resolve("layout.enc"),layout);
            var packedMetadata=call(channel,"readRetainedWalletState",metadata);
            check(packedMetadata.error==null&&packedMetadata.value instanceof Map);
            check(Arrays.equals((byte[])((Map<?,?>)packedMetadata.value).get("record"),v2));
            check(Arrays.equals((byte[])((Map<?,?>)packedMetadata.value).get("head"),RetainedWalletStateProof.head()));
            check(Arrays.equals(Files.readAllBytes(store.resolve("layout.enc")),layout));
            Files.delete(store.resolve("layout.enc"));Files.write(enrollment.resolve("head.enc"),RetainedWalletStateProof.record());
            check(registry.load().record()!=null); // Exact live registry BORROWED, no lock reacquisition/close.
            check(call(channel,"loadEnrollment",Map.of("enrollment",RetainedWalletStateProof.hex(2))).error!=null);
            check(call(channel,"publishEnrollment",publication).error!=null); // No blind retry.
            byte[] other=RetainedWalletStateProof.record();other[222]=1;
            check(call(channel,"reconcileEnrollmentPublication",Map.of("enrollment",RetainedWalletStateProof.hex(2),"expected",other)).error!=null);
            var matched=call(channel,"reconcileEnrollmentPublication",reconcile);
            check(matched.error==null&&Boolean.TRUE.equals(matched.value));
            channel.deliverHeld();check(lost.get(10,TimeUnit.SECONDS).error==null);
            Files.write(enrollment.resolve("head.enc"),other);
            check(call(channel,"reconcileEnrollmentPublication",reconcile).error!=null);
            check(Arrays.equals(Files.readAllBytes(enrollment.resolve("head.enc")),other));
            check(call(channel,"readRetainedWalletState",Map.of("enrollment",RetainedWalletStateProof.hex(2),"store",RetainedWalletStateProof.id(9))).error!=null);
            check(!Files.exists(root.resolve("docsafe-enrolled-store-"+RetainedWalletStateProof.hex(9))));
            // Failed reader close uses the same exact retained cleanup slot and
            // cleanup-only retry never revokes a replacement's active authentication.
            manualOwner=invoke(bridge,"reserveSelection");
            var retainedReader=new ExperimentalRetainedWalletStateReader(root,RetainedWalletStateProof.id(2),RetainedWalletStateProof.id(4),p->{});
            set(manualOwner,"reader",retainedReader);retainedReader.read(registry,()->{});
            Files.move(lock,saved);Files.write(lock,new byte[0]);
            check(invoke(bridge,"finishSelection",manualOwner) instanceof java.io.IOException);
            Class<?> pc=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$Pending");
            Constructor<?> constructor=pc.getDeclaredConstructor(MethodChannel.Result.class,long.class,byte[].class);constructor.setAccessible(true);
            byte[] authBytes={9};
            MethodChannel.Result authResult=new MethodChannel.Result(){
                public void success(Object value){throw new AssertionError("unrelated auth completed");}
                public void error(String code,String message,Object detail){throw new AssertionError("unrelated auth revoked");}
                public void notImplemented(){throw new AssertionError();}
            };
            Object authentication=constructor.newInstance(authResult,0L,authBytes);set(replacement,"pending",authentication);
            check(call(replacementChannel,"retryWalletSelectionCleanup",Map.of()).error!=null);
            check(field(replacement,"pending")==authentication&&(Long)field(replacement,"generation")==0&&authBytes[0]==9);
            check(call(channel,"readRetainedWalletState",metadata).error!=null);
            Files.delete(lock);Files.move(saved,lock);
            check(call(replacementChannel,"retryWalletSelectionCleanup",Map.of()).error==null);
            check(field(replacement,"pending")==authentication&&authBytes[0]==9);
            set(replacement,"pending",null);Arrays.fill(authBytes,(byte)0);manualOwner=null;
            authority(bridge,registry,reservation,-1);
            check(call(channel,"reconcileEnrollmentPublication",reconcile).error!=null);
        } finally {
            channel.deliverHeld();
            if(Files.exists(saved)){Files.deleteIfExists(lock);Files.move(saved,lock);}
            if(manualOwner!=null)invoke(bridge,"retrySelectionClose",manualOwner);
            set(replacement,"pending",null);bridge.destroy();replacement.destroy();
            check(((ExecutorService)field(replacement,"worker")).awaitTermination(10,TimeUnit.SECONDS));
            check(((ExecutorService)field(bridge,"worker")).awaitTermination(10,TimeUnit.SECONDS));
            registry.close();Looper.MAIN.shutdown();check(Looper.MAIN.awaitTermination(10,TimeUnit.SECONDS));
            try(var paths=Files.walk(root)){for(Path p:paths.sorted(Comparator.reverseOrder()).toList())Files.delete(p);}
        }
        System.out.println("PASS_ROOT_RETAINED_CHANNEL cases="+cases+" scope=compiled-bridge-host-auth-shims");
    }
}
