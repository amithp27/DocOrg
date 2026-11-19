package dev.docorg.docorg.index;

import android.app.Service;
import android.content.Intent;
import android.os.Binder;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Parcel;
import android.os.Process;
import android.os.RemoteException;
import java.io.File;
import java.nio.file.Files;
import java.util.Arrays;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.Callable;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.Future;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.TimeoutException;
import java.util.concurrent.atomic.AtomicBoolean;

/** One on-demand private index owner in :index. No document IO or root key.
 * Acknowledged STOP is not release: client must observe this Binder's death. */
public final class DocSafeIndexService extends Service {
  private static final AtomicBoolean CONSUMED=new AtomicBoolean();
  private final Object monitor=new Object();
  private final Handler control=new Handler(Looper.getMainLooper());
  private final ThreadPoolExecutor io=new ThreadPoolExecutor(1,1,0,TimeUnit.MILLISECONDS,
      new ArrayBlockingQueue<>(1),new ThreadPoolExecutor.AbortPolicy());
  private Owner owner;
  private final class Owner {
    final IndexWire.Identity identity;
    final IBinder.DeathRecipient death;
    boolean registered,revoked,busy,opened;
    long lastRequest;
    byte[] pendingKey;
    Result pendingResult;
    Owner(IndexWire.Identity identity) { this.identity=identity;death=()->{revoke(this);terminate();}; }
  }
  private static final class Result {
    final int status; final byte[] bytes;
    Result(int status,byte[] bytes){this.status=status;this.bytes=bytes;}
    Result(int status){this(status,null);}
  }
  private void terminate() {
    // Self only; no cached/caller PID and no claim that a request joined keys.
    if(!control.post(()->Process.killProcess(Process.myPid())))Process.killProcess(Process.myPid());
  }
  private void revoke(Owner expected) {
    synchronized(monitor) {
      if(owner!=expected)return;
      expected.revoked=true;
      if(expected.pendingKey!=null)Arrays.fill(expected.pendingKey,(byte)0);
      expected.pendingKey=null;
      if(expected.pendingResult!=null && expected.pendingResult.bytes!=null)Arrays.fill(expected.pendingResult.bytes,(byte)0);
      expected.pendingResult=null;
    }
    io.shutdownNow();
  }
  private boolean active(Owner expected) {
    synchronized(monitor) { return owner==expected && expected.registered && !expected.revoked && expected.identity.client.isBinderAlive(); }
  }
  private Owner match(IndexWire.Identity identity) {
    synchronized(monitor) { return owner!=null && owner.registered && owner.identity.same(identity)?owner:null; }
  }
  private int boot(IndexWire.Identity identity) {
    final Owner candidate;
    synchronized(monitor) {
      if(!CONSUMED.compareAndSet(false,true))return IndexWire.BUSY;
      candidate=new Owner(identity);owner=candidate;
    }
    try { identity.client.linkToDeath(candidate.death,0); }
    catch(RemoteException dead){revoke(candidate);terminate();return IndexWire.INTERRUPTED;}
    synchronized(monitor) {
      if(owner==candidate && !candidate.revoked && identity.client.isBinderAlive()){candidate.registered=true;return IndexWire.OK;}
    }
    revoke(candidate);terminate();return IndexWire.INTERRUPTED;
  }
  private Result execute(Owner expected,long request,Callable<Result> operation) {
    return execute(expected,request,null,operation);
  }
  private Result execute(Owner expected,long request,byte[] key,Callable<Result> operation) {
    synchronized(monitor) {
      if(!active(expected) || request<=expected.lastRequest || expected.busy)return new Result(IndexWire.BUSY);
      expected.lastRequest=request;expected.busy=true;expected.pendingKey=key;
    }
    final Future<Result> future;
    try {
      future=io.submit(()-> {
        try {
          if(!active(expected))return new Result(IndexWire.INTERRUPTED);
          Result result=operation.call();
          synchronized(monitor) {
            if(!active(expected)) { if(result.bytes!=null)Arrays.fill(result.bytes,(byte)0);return new Result(IndexWire.INTERRUPTED); }
            // Register before FutureTask can retain an unconsumed plaintext result.
            expected.pendingResult=result;
            return result;
          }
        } finally {
          if(key!=null)Arrays.fill(key,(byte)0);
          synchronized(monitor){if(expected.pendingKey==key)expected.pendingKey=null;}
        }
      });
    } catch(RejectedExecutionException closed) {
      synchronized(monitor){expected.busy=false;}revoke(expected);terminate();return new Result(IndexWire.INTERRUPTED);
    }
    try { return future.get(5,TimeUnit.SECONDS); }
    catch(InterruptedException interrupted){Thread.currentThread().interrupt();revoke(expected);terminate();return new Result(IndexWire.BUSY);}
    catch(TimeoutException pending){revoke(expected);terminate();return new Result(IndexWire.BUSY);} // NOT joined/released; exact death still required.
    catch(ExecutionException failed){revoke(expected);terminate();return new Result(IndexWire.SQL);}
  }
  private Result open(Owner expected,String cacheId,byte[] key) throws Exception {
    if(cacheId==null || !cacheId.matches("[0-9a-f]{32}") || key==null || key.length!=32)return new Result(IndexWire.ARGUMENT);
    synchronized(monitor) { if(expected.opened)return new Result(IndexWire.BUSY); }
    try {
      if(!active(expected))return new Result(IndexWire.INTERRUPTED);
      File directory=new File(getNoBackupFilesDir(),"metadata-index");
      if(!directory.exists() && !directory.mkdir())return new Result(IndexWire.SQL);
      if(!directory.isDirectory() || Files.isSymbolicLink(directory.toPath()))return new Result(IndexWire.ARGUMENT);
      File file=new File(directory,cacheId+".db");
      if(Files.isSymbolicLink(file.toPath()) || !file.getCanonicalFile().getParentFile().equals(directory.getCanonicalFile()))return new Result(IndexWire.ARGUMENT);
      boolean existed=file.exists();
      int status=NativeIndex.open(file.getAbsolutePath(),key,!existed);
      if(status==IndexWire.OK && active(expected))synchronized(monitor){expected.opened=true;}
      return new Result(status);
    } finally {
      Arrays.fill(key,(byte)0);
      synchronized(monitor){if(expected.pendingKey==key)expected.pendingKey=null;}
    }
  }
  private void deliver(Owner admitted,int code,Result result,Parcel reply) {
      // Reply admission and serialization linearize with STOP/client death.
      synchronized(monitor) {
        final Result produced=result;
        if(admitted!=null && code!=IndexWire.STOP && !active(admitted)) {
          if(result.bytes!=null)Arrays.fill(result.bytes,(byte)0);result=new Result(IndexWire.INTERRUPTED);
        }
        try { reply.writeNoException();reply.writeInt(result.status);reply.writeByteArray(result.bytes); }
        finally {
          if(result.bytes!=null)Arrays.fill(result.bytes,(byte)0);
          if(admitted!=null && admitted.pendingResult==produced){admitted.pendingResult=null;admitted.busy=false;}
        }
      }
  }
  private final Binder endpoint=new Binder() {
    @Override protected boolean onTransact(int code,Parcel data,Parcel reply,int flags) throws RemoteException {
      if(code<IndexWire.BOOT || code>IndexWire.STOP)return super.onTransact(code,data,reply,flags);
      IndexWire.boundary(data);
      IndexWire.Identity identity=IndexWire.Identity.read(data);
      Result result;Owner admitted=null;
      if(code==IndexWire.BOOT){IndexWire.end(data);result=new Result(boot(identity));}
      else {
        Owner expected=match(identity);admitted=expected;
        if(expected==null)result=new Result(IndexWire.INTERRUPTED);
        else if(code==IndexWire.STOP) {
          IndexWire.end(data);revoke(expected);result=new Result(IndexWire.OK);terminate();
        } else {
          long request=data.readLong();
          byte[] first=null,second=null;
          try {
            if(code==IndexWire.OPEN) {
              String cache=data.readString();first=IndexWire.bytes(data,32,false);IndexWire.end(data);final byte[] key=first;
              result=execute(expected,request,key,()->open(expected,cache,key));
            } else if(code==IndexWire.BEGIN) {
              first=IndexWire.bytes(data,1024,false);second=IndexWire.bytes(data,1024,true);IndexWire.end(data);
              final byte[] cookie=first,old=second;result=execute(expected,request,()->new Result(NativeIndex.begin(cookie,old)));
            } else if(code==IndexWire.PUT) {
              first=IndexWire.bytes(data,IndexWire.MAX_BYTES,false);IndexWire.end(data);final byte[] batch=first;
              result=execute(expected,request,()->new Result(NativeIndex.putBatch(batch)));
            } else if(code==IndexWire.REMOVE) {
              int kind=data.readInt();first=IndexWire.bytes(data,128,false);IndexWire.end(data);final byte[] id=first;
              result=execute(expected,request,()->new Result(NativeIndex.remove(kind,id)));
            } else if(code==IndexWire.FLUSH) {
              IndexWire.end(data);result=execute(expected,request,()->new Result(NativeIndex.flush()));
            } else if(code==IndexWire.FINISH) {
              long[] counts={data.readLong(),data.readLong(),data.readLong()};IndexWire.end(data);
              result=execute(expected,request,()->new Result(NativeIndex.finish(counts)));
            } else if(code==IndexWire.ADMIT) {
              first=IndexWire.bytes(data,1024,false);IndexWire.end(data);final byte[] cookie=first;
              result=execute(expected,request,()->new Result(NativeIndex.admit(cookie)));
            } else {
              first=IndexWire.bytes(data,1024,false);second=IndexWire.bytes(data,4096,false);IndexWire.end(data);
              final byte[] cookie=first,query=second;
              result=execute(expected,request,()-> {
                int state=NativeIndex.admit(cookie);if(state!=IndexWire.OK)return new Result(state);
                byte[] output=NativeIndex.query(query);return output==null?new Result(IndexWire.SQL):new Result(IndexWire.OK,output);
              });
            }
          } catch(RuntimeException malformed){result=new Result(IndexWire.ARGUMENT);}
          finally {if(first!=null)Arrays.fill(first,(byte)0);if(second!=null)Arrays.fill(second,(byte)0);}
        }
      }
      deliver(admitted,code,result,reply);
      return true;
    }
  };
  @Override public void onCreate(){super.onCreate();NativeIndex.load();}
  @Override public IBinder onBind(Intent intent){return endpoint;}
  @Override public void onDestroy(){Owner current=owner;if(current!=null)revoke(current);terminate();super.onDestroy();}
}
