package io.flutter.plugin.common;
import android.os.Looper;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;
/** Scheduling/message shim only. Does not implement real StandardMethodCodec. */
public final class MethodChannel {
    public interface Result { void success(Object value);void error(String code,String message,Object details);void notImplemented(); }
    public interface MethodCallHandler { void onMethodCall(MethodCall call,Result result); }
    public static final class Response {
        public final Object value;public final String error;
        Response(Object value,String error){this.value=value;this.error=error;}
    }
    private volatile MethodCallHandler handler;
    public volatile String holdMethod;
    public volatile CountDownLatch replyHeld=new CountDownLatch(0);
    public final CopyOnWriteArrayList<String> revocations=new CopyOnWriteArrayList<>();
    private final CopyOnWriteArrayList<Runnable> held=new CopyOnWriteArrayList<>();
    public void setMethodCallHandler(MethodCallHandler handler){this.handler=handler;}
    public void invokeMethod(String method,Object value){if(method.equals("revoked"))revocations.add((String)value);}
    public CompletableFuture<Response> call(String method,Map<String,Object> args){
        CompletableFuture<Response> future=new CompletableFuture<>();
        Looper.MAIN.execute(()->{
            MethodCallHandler active=handler;
            if(active==null){future.complete(new Response(null,"missing"));return;}
            active.onMethodCall(new MethodCall(method,args),new Result(){
                public void success(Object value){
                    Object encoded=value instanceof byte[] ? ((byte[])value).clone() : value;
                    Runnable reply=()->future.complete(new Response(encoded,null));
                    if(method.equals(holdMethod)){held.add(reply);replyHeld.countDown();}else reply.run();
                }
                public void error(String code,String message,Object details){future.complete(new Response(details,code));}
                public void notImplemented(){future.complete(new Response(null,"missing"));}
            });
        });
        return future;
    }
    public void deliverHeld(){holdMethod=null;for(Runnable reply:held)reply.run();held.clear();}
}
