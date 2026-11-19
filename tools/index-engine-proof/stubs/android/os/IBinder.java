package android.os;
public interface IBinder {
 int FIRST_CALL_TRANSACTION=1;
 interface DeathRecipient {void binderDied();}
 boolean isBinderAlive();
 void linkToDeath(DeathRecipient recipient,int flags) throws RemoteException;
}
