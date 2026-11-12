package dev.docsafe.indexworkerprobe;

import android.app.Activity;
import android.content.Context;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.ParcelFileDescriptor;
import android.os.ProxyFileDescriptorCallback;
import android.os.SystemClock;
import android.os.storage.StorageManager;
import android.system.ErrnoException;
import android.system.Os;
import android.system.OsConstants;
import android.util.Log;
import android.widget.TextView;
import dev.docorg.docorg.share.ExperimentalShareLease;
import dev.docorg.docorg.share.ExperimentalShareReadCallback;
import dev.docorg.docorg.view.ExperimentalPrivateViewBuffer;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import org.json.JSONObject;

/** Public generated memfd/proxy API experiment. No provider, grants, document,
 * vault key or hardware-authentication bypass. Activity is only an observer. */
public final class ShareProbeActivity extends Activity {
    private static Run retained;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        TextView text=new TextView(this);text.setText("Generated sealed-buffer/proxy test. No documents or keys.");setContentView(text);
        String nonce=getIntent().getStringExtra("run_nonce");
        if(nonce==null||!nonce.matches("[0-9a-f]{32}"))return;
        if(retained==null){retained=new Run(getApplicationContext(),nonce);retained.start();}
    }
    private static final class Run {
        final Context context;
        final String nonce;
        final Object lock=new Object();
        final Handler timer=new Handler(Looper.getMainLooper());
        final HandlerThread callbacks=new HandlerThread("DocSafe generated proxy callbacks");
        volatile Fixture current;
        Handler handler;
        boolean expired,finished;
        int groups,assertions;
        String status="RUNNING",phase="initial",failure="";
        Run(Context context,String nonce){this.context=context;this.nonce=nonce;}
        final Runnable watchdog=()->{synchronized(lock){if(!finished)expired=true;}};
        void start(){timer.postDelayed(watchdog,45000);new Thread(this::execute,"DocSafe generated proxy director").start();}
        void check(boolean value){synchronized(lock){assertions++;if(expired||!value)throw new IllegalStateException("Public fixture assertion");}}
        void pattern(byte[] bytes,int count,long offset){for(int i=0;i<count;i++)bytes[i]=(byte)((offset+i)%251);}
        void expected(byte[] bytes,int count,long offset){
            boolean equal=true;for(int i=0;i<count;i++)equal&=bytes[i]==(byte)((offset+i)%251);check(equal);
        }
        private final class Fixture {
            final List<Proxy> proxies=new ArrayList<>();
            final AtomicInteger sourceReads=new AtomicInteger();
            ExperimentalPrivateViewBuffer buffer;
            ExperimentalShareLease lease;
            boolean failedCleanup,bufferRequested,bufferReleased,closed;
            void prepare(int length,long duration)throws Exception {
                bufferRequested=true;
                buffer=new ExperimentalPrivateViewBuffer(length);
                byte[] scratch=new byte[65536];
                try {
                    for(int offset=0;offset<length;) {
                        int count=Math.min(scratch.length,length-offset);byte[] chunk=new byte[count];
                        try{pattern(chunk,count,offset);buffer.append(chunk);}finally{Arrays.fill(chunk,(byte)0);}
                        offset+=count;
                    }
                    buffer.seal();check(buffer.size()==length);
                    // Public fixture verification only, not AEAD admission.
                    for(int offset=0;offset<length;) {
                        int got=buffer.readAt(offset,scratch,Math.min(scratch.length,length-offset));
                        check(got>0);expected(scratch,got,offset);offset+=got;Arrays.fill(scratch,(byte)0);
                    }
                }finally{Arrays.fill(scratch,(byte)0);}
                lease=new ExperimentalShareLease("1".repeat(32),length,duration,SystemClock::elapsedRealtime);
                lease.activateVerifiedBuffer();
            }
            Proxy open()throws Exception {
                var reader=lease.acquire("1".repeat(32));
                Proxy owner=new Proxy(reader);proxies.add(owner); // Before platform allocation.
                owner.requested=true;
                owner.fd=context.getSystemService(StorageManager.class).openProxyFileDescriptor(
                        ParcelFileDescriptor.MODE_READ_ONLY,owner.observer,handler);
                return owner;
            }
            void close()throws Exception {
                if(closed)return;
                if(failedCleanup)throw new IOException("Retained fixture cleanup failure");
                try {
                    if(bufferRequested&&buffer==null&&!bufferReleased)throw new IOException("Buffer allocation outcome unresolved");
                    if(lease!=null)lease.revoke();
                    for(Proxy proxy:proxies)proxy.close();
                    if(lease!=null)lease.close();
                    if(buffer!=null){buffer.close();buffer=null;bufferReleased=true;}
                    closed=true;
                }catch(Exception error){failedCleanup=true;throw error;}
            }
            final class Proxy {
                final ExperimentalShareReadCallback callback;
                final AtomicInteger callbackReads=new AtomicInteger();
                ParcelFileDescriptor fd;
                boolean requested,closed,closeFailed;
                final ProxyFileDescriptorCallback observer=new ProxyFileDescriptorCallback(){
                    @Override public long onGetSize()throws ErrnoException{return callback.onGetSize();}
                    @Override public int onRead(long offset,int count,byte[] bytes)throws ErrnoException {
                        callbackReads.incrementAndGet();return callback.onRead(offset,count,bytes);
                    }
                    @Override public int onWrite(long offset,int count,byte[] bytes)throws ErrnoException{return callback.onWrite(offset,count,bytes);}
                    @Override public void onFsync()throws ErrnoException{callback.onFsync();}
                    @Override public void onRelease(){callback.onRelease();}
                };
                Proxy(ExperimentalShareLease.Reader reader){
                    callback=new ExperimentalShareReadCallback(reader,(offset,bytes,count)->{
                        sourceReads.incrementAndGet();return buffer.readAt(offset,bytes,count);
                    });
                }
                void close()throws Exception {
                    if(closeFailed)throw new IOException("Uncertain proxy close retained");
                    if(!closed&&fd!=null){
                        try{fd.close();closed=true;}catch(Exception error){closeFailed=true;throw error;}
                    }
                    if(requested) {
                        long deadline=SystemClock.elapsedRealtime()+5000;
                        while(!callback.isReleased()&&SystemClock.elapsedRealtime()<deadline)Thread.sleep(5);
                        check(callback.isReleased()&&!callback.hasReleaseFailure());
                    }
                }
            }
        }
        Fixture fixture(int length,long duration)throws Exception {
            Fixture fixture=new Fixture();current=fixture;fixture.prepare(length,duration);return fixture;
        }
        void read(Fixture.Proxy owner,long offset,int length)throws Exception {
            Os.lseek(owner.fd.getFileDescriptor(),offset,OsConstants.SEEK_SET);
            readSequential(owner,offset,length);
        }
        void readSequential(Fixture.Proxy owner,long offset,int length)throws Exception {
            byte[] bytes=new byte[length];
            try {
                int done=0;
                while(done<length){int got=Os.read(owner.fd.getFileDescriptor(),bytes,done,length-done);check(got>0);done+=got;}
                expected(bytes,length,offset);
            }finally{Arrays.fill(bytes,(byte)0);}
        }
        void deniedRead(Fixture fixture,Fixture.Proxy owner)throws Exception {
            int entered=owner.callbackReads.get(),sourceReads=fixture.sourceReads.get();
            Os.lseek(owner.fd.getFileDescriptor(),1500000,OsConstants.SEEK_SET);
            byte[] bytes=new byte[32];
            boolean refused=false;
            try{Os.read(owner.fd.getFileDescriptor(),bytes,0,bytes.length);}
            catch(ErrnoException error){refused=error.errno==OsConstants.EBADF||error.errno==OsConstants.EIO;}
            finally{Arrays.fill(bytes,(byte)0);}
            check(refused);check(owner.callbackReads.get()>entered);check(fixture.sourceReads.get()==sourceReads);
        }
        void execute() {
            try {
                callbacks.start();handler=new Handler(callbacks.getLooper());
                phase="independent-proxies";
                Fixture normal=fixture(200003,30000);var first=normal.open();var second=normal.open();
                check(Os.fstat(first.fd.getFileDescriptor()).st_size==200003);
                // No seek between these reads: shared offsets must fail.
                readSequential(first,0,32);readSequential(second,0,32);
                readSequential(first,32,17);readSequential(second,32,17);
                read(first,12345,17);readSequential(second,49,17);
                boolean denied=false;
                try{Os.write(first.fd.getFileDescriptor(),new byte[]{1},0,1);}
                catch(ErrnoException error){denied=error.errno==OsConstants.EBADF;}
                check(denied);check(first.callbackReads.get()>0&&second.callbackReads.get()>0);
                normal.close();current=null;groups++;

                phase="revoked-proxy";
                Fixture revoked=fixture(2*1024*1024,30000);var proxy=revoked.open();read(proxy,0,32);
                revoked.lease.revoke();deniedRead(revoked,proxy);check(revoked.lease.hasPendingReaders());
                revoked.close();current=null;groups++;

                phase="retained-reader";
                Fixture pending=fixture(200003,30000);proxy=pending.open();read(proxy,0,32);
                denied=false;
                try{pending.lease.close();}catch(IOException expected){denied=true;}
                check(denied&&pending.lease.hasPendingReaders());proxy.close();
                check(!pending.lease.hasPendingReaders());pending.close();current=null;groups++;

                phase="expired-proxy";
                long before=SystemClock.elapsedRealtime();
                Fixture expiry=fixture(2*1024*1024,2500);proxy=expiry.open();read(proxy,0,32);
                // Preparation precedes activation. Wait after a successful
                // initial read to exceed its full nonrenewable duration.
                long expiredAfter=SystemClock.elapsedRealtime()+2600;
                while(SystemClock.elapsedRealtime()<expiredAfter)Thread.sleep(10);
                check(SystemClock.elapsedRealtime()>before+2500);deniedRead(expiry,proxy);
                expiry.close();current=null;groups++;
                phase="private-control-codec";
                new ShareControlCodecProof(this::check).run();groups++;
                status="PASS_SHARE_COMPONENTS";
            }catch(Throwable error){status="INCONCLUSIVE_OR_FAILED";failure=error.getClass().getSimpleName();}
            finally {
                try{if(current!=null){current.close();current=null;}}
                catch(Throwable error){status="INCONCLUSIVE_OR_FAILED";failure=error.getClass().getSimpleName();}
                callbacks.quitSafely();
                try{callbacks.join(5000);if(callbacks.isAlive())throw new IOException("Callback thread retained");}
                catch(Exception error){status="INCONCLUSIVE_OR_FAILED";failure=error.getClass().getSimpleName();}
                synchronized(lock){if(expired)status="INCONCLUSIVE_OR_FAILED";finished=true;}
                timer.removeCallbacks(watchdog);publish();
            }
        }
        void publish() {
            try {
                JSONObject result=new JSONObject();
                synchronized(lock) {
                    result.put("status",status);result.put("run_nonce",nonce);result.put("groups",groups);
                    result.put("assertions",assertions);result.put("phase",status.equals("PASS_SHARE_COMPONENTS")?"complete":phase);
                    result.put("deadline_expired",expired);result.put("failure_class",failure);
                }
                result.put("cleanup_pending",current!=null||callbacks.isAlive());
                result.put("pending_proxies",current==null?0:1);
                result.put("ownership_model","application-owned");result.put("real_share_admitted",false);
                result.put("actual_provider_and_uri_grants","NOT_RUN");result.put("actual_sqlite_jni_keys","NOT_RUN");
                result.put("private_control_codec",groups==5?"PASS":"NOT_RUN");
                result.put("private_control_cross_uid","NOT_RUN");
                result.put("production_ui_lifecycle","NOT_RUN");
                Log.i("DocSafeShareProbeResult",result.toString());
            }catch(Exception error){Log.i("DocSafeShareProbeResult","PUBLIC_RESULT_UNAVAILABLE");}
        }
    }
}
