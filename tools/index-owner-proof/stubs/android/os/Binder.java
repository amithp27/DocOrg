package android.os;
import java.util.concurrent.CopyOnWriteArrayList;
public class Binder implements IBinder {
 private final CopyOnWriteArrayList<DeathRecipient> deaths=new CopyOnWriteArrayList<>();
 private volatile boolean alive=true;
 public static int getCallingUid(){return 1000;}
 public boolean isBinderAlive(){return alive;}
 public void linkToDeath(DeathRecipient r,int f)throws RemoteException {if(!alive)throw new RemoteException();deaths.add(r);}
 public boolean unlinkToDeath(DeathRecipient r,int f){return deaths.remove(r);}
 public boolean transact(int code,Parcel input,Parcel output,int flags)throws RemoteException{return false;}
 public void die(){if(!alive)return;alive=false;for(DeathRecipient r:deaths)r.binderDied();}
}
