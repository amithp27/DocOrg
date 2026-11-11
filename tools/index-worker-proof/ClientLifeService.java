package dev.docsafe.indexworkerprobe;

import android.app.Service;
import android.content.Intent;
import android.os.Binder;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Parcel;
import android.os.Process;
import android.os.RemoteException;
import java.util.Arrays;

/** Separate disposable client process, so its death is an actual Binder event. */
public final class ClientLifeService extends Service {
  private final Object monitor = new Object();
  private IBinder worker;
  private boolean consumed, workerDied;

  private final Binder endpoint = new Binder() {
    @Override protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
      if (code != Wire.CLIENT_ATTACH && code != Wire.CLIENT_EXIT)
        return super.onTransact(code, data, reply, flags);
      Wire.boundary(data);
      if (code == Wire.CLIENT_EXIT) {
        Wire.end(data);
        new Handler(Looper.getMainLooper()).post(() -> Process.killProcess(Process.myPid()));
        if (reply != null) { reply.writeNoException(); reply.writeInt(Wire.PENDING); }
        return true;
      }
      IBinder target = data.readStrongBinder();
      Wire.Identity identity = Wire.Identity.read(data); Wire.end(data);
      if (target == null || identity.client != endpoint) throw new SecurityException("Client life owner");
      synchronized (monitor) {
        if (consumed) throw new IllegalStateException("Client already consumed");
        consumed = true; worker = target; // Own exact remote before linking.
      }
      target.linkToDeath(() -> { synchronized (monitor) { workerDied = true; } }, 0);
      synchronized (monitor) {
        if (workerDied || !target.isBinderAlive()) throw new RemoteException("Worker died before setup");
      }
      int result = Wire.call(target, Wire.BOOT, identity::write);
      if (result == Wire.OK) {
        byte[] generated = new byte[32]; Arrays.fill(generated, (byte)0xa7);
        try {
          synchronized (monitor) {
            if (workerDied) throw new RemoteException("Worker died before transfer");
          }
          result = Wire.call(target, Wire.TRANSFER, out -> {
            identity.write(out); out.writeByteArray(generated);
          });
        } finally { Arrays.fill(generated, (byte)0); }
      }
      if (reply != null) { reply.writeNoException(); reply.writeInt(result); }
      return true;
    }
  };
  @Override public IBinder onBind(Intent intent) { return endpoint; }
  @Override public void onDestroy() {
    // A destroyed service must not leave a living client token maintaining the
    // worker. Process death triggers its exact registered client recipient.
    Process.killProcess(Process.myPid());
    super.onDestroy();
  }
}
