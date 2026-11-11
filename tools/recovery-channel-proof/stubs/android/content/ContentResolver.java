package android.content;
import android.net.Uri;
import android.os.CancellationSignal;
import android.os.ParcelFileDescriptor;
import java.nio.file.Path;
import java.io.IOException;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
public final class ContentResolver {
 public final java.util.List<String> modes=new java.util.concurrent.CopyOnWriteArrayList<>();
 public volatile Path path;public volatile boolean holdOpen,failClose,opened;
 public final java.util.Map<String,Path> paths=new java.util.concurrent.ConcurrentHashMap<>();
 public volatile CountDownLatch entered=new CountDownLatch(0),release=new CountDownLatch(0);
 public volatile CancellationSignal signal;public volatile ParcelFileDescriptor descriptor;
 public ParcelFileDescriptor openFileDescriptor(Uri uri,String mode,CancellationSignal signal)throws IOException {
  this.signal=signal;modes.add(mode);signal.throwIfCanceled();
  ParcelFileDescriptor result=new ParcelFileDescriptor(paths.getOrDefault(uri.toString(),path),mode);result.failClose=failClose;descriptor=result;opened=true;
  if(holdOpen){entered.countDown();try{if(!release.await(5,TimeUnit.SECONDS))throw new IOException("Generated held-open timeout");}
   catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException(error);}}
  return result; // Intentionally late return after cancellation exercises actual bridge ownership.
 }
}
