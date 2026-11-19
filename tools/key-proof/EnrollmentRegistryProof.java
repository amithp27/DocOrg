import dev.docorg.docorg.keys.ExperimentalEnrollmentRegistry;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;
import java.util.Comparator;

/** Public generated fixtures only. Key marker simulates existence, NOT Keystore. */
public final class EnrollmentRegistryProof {
    interface Attempt { void run() throws Exception; }
    static void rejects(Attempt attempt) throws Exception {
        try {attempt.run();}catch(IOException expected){return;}
        throw new AssertionError("Expected fail-closed enrollment");
    }
    static byte[] id(int n){byte[] out=new byte[16];out[15]=(byte)n;return out;}
    static void sync(Path root)throws IOException{try(FileChannel file=FileChannel.open(root,StandardOpenOption.READ)){file.force(true);}}
    static ExperimentalEnrollmentRegistry open(Path root)throws IOException{return ExperimentalEnrollmentRegistry.open(root,EnrollmentRegistryProof::sync);}
    static byte[] record(){
        byte[] out=new byte[223];System.arraycopy(new byte[]{'D','S','E','R',1,1,1},0,out,0,7);
        System.arraycopy(id(2),0,out,7,16);System.arraycopy(id(1),0,out,23,16);System.arraycopy(id(3),0,out,39,16);
        System.arraycopy(new byte[]{'D','S','L','R','O','O','T',1},0,out,55,8);
        System.arraycopy(id(2),0,out,63,16);System.arraycopy(id(3),0,out,79,16);
        return out; // Placeholder AEAD only: Dart tests prove authentication separately.
    }
    static byte[] record(int version){byte[] out=record();out[4]=(byte)version;return out;}
    static void child(Path root,String stop,int version)throws Exception{
        ExperimentalStorageCoordinator.Checkpoint checkpoint=stage->{if(stage.equals(stop))Runtime.getRuntime().halt(73);};
        try(ExperimentalEnrollmentRegistry journal=open(root)){
            var reservation=journal.reserve(id(1),id(2),id(3),id(4),checkpoint);
            journal.claimKeyCreation(reservation,checkpoint);
            Files.write(root.getParent().resolve("key.exists"),new byte[]{7},StandardOpenOption.CREATE_NEW);
            checkpoint.reach("key_created");
            journal.publish(record(version),()->{},checkpoint);
        }
    }
    public static void main(String[] args)throws Exception{
        if(args.length==4 && args[0].equals("child")){child(Path.of(args[1]),args[2],Integer.parseInt(args[3]));return;}
        Path temp=Files.createTempDirectory("docsafe-enrollment-registry-").toRealPath();
        try{
            for(int version:new int[]{1,2})for(String stop:new String[]{"reservation_created","reservation_written","reservation_durable","generation_durable",
                    "key_created","head_synced","head_renamed","none"}){
                Path scenario=Files.createDirectory(temp.resolve("v"+version+"-"+stop));Path root=Files.createDirectory(scenario.resolve("registry"));
                Process process=new ProcessBuilder(Path.of(System.getProperty("java.home"),"bin","java").toString(),"-cp",
                    System.getProperty("java.class.path"),"EnrollmentRegistryProof","child",root.toString(),stop,Integer.toString(version)).redirectErrorStream(true).start();
                String output=new String(process.getInputStream().readAllBytes(),java.nio.charset.StandardCharsets.UTF_8);
                int exit=process.waitFor();if(exit!=(stop.equals("none")?0:73))throw new AssertionError(output);
                byte[] before=Files.readAllBytes(root.resolve("enrollment.intent"));
                try(ExperimentalEnrollmentRegistry journal=open(root)){
                    rejects(()->journal.reserve(id(5),id(6),id(7),id(8),s->{}));
                    if(stop.equals("reservation_created")){rejects(journal::load);}
                    else{
                        var state=journal.load();
                        rejects(()->journal.claimKeyCreation(state.reservation,s->{}));
                        rejects(()->journal.publish(record(),()->{},s->{}));
                        boolean published=stop.equals("head_renamed")||stop.equals("none");
                        if((state.record()!=null)!=published)throw new AssertionError("Unexpected visibility "+stop);
                        if(published && !Arrays.equals(state.record(),record(version)))throw new AssertionError("Record bytes");
                    }
                }
                if(!Arrays.equals(before,Files.readAllBytes(root.resolve("enrollment.intent"))))throw new AssertionError("Reservation mutated");
                boolean generated=stop.equals("key_created")||stop.startsWith("head_")||stop.equals("none");
                if(Files.exists(scenario.resolve("key.exists"))!=generated)throw new AssertionError("Key marker changed");
            }
            Path root=Files.createDirectory(temp.resolve("normal"));
            try(ExperimentalEnrollmentRegistry journal=open(root)){
                var reservation=journal.reserve(id(1),id(2),id(3),id(4),s->{});
                rejects(()->journal.publish(record(),()->{},s->{}));
                journal.claimKeyCreation(reservation,s->{});
                rejects(()->journal.claimKeyCreation(reservation,s->{}));
                journal.publish(record(),()->{},s->{});
                rejects(()->journal.publish(record(),()->{},s->{}));
            }
            byte[] head=Files.readAllBytes(root.resolve("head.enc"));byte[] newer=head.clone();newer[4]=3;
            Files.write(root.resolve("head.enc"),newer);
            try(ExperimentalEnrollmentRegistry journal=open(root)){rejects(journal::load);}
            if(!Arrays.equals(newer,Files.readAllBytes(root.resolve("head.enc"))))throw new AssertionError("Unsupported version reset");
            Files.write(root.resolve("head.enc"),head);Files.delete(root.resolve("generation.started"));
            try(ExperimentalEnrollmentRegistry journal=open(root)){rejects(journal::load);}
            Path partial=Files.createDirectory(temp.resolve("sync-failure"));
            try(ExperimentalEnrollmentRegistry journal=open(partial)){
                var reservation=journal.reserve(id(1),id(2),id(3),id(4),s->{});
                rejects(()->journal.claimKeyCreation(reservation,s->{if(s.equals("generation_durable"))throw new IOException("Injected failure");}));
                rejects(()->journal.publish(record(),()->{},s->{}));
                rejects(()->journal.claimKeyCreation(reservation,s->{}));
            }
            System.out.println("PASS: v1/v2 eight enrollment process-exit points each, one-use permits, missing evidence, future-version preservation and failed generation barrier. Key existence simulated; no hardware/AEAD claim.");
        }finally{try(var files=Files.walk(temp)){for(Path file:files.sorted(Comparator.reverseOrder()).toList())Files.delete(file);}}
    }
}
