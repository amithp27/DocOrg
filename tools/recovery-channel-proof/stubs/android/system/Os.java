package android.system;
import java.io.FileDescriptor;
import java.io.IOException;
import java.io.RandomAccessFile;
import java.nio.file.Path;
import java.nio.file.Files;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.IdentityHashMap;
/** Real host regular files/stat/seek; not Android provider/fsync admission. */
public final class Os {
 private record Open(RandomAccessFile file,Path path){}
 private static final IdentityHashMap<FileDescriptor,Open> OPEN=new IdentityHashMap<>();
 public static synchronized void register(FileDescriptor fd,RandomAccessFile file,Path path){OPEN.put(fd,new Open(file,path));}
 public static synchronized void forget(FileDescriptor fd){OPEN.remove(fd);}
 public static synchronized int count(){return OPEN.size();}
 private static synchronized Open get(FileDescriptor fd)throws IOException{Open open=OPEN.get(fd);if(open==null)throw new IOException("Unknown generated FD");return open;}
 public static StructStat fstat(FileDescriptor fd)throws IOException {
  Open open=get(fd);StructStat stat=new StructStat();stat.st_size=open.file.length();
  stat.st_ino=Files.readAttributes(open.path,BasicFileAttributes.class).fileKey().hashCode();return stat;
 }
 public static long lseek(FileDescriptor fd,long offset,int whence)throws IOException {if(whence!=0)throw new IOException();get(fd).file.seek(offset);return offset;}
}
