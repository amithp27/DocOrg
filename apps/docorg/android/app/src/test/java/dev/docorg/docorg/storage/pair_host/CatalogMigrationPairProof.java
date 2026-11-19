import dev.docorg.docorg.CatalogBridgeProbeActivity;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;
import android.os.Looper;
import android.os.Handler;
import java.io.*;
import java.lang.reflect.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.atomic.*;

/** Actual compiled Activity routing; Android/lifecycle/codec/sync are host shims. */
public final class CatalogMigrationPairProof {
    private static int cases;
    private static Method execute;
    private static void check(boolean value) { if (!value) throw new AssertionError(); cases++; }
    private interface Attempt { void run() throws Exception; }
    private static void refuse(Attempt attempt) throws Exception {
        try { attempt.run(); } catch (Exception expected) { cases++; return; }
        throw new AssertionError("Expected refusal");
    }
    private static Object run(CatalogBridgeProbeActivity activity, String method, Map<String,Object> args) throws Exception {
        try { return execute.invoke(activity, new MethodCall(method,args), 0L); }
        catch(InvocationTargetException failure) { throw (Exception) failure.getCause(); }
    }
    private static Object field(Object owner, String name) throws Exception {
        Field field = owner.getClass().getDeclaredField(name); field.setAccessible(true); return field.get(owner);
    }
    private static final class Reply implements MethodChannel.Result {
        int replies;Object value;String error;
        public void success(Object value){replies++;this.value=value;}
        public void error(String code,String message,Object details){replies++;error=code;}
        public void notImplemented(){throw new AssertionError();}
    }
    private static Reply deliver(CatalogBridgeProbeActivity activity,MethodCall call,Object owner,byte[] bytes)throws Exception {
        Method delivery=Arrays.stream(CatalogBridgeProbeActivity.class.getDeclaredMethods()).filter(m->m.getName().equals("deliverStorageReply")).findFirst().orElseThrow();
        delivery.setAccessible(true);Reply reply=new Reply();delivery.invoke(activity,call,owner,null,bytes,reply);return reply;
    }
    @SuppressWarnings("unchecked")
    public static void main(String[] ignored) throws Exception {
        Path root=Files.createTempDirectory("catalog-pair-").toRealPath();
        FlutterActivity.testRoot=root.toFile();
        CatalogBridgeProbeActivity activity=new CatalogBridgeProbeActivity();
        ((AtomicBoolean)field(activity,"foreground")).set(true);
        execute=CatalogBridgeProbeActivity.class.getDeclaredMethod("execute",MethodCall.class,long.class);
        execute.setAccessible(true);
        String object="00000000000000000000000000000001";
        byte[] head=new byte[129]; head[0]=1;
        try {
            Map<String,String> source=(Map<String,String>)run(activity,"create",Map.of());
            String sourceToken=source.get("token");
            Map<String,Object> headless=Map.of("token",sourceToken,"attempt","00000000000000000000000000000074");
            Map<String,Object> future=Map.of("token",sourceToken,"attempt","00000000000000000000000000000075");
            Object beforeAdmission=((AtomicReference<?>)field(activity,"current")).get();
            refuse(()->run(activity,"finishMigrationAllocation",future)); // No actual prior request, never ACK.
            refuse(()->run(activity,"openMigrationPair",headless)); // Source head absent: no target allocation.
            run(activity,"finishMigrationAllocation",headless);run(activity,"finishMigrationAllocation",headless);
            check(((AtomicReference<?>)field(activity,"current")).get()==beforeAdmission);
            check(((AtomicReference<?>)field(activity,"migration")).get()==null);
            check(run(activity,"head",Map.of("token",sourceToken))==null);
            refuse(()->run(activity,"finishMigrationAllocation",Map.of("token","00000000000000000000000000000099","attempt","00000000000000000000000000000074")));
            refuse(()->run(activity,"openMigrationPair",future)); // Only NOW can exact rejection be joined.
            run(activity,"finishMigrationAllocation",future);
            Map<String,Object> sourceArgs=new HashMap<>(Map.of("token",sourceToken));
            sourceArgs.put("next",head);
            run(activity,"commit",sourceArgs);
            Path sourceRoot=root.resolve("docsafe-catalog-proof-"+source.get("fixture"));
            Files.write(sourceRoot.resolve(object+".enc"),new byte[0]);
            for(int i=2;i<=129;i++)Files.write(sourceRoot.resolve(String.format("%032x.enc",i)),new byte[]{(byte)i});
            Object current=((AtomicReference<?>)field(activity,"current")).get();
            MethodCall headCall=new MethodCall("head",Map.of("token",sourceToken));
            byte[] read=(byte[])run(activity,"head",Map.of("token",sourceToken));
            Reply positive=deliver(activity,headCall,current,read);check(positive.replies==1&&positive.error==null&&Arrays.equals((byte[])positive.value,head));
            AtomicBoolean foreground=(AtomicBoolean)field(activity,"foreground");foreground.set(false);
            Reply background=deliver(activity,headCall,current,read);check(background.replies==1&&"session_revoked".equals(background.error));foreground.set(true);
            AtomicLong epoch=(AtomicLong)field(activity,"foregroundEpoch");epoch.incrementAndGet();
            Reply stale=deliver(activity,headCall,current,read);check(stale.replies==1&&"session_revoked".equals(stale.error));epoch.set(0);
            ((AtomicReference<Object>)field(activity,"current")).set(null);
            Reply replaced=deliver(activity,headCall,current,read);check(replaced.replies==1&&"session_revoked".equals(replaced.error));
            ((AtomicReference<Object>)field(activity,"current")).set(current);
            ((AtomicBoolean)field(current,"cancelled")).set(true);
            Reply cancelled=deliver(activity,headCall,current,read);check(cancelled.replies==1&&"session_revoked".equals(cancelled.error));
            ((AtomicBoolean)field(current,"cancelled")).set(false);
            Map<String,Object> rejectedTarget=Map.of("token",sourceToken,"attempt","00000000000000000000000000000076",
                "enrollment","00000000000000000000000000000012","store",new byte[16]);
            refuse(()->run(activity,"openMigrationPair",rejectedTarget)); // Target/root admission rejection.
            run(activity,"finishMigrationAllocation",Map.of("token",sourceToken,"attempt","00000000000000000000000000000076"));
            check(Arrays.equals((byte[])run(activity,"head",Map.of("token",sourceToken)),head));
            Map<String,String> target=(Map<String,String>)run(activity,"openMigrationPair",Map.of("token",sourceToken,"attempt","00000000000000000000000000000071"));
            Map<String,Object> src=Map.of("token",sourceToken,"pair",target.get("pair"));
            Map<String,Object> dst=Map.of("token",target.get("token"),"pair",target.get("pair"));
            check(((AtomicReference<?>)field(activity,"current")).get()==current);
            Object originalPair=((AtomicReference<?>)field(activity,"migration")).get();
            Map<String,Object> busyAttempt=Map.of("token",sourceToken,"attempt","00000000000000000000000000000077");
            refuse(()->run(activity,"openMigrationPair",busyAttempt));
            run(activity,"finishMigrationAllocation",busyAttempt); // No-resource receipt cannot close another owner.
            check(((AtomicReference<?>)field(activity,"migration")).get()==originalPair);
            check(!source.get("fixture").equals(target.get("fixture")));
            check(!sourceToken.equals(target.get("token")));
            refuse(()->run(activity,"create",Map.of()));
            refuse(()->run(activity,"reopen",Map.of("fixture",source.get("fixture"))));
            refuse(()->run(activity,"openMigrationPair",src));
            refuse(()->run(activity,"head",Map.of("token",sourceToken)));
            refuse(()->run(activity,"head",Map.of("token",sourceToken,"pair","00000000000000000000000000000009")));
            refuse(()->run(activity,"head",Map.of("token","00000000000000000000000000000009","pair",target.get("pair"))));
            refuse(()->run(activity,"commit",src));
            refuse(()->run(activity,"beginWrite",new HashMap<>(dst){{put("id",object);}}));
            run(activity,"pinPreservationSource",new HashMap<>(src){{put("expected",head);}});
            Map<String,Object> first=(Map<String,Object>)run(activity,"enumeratePreservation",src);
            check(((List<?>)first.get("rows")).size()==128 && first.get("done").equals(false));
            Map<String,Object> last=(Map<String,Object>)run(activity,"nextEnumeration",src);
            check(((List<?>)last.get("rows")).size()==1 && last.get("done").equals(true));
            run(activity,"closeEnumeration",src);run(activity,"closeEnumeration",src);
            check(Files.size(sourceRoot.resolve(object+".enc"))==0);
            run(activity,"openPreservationSourceRead",new HashMap<>(src){{put("id",object);}});
            check(run(activity,"read",src)==null);
            run(activity,"closeRead",src);
            run(activity,"beginPreservation",dst);
            run(activity,"beginPreservationWrite",new HashMap<>(dst){{put("id",object);}});
            run(activity,"finishWrite",dst);
            run(activity,"openPreservationTargetRead",new HashMap<>(dst){{put("id",object);}});
            check(run(activity,"read",dst)==null);
            run(activity,"closeRead",dst);
            refuse(()->run(activity,"pinPreservationSource",new HashMap<>(dst){{put("expected",head);}}));
            run(activity,"finishPreservation",dst);
            String page="00000000000000000000000000000002";
            run(activity,"beginWrite",new HashMap<>(dst){{put("id",page);}});
            run(activity,"write",new HashMap<>(dst){{put("bytes",new byte[]{1});}});
            run(activity,"finishWrite",dst);
            run(activity,"commit",new HashMap<>(dst){{put("next",new byte[]{2});}});
            Object sourceSession=((AtomicReference<?>)field(activity,"current")).get();
            Field readerField=sourceSession.getClass().getDeclaredField("reader"); readerField.setAccessible(true);
            AtomicInteger closeAttempts=new AtomicInteger();
            readerField.set(sourceSession,new InputStream() {
                public int read(){return -1;}
                public void close() throws IOException {if(closeAttempts.incrementAndGet()==1)throw new IOException("close retry");}
            });
            refuse(()->run(activity,"finishMigrationPair",dst));
            check(((AtomicReference<?>)field(activity,"migration")).get()!=null);
            check(((AtomicReference<?>)field(activity,"current")).get()==current);
            run(activity,"finishMigrationPair",dst); // Target already closed; still retry source owner.
            check(closeAttempts.get()==2);
            check(((AtomicReference<?>)field(activity,"migration")).get()==null);
            check(Arrays.equals((byte[])run(activity,"head",Map.of("token",sourceToken)),head));
            refuse(()->run(activity,"head",dst));
            run(activity,"finishMigrationPair",dst); // Lost finish reply retries idempotently.
            check(Files.size(root.resolve("docsafe-catalog-proof-"+target.get("fixture")).resolve(object+".enc"))==0);
            Map<String,Object> firstAllocation=Map.of("token",sourceToken,"attempt","00000000000000000000000000000071");
            run(activity,"finishMigrationAllocation",firstAllocation); // Lost cleanup reply is exact-idempotent.
            refuse(()->run(activity,"finishMigrationAllocation",Map.of("token",sourceToken,"attempt","00000000000000000000000000000079")));
            Map<String,String> partial=(Map<String,String>)run(activity,"openMigrationPair",Map.of("token",sourceToken,"attempt","00000000000000000000000000000072"));
            refuse(()->run(activity,"finishMigrationAllocation",firstAllocation)); // Stale owner never closes new pair.
            Object allocation=field(activity,"migrationAllocation");
            Object retainedTarget=field(allocation,"target");
            // Simulate a post-acquire/pre-pair-publication exception. Target lease
            // remains registered even without a published pair/reply.
            Field pairField=allocation.getClass().getDeclaredField("pair");pairField.setAccessible(true);pairField.set(allocation,null);
            ((AtomicReference<Object>)field(activity,"migration")).set(null);
            Path partialRoot=root.resolve("docsafe-catalog-proof-"+partial.get("fixture"));
            Path lock=partialRoot.resolve("coordinator.lock"),saved=partialRoot.resolve("saved-original-lock");
            Map<String,Object> exactPartial=Map.of("token",sourceToken,"attempt","00000000000000000000000000000072");
            Files.move(lock,saved);Files.write(lock,new byte[0]);
            try {
                refuse(()->run(activity,"finishMigrationAllocation",exactPartial));
                check(field(allocation,"target")==retainedTarget&&!((Boolean)field(allocation,"finished")));
                refuse(()->run(activity,"head",Map.of("token",sourceToken)));
            } finally {Files.delete(lock);Files.move(saved,lock);}
            run(activity,"finishMigrationAllocation",exactPartial);
            run(activity,"finishMigrationAllocation",exactPartial);
            check(((AtomicReference<?>)field(activity,"current")).get()==current);
            check(Arrays.equals((byte[])run(activity,"head",Map.of("token",sourceToken)),head));
            refuse(()->run(activity,"openMigrationPair",Map.of("token",sourceToken,"attempt","00000000000000000000000000000072")));
            Map<String,String> second=(Map<String,String>)run(activity,"openMigrationPair",Map.of("token",sourceToken,"attempt","00000000000000000000000000000073"));
            Map<String,Object> secondTarget=Map.of("token",second.get("token"),"pair",second.get("pair"));
            run(activity,"beginPreservation",secondTarget);
            run(activity,"beginPreservationWrite",new HashMap<>(secondTarget){{put("id",object);}});
            // Exhaust this exact source opening while its real pair/writer is
            // still live. Rejected attempts must not consume that resource owner.
            Map<String,Boolean> receipts=(Map<String,Boolean>)field(current,"migrationAdmissionReceipts");
            int nextNonce=1000;
            while(receipts.size()<16) {
                String rejectedNonce=String.format("%032x",nextNonce++);
                refuse(()->run(activity,"openMigrationPair",Map.of("token",sourceToken,"attempt",rejectedNonce)));
            }
            check(receipts.size()==16&&!((Boolean)field(current,"migrationAdmissionClosed")));
            String overflowNonce=String.format("%032x",2000),futureNonce=String.format("%032x",2001);
            Map<String,Object> overflow=Map.of("token",sourceToken,"attempt",overflowNonce);
            refuse(()->run(activity,"finishMigrationAllocation",overflow)); // Unknown before fence => refusal.
            Object livePair=((AtomicReference<?>)field(activity,"migration")).get();
            refuse(()->run(activity,"openMigrationPair",overflow)); // 17th establishes fence BEFORE refusal.
            check((Boolean)field(current,"migrationAdmissionClosed"));
            check(receipts.size()==16&&!receipts.containsKey(overflowNonce));
            run(activity,"finishMigrationAllocation",overflow);run(activity,"finishMigrationAllocation",overflow);
            check(((AtomicReference<?>)field(activity,"migration")).get()==livePair);
            Object liveTarget=field(field(activity,"migrationAllocation"),"target");
            check(field(liveTarget,"writer")!=null&&!((AtomicBoolean)field(current,"cancelled")).get());
            Map<String,Object> futureRequest=Map.of("token",sourceToken,"attempt",futureNonce);
            run(activity,"finishMigrationAllocation",futureRequest); // Closed-source proof, no future allocation possible.
            refuse(()->run(activity,"openMigrationPair",futureRequest));
            check(receipts.size()==16&&((AtomicReference<?>)field(activity,"migration")).get()==livePair);
            refuse(()->run(activity,"finishMigrationAllocation",Map.of("token",String.format("%032x",9999),"attempt",futureNonce)));
            refuse(()->run(activity,"finishMigrationAllocation",firstAllocation)); // Never substitute proof for a stale RESOURCE owner.
            run(activity,"finishMigrationAllocation",Map.of("token",sourceToken,"attempt","00000000000000000000000000000073"));
            check(((AtomicReference<?>)field(activity,"migration")).get()==null);
            check(Arrays.equals((byte[])run(activity,"head",Map.of("token",sourceToken)),head));
            refuse(()->run(activity,"openMigrationPair",futureRequest)); // Fence remains after original pair retirement.
            Field io=CatalogBridgeProbeActivity.class.getDeclaredField("io");io.setAccessible(true);io.set(activity,new Handler(Looper.getMainLooper()));
            Method revoke=CatalogBridgeProbeActivity.class.getDeclaredMethod("revokeSession");revoke.setAccessible(true);revoke.invoke(activity);
            refuse(()->run(activity,"head",Map.of("token",sourceToken,"pair",second.get("pair"))));
            Looper.MAIN.submit(()->{}).get();
            check(((AtomicReference<?>)field(activity,"current")).get()==null);
            check(((AtomicReference<?>)field(activity,"migration")).get()==null);
            check(Files.size(sourceRoot.resolve(object+".enc"))==0);
            check(Files.exists(root.resolve("docsafe-catalog-proof-"+second.get("fixture")).resolve(object+".enc")));
            refuse(()->run(activity,"cleanup",Map.of("fixture",source.get("fixture"))));
            refuse(()->run(activity,"cleanup",Map.of("fixture",second.get("fixture"))));
            // A genuinely new source opening receives a fresh bounded budget.
            // Exercise the SAME helper used by main's busy-rejection path.
            epoch.set(0);foreground.set(true);
            Map<String,String> reopened=(Map<String,String>)run(activity,"reopen",Map.of("fixture",source.get("fixture")));
            String freshToken=reopened.get("token");
            Object freshSession=((AtomicReference<?>)field(activity,"current")).get();
            Map<String,Boolean> freshReceipts=(Map<String,Boolean>)field(freshSession,"migrationAdmissionReceipts");
            check(!freshToken.equals(sourceToken)&&freshReceipts.isEmpty()&&!((Boolean)field(freshSession,"migrationAdmissionClosed")));
            Method admission=CatalogBridgeProbeActivity.class.getDeclaredMethod("recordMigrationAttempt",MethodCall.class);admission.setAccessible(true);
            for(int n=3000;n<3016;n++)admission.invoke(activity,new MethodCall("openMigrationPair",Map.of("token",freshToken,"attempt",String.format("%032x",n))));
            check(freshReceipts.size()==16&&!((Boolean)field(freshSession,"migrationAdmissionClosed")));
            Map<String,Object> busyOverflow=Map.of("token",freshToken,"attempt",String.format("%032x",3016));
            refuse(()->admission.invoke(activity,new MethodCall("openMigrationPair",busyOverflow)));
            check((Boolean)field(freshSession,"migrationAdmissionClosed"));
            run(activity,"finishMigrationAllocation",busyOverflow);
            check(freshReceipts.size()==16&&Arrays.equals((byte[])run(activity,"head",Map.of("token",freshToken)),head));
            run(activity,"close",Map.of("token",freshToken));

        } finally {
            Looper.MAIN.shutdownNow();
            try(java.util.stream.Stream<Path> paths=Files.walk(root)) {
                for(Path path:paths.sorted(Comparator.reverseOrder()).toList())Files.delete(path);
            }
        }
        System.out.println("PASS_CATALOG_MIGRATION_PAIR cases="+cases);
    }
}
