import dev.docorg.docorg.keys.ExperimentalWalletSelectionJournal;
import java.io.*;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** Generated opaque tags; syntax/publication only, not MAC or Android acceptance. */
public final class WalletSelectionProof {
 static int checks;
 interface Work{void run()throws Exception;}
 static void check(boolean yes){if(!yes)throw new AssertionError();checks++;}
 static void refuses(Work w)throws Exception{try{w.run();}catch(IOException expected){checks++;return;}throw new AssertionError("Expected refusal");}
 static byte[] record(int op,byte[] prior,int kind,int guards)throws Exception{
  byte[] b=new byte[1716];byte[] header={'D','S','W','S',1,1,1,0};System.arraycopy(header,0,b,0,8);
  b[8]=(byte)kind;b[9]=(byte)guards;b[19]=1;b[35]=(byte)op;
  if(prior!=null)System.arraycopy(MessageDigest.getInstance("SHA-256").digest(prior),0,b,36,32);
  b[83]=(byte)(100+op);b[99]=50;b[115]=(byte)(150+op);b[147]=2;
  for(int i=0;i<guards;i++){int at=148+96*i;b[at+15]=(byte)(i+1);b[at+31]=(byte)(i+20);b[at+63]=1;b[at+95]=2;}
  Arrays.fill(b,1684,1716,(byte)9);return b;
 }
 static Path directory(Path base)throws Exception{return Files.createTempDirectory(base,"generated-selection-").toRealPath();}
 public static void main(String[] args)throws Exception{
  if(args.length==2){
   Path root=Path.of(args[0]);String mode=args[1];byte[] a=record(1,null,1,0),b=record(2,a,2,2);
   try(var j=ExperimentalWalletSelectionJournal.open(root,p->{})){
    if(mode.startsWith("crash:")){
     j.publish(null,a,()->{},()->{},step->{});
     String phase=mode.substring(6);
     j.publish(a,b,()->{},()->{},step->{if(step.equals(phase))Runtime.getRuntime().halt(75);});
     throw new AssertionError("Crash checkpoint not reached");
    }
    check(Arrays.equals(j.load(),mode.equals("verify:new")?b:a));
    check(Arrays.equals(Files.readAllBytes(root.resolve(String.format("%032x.enc",1))),a));
    System.out.println("PASS_SELECTION_RESTART "+mode);return;
   }
  }
  Path base=Path.of(args[0]);byte[] first=record(1,null,1,0),next=record(2,first,2,2);
  for(int kind=1;kind<=3;kind++)ExperimentalWalletSelectionJournal.validate(record(kind,null,kind,kind==2?16:0));
  for(int length:new int[]{0,1715,1717})refuses(()->ExperimentalWalletSelectionJournal.validate(new byte[length]));
  for(int at:new int[]{4,5,6,7,8,9,10,11,12,20,68,84,100,116,148}){
   byte[] bad=first.clone();if(at==20)bad[35]=0;else if(at==68)bad[83]=0;else if(at==84)bad[99]=0;else if(at==100)bad[115]=0;else if(at==116)bad[147]=0;else bad[at]=(byte)255;
   refuses(()->ExperimentalWalletSelectionJournal.validate(bad));
  }
  byte[] unsorted=next.clone();unsorted[163]=3;refuses(()->ExperimentalWalletSelectionJournal.validate(unsorted));
  byte[] duplicate=next.clone();duplicate[275]=20;refuses(()->ExperimentalWalletSelectionJournal.validate(duplicate));
  Path dir=directory(base);Files.write(dir.resolve("unknown.keep"),new byte[]{42});
  try(var j=ExperimentalWalletSelectionJournal.open(dir,p->{})){
   check(j.load()==null);j.publish(null,first,()->{},()->{},s->{});check(Arrays.equals(first,j.load()));
   refuses(()->j.publish(null,next,()->{},()->{},s->{}));
   byte[] wrong=next.clone();wrong[36]^=1;refuses(()->j.publish(first,wrong,()->{},()->{},s->{}));
   refuses(()->j.publish(first,next,()->{},()->{throw new IOException("generated target refusal");},s->{}));check(Arrays.equals(first,j.load()));
   j.publish(first,next,()->{},()->{},s->{});check(Arrays.equals(next,j.load()));
   check(Arrays.equals(Files.readAllBytes(dir.resolve(String.format("%032x.enc",1))),first));
   check(Arrays.equals(Files.readAllBytes(dir.resolve(String.format("%032x.enc",2))),next));
   refuses(()->ExperimentalWalletSelectionJournal.open(dir,p->{}));
  }
  try(var j=ExperimentalWalletSelectionJournal.open(dir,p->{})){check(Arrays.equals(next,j.load()));}
  check(Files.readAllBytes(dir.resolve("unknown.keep"))[0]==42);
  for(String phase:new String[]{"object_created","object_chunk","object_synced","object_closed","object_directory_synced","head_synced","head_renamed","head_directory_synced"}){
   Path d=directory(base);
   try(var j=ExperimentalWalletSelectionJournal.open(d,p->{})){
    j.publish(null,first,()->{},()->{},s->{});
    AtomicBoolean reached=new AtomicBoolean();
    try{j.publish(first,next,()->{},()->{},s->{if(s.equals(phase)){reached.set(true);throw new IOException("generated interruption");}});}catch(IOException expected){}
    // Unknown coordinator checkpoint names are not counted as tested faults.
    check(reached.get());
    byte[] found=j.load();check(Arrays.equals(found,phase.startsWith("head_")&&!phase.equals("head_synced")?next:first));
   }
   try(var j=ExperimentalWalletSelectionJournal.open(d,p->{})){check(j.load()!=null);}
  }
  Path full=directory(base);AtomicBoolean failSync=new AtomicBoolean();
  try(var j=ExperimentalWalletSelectionJournal.open(full,p->{if(failSync.get())throw new IOException("generated no-space/sync failure");})){
   j.publish(null,first,()->{},()->{},s->{});failSync.set(true);
   refuses(()->j.publish(first,next,()->{},()->{},s->{}));check(Arrays.equals(j.load(),first));
  }
  Path corrupt=directory(base);byte[] newer=first.clone();newer[4]=2;Files.write(corrupt.resolve("head.enc"),newer);
  try(var j=ExperimentalWalletSelectionJournal.open(corrupt,p->{})){refuses(j::load);}
  check(Arrays.equals(Files.readAllBytes(corrupt.resolve("head.enc")),newer));
  Path link=base.resolve("generated-selection-symlink");Files.createSymbolicLink(link,dir);refuses(()->ExperimentalWalletSelectionJournal.open(link,p->{}));
  System.out.println("PASS_WALLET_SELECTION_HOST checks="+checks+"; callbacks/faults synthetic; no MAC/Android/power-loss claim");
 }
}
