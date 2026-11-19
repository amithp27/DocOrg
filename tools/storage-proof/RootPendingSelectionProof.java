import dev.docorg.docorg.ExperimentalRootKeyBridge;
import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import android.os.Looper;
import kotlin.Unit;
import java.lang.reflect.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;

/** Actual bridge/journal, host Android/auth/codec shims. Trusted Owned injection
 * tests native binding, never Keystore authentication. Generated files retained. */
public final class RootPendingSelectionProof {
 static int checks;
 static void check(boolean b){if(!b)throw new AssertionError();checks++;}
 static byte[] id(int n){byte[] b=new byte[16];b[15]=(byte)n;return b;}
 static String hex(byte[] b){StringBuilder s=new StringBuilder();for(byte v:b)s.append(String.format(Locale.ROOT,"%02x",v&255));return s.toString();}
 static Object field(Object owner,String name)throws Exception{Field f=owner.getClass().getDeclaredField(name);f.setAccessible(true);return f.get(owner);}
 static MethodChannel.Response call(MethodChannel c,String m,Map<String,Object> a)throws Exception{return c.call(m,a).get(10,TimeUnit.SECONDS);}
 static Map<String,Object> stage(byte[] hint,byte[] record){Map<String,Object>a=new HashMap<>();a.put("expected",null);a.put("next",hint);a.put("record",record);return a;}
 @SuppressWarnings("unchecked") static void authority(ExperimentalRootKeyBridge bridge,ExperimentalEnrollmentRegistry registry,
     ExperimentalEnrollmentRegistry.Reservation reservation,boolean published)throws Exception {
  Class<?> owned=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$Owned");
  Constructor<?> c=Arrays.stream(owned.getDeclaredConstructors()).filter(x->x.getParameterCount()==10).findFirst().orElseThrow();c.setAccessible(true);
  Object item=c.newInstance(id(3),id(5),"generated-alias","TEE",hex(id(2)),registry,reservation,
      (Long)field(bridge,"generation"),published,0L);
  ((Map<String,Object>)field(bridge,"owned")).put(hex(id(5)),item);
 }
 public static void main(String[] args)throws Exception {
  Path root=Files.createTempDirectory(Path.of(args[0]),"root-pending-").toRealPath();FlutterActivity.testRoot=root.toFile();
  Files.write(root.resolve("source.keep"),new byte[]{42});
  MethodChannel a=new MethodChannel(),b=new MethodChannel();
  ExperimentalRootKeyBridge first=new ExperimentalRootKeyBridge(new FlutterActivity(),a,done->{done.invoke(null);return Unit.INSTANCE;});
  ExperimentalRootKeyBridge cold=new ExperimentalRootKeyBridge(new FlutterActivity(),b,done->{done.invoke(null);return Unit.INSTANCE;});
  ExperimentalEnrollmentRegistry registry=null;
  try {
   check(call(b,"readPendingWalletSelection",Map.of()).value==null); // No resume/root/auth required.
   check(((Map<?,?>)field(cold,"owned")).isEmpty());
   byte[] hint=PendingWalletSelectionProof.record(1),record=PendingWalletSelectionProof.enrollment();
   check(call(a,"stagePendingWalletSelection",stage(hint,record)).error!=null);
   check(!Files.exists(root.resolve("docsafe-pending-wallet-selection")));
   first.resume();
   Path target=Files.createDirectory(root.resolve("generated-registry"));
   registry=ExperimentalEnrollmentRegistry.open(target,p->{});
   var reservation=registry.reserve(id(2),id(3),id(5),id(4),s->{});registry.claimKeyCreation(reservation,s->{});
   authority(first,registry,reservation,false);
   byte[] wrong=record.clone();wrong[55]^=1;
   check(call(a,"stagePendingWalletSelection",stage(hint,wrong)).error!=null);
   check(call(a,"stagePendingWalletSelection",stage(hint,record)).error==null);
   check(Arrays.equals((byte[])call(b,"readPendingWalletSelection",Map.of()).value,hint));
   check(call(a,"stagePendingWalletSelection",stage(PendingWalletSelectionProof.record(2),record)).error!=null);
   check(call(b,"clearPendingWalletSelection",Map.of("expected",PendingWalletSelectionProof.record(2))).error!=null);
   check(Arrays.equals((byte[])call(b,"readPendingWalletSelection",Map.of()).value,hint));
   check(call(b,"clearPendingWalletSelection",Map.of("expected",hint)).error==null);
   check(call(b,"readPendingWalletSelection",Map.of()).value==null);
   check(first.authorizeStore(hex(id(2)),id(4),true)==(Long)field(first,"generation"));
   authority(first,registry,reservation,true);
   check(call(a,"stagePendingWalletSelection",stage(hint,record)).error!=null); // Published is not a fresh permit.
   byte[] future=hint.clone();future[4]=2;
   Path pointer=root.resolve("docsafe-pending-wallet-selection/pending-selection.bin");Files.write(pointer,future);
   check("pending_selection_format_unsupported".equals(call(b,"readPendingWalletSelection",Map.of()).error));
   check(call(b,"clearPendingWalletSelection",Map.of("expected",hint)).error!=null);
   check(Arrays.equals(Files.readAllBytes(pointer),future));
   check(Files.readAllBytes(root.resolve("source.keep"))[0]==42);
   check(Files.exists(target.resolve("enrollment.intent"))&&Files.exists(target.resolve("generation.started")));
  } finally {
   first.destroy();cold.destroy();
   check(((ExecutorService)field(first,"worker")).awaitTermination(10,TimeUnit.SECONDS));
   check(((ExecutorService)field(cold,"worker")).awaitTermination(10,TimeUnit.SECONDS));
   if(registry!=null)registry.close();
   Looper.MAIN.shutdown();check(Looper.MAIN.awaitTermination(10,TimeUnit.SECONDS));
  }
  System.out.println("PASS_ROOT_PENDING_SELECTION checks="+checks+" auth=SHIMMED files=ACTUAL");
 }
}
