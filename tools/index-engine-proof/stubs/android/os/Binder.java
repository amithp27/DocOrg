package android.os;
public class Binder implements IBinder {
 public static int getCallingUid(){return 1000;}
 public boolean isBinderAlive(){return true;}
 public void linkToDeath(DeathRecipient r,int f) throws RemoteException {}
 protected boolean onTransact(int code,Parcel data,Parcel reply,int flags) throws RemoteException {return false;}
}
