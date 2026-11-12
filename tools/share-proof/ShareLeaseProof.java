import dev.docorg.docorg.share.ExperimentalShareLease;
import java.io.IOException;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;

/** Public policy fixtures only. No descriptors, keys, Android grants or app. */
public final class ShareLeaseProof {
    private static final String TOKEN="11111111111111111111111111111111";
    private static int groups;
    private interface Checked { void run()throws Exception; }
    private static void check(boolean value){if(!value)throw new AssertionError("Share policy assertion");}
    private static void refused(Checked action)throws Exception {
        try{action.run();throw new AssertionError("Share policy refusal missing");}
        catch(IOException expected){check("Shared copy unavailable".equals(expected.getMessage())&&expected.getCause()==null);}
    }
    private static void invalid(Checked action)throws Exception {
        try{action.run();throw new AssertionError("Share bounds accepted");}
        catch(IllegalArgumentException expected){check("Share lease bounds".equals(expected.getMessage()));}
    }
    private static ExperimentalShareLease lease(AtomicLong time)throws Exception {
        var lease=new ExperimentalShareLease(TOKEN,123,100,time::get);lease.activateVerifiedBuffer();return lease;
    }
    public static void main(String[] args)throws Exception {
        for(String token:new String[]{null,"../token","0".repeat(32),"A".repeat(32)})
            invalid(()->new ExperimentalShareLease(token,1,1,()->0));
        for(long length:new long[]{-1,0,ExperimentalShareLease.MAX_BYTES+1,Long.MAX_VALUE})
            invalid(()->new ExperimentalShareLease(TOKEN,length,1,()->0));
        for(long duration:new long[]{-1,0,ExperimentalShareLease.MAX_LEASE_MILLIS+1,Long.MAX_VALUE})
            invalid(()->new ExperimentalShareLease(TOKEN,1,duration,()->0));
        groups++;

        var maximum=new ExperimentalShareLease(TOKEN,ExperimentalShareLease.MAX_BYTES,
                ExperimentalShareLease.MAX_LEASE_MILLIS,()->0);
        maximum.activateVerifiedBuffer();check(maximum.size(TOKEN)==ExperimentalShareLease.MAX_BYTES);maximum.close();groups++;

        var unverified=new ExperimentalShareLease(TOKEN,1,1,()->0);
        refused(()->unverified.size(TOKEN));refused(()->unverified.acquire(TOKEN));
        unverified.activateVerifiedBuffer();refused(unverified::activateVerifiedBuffer);
        check(unverified.size(TOKEN)==1);unverified.close();groups++;

        var time=new AtomicLong(10);var scoped=lease(time);
        refused(()->scoped.size(null));refused(()->scoped.acquire("2".repeat(32)));
        check(scoped.size(TOKEN)==123);scoped.close();groups++;

        var limited=lease(time);var first=limited.acquire(TOKEN);var second=limited.acquire(TOKEN);
        refused(()->limited.acquire(TOKEN));check(first.size()==123&&second.size()==123);
        first.release();first.release();var replacement=limited.acquire(TOKEN);
        refused(first::size);second.release();replacement.release();check(!limited.hasPendingReaders());limited.close();groups++;

        var exhausted=lease(time);
        for(int n=0;n<ExperimentalShareLease.MAX_TOTAL_OPENS;n++)exhausted.acquire(TOKEN).release();
        refused(()->exhausted.acquire(TOKEN));check(exhausted.size(TOKEN)==123);exhausted.close();groups++;

        var ranges=lease(time);var reader=ranges.acquire(TOKEN);
        for(long[] range:new long[][]{{0,10,10},{120,10,3},{123,10,0},{Long.MAX_VALUE,10,0},{0,0,0},{1,Integer.MAX_VALUE,122}}) {
            var read=reader.beginRead(range[0],(int)range[1]);
            check(read.offset==range[0]&&read.count==range[2]);read.check();read.close();
        }
        var rangeReader=reader;
        refused(()->rangeReader.beginRead(-1,1));refused(()->rangeReader.beginRead(0,-1));
        reader.release();ranges.close();groups++;

        var held=lease(time);reader=held.acquire(TOKEN);var read=reader.beginRead(0,3);
        var exactReader=reader;
        refused(()->exactReader.beginRead(0,3));refused(exactReader::release);
        refused(held::close);check(held.hasPendingReaders());refused(read::check);
        read.close();check(held.hasPendingReaders());reader.release();held.close();held.close();groups++;

        var late=lease(time);reader=late.acquire(TOKEN);var earlier=reader.beginRead(0,3);earlier.close();
        var current=reader.beginRead(3,3);earlier.close();refused(earlier::check);
        refused(reader::release);current.check();current.close();reader.release();late.close();groups++;

        var expiring=lease(time);reader=expiring.acquire(TOKEN);read=reader.beginRead(0,3);
        time.set(109);read.check();time.set(110);refused(read::check);refused(()->expiring.size(TOKEN));
        refused(expiring::close);check(expiring.hasPendingReaders());read.close();reader.release();expiring.close();groups++;

        time.set(10);var rollback=lease(time);reader=rollback.acquire(TOKEN);time.set(11);reader.size();time.set(10);
        refused(reader::size);time.set(12);refused(()->rollback.acquire(TOKEN));reader.release();rollback.close();groups++;

        var brokenClock=new AtomicLong(0);
        var failing=new ExperimentalShareLease(TOKEN,1,100,()->{
            if(brokenClock.get()!=0)throw new IllegalStateException("PRIVATE-FIXTURE");return 0;
        });
        failing.activateVerifiedBuffer();reader=failing.acquire(TOKEN);brokenClock.set(1);
        refused(reader::size);reader.release();failing.close();groups++;

        for(long now:new long[]{-1,Long.MAX_VALUE}) {
            var invalidClock=new ExperimentalShareLease(TOKEN,1,1,()->now);
            refused(invalidClock::activateVerifiedBuffer);refused(()->invalidClock.acquire(TOKEN));invalidClock.close();
        }
        groups++;

        time.set(10);var revoked=lease(time);reader=revoked.acquire(TOKEN);read=reader.beginRead(0,3);
        revoked.revoke();revoked.revoke();refused(read::check);refused(()->revoked.size(TOKEN));
        refused(revoked::close);read.close();reader.release();revoked.close();refused(revoked::activateVerifiedBuffer);groups++;

        var preclosed=new ExperimentalShareLease(TOKEN,1,1,()->0);preclosed.close();
        refused(preclosed::activateVerifiedBuffer);check(!preclosed.hasPendingReaders());groups++;

        for(boolean close:new boolean[]{false,true}) {
            var ref=new AtomicReference<ExperimentalShareLease>();
            var reentrant=new ExperimentalShareLease(TOKEN,1,100,()->{
                if(close){try{ref.get().close();}catch(IOException error){throw new AssertionError(error);}}
                else ref.get().revoke();
                return 0;
            });
            ref.set(reentrant);refused(reentrant::activateVerifiedBuffer);
            refused(()->reentrant.acquire(TOKEN));check(!reentrant.hasPendingReaders());reentrant.close();
        }
        groups++;

        var liveRef=new AtomicReference<ExperimentalShareLease>();var samples=new AtomicLong();
        var duringRead=new ExperimentalShareLease(TOKEN,1,100,()->{
            if(samples.incrementAndGet()>1)liveRef.get().revoke();return 0;
        });
        liveRef.set(duringRead);duringRead.activateVerifiedBuffer();refused(()->duringRead.acquire(TOKEN));
        check(!duringRead.hasPendingReaders());duringRead.close();groups++;

        var recursiveRef=new AtomicReference<ExperimentalShareLease>();
        var recursive=new ExperimentalShareLease(TOKEN,1,100,()->{
            try{recursiveRef.get().activateVerifiedBuffer();}
            catch(IOException expected){}
            return 0;
        });
        recursiveRef.set(recursive);refused(recursive::activateVerifiedBuffer);
        refused(()->recursive.acquire(TOKEN));recursive.close();groups++;

        var fatalClock=new AtomicLong();
        var fatal=new ExperimentalShareLease(TOKEN,1,100,()->{
            if(fatalClock.get()==1)throw new AssertionError("PUBLIC-FATAL-CLOCK");return 0;
        });
        fatal.activateVerifiedBuffer();fatalClock.set(1);
        try{fatal.size(TOKEN);throw new IllegalStateException("Clock Error suppressed");}
        catch(AssertionError expected){check("PUBLIC-FATAL-CLOCK".equals(expected.getMessage()));}
        fatalClock.set(0);refused(()->fatal.acquire(TOKEN));fatal.close();groups++;

        for(boolean readCallback:new boolean[]{false,true}) {
            var ownerRef=new AtomicReference<ExperimentalShareLease.Reader>();var releaseOnClock=new AtomicLong();
            var releasedOnClock=new ExperimentalShareLease(TOKEN,1,100,()->{
                if(releaseOnClock.get()==1){
                    try{ownerRef.get().release();}catch(IOException error){throw new AssertionError(error);}
                }
                return 0;
            });
            releasedOnClock.activateVerifiedBuffer();var releasedReader=releasedOnClock.acquire(TOKEN);
            ownerRef.set(releasedReader);releaseOnClock.set(1);
            if(readCallback)refused(()->releasedReader.beginRead(0,1));else refused(releasedReader::size);
            check(!releasedOnClock.hasPendingReaders());releasedOnClock.close();
        }
        groups++;

        var holdClock=new AtomicLong();var clockEntered=new CountDownLatch(1);var clockRelease=new CountDownLatch(1);
        var independent=new ExperimentalShareLease(TOKEN,1,100,()->{
            if(holdClock.get()==1) {
                clockEntered.countDown();
                try{if(!clockRelease.await(5,TimeUnit.SECONDS))throw new IllegalStateException("Held clock timeout");}
                catch(InterruptedException error){Thread.currentThread().interrupt();throw new IllegalStateException("Held clock interrupted");}
            }
            return 0;
        });
        independent.activateVerifiedBuffer();var clockReader=independent.acquire(TOKEN);holdClock.set(1);
        var threadError=new AtomicReference<Throwable>();
        var sampling=new Thread(()->{try{refused(clockReader::size);}catch(Throwable error){threadError.set(error);}});
        sampling.start();check(clockEntered.await(5,TimeUnit.SECONDS));
        var revokedWithoutJoin=new CountDownLatch(1);
        var revoking=new Thread(()->{independent.revoke();revokedWithoutJoin.countDown();});revoking.start();
        boolean revokedPromptly=revokedWithoutJoin.await(1,TimeUnit.SECONDS);
        clockRelease.countDown();sampling.join(5000);revoking.join(5000);
        check(revokedPromptly&&!sampling.isAlive()&&!revoking.isAlive()&&threadError.get()==null);
        clockReader.release();independent.close();groups++;

        var concurrent=lease(time);
        var accepted=new ConcurrentLinkedQueue<ExperimentalShareLease.Reader>();
        var errors=new ConcurrentLinkedQueue<Throwable>();
        var ready=new CountDownLatch(20);var go=new CountDownLatch(1);var done=new CountDownLatch(20);
        for(int n=0;n<20;n++)new Thread(()->{
            ready.countDown();
            try{check(go.await(5,TimeUnit.SECONDS));accepted.add(concurrent.acquire(TOKEN));}
            catch(IOException expected){}
            catch(Throwable error){errors.add(error);}
            finally{done.countDown();}
        }).start();
        check(ready.await(5,TimeUnit.SECONDS));go.countDown();check(done.await(5,TimeUnit.SECONDS));
        check(errors.isEmpty()&&accepted.size()==2&&concurrent.hasPendingReaders());
        for(var owner:accepted)owner.release();concurrent.close();groups++;

        System.out.println("PASS_SHARE_LEASE_POLICY groups="+groups+" provider_and_app_admission=false");
    }
}
