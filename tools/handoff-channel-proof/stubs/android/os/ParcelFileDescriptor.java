package android.os;
import android.system.Os;
import java.io.*;
import java.nio.file.Path;
import java.util.concurrent.atomic.AtomicBoolean;
public final class ParcelFileDescriptor implements AutoCloseable {
 public static final AtomicBoolean HOLD_WRITE=new AtomicBoolean();
 public static volatile java.util.concurrent.CountDownLatch writeEntered=new java.util.concurrent.CountDownLatch(0),allowWrite=new java.util.concurrent.CountDownLatch(0);
 public static final AtomicBoolean HOLD_READ=new AtomicBoolean();
 public static volatile java.util.concurrent.CountDownLatch readEntered=new java.util.concurrent.CountDownLatch(0),allowRead=new java.util.concurrent.CountDownLatch(0);
 public static volatile byte[] readBuffer;
 public final java.util.concurrent.CountDownLatch closedSignal=new java.util.concurrent.CountDownLatch(1);
 private final RandomAccessFile file;private final FileDescriptor fd;
 private final AtomicBoolean closed=new AtomicBoolean();public volatile boolean failClose;
 public ParcelFileDescriptor(Path path,String mode)throws IOException {
  file=new RandomAccessFile(path.toFile(),mode);fd=file.getFD();Os.register(fd,file,path);
 }
 public FileDescriptor getFileDescriptor(){return fd;}
 public void close()throws IOException {
  if(failClose)throw new IOException("Generated uncertain descriptor close");
  if(closed.compareAndSet(false,true)){file.close();Os.forget(fd);closedSignal.countDown();}
 }
 public static final class AutoCloseOutputStream extends FileOutputStream {
  private final ParcelFileDescriptor owner;
  public AutoCloseOutputStream(ParcelFileDescriptor owner){super(owner.fd);this.owner=owner;}
  public void write(byte[] bytes)throws IOException {
   if(HOLD_WRITE.compareAndSet(true,false)) {
    writeEntered.countDown();
    try{if(!allowWrite.await(5,java.util.concurrent.TimeUnit.SECONDS))throw new IOException("Generated held-write timeout");}
    catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException(error);}
   }
   super.write(bytes);
  }
  public void close()throws IOException{owner.close();}
 }
 public static final class AutoCloseInputStream extends FileInputStream {
  private final ParcelFileDescriptor owner;
  public AutoCloseInputStream(ParcelFileDescriptor owner){super(owner.fd);this.owner=owner;}
  public int read(byte[] bytes,int offset,int length)throws IOException {
   int count=super.read(bytes,offset,length);
   if(HOLD_READ.compareAndSet(true,false)) {
    readBuffer=bytes;readEntered.countDown();
    try{if(!allowRead.await(5,java.util.concurrent.TimeUnit.SECONDS))throw new IOException("Generated held-read timeout");}
    catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException(error);}
   }
   return count;
  }
  public void close()throws IOException{owner.close();}
 }
}
