import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.*;
import java.nio.channels.FileChannel;
import java.nio.file.*;
import java.util.Base64;

/** Generated-only host bridge: real native leases, preservation and CAS.
 * No key material crosses this protocol. Not an Android channel admission. */
public final class PagedMigrationWorker {
 public static void main(String[] args)throws Exception{
  if(args.length!=3)throw new IllegalArgumentException("Synthetic arguments");
  Path root=Path.of(args[0]).toRealPath();boolean source=args[1].equals("source");String stop=args[2];
  ExperimentalStorageCoordinator.ActiveSession active=()->{};
  ExperimentalStorageCoordinator.Checkpoint checkpoint=step->{if(step.equals(stop))Runtime.getRuntime().halt(73);};
  try(var lease=ExperimentalStorageCoordinator.acquire(root,dir->{try(var fd=FileChannel.open(dir,StandardOpenOption.READ)){fd.force(true);}})){
   byte[] expected=source?lease.readHead():null;
   try(var pin=source?lease.pinSnapshot(expected):null){
    InputStream reader=null;ExperimentalStorageCoordinator.Lease.ObjectWrite writer=null;
    ExperimentalStorageCoordinator.Lease.PreservationTarget preservation=null;
    try{
     BufferedReader input=new BufferedReader(new InputStreamReader(System.in));System.out.println("READY");System.out.flush();
     for(String line;(line=input.readLine())!=null;){
      try{
       if(line.equals("quit"))return;
       else if(line.equals("head")){byte[] head=lease.readHead();System.out.println("HEAD "+(head==null?"-":Base64.getEncoder().encodeToString(head)));}
       else if(line.equals("list")){
        if(source){var entries=lease.preservationObjects(expected,active);System.out.println("LIST "+entries.size());for(var entry:entries)System.out.println("ITEM "+entry.objectId()+" "+entry.length());}
        else{try(var empty=lease.createPreservationTarget(active,checkpoint)){System.out.println("LIST 0");}}
        System.out.println("END");
       }else if(line.equals("preserve-begin")&&!source){preservation=lease.createPreservationTarget(active,checkpoint);System.out.println("BEGUN");}
       else if(line.equals("preserve-end")&&!source){if(preservation!=null){preservation.close();preservation=null;}System.out.println("ENDED");}
       else if(line.startsWith("open ")){
        if(reader!=null)throw new IOException("Reader already owned");String id=line.substring(5);
        reader=source?lease.readPreservationObject(id,expected,active):preservation==null?lease.readObject(id):preservation.readObject(id);System.out.println("OPEN");
       }else if(line.equals("next")){
        if(reader==null)throw new IOException("Reader missing");byte[] bytes=new byte[65536];int n=reader.read(bytes);
        if(n<0){reader.close();reader=null;System.out.println("EOF");}else if(n==0)throw new IOException("Nonprogressing read");else System.out.println("DATA "+Base64.getEncoder().encodeToString(java.util.Arrays.copyOf(bytes,n)));
       }else if(line.equals("close-reader")){if(reader!=null){reader.close();reader=null;}System.out.println("CLOSED");}
       else if(line.startsWith("begin ")&&!source){if(writer!=null)throw new IOException("Writer owned");writer=preservation==null?lease.beginObject(line.substring(6),active,checkpoint):preservation.beginObject(line.substring(6));System.out.println("BEGUN");}
       else if(line.startsWith("write ")&&!source){if(writer==null||line.length()>87400)throw new IOException("Write bounds");writer.write(Base64.getDecoder().decode(line.substring(6)));System.out.println("WRITTEN");}
       else if(line.equals("finish")&&!source){if(writer==null)throw new IOException("Writer missing");writer.finish();writer=null;System.out.println("FINISHED");}
       else if(line.equals("abort")&&!source){if(writer!=null){writer.close();writer=null;}System.out.println("ABORTED");}
       else if(line.equals("cancel")){lease.requestCancellation();System.out.println("CANCELLED");}
       else if(line.startsWith("commit ")&&!source){byte[] next=Base64.getDecoder().decode(line.substring(7));lease.commitHead(null,next,active,()->{},checkpoint);System.out.println("COMMITTED");}
       else throw new IOException("Unsupported synthetic command");
      }catch(IOException|IllegalArgumentException error){System.out.println("REJECTED");}
      System.out.flush();
     }
    }finally{try{if(reader!=null)reader.close();}finally{try{if(writer!=null)writer.close();}finally{if(preservation!=null)preservation.close();}}}
   }
  }
 }
}
