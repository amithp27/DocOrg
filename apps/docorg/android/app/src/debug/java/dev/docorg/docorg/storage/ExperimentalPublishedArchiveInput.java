package dev.docorg.docorg.storage;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.util.Arrays;
import java.util.Objects;
import java.util.concurrent.atomic.AtomicBoolean;

/** Read-only previously published private CIPHERTEXT archive. Caller acquires
 * and retains the exact directory lease BEFORE constructing/registering this
 * owner, then invokes begin on its worker. Constructor performs no IO. Native
 * adapter must validate private root/store/authenticated generation. No keys,
 * arbitrary caller paths, mutation, deletion or filename-based repair API.
 */
public final class ExperimentalPublishedArchiveInput implements AutoCloseable {
    private final Path root,file;
    private final long expectedBytes;
    private final ExperimentalStorageCoordinator.Lease lease;
    private final ExperimentalStorageCoordinator.ActiveSession scope;
    private final Object io=new Object();
    private final AtomicBoolean revoked=new AtomicBoolean();
    private volatile FileChannel reader;
    private Object identity;
    private long readBytes;
    private boolean attempted,complete,closed;
    public ExperimentalPublishedArchiveInput(Path root,String archive,long expectedBytes,
            ExperimentalStorageCoordinator.Lease lease,ExperimentalStorageCoordinator.ActiveSession scope) {
        if(archive==null||!archive.matches("[0-9a-f]{32}")||archive.matches("0{32}")||
            expectedBytes<1||expectedBytes>ExperimentalEncryptedArchiveFile.MAX_BYTES)
            throw new IllegalArgumentException("Published archive context bounds");
        this.root=Objects.requireNonNull(root).toAbsolutePath().normalize();
        this.file=this.root.resolve(archive+".dsafe");this.expectedBytes=expectedBytes;
        this.lease=Objects.requireNonNull(lease);this.scope=Objects.requireNonNull(scope);
    }
    private BasicFileAttributes attributes()throws IOException {
        BasicFileAttributes attrs=Files.readAttributes(file,BasicFileAttributes.class,LinkOption.NOFOLLOW_LINKS);
        if(!attrs.isRegularFile()||attrs.fileKey()==null||attrs.size()!=expectedBytes)
            throw new IOException("Published archive identity/size unavailable");
        return attrs;
    }
    private void active()throws IOException {
        if(revoked.get()||closed)throw new IOException("Published archive input revoked");
        lease.checkOwnership();scope.check();
        if(!root.equals(root.toRealPath()))throw new IOException("Published archive root aliased");
        if(identity!=null&&!identity.equals(attributes().fileKey()))throw new IOException("Published archive replaced");
        if(revoked.get())throw new IOException("Published archive input revoked");
    }
    public void begin()throws IOException {
        synchronized(io) {
            active();if(attempted)throw new IOException("Published input already started");attempted=true;
            identity=attributes().fileKey();
            reader=FileChannel.open(file,StandardOpenOption.READ,LinkOption.NOFOLLOW_LINKS);
            active();if(reader.size()!=expectedBytes)throw new IOException("Published archive changed on open");
        }
    }
    /** null only after exact EOF and joined reader close. Source is never deleted. */
    public byte[] read()throws IOException {
        synchronized(io) {
            active();if(complete)return null;
            FileChannel channel=reader;if(channel==null)throw new IOException("Published input unavailable");
            byte[] bytes=new byte[ExperimentalEncryptedArchiveFile.CHUNK_BYTES];
            int count=channel.read(ByteBuffer.wrap(bytes));active();
            if(count<0) {
                if(readBytes!=expectedBytes||channel.size()!=expectedBytes)throw new IOException("Published archive EOF mismatch");
                channel.close();reader=null;complete=true;return null;
            }
            if(count<1||readBytes+count>expectedBytes)throw new IOException("Published archive read bounds");
            readBytes+=count;return Arrays.copyOf(bytes,count);
        }
    }
    public void interrupt()throws IOException {
        revoked.set(true);IOException failure=null;
        FileChannel channel=reader;
        try{if(channel!=null)channel.close();}catch(IOException error){failure=error;}
        synchronized(io) {
            try{if(reader!=null){reader.close();reader=null;}}catch(IOException error){failure=failure==null?error:failure;}
        }
        if(failure!=null)throw failure;
    }
    @Override public void close()throws IOException {
        interrupt();
        synchronized(io) {
            if(closed)return;
            lease.close();closed=true;
        }
    }
}
