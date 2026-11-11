import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.RandomAccessFile;
import java.nio.channels.FileChannel;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Base64;

/** Host-only bounded fixture protocol. Carries opaque bytes, NEVER vault keys.
 * Not an Android channel/parser admission or a head-publication capability. */
@SuppressWarnings("try")
public final class PreservationCopyWorker {
    public static void main(String[] args) throws Exception {
        if(args.length!=3 || !(args[1].equals("source") || args[1].equals("target")))
            throw new IllegalArgumentException("Generated worker arguments");
        Path root=Path.of(args[0]).toRealPath();
        boolean source=args[1].equals("source");String stop=args[2];
        boolean[] active={true};String[] current={null};
        ExperimentalStorageCoordinator.ActiveSession scope=()->{if(!active[0])throw new IOException("Scope revoked");};
        ExperimentalStorageCoordinator.Checkpoint checkpoint=step->{
            if(step.equals(stop))Runtime.getRuntime().halt(73);
            if(stop.equals("fail-object_chunk") && step.equals("object_chunk"))throw new IOException("Generated storage fault");
            if(stop.equals("corrupt") && step.equals("object_closed")) {
                try(var file=new RandomAccessFile(root.resolve(current[0]+".enc").toFile(),"rw")) {
                    if(file.length()>0){int first=file.read();file.seek(0);file.write(first^1);}
                }
            }
        };
        try(var lease=ExperimentalStorageCoordinator.acquire(root,dir->{
            try(var fd=FileChannel.open(dir,StandardOpenOption.READ)){fd.force(true);}
        })) {
            byte[] head=source?lease.readHead():null;
            try(var pin=source?lease.pinSnapshot(head):null;
                var target=source?null:lease.createPreservationTarget(scope,checkpoint)) {
                InputStream reader=null;
                ExperimentalStorageCoordinator.Lease.ObjectWrite writer=null;
                try {
                    BufferedReader commands=new BufferedReader(new InputStreamReader(System.in));
                    System.out.println("READY");System.out.flush();
                    for(String line;(line=commands.readLine())!=null;) {
                        try {
                            if(line.equals("quit"))return;
                            if(line.equals("head") && source) {
                                System.out.println("HEAD "+Base64.getEncoder().encodeToString(lease.readHead()));
                            } else if(line.equals("headless") && !source) {
                                if(lease.readHead()!=null)throw new IOException("Unexpected destination head");
                                System.out.println("HEADLESS");
                            } else if(line.equals("list") && source) {
                                var objects=lease.preservationObjects(head,scope);
                                System.out.println("LIST "+objects.size());
                                for(var object:objects)System.out.println("ITEM "+object.objectId()+" "+object.length());
                                System.out.println("END");
                            } else if(line.startsWith("open ")) {
                                if(reader!=null)throw new IOException("Reader already owned");
                                String id=line.substring(5);
                                reader=source?lease.readPreservationObject(id,head,scope):target.readObject(id);
                                System.out.println("OPEN");
                            } else if(line.equals("next")) {
                                if(reader==null)throw new IOException("Reader missing");
                                byte[] bytes=new byte[65536];int count=reader.read(bytes);
                                if(count<0){reader.close();reader=null;System.out.println("EOF");}
                                else if(count==0)throw new IOException("Nonprogressing fixture input");
                                else System.out.println("DATA "+Base64.getEncoder().encodeToString(java.util.Arrays.copyOf(bytes,count)));
                            } else if(line.equals("close-reader")) {
                                if(reader!=null){reader.close();reader=null;}System.out.println("CLOSED");
                            } else if(line.startsWith("begin ") && !source) {
                                if(writer!=null)throw new IOException("Writer already owned");
                                current[0]=line.substring(6);writer=target.beginObject(current[0]);System.out.println("BEGUN");
                            } else if(line.startsWith("write ") && !source) {
                                if(writer==null || line.length()>87400)throw new IOException("Write fixture bounds");
                                writer.write(Base64.getDecoder().decode(line.substring(6)));System.out.println("WRITTEN");
                            } else if(line.equals("finish") && !source) {
                                if(writer==null)throw new IOException("Writer missing");
                                writer.finish();writer=null;System.out.println("FINISHED");
                            } else if(line.equals("abort") && !source) {
                                if(writer!=null){writer.close();writer=null;}System.out.println("ABORTED");
                            } else if(line.equals("cancel")) {
                                active[0]=false;lease.requestCancellation();System.out.println("CANCELLED");
                            } else throw new IOException("Unknown fixture command");
                        } catch(IOException | IllegalArgumentException failure) {
                            System.out.println("REJECTED");
                        }
                        System.out.flush();
                    }
                } finally {
                    try {if(reader!=null)reader.close();}
                    finally {if(writer!=null)writer.close();}
                }
            }
        }
    }
}
