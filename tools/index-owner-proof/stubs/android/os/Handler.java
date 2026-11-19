package android.os;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.CopyOnWriteArrayList;
public class Handler {
 private static final ConcurrentLinkedQueue<Runnable> tasks=new ConcurrentLinkedQueue<>();
 private static final CopyOnWriteArrayList<Runnable> delayed=new CopyOnWriteArrayList<>();
 public Handler(Looper l){}
 public boolean post(Runnable r){tasks.add(r);return true;}
 public boolean postDelayed(Runnable r,long ms){delayed.addIfAbsent(r);return true;}
 public void removeCallbacks(Runnable r){tasks.remove(r);delayed.remove(r);}
 public static boolean runOne(){Runnable r=tasks.poll();if(r==null)return false;r.run();return true;}
 public static void expire(){Runnable[] due=delayed.toArray(new Runnable[0]);delayed.clear();for(Runnable r:due)r.run();}
}
