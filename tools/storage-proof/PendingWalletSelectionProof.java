import dev.docorg.docorg.keys.ExperimentalPendingWalletSelection;
import java.io.*;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** Actual host files, generated hint bytes; not authentication or power-loss proof. */
public final class PendingWalletSelectionProof {
 static int checks;
 interface Work {void run()throws Exception;}
 static void check(boolean b){if(!b)throw new AssertionError();checks++;}
 static void refuses(Work w)throws Exception {try{w.run();}catch(IOException expected){checks++;return;}throw new AssertionError("Expected refusal");}
 public static byte[] enrollment(){
  byte[] b=new byte[223];System.arraycopy(new byte[]{68,83,69,82,1,1,1},0,b,0,7);
  b[22]=3;b[38]=2;b[54]=5;System.arraycopy(new byte[]{68,83,76,82,79,79,84,1},0,b,55,8);b[78]=3;b[94]=5;return b;
 }
 public static byte[] record(int op)throws Exception {
  byte[] b=new byte[152];System.arraycopy(new byte[]{68,83,87,80,1,2,0,0},0,b,0,8);b[23]=(byte)op;b[39]=2;b[55]=4;
  System.arraycopy(MessageDigest.getInstance("SHA-256").digest(enrollment()),0,b,56,32);b[119]=7;
  System.arraycopy(MessageDigest.getInstance("SHA-256").digest(new byte[0]),0,b,120,32);return b;
 }
 static Path directory(Path base)throws Exception{return Files.createTempDirectory(base,"pending-").toRealPath();}
 public static void main(String[] args)throws Exception {
  Path base=Path.of(args[0]);byte[] a=record(1),b=record(2);
  if(args.length==2){
   try(var j=ExperimentalPendingWalletSelection.open(base,p->{})){
    if(args[1].startsWith("crash:")) {String step=args[1].substring(6);j.stage(null,a,()->{},()->{},at->{if(at.equals(step))Runtime.getRuntime().halt(75);});throw new AssertionError();}
    check(Arrays.equals(j.load(),args[1].equals("verify:new")?a:null));
    check(Files.readAllBytes(base.resolve("source.keep"))[0]==42);
    System.out.println("PASS_PENDING_RESTART "+args[1]);return;
   }
  }
  ExperimentalPendingWalletSelection.validate(a);
  byte[] locator=new byte[16],vault=new byte[16],key=new byte[16];locator[15]=2;vault[15]=3;key[15]=5;
  ExperimentalPendingWalletSelection.verifyRecord(a,enrollment(),locator,vault,key);
  byte[] bad=enrollment();bad[55]^=1;refuses(()->ExperimentalPendingWalletSelection.verifyRecord(a,bad,locator,vault,key));
  for(int at:new int[]{0,4,5,6,7}){byte[] wrong=a.clone();wrong[at]=(byte)255;refuses(()->ExperimentalPendingWalletSelection.validate(wrong));}
  for(int[] field:new int[][]{{8,24},{24,40},{40,56},{56,88},{88,120},{120,152}}){byte[] wrong=a.clone();Arrays.fill(wrong,field[0],field[1],(byte)0);refuses(()->ExperimentalPendingWalletSelection.validate(wrong));}
  Path root=directory(base);Files.write(root.resolve("source.keep"),new byte[]{42});
  try(var j=ExperimentalPendingWalletSelection.open(root,p->{})){
   check(j.load()==null);j.stage(null,a,()->{},()->{},s->{});check(Arrays.equals(j.load(),a));
   refuses(()->j.stage(null,b,()->{},()->{},s->{}));refuses(()->j.stage(a,b,()->{},()->{},s->{}));
   refuses(()->j.clear(b,()->{},s->{}));check(Arrays.equals(j.load(),a));
   j.clear(a,()->{},s->{});check(j.load()==null);refuses(()->j.clear(a,()->{},s->{}));
   check(Files.readAllBytes(root.resolve("source.keep"))[0]==42);
  }
  for(String phase:new String[]{"pending_created","pending_written","pending_synced","pending_renamed","pending_directory_synced","pending_readback"}){
   Path dir=directory(base);AtomicBoolean reached=new AtomicBoolean();
   try(var j=ExperimentalPendingWalletSelection.open(dir,p->{})){
    refuses(()->j.stage(null,a,()->{},()->{},s->{if(s.equals(phase)){reached.set(true);throw new IOException("generated fault");}}));
    check(reached.get());boolean after=phase.equals("pending_renamed")||phase.equals("pending_directory_synced")||phase.equals("pending_readback");
    check(Arrays.equals(j.load(),after?a:null));
   }
  }
  for(String phase:new String[]{"pending_cleared","pending_clear_directory_synced"}){
   Path dir=directory(base);AtomicBoolean reached=new AtomicBoolean();
   try(var j=ExperimentalPendingWalletSelection.open(dir,p->{})){
    j.stage(null,a,()->{},()->{},s->{});
    refuses(()->j.clear(a,()->{},s->{if(s.equals(phase)){reached.set(true);throw new IOException("clear fault");}}));
    check(reached.get()&&j.load()==null);
   }
  }
  Path future=directory(base);byte[] newer=a.clone();newer[4]=2;Files.write(future.resolve("pending-selection.bin"),newer);
  try(var j=ExperimentalPendingWalletSelection.open(future,p->{})){refuses(j::load);refuses(()->j.stage(null,a,()->{},()->{},s->{}));refuses(()->j.clear(a,()->{},s->{}));}
  check(Arrays.equals(Files.readAllBytes(future.resolve("pending-selection.bin")),newer));
  Path link=base.resolve("pending-symlink");Files.createSymbolicLink(link,root);refuses(()->ExperimentalPendingWalletSelection.open(link,p->{}));
  System.out.println("PASS_PENDING_SELECTION_HOST checks="+checks+" auth=NOT_RUN power_loss=NOT_RUN");
 }
}
