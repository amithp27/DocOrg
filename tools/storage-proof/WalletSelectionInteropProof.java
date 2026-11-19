import java.nio.file.*;
import java.util.*;
import dev.docorg.docorg.keys.ExperimentalWalletSelectionJournal;
/** Reads real Dart MAC-bearing public fixture bytes; native checks syntax only. */
public final class WalletSelectionInteropProof {
 public static void main(String[] args)throws Exception{
  Path root=Path.of(args[0]);int kind=0;byte[] previous=null;
  Path journal=Files.createDirectory(root.resolve("dart-selected-journal"));
  try(var selected=ExperimentalWalletSelectionJournal.open(journal,p->{})){
  for(String name:new String[]{"create","migrate","restore"}){
   byte[] b=Files.readAllBytes(root.resolve(name+".bin"));
   ExperimentalWalletSelectionJournal.validate(b);
   kind++;
   if(b.length!=1716||b[8]!=kind||b[9]!=(kind==1?0:16)||b[19]!=1||b[35]!=kind||b[83]!=101||b[99]!=50||(b[115]&255)!=151||b[147]!=2)
    throw new AssertionError("Dart/native fixed fields differ");
   if(kind!=1){for(int i=0;i<16;i++)if(b[148+96*i+15]!=i+1||b[148+96*i+31]!=i+21)throw new AssertionError("Dart/native guard offset differs");}
   if(Arrays.equals(Arrays.copyOfRange(b,1684,1716),new byte[32]))throw new AssertionError("Missing generated MAC");
   selected.publish(previous,b,()->{},()->{},s->{});
   if(!Arrays.equals(selected.load(),b))throw new AssertionError("Dart/native selection publication differs");
   previous=b;
  }
  }
  try(var selected=ExperimentalWalletSelectionJournal.open(journal,p->{})){
   if(!Arrays.equals(selected.load(),previous))throw new AssertionError("Dart/native selection reopen differs");
  }
  System.out.println("PASS_DART_JAVA_SELECTION_INTEROP kinds=3; native syntax only");
 }
}
