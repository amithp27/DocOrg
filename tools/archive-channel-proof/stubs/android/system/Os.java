package android.system;
import java.io.FileDescriptor;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.IdentityHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
/** Host shim: real Mac file/directory force/close, fake Android stat/UID.
 * No Android permission/durability proof is implied by this substitute.
 */
public final class Os {
    private static final IdentityHashMap<FileDescriptor,FileChannel> OPEN=new IdentityHashMap<>();
    public static final AtomicBoolean BLOCK_NEXT_SYNC=new AtomicBoolean(),FAIL_NEXT_CLOSE=new AtomicBoolean();
    public static volatile CountDownLatch syncEntered=new CountDownLatch(0),allowSync=new CountDownLatch(0);
    public static FileDescriptor open(String path,int flags,int mode)throws IOException{
        FileChannel channel=FileChannel.open(Path.of(path),StandardOpenOption.READ);
        FileDescriptor fd=new FileDescriptor();synchronized(OPEN){OPEN.put(fd,channel);}return fd;
    }
    public static StructStat stat(String ignored){return new StructStat();}
    public static StructStat fstat(FileDescriptor fd)throws IOException{channel(fd);return new StructStat();}
    private static FileChannel channel(FileDescriptor fd)throws IOException{
        synchronized(OPEN){FileChannel result=OPEN.get(fd);if(result==null)throw new IOException("Unknown generated descriptor");return result;}
    }
    public static void fsync(FileDescriptor fd)throws IOException{
        if(BLOCK_NEXT_SYNC.compareAndSet(true,false)){
            syncEntered.countDown();
            try{if(!allowSync.await(5,TimeUnit.SECONDS))throw new IOException("Generated sync barrier timeout");}
            catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException(error);}
        }
        channel(fd).force(true);
    }
    public static void close(FileDescriptor fd)throws IOException{
        if(FAIL_NEXT_CLOSE.compareAndSet(true,false))throw new IOException("Generated unjoined directory close");
        FileChannel channel=channel(fd);channel.close();synchronized(OPEN){OPEN.remove(fd);}
    }
    public static int openCount(){synchronized(OPEN){return OPEN.size();}}
}
