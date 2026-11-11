package android.system;
import java.io.*;
import java.nio.channels.FileChannel;
import java.nio.file.*;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.IdentityHashMap;
import java.util.concurrent.atomic.AtomicBoolean;
/** Real host IO; simulated Android stat/UID. Never an APK source. */
public final class Os {
 private record Open(RandomAccessFile file,FileChannel directory,Path path){}
 private static final IdentityHashMap<FileDescriptor,Open> OPEN=new IdentityHashMap<>();
 public static final AtomicBoolean FAIL_NEXT_CLOSE=new AtomicBoolean(),FAIL_SYNC_WITH_SUPPRESSED=new AtomicBoolean();
 public static volatile FileDescriptor lastDirectory;
 public static synchronized void register(FileDescriptor fd,RandomAccessFile file,Path path){OPEN.put(fd,new Open(file,null,path));}
 public static synchronized void forget(FileDescriptor fd){OPEN.remove(fd);}
 public static synchronized int count(){return OPEN.size();}
 private static synchronized Open get(FileDescriptor fd)throws IOException{Open result=OPEN.get(fd);if(result==null)throw new IOException("Unknown generated FD");return result;}
 public static FileDescriptor open(String path,int flags,int mode)throws IOException {
  Path root=Path.of(path);FileChannel channel=FileChannel.open(root,StandardOpenOption.READ);
  FileDescriptor fd=new FileDescriptor();synchronized(Os.class){OPEN.put(fd,new Open(null,channel,root));}
  lastDirectory=fd;return fd;
 }
 public static StructStat stat(String path)throws IOException {
  Path file=Path.of(path);StructStat stat=new StructStat();
  stat.st_mode=Files.isDirectory(file)?16384:32768;
  stat.st_ino=Files.readAttributes(file,BasicFileAttributes.class).fileKey().hashCode();return stat;
 }
 public static StructStat fstat(FileDescriptor fd)throws IOException {
  Open open=get(fd);StructStat stat=stat(open.path.toString());
  stat.st_size=open.file==null?0:open.file.length();return stat;
 }
 public static long lseek(FileDescriptor fd,long offset,int whence)throws IOException {
  Open open=get(fd);if(whence!=0||open.file==null)throw new IOException("Generated seek failure");open.file.seek(offset);return offset;
 }
 public static void fsync(FileDescriptor fd)throws IOException {
  if(FAIL_SYNC_WITH_SUPPRESSED.compareAndSet(true,false)) {
   IOException failure=new IOException("Generated acquire failure");failure.addSuppressed(new IOException("Generated uncertain cleanup evidence"));throw failure;
  }
  get(fd).directory.force(true);
 }
 public static void close(FileDescriptor fd)throws IOException {
  if(FAIL_NEXT_CLOSE.compareAndSet(true,false))throw new IOException("Generated uncertain directory close");
  Open open=get(fd);if(open.file!=null)open.file.close();else open.directory.close();forget(fd);
 }
}
