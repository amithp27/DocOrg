import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import dev.docorg.docorg.keys.ExperimentalRetainedWalletStateReader;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.file.*;
import java.util.*;

/** Generated syntax-only fixtures; no MAC, Keystore, Android or power-loss claim. */
public final class RetainedWalletStateProof {
    static int cases;
    interface Work { void run()throws Exception; }
    static void check(boolean value){if(!value)throw new AssertionError();cases++;}
    static void refuses(Work work)throws Exception{try{work.run();}catch(IOException expected){cases++;return;}throw new AssertionError("Expected refusal");}
    static byte[] id(int n){byte[] b=new byte[16];b[15]=(byte)n;return b;}
    static String hex(int n){return String.format(Locale.ROOT,"%032x",n);}
    static byte[] record(){
        byte[] b=new byte[223];System.arraycopy(new byte[]{'D','S','E','R',1,1,1},0,b,0,7);
        System.arraycopy(id(3),0,b,7,16);System.arraycopy(id(2),0,b,23,16);System.arraycopy(id(5),0,b,39,16);
        System.arraycopy(new byte[]{'D','S','L','R','O','O','T',1},0,b,55,8);
        System.arraycopy(id(3),0,b,63,16);System.arraycopy(id(5),0,b,79,16);return b;
    }
    static byte[] head(){byte[] b=new byte[129];System.arraycopy(new byte[]{'D','S','W','H',2},0,b,0,5);System.arraycopy(id(3),0,b,5,16);return b;}
    static ExperimentalRetainedWalletStateReader reader(Path root)throws Exception{return new ExperimentalRetainedWalletStateReader(root,id(2),id(4),p->{});}
    interface ExactClose {void close(java.nio.channels.FileChannel exact)throws IOException;}
    static Object rawField(Object owner,String name)throws ReflectiveOperationException {
        java.lang.reflect.Field field=owner.getClass().getDeclaredField(name);field.setAccessible(true);return field.get(owner);
    }
    static void rawHook(ExperimentalStorageCoordinator.Lease lease,Runnable afterFinalIo,ExactClose close)throws ReflectiveOperationException {
        java.lang.reflect.Field field=lease.getClass().getDeclaredField("rawControlIo");field.setAccessible(true);
        Object hook=java.lang.reflect.Proxy.newProxyInstance(lease.getClass().getClassLoader(),new Class<?>[]{field.getType()},(proxy,method,args)->{
            if(method.getName().equals("finalMetadataIo")){afterFinalIo.run();return null;}
            if(method.getName().equals("close")){close.close((java.nio.channels.FileChannel)args[0]);return null;}
            throw new AssertionError("Unexpected raw-control test hook");
        });field.set(lease,hook);
    }
    static void finalRawBoundaries(Path root)throws Exception {
        Files.createDirectory(root);Files.write(root.resolve("head.enc"),head());
        for(boolean atClose:new boolean[]{false,true})for(boolean cancel:new boolean[]{false,true}) {
            try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
                java.util.concurrent.atomic.AtomicBoolean live=new java.util.concurrent.atomic.AtomicBoolean(true);
                int[] closes={0};Runnable revoke=()->{if(cancel)lease.requestCancellation();else live.set(false);};
                rawHook(lease,()->{if(!atClose)revoke.run();},exact->{exact.close();closes[0]++;if(atClose)revoke.run();});
                refuses(()->lease.readUntrustedHeadControl(()->{if(!live.get())throw new IOException("late metadata owner revoked");}));
                check(closes[0]==1&&rawField(lease,"rawControlInput")==null);
            }
        }
        var lease=ExperimentalStorageCoordinator.acquire(root,p->{});
        java.util.concurrent.atomic.AtomicBoolean fail=new java.util.concurrent.atomic.AtomicBoolean(true);
        java.util.concurrent.atomic.AtomicReference<java.nio.channels.FileChannel> exact=new java.util.concurrent.atomic.AtomicReference<>();
        try {
            rawHook(lease,()->{},channel->{exact.compareAndSet(null,channel);check(exact.get()==channel);if(fail.get())throw new IOException("exact raw close failed");channel.close();});
            refuses(()->lease.readUntrustedHeadControl(()->{}));
            check(exact.get()!=null&&exact.get().isOpen()&&rawField(lease,"rawControlInput")==exact.get());
            refuses(()->lease.readUntrustedHeadControl(()->{}));refuses(lease::close);
            check(rawField(lease,"rawControlInput")==exact.get()&&exact.get().isOpen());
            fail.set(false);lease.close();check(!exact.get().isOpen()&&rawField(lease,"rawControlInput")==null);
        }finally{fail.set(false);lease.close();}
        check(Arrays.equals(Files.readAllBytes(root.resolve("head.enc")),head()));
    }
    static void retainedV2FinalDelivery(Path root)throws Exception {
        var r=reader(root);int[] closes={0};boolean[] installed={false};
        try {
            refuses(()->r.read(null,()->{
                try {
                    var lease=(ExperimentalStorageCoordinator.Lease)rawField(r,"storeLease");
                    if(lease!=null&&!installed[0]){rawHook(lease,()->{},exact->{exact.close();closes[0]++;});installed[0]=true;}
                    if(lease!=null&&closes[0]==2&&!((Boolean)rawField(lease,"rawControlReading")))throw new IOException("revoked after second raw read");
                }catch(ReflectiveOperationException error){throw new IOException(error);}
            }));check(closes[0]==2);
        }finally{r.close();}
    }
    static void packedControlCases(Path root)throws Exception {
        Files.createDirectory(root);Path headPath=root.resolve("head.enc"),layoutPath=root.resolve("layout.enc");byte[] opaque={4,3,2,1};
        Path source=root.resolve(hex(44)+".enc");Files.write(source,new byte[]{9,9});
        try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
            var absent=lease.readUntrustedPackedControls(()->{});check(absent.head()==null&&absent.layout()==null);
            Files.write(headPath,head());
            try(var writer=lease.beginObject(hex(45),()->{},s->{})){refuses(()->lease.readUntrustedPackedControls(()->{}));}
            try(var pin=lease.pinSnapshot(head())){refuses(()->lease.readUntrustedPackedControls(()->{}));}
            Files.write(layoutPath,opaque);Files.createSymbolicLink(root.resolve(hex(46)+".enc"),root.resolve("not-an-object-target"));
            var pair=lease.readUntrustedPackedControls(()->{});check(Arrays.equals(pair.head(),head())&&Arrays.equals(pair.layout(),opaque));
            byte[] mutable=pair.layout();mutable[0]=0;check(pair.layout()[0]==4);mutable=pair.head();mutable[0]=0;check(pair.head()[0]=='D');
            refuses(lease::readHead);refuses(lease::checkOwnership);refuses(()->lease.readObject(hex(44)));
            Files.write(layoutPath,new byte[ExperimentalStorageCoordinator.MAX_LAYOUT_CONTROL_BYTES]);check(lease.readUntrustedPackedControls(()->{}).layout().length==ExperimentalStorageCoordinator.MAX_LAYOUT_CONTROL_BYTES);
            Files.write(layoutPath,new byte[ExperimentalStorageCoordinator.MAX_LAYOUT_CONTROL_BYTES+1]);refuses(()->lease.readUntrustedPackedControls(()->{}));
            Files.write(layoutPath,new byte[0]);refuses(()->lease.readUntrustedPackedControls(()->{}));Files.write(layoutPath,opaque);
            Path saved=root.resolve("saved-layout");Files.move(layoutPath,saved);Files.createSymbolicLink(layoutPath,saved);
            refuses(()->lease.readUntrustedPackedControls(()->{}));Files.delete(layoutPath);Files.move(saved,layoutPath);
            Files.write(headPath,new byte[ExperimentalStorageCoordinator.MAX_HEAD_BYTES+1]);refuses(()->lease.readUntrustedPackedControls(()->{}));Files.write(headPath,head());
        }
        for(int changeAt:new int[]{2,4}) {
            Files.write(headPath,head());Files.write(layoutPath,opaque);
            try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
                int[] closes={0};byte[] changed=head();changed[128]^=1;
                rawHook(lease,()->{},exact->{exact.close();if(++closes[0]==changeAt)Files.write(headPath,changed);});
                refuses(()->lease.readUntrustedPackedControls(()->{}));check(Arrays.equals(Files.readAllBytes(headPath),changed));
            }
        }
        for(boolean atClose:new boolean[]{false,true})for(boolean cancel:new boolean[]{false,true}) {
            Files.write(headPath,head());
            try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
                boolean[] live={true};int[] closes={0};Runnable revoke=()->{if(cancel)lease.requestCancellation();else live[0]=false;};
                rawHook(lease,()->{if(!atClose)revoke.run();},exact->{exact.close();if(++closes[0]==4&&atClose)revoke.run();});
                refuses(()->lease.readUntrustedPackedControls(()->{if(!live[0])throw new IOException("packed metadata revoked");}));check(closes[0]==4);
            }
        }
        var lease=ExperimentalStorageCoordinator.acquire(root,p->{});boolean[] fail={true};
        java.util.concurrent.atomic.AtomicReference<java.nio.channels.FileChannel> exact=new java.util.concurrent.atomic.AtomicReference<>();
        try {
            rawHook(lease,()->{},channel->{exact.compareAndSet(null,channel);check(exact.get()==channel);if(fail[0])throw new IOException("packed metadata exact close failed");channel.close();});
            refuses(()->lease.readUntrustedPackedControls(()->{}));check(rawField(lease,"rawControlInput")==exact.get()&&exact.get().isOpen());
            refuses(()->lease.readUntrustedPackedControls(()->{}));refuses(lease::close);fail[0]=false;lease.close();check(!exact.get().isOpen());
        }finally{fail[0]=false;lease.close();}
        check(Arrays.equals(Files.readAllBytes(source),new byte[]{9,9})&&Arrays.equals(Files.readAllBytes(layoutPath),opaque));
    }
    static void rawControlCases(Path root)throws Exception {
        Files.createDirectory(root);Path path=root.resolve("head.enc");byte[] expected=head();
        Path opaqueSource=root.resolve(hex(8)+".enc");byte[] source={9,8,7};Files.write(opaqueSource,source);
        try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
            check(lease.readUntrustedHeadControl(()->{})==null);
            Files.write(path,expected);
            try(var writer=lease.beginObject(hex(9),()->{},s->{})){refuses(()->lease.readUntrustedHeadControl(()->{}));}
            try(var pin=lease.pinSnapshot(expected)){refuses(()->lease.readUntrustedHeadControl(()->{}));}
            try(var object=lease.readObject(hex(8))){refuses(()->lease.readUntrustedHeadControl(()->{}));}
            byte[] layout={6,5,4};Files.write(root.resolve("layout.enc"),layout);
            // An unopenable document path proves metadata never inventories or
            // resolves the object namespace, including unrelated symlinks.
            Path trap=root.resolve(hex(10)+".enc");Files.createSymbolicLink(trap,root.resolve("missing-object-target"));
            refuses(lease::readHead);refuses(lease::checkOwnership);
            byte[] copy=lease.readUntrustedHeadControl(()->{});check(Arrays.equals(copy,expected));copy[0]=0;
            check(Arrays.equals(lease.readUntrustedHeadControl(()->{}),expected));
            refuses(()->lease.readUntrustedHeadControl(null));
            for(int revokeAt:new int[]{1,3,4}) {
                int[] calls={0};refuses(()->lease.readUntrustedHeadControl(()->{if(++calls[0]==revokeAt)throw new IOException("metadata owner revoked");}));
                check(calls[0]==revokeAt);
            }
            int[] deniedDocumentCalls={0};
            check(Arrays.equals(lease.readUntrustedHeadControl(()->{
                try{lease.readObject(hex(8));throw new AssertionError("Metadata read enabled document IO");}
                catch(IOException expectedRefusal){deniedDocumentCalls[0]++;}
            }),expected));check(deniedDocumentCalls[0]>0);
            for(int size:new int[]{0,128,ExperimentalStorageCoordinator.MAX_HEAD_BYTES+1}) {
                Files.write(path,new byte[size]);
                if(size==128)check(lease.readUntrustedHeadControl(()->{}).length==128); // Opaque transport; reader owns schema checks.
                else refuses(()->lease.readUntrustedHeadControl(()->{}));
            }
            Files.write(path,expected);Path target=root.resolve("synthetic-target");Files.write(target,expected);Files.delete(path);Files.createSymbolicLink(path,target);
            refuses(()->lease.readUntrustedHeadControl(()->{}));Files.delete(path);Files.write(path,expected);
            int[] truncated={0};refuses(()->lease.readUntrustedHeadControl(()->{if(++truncated[0]==2)Files.write(path,new byte[1]);}));
            check(Files.size(path)==1);Files.write(path,expected);
            int[] changed={0};byte[] different=expected.clone();different[128]^=1;
            refuses(()->lease.readUntrustedHeadControl(()->{if(++changed[0]==3)Files.write(path,different);}));
            check(Arrays.equals(Files.readAllBytes(path),different));Files.write(path,expected);
            int[] replaced={0};
            refuses(()->lease.readUntrustedHeadControl(()->{if(++replaced[0]==4){
                Path replacement=root.resolve("replacement-head");Files.write(replacement,different);Files.move(replacement,path,StandardCopyOption.REPLACE_EXISTING);
            }}));
            check(Arrays.equals(Files.readAllBytes(path),different));Files.write(path,expected);
            check(Arrays.equals(lease.readUntrustedHeadControl(()->{}),expected));
            refuses(lease::readHead);refuses(lease::checkOwnership);
            check(Arrays.equals(Files.readAllBytes(opaqueSource),source));check(Arrays.equals(Files.readAllBytes(root.resolve("layout.enc")),layout));
            check(Files.isSymbolicLink(trap)&&!Files.exists(root.resolve("missing-object-target")));
        }
        try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
            lease.requestCancellation();refuses(()->lease.readUntrustedHeadControl(()->{}));
        }
        try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{})) {
            int[] calls={0};refuses(()->lease.readUntrustedHeadControl(()->{if(++calls[0]==3)lease.requestCancellation();}));
            check(calls[0]==3);check(Arrays.equals(Files.readAllBytes(path),expected));
        }
    }
    public static void main(String[] ignored)throws Exception {
        Path root=Files.createTempDirectory("retained-state-").toRealPath();
        Path enrollment=root.resolve("docsafe-enrollment-proof-"+hex(2)),store=root.resolve("docsafe-enrolled-store-"+hex(4));
        try {
            try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
            check(!Files.exists(enrollment)&&!Files.exists(store));
            Files.createDirectory(enrollment);Files.createDirectory(store);
            try(var registry=ExperimentalEnrollmentRegistry.open(enrollment,p->{})){
                var reservation=registry.reserve(id(2),id(3),id(5),id(4),s->{});
                registry.claimKeyCreation(reservation,s->{});registry.publish(record(),()->{},s->{});
                try(var lease=ExperimentalStorageCoordinator.acquire(store,p->{})){lease.commitHead(null,head(),()->{},()->{},s->{});}
                try(var r=reader(root)){
                    var state=r.read(registry,()->{});check(Arrays.equals(state.record(),record()));check(Arrays.equals(state.head(),head()));
                    byte[] mutable=state.record();mutable[0]=0;check(state.record()[0]=='D');
                    refuses(()->r.read(registry,()->{}));
                }
                check(registry.load().record()!=null); // Borrower never closes registry.
                Path foreign=Files.createDirectory(root.resolve("foreign-registry"));
                try(var other=ExperimentalEnrollmentRegistry.open(foreign,p->{});var r=reader(root)){refuses(()->r.read(other,()->{}));}
                try(var r=new ExperimentalRetainedWalletStateReader(root,id(2),id(9),p->{})){refuses(()->r.read(registry,()->{}));}
                check(!Files.exists(root.resolve("docsafe-enrolled-store-"+hex(9))));
                try(var r=reader(root)){refuses(()->r.read(registry,()->{throw new IOException("cancelled");}));}
            }
            try(var r=reader(root)){check(Arrays.equals(r.read(null,()->{}).head(),head()));}
            for(int size:new int[]{0,128,130}){
                Files.write(store.resolve("head.enc"),new byte[size]);
                try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
            }
            byte[] future=head();future[4]=3;Files.write(store.resolve("head.enc"),future);
            try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
            check(Arrays.equals(Files.readAllBytes(store.resolve("head.enc")),future));
            Files.write(store.resolve("head.enc"),head());
            Path moved=root.resolve("store-original");Files.move(store,moved);Files.createSymbolicLink(store,moved);
            try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
            Files.delete(store);Files.move(moved,store);
            // Acquire both resources; post-IO revocation must still release via explicit owner close.
            int[] calls={0};
            try(var r=reader(root)){refuses(()->r.read(null,()->{if(++calls[0]>=4)throw new IOException("revoked after IO");}));}
            check(calls[0]>=4);
            byte[] wrongVault=head();wrongVault[20]=9;Files.write(store.resolve("head.enc"),wrongVault);
            try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
            Files.write(store.resolve("head.enc"),head());
            byte[] version2=record();version2[4]=2;Files.write(enrollment.resolve("head.enc"),version2);
            try(var r=reader(root)){
                var state=r.read(null,()->{});check(Arrays.equals(state.record(),version2));check(Arrays.equals(state.head(),head()));
                byte[] mutable=state.record();mutable[4]=1;check(state.record()[4]==2);
            }
            // Metadata transport accepts public v2 syntax only; opaque body/Root
            // authentication and document access remain outside this proof.
            byte[] opaqueLayout={8,7,6,5};Files.write(store.resolve("layout.enc"),opaqueLayout);
            try(var r=reader(root)){
                var state=r.read(null,()->{});check(Arrays.equals(state.record(),version2));check(Arrays.equals(state.head(),head()));
                byte[] copy=state.head();copy[0]=0;check(state.head()[0]=='D');
            }
            try(var lease=ExperimentalStorageCoordinator.acquire(store,p->{})){refuses(lease::readHead);refuses(lease::checkOwnership);refuses(()->lease.readObject(hex(8)));}
            try(var busy=ExperimentalStorageCoordinator.acquire(store,p->{});var r=reader(root)){refuses(()->r.read(null,()->{}));}
            retainedV2FinalDelivery(root);
            Files.write(enrollment.resolve("head.enc"),record());
            try(var r=reader(root)){refuses(()->r.read(null,()->{}));} // v1 keeps strict packed refusal.
            Files.write(enrollment.resolve("head.enc"),version2);
            check(Arrays.equals(Files.readAllBytes(store.resolve("layout.enc")),opaqueLayout));
            check(Arrays.equals(Files.readAllBytes(store.resolve("head.enc")),head()));
            check(Arrays.equals(Files.readAllBytes(enrollment.resolve("head.enc")),version2));
            Files.delete(store.resolve("layout.enc")); // Test-only synthetic fixture cleanup.
            for(int offset:new int[]{4,5,6,62,23}) {
                byte[] unknown=version2.clone();unknown[offset]=(byte)(offset==4?3:2);Files.write(enrollment.resolve("head.enc"),unknown);
                try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
                check(Arrays.equals(Files.readAllBytes(enrollment.resolve("head.enc")),unknown));
            }
            Files.write(enrollment.resolve("head.enc"),record());
            try(var r=reader(root)){check(Arrays.equals(r.read(null,()->{}).record(),record()));}
            var failed=reader(root);failed.read(null,()->{});
            Path lock=store.resolve("coordinator.lock"),saved=store.resolve("original-lock");
            try {
                Files.move(lock,saved);Files.write(lock,new byte[0]);
                refuses(failed::close);
                try(var blocked=reader(root)){refuses(()->blocked.read(null,()->{}));}
            } finally {
                if(Files.exists(saved)){Files.deleteIfExists(lock);Files.move(saved,lock);}
                failed.close();
            }
            failed.close();
            try(var r=reader(root)){check(r.read(null,()->{}).record().length==223);}
            rawControlCases(root.resolve("raw-control-cases"));finalRawBoundaries(root.resolve("raw-final-boundaries"));
            packedControlCases(root.resolve("packed-control-cases"));
        } finally {
            try(var paths=Files.walk(root)){for(Path p:paths.sorted(Comparator.reverseOrder()).toList())Files.delete(p);}
        }
        System.out.println("PASS_RETAINED_STATE cases="+cases+" scope=generated-host-metadata-no-auth");
    }
}
