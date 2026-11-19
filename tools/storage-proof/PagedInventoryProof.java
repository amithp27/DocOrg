import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** Generated actual host files; no Android channel, AEAD or migration claim. */
public final class PagedInventoryProof {
 static int cases;
 interface Work {void run() throws Exception;}
 static void check(boolean value){if(!value)throw new AssertionError();cases++;}
 static void refuses(Work work)throws Exception{try{work.run();}catch(Exception expected){cases++;return;}throw new AssertionError("Expected refusal");}
 public static void main(String[] args)throws Exception{
  Path root=Files.createTempDirectory(Path.of(args[0]),"generated-inventory-").toRealPath();
  byte[] head=new byte[129];head[0]=7;Files.write(root.resolve("head.enc"),head);
  Map<String,Long> wanted=new HashMap<>();
  for(int i=1;i<=10000;i++){
   String id=String.format("%032x",i);byte[] bytes=new byte[i%4];Arrays.fill(bytes,(byte)(i%251));
   Files.write(root.resolve(id+".enc"),bytes);wanted.put(id,(long)bytes.length);
  }
  AtomicBoolean revoked=new AtomicBoolean();
  ExperimentalStorageCoordinator.ActiveSession active=()->{if(revoked.get())throw new IOException("Generated cancellation");};
  try(ExperimentalStorageCoordinator.Lease lease=ExperimentalStorageCoordinator.acquire(root,p->{})){
   var cursor=lease.newPagedInventory(active);cursor.start(head);
   refuses(()->lease.beginObject("f".repeat(32),active,s->{}));
   Map<String,Long> actual=new HashMap<>();int pages=0;
   while(true){var page=cursor.next();check(page.rows.size()<=128);pages++;
    for(var row:page.rows){String id=(String)row.get("id");check(actual.put(id,(Long)row.get("length"))==null);}
    if(page.done)break;
   }
   check(actual.equals(wanted));check(pages==79);refuses(cursor::next);cursor.close();cursor.close();
   check(Arrays.equals(head,lease.readHead()));
   var cancelled=lease.newPagedInventory(active);cancelled.start(head);check(cancelled.next().rows.size()==128);
   revoked.set(true);refuses(cancelled::next);cancelled.close();revoked.set(false);
   var changed=lease.newPagedInventory(active);changed.start(head);byte[] altered=head.clone();altered[1]=8;
   Files.write(root.resolve("head.enc"),altered);refuses(changed::next);changed.close();Files.write(root.resolve("head.enc"),head);
   Path foreign=root.resolve("do-not-delete.pending");Files.write(foreign,new byte[]{99});
   var invalid=lease.newPagedInventory(active);invalid.start(head);
   refuses(()->{while(!invalid.next().done){}});refuses(invalid::next);invalid.close();
   check(Files.readAllBytes(foreign)[0]==99);check(Arrays.equals(head,lease.readHead()));
   Files.delete(foreign); // Exact generated fixture only.
   Path symbolic=root.resolve("f".repeat(32)+".enc");Files.createSymbolicLink(symbolic,root.resolve("head.enc"));
   var links=lease.newPagedInventory(active);links.start(head);refuses(()->{while(!links.next().done){}});links.close();Files.delete(symbolic);
  }
  Path empty=Files.createTempDirectory(Path.of(args[0]),"generated-empty-").toRealPath();
  try(var lease=ExperimentalStorageCoordinator.acquire(empty,p->{})){
   var cursor=lease.newPagedInventory(()->{});cursor.start(null);var page=cursor.next();check(page.done && page.rows.isEmpty());cursor.close();
  }
  for(boolean started:new boolean[]{false,true}){
   Path cancellation=Files.createTempDirectory(Path.of(args[0]),"generated-native-cancel-").toRealPath();
   Files.write(cancellation.resolve("head.enc"),head);
   try(var lease=ExperimentalStorageCoordinator.acquire(cancellation,p->{})){
    var cursor=lease.newPagedInventory(()->{});
    if(started)cursor.start(head);
    lease.requestCancellation();
    if(started)refuses(cursor::next);else refuses(()->cursor.start(head));
    cursor.close();check(Arrays.equals(head,lease.readHead()));
   }
  }
  Path copied=Files.createTempDirectory(Path.of(args[0]),"generated-copy-").toRealPath();
  try(var lease=ExperimentalStorageCoordinator.acquire(copied,p->{})){
   try(var target=lease.createPreservationTarget(()->{},s->{},100000)){
    for(int i=1;i<=10000;i++){
     String id=String.format("%032x",i);
     try(var writer=target.beginObject(id)) { if(i%4!=0)writer.write(new byte[i%4]);writer.finish(); }
     try(var input=target.readObject(id)){check(input.readAllBytes().length==i%4);}
    }
   }
   check(lease.readHead()==null);
   var inventory=lease.newPagedInventory(()->{});inventory.start(null);int records=0;
   while(true){var page=inventory.next();records+=page.rows.size();if(page.done)break;}
   check(records==10000);inventory.close();
  }
  System.out.println("PASS_PAGED_INVENTORY objects=10000 pages=79 checks="+cases+" native_android=NOT_RUN");
 }
}
