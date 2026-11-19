import android.os.Looper;
import dev.docorg.docorg.ExperimentalPackedStoreBridge;
import dev.docorg.docorg.ExperimentalRootKeyBridge;
import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import dev.docorg.docorg.storage.ExperimentalPackedLayoutOwner;
import io.flutter.embedding.android.FlutterActivity;
import io.flutter.plugin.common.MethodChannel;
import kotlin.Unit;
import java.lang.reflect.*;
import java.nio.ByteBuffer;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.*;

/** Actual Root authorization/packed bridge/lease/files. Root ownership is injected
 * through explicit authentication shims, layout body is synthetic opaque bytes.
 * No MAC/Root authentication, physical Android, durability or rollout acceptance. */
public final class PackedStoreBridgeProof {
    static int checks;static final String LOCATOR=PackedLayoutProof.id(11);
    static void check(boolean value){checks++;if(!value)throw new AssertionError("Packed bridge check "+checks);}
    static Object field(Object owner,String name)throws Exception{Field f=owner.getClass().getDeclaredField(name);f.setAccessible(true);return f.get(owner);}
    static void set(Object owner,String name,Object value)throws Exception{Field f=owner.getClass().getDeclaredField(name);f.setAccessible(true);f.set(owner,value);}
    static byte[] id(int n){return HexFormat.of().parseHex(PackedLayoutProof.id(n));}
    static MethodChannel.Response call(MethodChannel channel,String method,Map<String,Object> args)throws Exception{return channel.call(method,args).get(10,TimeUnit.SECONDS);}
    static Object success(MethodChannel channel,String method,Map<String,Object> args)throws Exception{var reply=call(channel,method,args);check(reply.error==null);return reply.value;}
    static void refused(MethodChannel channel,String method,Map<String,Object> args)throws Exception{check(call(channel,method,args).error!=null);}
    @SuppressWarnings("unchecked") static void authority(ExperimentalRootKeyBridge root,ExperimentalEnrollmentRegistry registry,ExperimentalEnrollmentRegistry.Reservation reservation,boolean published)throws Exception{
        Class<?> type=Class.forName("dev.docorg.docorg.ExperimentalRootKeyBridge$Owned");
        Constructor<?> ctor=Arrays.stream(type.getDeclaredConstructors()).filter(c->c.getParameterCount()==10).findFirst().orElseThrow();ctor.setAccessible(true);
        Object item=ctor.newInstance(id(12),id(13),"host-authorization-shim","TEE",LOCATOR,registry,reservation,field(root,"generation"),published,0L);
        ((Map<String,Object>)field(root,"owned")).put(PackedLayoutProof.id(13),item);
    }
    @SuppressWarnings("unchecked") static Map<String,Object> describe(MethodChannel channel)throws Exception{return (Map<String,Object>)success(channel,"describe",Map.of());}
    static String handle(Map<String,Object> described){return described.get("instance")+":"+described.get("serial");}
    static Map<String,Object> opening(Map<String,Object> described,boolean fresh){return Map.of("instance",described.get("instance"),"serial",described.get("serial"),"enrollment",LOCATOR,"store",id(900001),"freshUnpublishedTarget",fresh);}
    static Map<String,Object> args(String handle){return Map.of("handle",handle);}
    static Map<String,Object> args(String handle,String name,Object value){return Map.of("handle",handle,name,value);}
    @SuppressWarnings("unchecked") static Map<String,Object> open(MethodChannel channel,boolean fresh)throws Exception{
        var description=describe(channel);var value=(Map<String,Object>)success(channel,"openControls",opening(description,fresh));check(value.get("handle").equals(handle(description)));return value;
    }
    static List<Map<String,Object>> packs(ExperimentalPackedLayoutOwner.CoreLayout layout){
        return layout.packs().stream().map(p->Map.<String,Object>of("generation",p.generationId,"length",p.length,"sha256",p.sha256())).toList();
    }
    static void admit(MethodChannel channel,Map<String,Object> opened,ExperimentalPackedLayoutOwner.CoreLayout selected)throws Exception{
        success(channel,"admit",Map.of("handle",opened.get("handle"),"layout",opened.get("layout"),"head",opened.get("head"),"packs",packs(selected)));
    }
    static void close(MethodChannel channel,String handle)throws Exception{success(channel,"close",args(handle));}
    public static void main(String[] ignored)throws Exception{
        Path root=Files.createTempDirectory("packed-store-bridge-").toRealPath();FlutterActivity.testRoot=root.toFile();Files.createDirectory(root.resolve("ciphertext-spools"));
        Path store=root.resolve("docsafe-enrolled-store-"+PackedLayoutProof.STORE);
        ExperimentalPackedLayoutOwner.CoreLayout selected;
        try(var fixture=new PackedLayoutProof.Fixture(store,3)){selected=fixture.publish(100090);}
        Path enrollment=Files.createDirectory(root.resolve("docsafe-enrollment-proof-"+LOCATOR));
        var registry=ExperimentalEnrollmentRegistry.open(enrollment,p->{});
        var reservation=registry.reserve(id(11),id(12),id(13),id(900001),s->{});registry.claimKeyCreation(reservation,s->{});
        var rootChannel=new MethodChannel();var rootBridge=new ExperimentalRootKeyBridge(new FlutterActivity(),rootChannel,done->{done.invoke(null);return Unit.INSTANCE;});rootBridge.resume();
        var channel=new MethodChannel();var bridge=new ExperimentalPackedStoreBridge(new FlutterActivity(),channel,rootBridge,true);bridge.resume();
        var foreignChannel=new MethodChannel();var foreignBridge=new ExperimentalPackedStoreBridge(new FlutterActivity(),foreignChannel,rootBridge,true);foreignBridge.resume();
        String active=null;
        try{
            authority(rootBridge,registry,reservation,true);
            // Two live issuers: a foreign unissued cleanup must refuse, because
            // that issuer can still accept its delayed open. No issuer history.
            var initial=describe(channel);var foreignDescription=describe(foreignChannel);String oldIssuerHandle=handle(initial);
            check(!initial.get("instance").equals(foreignDescription.get("instance")));
            refused(foreignChannel,"close",args(oldIssuerHandle));
            success(channel,"openControls",opening(initial,false));check(field(bridge,"slot")!=null);
            // A matching LIVE foreign owner is known and may be joined exactly.
            close(foreignChannel,oldIssuerHandle);check(field(bridge,"slot")==null);
            refused(channel,"openControls",opening(initial,false));
            var description=describe(channel);String abandoned=handle(description);close(channel,abandoned);
            refused(channel,"openControls",opening(description,false)); // Cleanup-before-open consumes this serial.
            var staleOpened=open(channel,false);String staleHandle=(String)staleOpened.get("handle");
            byte[] stale=((byte[])staleOpened.get("head")).clone();stale[128]^=1;Files.write(store.resolve("head.enc"),stale);
            refused(channel,"admit",Map.of("handle",staleHandle,"layout",staleOpened.get("layout"),"head",staleOpened.get("head"),"packs",packs(selected)));
            Files.write(store.resolve("head.enc"),(byte[])staleOpened.get("head"));close(channel,staleHandle);
            var opened=open(channel,false);active=(String)opened.get("handle");
            check(Arrays.equals((byte[])opened.get("layout"),selected.opaqueLayout()));
            byte[] wrong=((byte[])opened.get("layout")).clone();wrong[0]^=1;
            refused(channel,"admit",Map.of("handle",active,"layout",wrong,"head",opened.get("head"),"packs",packs(selected)));
            admit(channel,opened,selected);
            refused(foreignChannel,"close",args(oldIssuerHandle)); // Never revoke a replacement opening.
            check(Arrays.equals((byte[])success(channel,"head",args(active)),(byte[])opened.get("head")));
            success(channel,"openRead",args(active,"object",PackedLayoutProof.id(2)));
            check(Arrays.equals((byte[])success(channel,"read",args(active)),new byte[]{2,0,(byte)255}));check(success(channel,"read",args(active))==null);
            success(channel,"closeRead",args(active));
            success(channel,"beginInstall",args(active,"object",PackedLayoutProof.id(9)));
            success(channel,"writeInstall",args(active,"bytes",ByteBuffer.wrap(new byte[]{9,8,7}).asReadOnlyBuffer()));
            success(channel,"finishInstall",args(active));
            try(var files=Files.list(root.resolve("ciphertext-spools"))){check(files.count()==1);} // Retained BEFORE exact ACK.
            success(channel,"ackInstall",args(active));
            try(var files=Files.list(root.resolve("ciphertext-spools"))){check(files.count()==0);}
            success(channel,"openRead",args(active,"object",PackedLayoutProof.id(9)));
            check(Arrays.equals((byte[])success(channel,"read",args(active)),new byte[]{9,8,7}));success(channel,"closeRead",args(active));
            byte[] next=((byte[])opened.get("head")).clone();next[128]++;
            success(channel,"commit",Map.of("handle",active,"expected",opened.get("head"),"next",next));
            check(Arrays.equals((byte[])success(channel,"head",args(active)),next));
            refused(channel,"commit",Map.of("handle",active,"expected",opened.get("head"),"next",next));
            close(channel,active);active=null;
            check(rootBridge.acceptsStore(LOCATOR,id(900001),(Long)field(rootBridge,"generation"))); // Store cleanup never cancels Root.
            opened=open(channel,false);active=(String)opened.get("handle");admit(channel,opened,selected);
            success(channel,"openRead",args(active,"object",PackedLayoutProof.id(9)));
            check(Arrays.equals((byte[])success(channel,"read",args(active)),new byte[]{9,8,7}));success(channel,"closeRead",args(active));
            // Exact failed operation close survives, blocks lease release, retries.
            Object job=field(bridge,"slot"),session=field(job,"session"),resources=field(session,"resources");
            var fault=new PackedLayoutProof.FaultIo();set(resources,"io",fault);
            success(channel,"openRead",args(active,"object",PackedLayoutProof.id(2)));success(channel,"read",args(active));
            fault.failName=PackedLayoutProof.id(100090)+".pack";fault.fail=true;
            try{check(call(channel,"close",args(active)).error.equals("cleanup_required"));check(field(bridge,"slot")==job);}
            finally{fault.fail=false;}
            close(channel,active);active=null;check(fault.channels.stream().allMatch(c->c.successes==1));
            // Lost successful install reply keeps the encrypted input. No ACK is fabricated.
            opened=open(channel,false);active=(String)opened.get("handle");admit(channel,opened,selected);
            success(channel,"beginInstall",args(active,"object",PackedLayoutProof.id(10)));success(channel,"writeInstall",args(active,"bytes",new byte[]{10,11}));
            channel.holdMethod="finishInstall";channel.replyHeld=new CountDownLatch(1);
            var lostInstall=channel.call("finishInstall",args(active));check(channel.replyHeld.await(10,TimeUnit.SECONDS));check(!lostInstall.isDone());
            close(channel,active);active=null;channel.deliverHeld();check(lostInstall.get(10,TimeUnit.SECONDS).error==null);
            try(var files=Files.list(root.resolve("ciphertext-spools"))){check(files.count()==1);}
            check(Arrays.equals(Files.readAllBytes(store.resolve(PackedLayoutProof.id(10)+".enc")),new byte[]{10,11}));
            // Lost open reply: exact known allocation owner still closes native IO.
            description=describe(channel);String lostHandle=handle(description);channel.holdMethod="openControls";channel.replyHeld=new CountDownLatch(1);
            var lost=channel.call("openControls",opening(description,false));check(channel.replyHeld.await(10,TimeUnit.SECONDS));check(!lost.isDone());close(channel,lostHandle);
            channel.deliverHeld();check(lost.get(10,TimeUnit.SECONDS).error==null);
            opened=open(channel,false);active=(String)opened.get("handle");check(!active.equals(lostHandle));admit(channel,opened,selected);
            // Failed immutable collision retains ciphertext input and source bytes.
            success(channel,"beginInstall",args(active,"object",PackedLayoutProof.id(2)));success(channel,"writeInstall",args(active,"bytes",new byte[]{5}));
            refused(channel,"finishInstall",args(active));
            try(var files=Files.list(root.resolve("ciphertext-spools"))){check(files.count()==2);}close(channel,active);active=null;
            check(Arrays.equals(Files.readAllBytes(store.resolve(PackedLayoutProof.id(2)+".enc")),new byte[]{2,0,(byte)255}));
            authority(rootBridge,registry,reservation,false);
            description=describe(channel);refused(channel,"openControls",opening(description,false));close(channel,handle(description));
            opened=open(channel,true);active=(String)opened.get("handle");check(Arrays.equals((byte[])opened.get("head"),next));
            close(channel,active);active=null;
            authority(rootBridge,registry,reservation,true);opened=open(channel,false);active=(String)opened.get("handle");admit(channel,opened,selected);
            rootBridge.pause();refused(channel,"head",args(active));close(channel,active);active=null;
            check(Arrays.equals(Files.readAllBytes(store.resolve("layout.enc")),selected.opaqueLayout()));
            try(var lease=ExperimentalStorageCoordinator.acquire(store,p->{})){PackedLayoutProof.denied(lease::readHead,"legacy packed API remains closed");}
        }finally{
            channel.deliverHeld();if(active!=null)close(channel,active);foreignBridge.destroy();bridge.destroy();rootBridge.destroy();
            check(((ExecutorService)field(foreignBridge,"io")).awaitTermination(10,TimeUnit.SECONDS));check(((ExecutorService)field(bridge,"io")).awaitTermination(10,TimeUnit.SECONDS));check(((ExecutorService)field(rootBridge,"worker")).awaitTermination(10,TimeUnit.SECONDS));
            registry.close();Looper.MAIN.shutdown();check(Looper.MAIN.awaitTermination(10,TimeUnit.SECONDS));
            try(var files=Files.walk(root)){for(Path path:files.sorted(Comparator.reverseOrder()).toList())Files.delete(path);}
        }
        System.out.println("PASS_PACKED_STORE_BRIDGE checks="+checks+" scope=actual-native-files-and-authorization-shims; no-MAC-or-Android-auth-claim");
    }
}
