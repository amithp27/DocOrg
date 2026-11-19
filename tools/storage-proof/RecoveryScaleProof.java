import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.atomic.*;

/** Actual generated host files; verifyCommitted is a synthetic trust callback. */
public final class RecoveryScaleProof {
 static int checks;
 interface Work{void run()throws Exception;}
 static void check(boolean ok){if(!ok)throw new AssertionError();checks++;}
 static void refuses(Work work)throws Exception{try{work.run();}catch(Exception expected){checks++;return;}throw new AssertionError("Expected refusal");}
 static void originals(Path root,byte[] head)throws Exception{
  check(Arrays.equals(Files.readAllBytes(root.resolve("head.enc")),head));
  for(int i=1;i<=10000;i++)check(Arrays.equals(Files.readAllBytes(root.resolve(String.format("%032x.enc",i))),new byte[]{(byte)i}));
 }
 public static void main(String[] args)throws Exception{
  Path root=Files.createTempDirectory(Path.of(args[0]),"generated-recovery-scale-").toRealPath();
  byte[] head=new byte[129];head[0]=2;Files.write(root.resolve("head.enc"),head);
  for(int i=1;i<=10000;i++)Files.write(root.resolve(String.format("%032x.enc",i)),new byte[]{(byte)i});
  Path pending=root.resolve("a".repeat(32)+".pending"),stage=root.resolve("b".repeat(32)+".stage");
  Files.write(pending,new byte[]{1});Files.write(stage,new byte[]{2});
  AtomicBoolean failSync=new AtomicBoolean();
  try(var lease=ExperimentalStorageCoordinator.acquire(root,p->{if(failSync.get())throw new IOException("Generated sync refusal");})){
   refuses(()->lease.recoverTemporary(()->{throw new IOException("Generated unverified state");}));
   check(Files.exists(pending)&&Files.exists(stage));
   check(lease.recoverTemporary(()->{})==2);check(!Files.exists(pending)&&!Files.exists(stage));originals(root,head);
   check(lease.recoverTemporary(()->{})==0);
   for(int i=0;i<4097;i++)Files.write(root.resolve(String.format("%032x.pending",20000+i)),new byte[0]);
   refuses(()->lease.recoverTemporary(()->{}));
   for(int i=0;i<4097;i++)check(Files.exists(root.resolve(String.format("%032x.pending",20000+i))));
   // Exact generated test artifacts only, after proving the all-before-delete guard.
   for(int i=0;i<4097;i++)Files.delete(root.resolve(String.format("%032x.pending",20000+i)));
   Path symlink=root.resolve("c".repeat(32)+".pending");Files.createSymbolicLink(symlink,root.resolve("head.enc"));
   refuses(()->lease.recoverTemporary(()->{}));check(Files.isSymbolicLink(symlink));Files.delete(symlink);
   Files.write(pending,new byte[]{1});failSync.set(true);refuses(()->lease.recoverTemporary(()->{}));
   check(!Files.exists(pending));originals(root,head);failSync.set(false);
  }
  for(boolean inProof:new boolean[]{false,true}){
   Path cancelled=Files.createTempDirectory(Path.of(args[0]),"generated-cancel-").toRealPath();
   Files.write(cancelled.resolve("head.enc"),head);Path temp=cancelled.resolve("a".repeat(32)+".pending");Files.write(temp,new byte[]{1});
   try(var lease=ExperimentalStorageCoordinator.acquire(cancelled,p->{})){
    AtomicInteger proofs=new AtomicInteger();if(!inProof)lease.requestCancellation();
    refuses(()->lease.recoverTemporary(()->{proofs.incrementAndGet();lease.requestCancellation();}));
    check(proofs.get()==(inProof?1:0));check(Files.exists(temp));check(Arrays.equals(head,lease.readHead()));
   }
  }
  System.out.println("PASS_RECOVERY_SCALE objects=10000 checks="+checks+" platform=HOST proof_callback=SIMULATED");
 }
}
