import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;

/** Public syntax/discovery refusal only. Placeholder record AEAD, no Keystore,
 * actual future-format support, root authenticity or Android admission claim. */
@SuppressWarnings("try")
public final class EnrollmentCompatibilityProof {
    interface Work { void run() throws Exception; }
    static void require(boolean value) {if(!value)throw new AssertionError("Compatibility fixture");}
    static void reject(Work work, boolean unsupported) throws Exception {
        try {work.run();} catch(IOException error) {
            require((error instanceof ExperimentalEnrollmentRegistry.UnsupportedFormat)==unsupported);return;
        }
        throw new AssertionError("Expected compatibility refusal");
    }
    static String hex(int n) {return String.format("%032x",n);}
    static byte[] id(int n) {byte[] out=new byte[16];out[15]=(byte)n;return out;}
    static void sync(Path root) throws IOException {
        try(var fd=FileChannel.open(root,StandardOpenOption.READ)){fd.force(true);}
    }
    static void clean(Path path) throws IOException {
        if(Files.isDirectory(path,LinkOption.NOFOLLOW_LINKS)) {
            try(var entries=Files.newDirectoryStream(path)){for(var entry:entries)clean(entry);}
        }
        Files.deleteIfExists(path);
    }
    static byte[] record() {
        byte[] out=new byte[223];
        System.arraycopy(new byte[]{'D','S','E','R',1,1,1},0,out,0,7);
        System.arraycopy(id(2),0,out,7,16);System.arraycopy(id(1),0,out,23,16);System.arraycopy(id(3),0,out,39,16);
        System.arraycopy(new byte[]{'D','S','L','R','O','O','T',1},0,out,55,8);
        System.arraycopy(id(2),0,out,63,16);System.arraycopy(id(3),0,out,79,16);return out;
    }
    static Path prepared(Path temp,String name) throws Exception {
        Path root=Files.createDirectory(temp.resolve(name));
        try(var registry=ExperimentalEnrollmentRegistry.open(root,EnrollmentCompatibilityProof::sync)) {
            var reservation=registry.reserve(id(1),id(2),id(3),id(4),step->{});
            registry.claimKeyCreation(reservation,step->{});
            registry.publish(record(),()->{},step->{});
        }
        return root;
    }
    static void load(Path root) throws Exception {
        try(var registry=ExperimentalEnrollmentRegistry.open(root,EnrollmentCompatibilityProof::sync)){registry.load();}
    }
    public static void main(String[] args) throws Exception {
        Path temp=Files.createTempDirectory("docsafe-enrollment-compatibility-").toRealPath();int cases=0;
        try {
            Path empty=Files.createDirectory(temp.resolve("empty"));
            require(ExperimentalEnrollmentRegistry.discoverExisting(empty).isEmpty());
            Files.write(empty.resolve("unrelated-private-artifact"),new byte[]{7});
            require(ExperimentalEnrollmentRegistry.discoverExisting(empty).isEmpty());
            require(Files.readAllBytes(empty.resolve("unrelated-private-artifact"))[0]==7);cases++;

            Path known=Files.createDirectory(temp.resolve("known"));
            Path first=Files.createDirectory(known.resolve("docsafe-enrollment-proof-"+hex(2)));
            Path second=Files.createDirectory(known.resolve("docsafe-enrollment-proof-"+hex(1)));
            var found=ExperimentalEnrollmentRegistry.discoverExisting(known);
            require(found.equals(java.util.List.of(hex(1),hex(2))));
            try{found.clear();throw new AssertionError();}catch(UnsupportedOperationException expected){}
            require(!Files.exists(first.resolve("coordinator.lock")) && !Files.exists(second.resolve("coordinator.lock")));cases++;

            int index=0;
            for(String name:new String[]{"docsafe-enrollment-v2-"+hex(1),"docsafe-enrollment-proof-ABC","docsafe-enrollment-proof-"+hex(0),"docsafe-enrollment-proof-.."}) {
                Path root=Files.createDirectory(temp.resolve("namespace-"+index++));
                Path artifact=Files.createDirectory(root.resolve(name));
                reject(()->ExperimentalEnrollmentRegistry.discoverExisting(root),true);
                require(Files.isDirectory(artifact));require(!Files.exists(artifact.resolve("coordinator.lock")));cases++;
            }
            Path links=Files.createDirectory(temp.resolve("links"));
            Path link=links.resolve("docsafe-enrollment-proof-"+hex(1));Files.createSymbolicLink(link,empty);
            reject(()->ExperimentalEnrollmentRegistry.discoverExisting(links),false);require(Files.isSymbolicLink(link));cases++;

            Path files=Files.createDirectory(temp.resolve("files"));Path artifact=files.resolve("docsafe-enrollment-proof-"+hex(1));
            Files.write(artifact,new byte[]{8});reject(()->ExperimentalEnrollmentRegistry.discoverExisting(files),false);
            require(Files.readAllBytes(artifact)[0]==8);cases++;

            Path counts=Files.createDirectory(temp.resolve("counts"));
            for(int i=1;i<=16;i++)Files.createDirectory(counts.resolve("docsafe-enrollment-proof-"+hex(i)));
            require(ExperimentalEnrollmentRegistry.discoverExisting(counts).size()==16);
            Files.createDirectory(counts.resolve("docsafe-enrollment-proof-"+hex(17)));
            reject(()->ExperimentalEnrollmentRegistry.discoverExisting(counts),false);cases++;

            Path scan=Files.createDirectory(temp.resolve("scan"));
            for(int i=1;i<=512;i++)Files.write(scan.resolve("unrelated-"+i),new byte[0]);
            require(ExperimentalEnrollmentRegistry.discoverExisting(scan).isEmpty());
            Files.write(scan.resolve("unrelated-513"),new byte[0]);
            reject(()->ExperimentalEnrollmentRegistry.discoverExisting(scan),false);cases++;

            Path rootLink=temp.resolve("root-link");Files.createSymbolicLink(rootLink,known);
            reject(()->ExperimentalEnrollmentRegistry.discoverExisting(rootLink),false);cases++;

            for(int offset:new int[]{4,5,6,62}) {
                Path root=prepared(temp,"record-"+offset);byte[] newer=record();newer[offset]=(byte)(offset==4?3:2);
                Files.write(root.resolve("head.enc"),newer);reject(()->load(root),true);
                require(Arrays.equals(newer,Files.readAllBytes(root.resolve("head.enc"))));cases++;
            }
            // Both public versions retain strict algorithm/wrapper/reservation
            // binding. Generated opaque bodies do not establish authentication.
            for(int version:new int[]{1,2}) {
                Path supported=Files.createDirectory(temp.resolve("supported-"+version));byte[] opaque=record();opaque[4]=(byte)version;
                try(var registry=ExperimentalEnrollmentRegistry.open(supported,EnrollmentCompatibilityProof::sync)) {
                    var r=registry.reserve(id(1),id(2),id(3),id(4),s->{});registry.claimKeyCreation(r,s->{});
                    for(int offset:new int[]{7,23,39,63,79}) {
                        byte[] mismatch=opaque.clone();mismatch[offset]^=1;
                        reject(()->registry.publish(mismatch,()->{},s->{}),false);
                        require(!Files.exists(supported.resolve("head.enc")));cases++;
                    }
                    registry.publish(opaque,()->{},s->{});
                    byte[] other=opaque.clone();other[4]=(byte)(version==1?2:1);
                    reject(()->registry.publish(other,()->{},s->{}),false);
                    require(Arrays.equals(opaque,Files.readAllBytes(supported.resolve("head.enc"))));cases++;
                }
                try(var registry=ExperimentalEnrollmentRegistry.open(supported,EnrollmentCompatibilityProof::sync)) {
                    require(Arrays.equals(registry.load().record(),opaque));cases++;
                }
                for(int offset:new int[]{4,5,6,62})for(int invalid:new int[]{0,offset==4?3:2,255}) {
                    byte[] unknown=opaque.clone();unknown[offset]=(byte)invalid;Files.write(supported.resolve("head.enc"),unknown);
                    reject(()->load(supported),invalid>0);require(Arrays.equals(unknown,Files.readAllBytes(supported.resolve("head.enc"))));cases++;
                }
                Files.write(supported.resolve("head.enc"),opaque);load(supported);
            }
            Path reservation=prepared(temp,"reservation");Path intent=reservation.resolve("enrollment.intent");
            byte[] futureIntent=Files.readAllBytes(intent);futureIntent[7]=2;Files.write(intent,futureIntent);
            reject(()->load(reservation),true);require(Arrays.equals(futureIntent,Files.readAllBytes(intent)));cases++;

            Path generation=prepared(temp,"generation");Path marker=generation.resolve("generation.started");
            byte[] futureMarker=Files.readAllBytes(marker);futureMarker[7]=2;Files.write(marker,futureMarker);
            reject(()->load(generation),true);require(Arrays.equals(futureMarker,Files.readAllBytes(marker)));cases++;

            Path malformed=prepared(temp,"malformed");byte[] wrong=record();wrong[0]='X';wrong[4]=2;
            Files.write(malformed.resolve("head.enc"),wrong);reject(()->load(malformed),false);
            require(Arrays.equals(wrong,Files.readAllBytes(malformed.resolve("head.enc"))));cases++;

            Path longer=prepared(temp,"longer");byte[] futureLong=Arrays.copyOf(record(),224);futureLong[4]=3;
            Files.write(longer.resolve("head.enc"),futureLong);reject(()->load(longer),true);
            require(Arrays.equals(futureLong,Files.readAllBytes(longer.resolve("head.enc"))));cases++;

            Path missing=prepared(temp,"missing");Files.delete(missing.resolve("enrollment.intent"));
            reject(()->load(missing),false);require(!Files.exists(missing.resolve("enrollment.intent")));
            require(Arrays.equals(record(),Files.readAllBytes(missing.resolve("head.enc"))));cases++;
            System.out.println("PASS_ENROLLMENT_COMPATIBILITY cases="+cases);
        } finally {clean(temp);}
    }
}
