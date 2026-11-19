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
            try(var r=reader(root)){refuses(()->r.read(null,()->{}));}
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
        } finally {
            try(var paths=Files.walk(root)){for(Path p:paths.sorted(Comparator.reverseOrder()).toList())Files.delete(p);}
        }
        System.out.println("PASS_RETAINED_STATE cases="+cases+" scope=generated-host-metadata-no-auth");
    }
}
