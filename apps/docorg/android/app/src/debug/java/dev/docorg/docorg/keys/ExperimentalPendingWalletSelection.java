package dev.docorg.docorg.keys;

import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.*;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.UUID;

/** Untrusted bounded review hint only. This private journal never publishes or
 * deletes a wallet/enrollment and never authenticates the asserted head hash. */
public final class ExperimentalPendingWalletSelection implements AutoCloseable {
    public static final int RECORD_BYTES=152;
    private static final byte[] MAGIC={'D','S','W','P'};
    private final Path root;
    private final ExperimentalStorageCoordinator.Lease lease;
    private final ExperimentalStorageCoordinator.DirectorySync sync;
    private boolean closed;
    public static final class UnsupportedFormat extends IOException {
        private static final long serialVersionUID=1L;
        public UnsupportedFormat(){super("Unsupported pending selection; preserve wallets");}
    }
    private ExperimentalPendingWalletSelection(Path root, ExperimentalStorageCoordinator.Lease lease,
            ExperimentalStorageCoordinator.DirectorySync sync){this.root=root;this.lease=lease;this.sync=sync;}
    public static ExperimentalPendingWalletSelection open(Path root, ExperimentalStorageCoordinator.DirectorySync sync)throws IOException {
        return new ExperimentalPendingWalletSelection(root.toAbsolutePath().normalize(),ExperimentalStorageCoordinator.acquire(root,sync),sync);
    }
    public static void validate(byte[] bytes)throws IOException {
        if(bytes==null||bytes.length<5||!Arrays.equals(Arrays.copyOf(bytes,4),MAGIC))throw new IOException("Pending selection domain/bounds");
        if(bytes[4]!=1)throw new UnsupportedFormat();
        if(bytes.length!=RECORD_BYTES||bytes[5]<1||bytes[5]>2||bytes[6]!=0||bytes[7]!=0)throw new IOException("Pending selection canonical bounds");
        for(int[] f:new int[][]{{8,16},{24,16},{40,16},{56,32},{88,32},{120,32}}){
            int value=0;for(int i=f[0];i<f[0]+f[1];i++)value|=bytes[i];
            if(value==0)throw new IOException("Pending selection zero identity/digest");
        }
    }
    public static String locator(byte[] b)throws IOException {validate(b);StringBuilder s=new StringBuilder();for(int i=24;i<40;i++)s.append(String.format(java.util.Locale.ROOT,"%02x",b[i]&255));return s.toString();}
    public static byte[] store(byte[] b)throws IOException {validate(b);return Arrays.copyOfRange(b,40,56);}
    public static void verifyRecord(byte[] hint,byte[] record,byte[] locator,byte[] vault,byte[] keyId)throws IOException {
        validate(hint);
        if(record==null||record.length!=223||!Arrays.equals(Arrays.copyOf(record,7),new byte[]{68,83,69,82,1,1,1})||
            !Arrays.equals(Arrays.copyOfRange(record,7,23),vault)||!Arrays.equals(Arrays.copyOfRange(record,23,39),locator)||
            !Arrays.equals(Arrays.copyOfRange(record,39,55),keyId)||
            !Arrays.equals(Arrays.copyOfRange(record,55,63),new byte[]{68,83,76,82,79,79,84,1})||
            !Arrays.equals(Arrays.copyOfRange(record,63,79),vault)||!Arrays.equals(Arrays.copyOfRange(record,79,95),keyId)||
            !Arrays.equals(Arrays.copyOfRange(hint,24,40),locator))throw new IOException("Pending enrollment wrapper binding");
        try{if(!MessageDigest.isEqual(Arrays.copyOfRange(hint,56,88),MessageDigest.getInstance("SHA-256").digest(record)))throw new IOException("Pending enrollment digest differs");}
        catch(java.security.NoSuchAlgorithmException e){throw new IOException(e);}
    }
    private void check()throws IOException {if(closed)throw new IOException("Pending hint journal closed");lease.checkOwnership();}
    public byte[] load()throws IOException {
        check();Path path=root.resolve("pending-selection.bin");
        if(!Files.exists(path,LinkOption.NOFOLLOW_LINKS))return null;
        if(!Files.isRegularFile(path,LinkOption.NOFOLLOW_LINKS))throw new IOException("Pending hint file type");
        try(FileChannel input=FileChannel.open(path,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS)){
            if(input.size()!=RECORD_BYTES)throw new IOException("Pending hint file bounds");
            ByteBuffer bytes=ByteBuffer.allocate(RECORD_BYTES);
            while(bytes.hasRemaining())if(input.read(bytes)<=0)throw new IOException("Pending hint truncated");
            if(input.read(ByteBuffer.allocate(1))!=-1)throw new IOException("Pending hint trailing bytes");
            byte[] value=bytes.array();validate(value);return value;
        }
    }
    /** Only absence may be replaced. A lost ACK requires readback, never retry. */
    public void stage(byte[] expected,byte[] next,ExperimentalStorageCoordinator.ActiveSession active,
            ExperimentalStorageCoordinator.ActiveSession target,ExperimentalStorageCoordinator.Checkpoint point)throws IOException {
        check();validate(next);if(expected!=null||load()!=null)throw new IOException("Unresolved pending selection");
        byte[] proposed=next.clone();active.check();target.check();
        Path temporary=root.resolve(UUID.randomUUID().toString()+".pending");
        try(FileChannel output=FileChannel.open(temporary,StandardOpenOption.CREATE_NEW,StandardOpenOption.WRITE,LinkOption.NOFOLLOW_LINKS)){
            point.reach("pending_created");ByteBuffer bytes=ByteBuffer.wrap(proposed);
            while(bytes.hasRemaining())if(output.write(bytes)<=0)throw new IOException("Pending write nonprogressing");
            point.reach("pending_written");output.force(true);point.reach("pending_synced");
        }
        active.check();target.check();if(load()!=null)throw new IOException("Pending CAS changed");
        Files.move(temporary,root.resolve("pending-selection.bin"),StandardCopyOption.ATOMIC_MOVE);
        point.reach("pending_renamed");sync.sync(root);point.reach("pending_directory_synced");
        if(!MessageDigest.isEqual(load(),proposed))throw new IOException("Pending readback differs");
        point.reach("pending_readback");
    }
    /** Delete ONLY this exact hint pointer under the exclusive private lease. */
    public void clear(byte[] expected,ExperimentalStorageCoordinator.ActiveSession active,
            ExperimentalStorageCoordinator.Checkpoint point)throws IOException {
        check();validate(expected);byte[] current=load();
        if(current==null||!MessageDigest.isEqual(current,expected))throw new IOException("Pending clear CAS differs");
        active.check();check();Files.delete(root.resolve("pending-selection.bin"));point.reach("pending_cleared");
        sync.sync(root);point.reach("pending_clear_directory_synced");
        if(load()!=null)throw new IOException("Pending clear readback differs");
    }
    @Override public void close()throws IOException {if(!closed){lease.close();closed=true;}}
}
