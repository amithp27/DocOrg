package dev.docorg.docorg.index;

import android.os.Binder;
import android.os.Parcel;
import java.lang.reflect.*;
import java.util.Arrays;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicReference;

/** Exercises actual service ownership code with host control stubs. No Binder claim. */
public final class IndexServiceOwnershipProof {
  static void require(boolean b,String n){if(!b)throw new AssertionError(n);}
  static Field field(Class<?> c,String n)throws Exception{Field f=c.getDeclaredField(n);f.setAccessible(true);return f;}
  static Method method(Class<?> c,String n,Class<?>... types)throws Exception{Method m=c.getDeclaredMethod(n,types);m.setAccessible(true);return m;}
  static boolean zero(byte[] b){for(byte x:b)if(x!=0)return false;return true;}
  public static void main(String[] args)throws Exception {
    Class<?> service=DocSafeIndexService.class;
    Class<?> owner=Class.forName(service.getName()+"$Owner"),result=Class.forName(service.getName()+"$Result");
    Constructor<?> own=owner.getDeclaredConstructor(DocSafeIndexService.class,IndexWire.Identity.class);own.setAccessible(true);
    Constructor<?> value=result.getDeclaredConstructor(int.class,byte[].class);value.setAccessible(true);
    Method execute=method(service,"execute",owner,long.class,byte[].class,Callable.class), revoke=method(service,"revoke",owner);
    for(int scenario=0;scenario<5;scenario++) {
      DocSafeIndexService s=new DocSafeIndexService();
      Object o=own.newInstance(s,new IndexWire.Identity(1,"00000000-0000-0000-0000-000000000000","0".repeat(64),new Binder()));
      field(service,"owner").set(s,o);field(owner,"registered").set(o,true);
      byte[] bytes=new byte[128],key=new byte[32];Arrays.fill(bytes,(byte)9);Arrays.fill(key,(byte)8);
      CountDownLatch entered=new CountDownLatch(1),release=new CountDownLatch(1);
      AtomicReference<Throwable> failure=new AtomicReference<>();
      Callable<Object> op=()->{entered.countDown();for(;;){try{require(release.await(2,TimeUnit.SECONDS),"operation-release");break;}catch(InterruptedException cancelled){/* deterministic late return */}}return value.newInstance(0,bytes);};
      Thread waiter=new Thread(()->{try{execute.invoke(s,o,1L,key,op);}catch(Throwable e){failure.set(e);}},"generated-waiter");
      waiter.start();require(entered.await(2,TimeUnit.SECONDS),"operation-entered");
      if(scenario==0) { // Cancellation before output is returned must wipe the late result.
        revoke.invoke(s,o);release.countDown();
      } else if(scenario==1) { // Result retained by a completed Future is owned until delivery.
        release.countDown();waiter.join(2000);require(!waiter.isAlive(),"future-returned");
        require(field(owner,"pendingResult").get(o)!=null,"result-registered");
        require(field(owner,"busy").getBoolean(o),"no-second-command-before-delivery");
        revoke.invoke(s,o);
      } else if(scenario>=3) {
        release.countDown();waiter.join(2000);require(!waiter.isAlive(),"delivery-ready");
        Object produced=field(owner,"pendingResult").get(o);Parcel reply=new Parcel();
        Method deliver=method(service,"deliver",owner,int.class,result,Parcel.class);
        if(scenario==3) {
          revoke.invoke(s,o);deliver.invoke(s,o,IndexWire.QUERY,produced,reply);
          require(reply.status==IndexWire.INTERRUPTED && reply.output==null,"revoked-output-not-serialized");
        } else {
          CountDownLatch writing=new CountDownLatch(1),finish=new CountDownLatch(1),revoked=new CountDownLatch(1);
          reply.beforeWrite=()->{writing.countDown();try{require(finish.await(2,TimeUnit.SECONDS),"finish-write");}catch(InterruptedException e){throw new AssertionError(e);}};
          Thread delivery=new Thread(()->{try{deliver.invoke(s,o,IndexWire.QUERY,produced,reply);}catch(Throwable e){failure.set(e);}});
          delivery.start();require(writing.await(2,TimeUnit.SECONDS),"serialization-entered");
          Thread cancellation=new Thread(()->{try{revoke.invoke(s,o);revoked.countDown();}catch(Throwable e){failure.set(e);}});
          cancellation.start();require(!revoked.await(30,TimeUnit.MILLISECONDS),"revoke-cannot-overtake-serialization");
          finish.countDown();delivery.join(2000);cancellation.join(2000);
          require(!delivery.isAlive() && !cancellation.isAlive() && reply.status==0 && reply.output!=null,"delivery-linearized-before-revoke");
        }
      } else { // Interrupt waiter while result completion contends with revocation.
        Object monitor=field(service,"monitor").get(s);
        synchronized(monitor){release.countDown();waiter.interrupt();}
      }
      waiter.join(2000);require(!waiter.isAlive() && failure.get()==null,"waiter-terminal");
      ThreadPoolExecutor io=(ThreadPoolExecutor)field(service,"io").get(s);
      io.shutdownNow();require(io.awaitTermination(2,TimeUnit.SECONDS),"executor-terminal");
      require(zero(key),"pending-key-zero");
      require(zero(bytes),"result-zero");
      require(field(owner,"pendingResult").get(o)==null,"no-retained-output");
    }
    System.out.println("PASS_INDEX_SERVICE_OWNERSHIP cases=5 native_binder=NOT_RUN");
  }
}
