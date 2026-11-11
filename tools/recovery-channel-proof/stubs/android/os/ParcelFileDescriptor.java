package android.os;
import android.system.Os;
import java.io.*;
import java.nio.file.Path;
import java.util.concurrent.atomic.AtomicBoolean;
public final class ParcelFileDescriptor implements AutoCloseable {
 private final RandomAccessFile file;private final FileDescriptor fd;
 private final AtomicBoolean closed=new AtomicBoolean();public volatile boolean failClose;
 public ParcelFileDescriptor(Path path,String mode)throws IOException {
  file=new RandomAccessFile(path.toFile(),mode);fd=file.getFD();Os.register(fd,file,path);
 }
 public FileDescriptor getFileDescriptor(){return fd;}
 public void close()throws IOException {
  if(failClose)throw new IOException("Generated uncertain descriptor close");
  if(closed.compareAndSet(false,true)){file.close();Os.forget(fd);}
 }
 public static final class AutoCloseOutputStream extends FileOutputStream {
  private final ParcelFileDescriptor owner;
  public AutoCloseOutputStream(ParcelFileDescriptor owner){super(owner.fd);this.owner=owner;}
  public void close()throws IOException{owner.close();}
 }
 public static final class AutoCloseInputStream extends FileInputStream {
  private final ParcelFileDescriptor owner;
  public AutoCloseInputStream(ParcelFileDescriptor owner){super(owner.fd);this.owner=owner;}
  public void close()throws IOException{owner.close();}
 }
}
