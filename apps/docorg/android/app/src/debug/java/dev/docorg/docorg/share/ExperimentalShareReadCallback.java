package dev.docorg.docorg.share;

import android.annotation.TargetApi;
import android.os.ProxyFileDescriptorCallback;
import android.system.ErrnoException;
import android.system.OsConstants;
import java.io.IOException;
import java.util.Arrays;
import java.util.Objects;

/** Read-only proxy callback candidate. No URI/provider/grant/publication API.
 * Parent must reserve the policy Reader before allocating a proxy, retain this
 * callback through late onRelease, and reconcile failed platform ownership.
 * Synchronized release joins callback IO; it cannot bound a blocked source.
 */
@TargetApi(26)
public final class ExperimentalShareReadCallback extends ProxyFileDescriptorCallback {
    @FunctionalInterface public interface ReadAt {
        /** Borrow scratch until return; return1..count bytes or throw. */
        int read(long offset,byte[] scratch,int count)throws IOException;
    }
    private final ExperimentalShareLease.Reader reader;
    private final ReadAt source;
    private boolean released,releasing,releaseFailed;
    public ExperimentalShareReadCallback(ExperimentalShareLease.Reader reader,ReadAt source) {
        this.reader=Objects.requireNonNull(reader);this.source=Objects.requireNonNull(source);
    }
    private ErrnoException failure(int code){return new ErrnoException("Shared copy unavailable",code);}
    @Override public synchronized long onGetSize()throws ErrnoException {
        if(released||releasing)throw failure(OsConstants.EBADF);
        try {
            long size=reader.size();
            if(released||releasing)throw failure(OsConstants.EBADF);
            return size;
        }catch(IOException error){throw failure(OsConstants.EBADF);}
    }
    @Override public synchronized int onRead(long offset,int requested,byte[] data)throws ErrnoException {
        if(data==null||offset<0||requested<0||requested>data.length||requested>ExperimentalShareLease.MAX_BYTES)
            throw failure(OsConstants.EINVAL);
        Arrays.fill(data,0,requested,(byte)0);
        ExperimentalShareLease.Read permit=null;
        byte[] scratch=null;
        boolean completed=false;
        try {
            if(released||releasing)throw failure(OsConstants.EBADF);
            permit=reader.beginRead(offset,requested);
            int count=permit.count,done=0;
            scratch=new byte[Math.min(65536,count)];
            while(done<count) {
                permit.check();
                int wanted=Math.min(scratch.length,count-done);
                int got=source.read(offset+done,scratch,wanted);
                if(got<1||got>wanted)throw failure(OsConstants.EIO);
                if(released||releasing)throw failure(OsConstants.EBADF);
                permit.check();
                System.arraycopy(scratch,0,data,done,got);done+=got;
                Arrays.fill(scratch,(byte)0);
            }
            if(released||releasing)throw failure(OsConstants.EBADF);
            permit.check();
            if(released||releasing)throw failure(OsConstants.EBADF);
            completed=true;return count;
        }catch(IOException|RuntimeException error){throw failure(OsConstants.EIO);}
        finally {
            if(scratch!=null)Arrays.fill(scratch,(byte)0);
            if(!completed)Arrays.fill(data,0,requested,(byte)0);
            if(permit!=null)permit.close();
        }
    }
    @Override public synchronized int onWrite(long offset,int size,byte[] data)throws ErrnoException {
        throw failure(OsConstants.EBADF);
    }
    @Override public synchronized void onFsync()throws ErrnoException {
        throw failure(OsConstants.EBADF);
    }
    /** Android calls this after closing the proxy. This only acknowledges the
     * policy reader, not parent buffer/grant/worker cleanup or recipient use. */
    @Override public synchronized void onRelease() {
        if(released)return;
        releasing=true;
        try{reader.release();released=true;releaseFailed=false;}
        catch(IOException error){releaseFailed=true;}
    }
    public synchronized boolean isReleased(){return released;}
    public synchronized boolean hasReleaseFailure(){return releaseFailed;}
}
