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
import java.util.HashSet;
import java.util.Set;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.RejectedExecutionException;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.atomic.AtomicBoolean;

/** Disposable same-UID Binder lifecycle simulation. No SQLite, JNI or real key. */
public final class IndexWorkerService extends Service {
  private final Object monitor = new Object();
  private static final AtomicBoolean PROCESS_CONSUMED = new AtomicBoolean();
  private final ExecutorService io = new ThreadPoolExecutor(1, 1, 0, TimeUnit.MILLISECONDS,
      new ArrayBlockingQueue<>(4), new ThreadPoolExecutor.AbortPolicy());
  private final Handler control = new Handler(Looper.getMainLooper());
  private Owner owner;

  private final class Owner {
    final Wire.Identity identity;
    final IBinder.DeathRecipient death;
    boolean registered, revoked, joined;
    final Set<Long> requests = new HashSet<>();
    final CountDownLatch delivery = new CountDownLatch(1);
    byte[] generatedKey;
    Owner(Wire.Identity identity) {
      this.identity = identity;
      death = () -> { if (revoke(this)) terminate(); };
    }
  }

  private void terminate() {
    // Self-termination only. Client must observe this exact Binder's death;
    // acceptance of this request does not establish release.
    if (!control.post(() -> Process.killProcess(Process.myPid())))
      Process.killProcess(Process.myPid());
  }
  private boolean revoke(Owner expected) {
    synchronized (monitor) {
      if (owner != expected) return false;
      expected.revoked = true;
      if (expected.generatedKey != null) Arrays.fill(expected.generatedKey, (byte)0);
      expected.generatedKey = null;
    }
    io.shutdownNow();
    return true;
  }
  private boolean active(Owner expected) {
    synchronized (monitor) {
      return owner == expected && expected.registered && !expected.revoked &&
          expected.generatedKey != null;
    }
  }
  private Owner match(Wire.Identity identity) {
    synchronized (monitor) {
      return owner != null && owner.registered && owner.identity.same(identity) ? owner : null;
    }
  }
  private int boot(Wire.Identity identity) {
    final Owner candidate;
    synchronized (monitor) {
      if (!PROCESS_CONSUMED.compareAndSet(false, true)) return Wire.REFUSED;
      candidate = new Owner(identity);
      owner = candidate; // Publish exact owner before death registration.
    }
    try { identity.client.linkToDeath(candidate.death, 0); }
    catch (RemoteException dead) { revoke(candidate); terminate(); return Wire.REFUSED; }
    synchronized (monitor) {
      if (owner != candidate || candidate.revoked || !identity.client.isBinderAlive()) {
        candidate.revoked = true;
      } else { candidate.registered = true; return Wire.OK; }
    }
    revoke(candidate); terminate(); return Wire.REFUSED;
  }
  private int transfer(Owner expected, byte[] generated) {
    try {
      synchronized (monitor) {
        if (owner != expected || expected.revoked || !expected.registered ||
            !expected.identity.client.isBinderAlive() || expected.generatedKey != null || generated.length != 32)
          return Wire.REFUSED;
        // All bytes must be the public probe pattern; no arbitrary key input.
        for (byte value : generated) if (value != (byte)0xa7) return Wire.REFUSED;
        expected.generatedKey = generated.clone();
        return Wire.OK;
      }
    } finally { Arrays.fill(generated, (byte)0); }
  }
  private void callback(Owner expected, IBinder target, long request, int stage) {
    if (!active(expected)) return;
    Parcel data = Parcel.obtain();
    try {
      data.writeInterfaceToken(Wire.TOKEN); expected.identity.write(data);
      data.writeStrongBinder(endpoint); data.writeLong(request); data.writeInt(stage);
      // Never call a remote object while holding the admission monitor.
      target.transact(Wire.CALLBACK, data, null, IBinder.FLAG_ONEWAY);
    } catch (RemoteException dead) { if (revoke(expected)) terminate(); }
    finally { data.recycle(); }
    // Receiver also checks admission/generation before publishing queued output.
  }
  private int queue(Owner expected, IBinder callback, long request, int mode) {
    if (callback == null || request <= 0 || !active(expected)) return Wire.REFUSED;
    synchronized (monitor) {
      if (owner != expected || expected.revoked || expected.requests.size() >= 5 ||
          !expected.requests.add(request)) return Wire.REFUSED;
    }
    try {
      io.execute(() -> {
        if (!active(expected)) return;
        callback(expected, callback, request, Wire.STARTED);
        if (mode == 1) {
          CountDownLatch deliberatelyStuck = new CountDownLatch(1);
          for (;;) {
            try { deliberatelyStuck.await(); }
            catch (InterruptedException ignored) { /* Simulate uninterruptible native IO. */ }
          }
        }
        if (mode == 2) {
          try {
            if (!expected.delivery.await(10, TimeUnit.SECONDS)) return;
          } catch (InterruptedException revoked) { Thread.currentThread().interrupt(); return; }
        }
        callback(expected, callback, request, Wire.DONE);
      });
      return Wire.OK;
    } catch (RejectedExecutionException closed) { return Wire.REFUSED; }
  }
  private int close(Owner expected) {
    synchronized (monitor) { if (expected.joined) return Wire.CLOSED; }
    revoke(expected);
    try {
      if (!io.awaitTermination(100, TimeUnit.MILLISECONDS)) return Wire.PENDING;
    } catch (InterruptedException interrupted) {
      Thread.currentThread().interrupt(); return Wire.PENDING;
    }
    expected.identity.client.unlinkToDeath(expected.death, 0);
    // Retain this exact terminal owner: lost CLOSED replies must remain
    // reconcilable through idempotent CLOSE or TERMINATE, never fresh BOOT.
    synchronized (monitor) { expected.joined = true; }
    return Wire.CLOSED; // Simulated queue joined and generated buffer cleared.
  }
  private final Binder endpoint = new Binder() {
    @Override protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
      if (code < Wire.BOOT || code > Wire.DELIVER) return super.onTransact(code, data, reply, flags);
      Wire.boundary(data);
      Wire.Identity identity = Wire.Identity.read(data);
      int result;
      if (code == Wire.BOOT) { Wire.end(data); result = boot(identity); }
      else {
        Owner current = match(identity);
        if (current == null) result = Wire.REFUSED;
        else if (code == Wire.TRANSFER) {
          int at = data.dataPosition(), size = data.readInt();
          if (size != 32) throw new IllegalArgumentException("Public key length");
          data.setDataPosition(at);
          byte[] generated = data.createByteArray();
          try { Wire.end(data); result = transfer(current, generated); }
          finally { Arrays.fill(generated, (byte)0); }
        } else if (code == Wire.QUEUE) {
          IBinder callback = data.readStrongBinder(); long request = data.readLong(); int mode = data.readInt();
          Wire.end(data);
          result = mode >= 0 && mode <= 2 ? queue(current, callback, request, mode) : Wire.REFUSED;
        } else {
          Wire.end(data);
          if (code == Wire.REVOKE) { revoke(current); result = Wire.PENDING; }
          else if (code == Wire.TERMINATE) { revoke(current); terminate(); result = Wire.PENDING; }
          else if (code == Wire.CLOSE) result = close(current);
          else if (code == Wire.DELIVER) {
            if (active(current)) { current.delivery.countDown(); result = Wire.OK; }
            else result = Wire.REFUSED;
          }
          else result = active(current) ? Wire.OK : Wire.REFUSED;
        }
      }
      if (reply != null) { reply.writeNoException(); reply.writeInt(result); }
      return true;
    }
  };
  @Override public IBinder onBind(Intent intent) { return endpoint; }
  @Override public void onDestroy() {
    Owner current;
    synchronized (monitor) { current = owner; }
    if (current != null) revoke(current);
    io.shutdownNow();
    terminate(); // Destruction cannot leave ignored-interrupt IO behind.
    super.onDestroy(); // Client still joins exact death; this is only a request.
  }
}
