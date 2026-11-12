import android.system.ErrnoException;
import android.system.OsConstants;
import dev.docorg.docorg.share.ExperimentalShareLease;
import dev.docorg.docorg.share.ExperimentalShareReadCallback;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import java.util.function.LongSupplier;

/** Actual SDK-compiled callback with public source/Android-parent shims. */
public final class ShareReadCallbackProof {
    private static int groups;
    private interface Checked { void run()throws Exception; }
    private static void check(boolean value){if(!value)throw new AssertionError("Share callback assertion");}
    private static void denied(int code,Checked action)throws Exception {
        try{action.run();throw new AssertionError("Callback refusal missing");}
        catch(ErrnoException error){check(error.errno==code&&!error.getMessage().contains("PRIVATE-FIXTURE")&&error.getCause()==null);}
    }
    private static int pattern(long offset,byte[] bytes,int count) {
        for(int i=0;i<count;i++)bytes[i]=(byte)((offset+i)%251);return count;
    }
    private static void expected(byte[] bytes,int count,long offset) {
        for(int i=0;i<count;i++)check(bytes[i]==(byte)((offset+i)%251));
    }
    private static final class Fixture {
        final AtomicLong time=new AtomicLong();
        LongSupplier clock=time::get;
        final ExperimentalShareLease lease=new ExperimentalShareLease("1".repeat(32),200003,100,()->clock.getAsLong());
        final List<byte[]> scratch=new ArrayList<>();
        ExperimentalShareReadCallback.ReadAt source=ShareReadCallbackProof::pattern;
        final ExperimentalShareReadCallback callback;
        Fixture()throws Exception {
            lease.activateVerifiedBuffer();var reader=lease.acquire("1".repeat(32));
            callback=new ExperimentalShareReadCallback(reader,(offset,bytes,count)->{
                check(bytes.length<=65536&&count>0&&count<=bytes.length);scratch.add(bytes);
                return source.read(offset,bytes,count);
            });
        }
        void wiped(){for(byte[] bytes:scratch)check(Arrays.equals(bytes,new byte[bytes.length]));}
        void close()throws Exception {
            callback.onRelease();callback.onRelease();check(callback.isReleased()&&!callback.hasReleaseFailure());
            check(!lease.hasPendingReaders());lease.close();wiped();
        }
    }
    public static void main(String[] args)throws Exception {
        var normal=new Fixture();byte[] data=new byte[150016];Arrays.fill(data,(byte)-1);
        check(normal.callback.onGetSize()==200003&&normal.callback.onRead(17,150000,data)==150000);
        expected(data,150000,17);check(data[150000]==-1&&normal.scratch.size()==3);normal.close();groups++;

        var shortReads=new Fixture();shortReads.source=(offset,bytes,count)->pattern(offset,bytes,Math.min(count,7));
        data=new byte[300];check(shortReads.callback.onRead(11,300,data)==300);expected(data,300,11);shortReads.close();groups++;

        var eof=new Fixture();data=new byte[32];Arrays.fill(data,(byte)9);
        check(eof.callback.onRead(200000,32,data)==3);expected(data,3,200000);
        for(int i=3;i<data.length;i++)check(data[i]==0);
        check(eof.callback.onRead(Long.MAX_VALUE,32,data)==0&&eof.callback.onRead(0,0,new byte[0])==0);
        eof.close();groups++;

        var invalid=new Fixture();
        denied(OsConstants.EINVAL,()->invalid.callback.onRead(-1,1,new byte[1]));
        denied(OsConstants.EINVAL,()->invalid.callback.onRead(0,-1,new byte[1]));
        denied(OsConstants.EINVAL,()->invalid.callback.onRead(0,2,new byte[1]));
        denied(OsConstants.EINVAL,()->invalid.callback.onRead(0,1,null));invalid.close();groups++;

        for(int progress:new int[]{-1,0,2}) {
            var stuck=new Fixture();stuck.source=(offset,bytes,count)->{Arrays.fill(bytes,(byte)7);return progress;};
            byte[] output={9};denied(OsConstants.EIO,()->stuck.callback.onRead(0,1,output));
            check(output[0]==0);stuck.close();
        }
        groups++;

        for(int fault=0;fault<3;fault++) {
            var broken=new Fixture();int mode=fault;
            broken.source=(offset,bytes,count)->{
                pattern(offset,bytes,count);
                if(offset>=65536) {
                    if(mode==0)throw new IOException("PRIVATE-FIXTURE");
                    if(mode==1)throw new IllegalStateException("PRIVATE-FIXTURE");
                    throw new AssertionError("PUBLIC-FATAL-SOURCE");
                }
                return count;
            };
            byte[] output=new byte[131072];
            if(mode<2)denied(OsConstants.EIO,()->broken.callback.onRead(0,output.length,output));
            else {
                try{broken.callback.onRead(0,output.length,output);throw new IllegalStateException("Fatal source suppressed");}
                catch(AssertionError error){check("PUBLIC-FATAL-SOURCE".equals(error.getMessage()));}
            }
            check(Arrays.equals(output,new byte[output.length]));broken.close();groups++;
        }

        for(boolean expire:new boolean[]{false,true}) {
            var revoked=new Fixture();revoked.source=(offset,bytes,count)->{
                pattern(offset,bytes,count);if(expire)revoked.time.set(100);else revoked.lease.revoke();return count;
            };
            byte[] output=new byte[10];denied(OsConstants.EIO,()->revoked.callback.onRead(0,10,output));
            check(Arrays.equals(output,new byte[10]));revoked.close();groups++;
        }

        var readOnly=new Fixture();denied(OsConstants.EBADF,()->readOnly.callback.onWrite(0,1,new byte[]{1}));
        denied(OsConstants.EBADF,readOnly.callback::onFsync);check(readOnly.scratch.isEmpty());readOnly.close();groups++;

        var closed=new Fixture();closed.close();byte[] old={9,9};
        denied(OsConstants.EBADF,()->closed.callback.onRead(0,2,old));check(Arrays.equals(old,new byte[2]));
        denied(OsConstants.EBADF,closed.callback::onGetSize);groups++;

        var reentrant=new Fixture();reentrant.source=(offset,bytes,count)->{
            pattern(offset,bytes,count);reentrant.callback.onRelease();return count;
        };
        byte[] output=new byte[3];denied(OsConstants.EBADF,()->reentrant.callback.onRead(0,3,output));
        check(reentrant.callback.hasReleaseFailure()&&!reentrant.callback.isReleased()&&reentrant.lease.hasPendingReaders());
        check(Arrays.equals(output,new byte[3]));reentrant.close();groups++;

        var finalClock=new Fixture();var samples=new AtomicLong();
        finalClock.clock=()->{
            if(samples.incrementAndGet()==4)finalClock.callback.onRelease();return 0;
        };
        byte[] finalOutput=new byte[3];denied(OsConstants.EBADF,()->finalClock.callback.onRead(0,3,finalOutput));
        check(Arrays.equals(finalOutput,new byte[3]));finalClock.close();groups++;

        var sizeClock=new Fixture();var sizeRefused=new AtomicLong();
        sizeClock.source=(offset,bytes,count)->{
            sizeClock.clock=()->{sizeClock.callback.onRelease();return 0;};
            try{sizeClock.callback.onGetSize();throw new IOException("Size published after release");}
            catch(ErrnoException error){check(error.errno==OsConstants.EBADF);sizeRefused.incrementAndGet();}
            return pattern(offset,bytes,count);
        };
        byte[] sizeOutput=new byte[3];denied(OsConstants.EBADF,()->sizeClock.callback.onRead(0,3,sizeOutput));
        check(sizeRefused.get()==1&&Arrays.equals(sizeOutput,new byte[3]));sizeClock.close();groups++;

        var held=new Fixture();var entered=new CountDownLatch(1);var allow=new CountDownLatch(1);
        held.source=(offset,bytes,count)->{
            entered.countDown();
            try{if(!allow.await(5,TimeUnit.SECONDS))throw new IOException("Held fixture timeout");}
            catch(InterruptedException error){Thread.currentThread().interrupt();throw new IOException("Interrupted fixture");}
            return pattern(offset,bytes,count);
        };
        var failure=new AtomicReference<Throwable>();byte[] heldOutput=new byte[3];
        var reading=new Thread(()->{try{check(held.callback.onRead(0,3,heldOutput)==3);}catch(Throwable error){failure.set(error);}});
        reading.start();check(entered.await(5,TimeUnit.SECONDS));
        var releasing=new Thread(held.callback::onRelease);releasing.start();
        long end=System.nanoTime()+TimeUnit.SECONDS.toNanos(5);
        while(releasing.getState()!=Thread.State.BLOCKED&&System.nanoTime()<end)Thread.sleep(2);
        check(releasing.getState()==Thread.State.BLOCKED&&held.lease.hasPendingReaders());
        allow.countDown();reading.join(5000);releasing.join(5000);
        check(!reading.isAlive()&&!releasing.isAlive()&&failure.get()==null);expected(heldOutput,3,0);held.close();groups++;

        System.out.println("PASS_SHARE_READ_CALLBACK groups="+groups+" actual_provider_buffer_and_app_admission=false");
    }
}
