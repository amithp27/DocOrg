package dev.docsafe.indexworkerprobe;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.ServiceConnection;
import android.os.Binder;
import android.os.Bundle;
import android.os.IBinder;
import android.os.Parcel;
import android.os.RemoteException;
import android.os.Handler;
import android.os.Looper;
import android.view.WindowManager;
import android.widget.TextView;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.lang.ref.WeakReference;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.HashMap;
import java.util.UUID;
import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicReference;
import org.json.JSONObject;

/** Generated-only director. Retains pending ownership across Activity instances. */
public final class WorkerProbeActivity extends Activity {
  private static Run retained;
  private TextView text;
  @Override public void onCreate(Bundle state) {
    super.onCreate(state);
    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON |
        WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED);
    text = new TextView(this); text.setPadding(24, 48, 24, 24); text.setTextSize(20);
    setContentView(text);
    String nonce = getIntent().getStringExtra("run_nonce");
    if (nonce == null || !nonce.matches("[0-9a-f]{32}")) {
      text.setText("Start through the generated test runner."); return;
    }
    if (retained == null) {
      retained = new Run(getApplicationContext(), nonce); retained.attach(this);
      retained.start();
    } else if (retained.nonce.equals(nonce)) retained.attach(this);
    else text.setText("Existing generated run retained.");
  }
  @Override public void onDestroy() {
    if (retained != null) retained.detach(this, isChangingConfigurations(), isFinishing(), getChangingConfigurations());
    super.onDestroy();
  }

  private static final class Packet {
    final Wire.Identity identity;
    final IBinder worker;
    final long request;
    final int stage;
    Packet(Wire.Identity identity, IBinder worker, long request, int stage) {
      this.identity = identity; this.worker = worker; this.request = request; this.stage = stage;
    }
  }
  private static final class Run {
    final Context context;
    final String nonce;
    final Object slot = new Object();
    final List<Binding> bindings = new ArrayList<>();
    Owner current;
    boolean aborted, finished, started;
    int assertions, groups;
    long nextGeneration = 1;
    String status = "RUNNING";
    String phase = "initial", failureClass = "";
    String step = "initial", failureOrigin = "";
    int lastRpc = -1, lastReply = -1;
    long lastRequest = -1;
    boolean activityCancelled, failureWasAborted, failureOwnerDead, failureOwnerRevoked;
    boolean deadlineExpired, observerChangingConfig, observerFinishing;
    int observerDestructions, observerConfigurationMask;
    WeakReference<WorkerProbeActivity> ui = new WeakReference<>(null);
    final Handler deadlineHandler = new Handler(Looper.getMainLooper());
    final Runnable deadline = () -> {
      synchronized (slot) { if (finished) return; deadlineExpired = true; }
      cancelIfRunning(false);
    };
    Run(Context context, String nonce) { this.context = context; this.nonce = nonce; }
    void start() {
      synchronized (slot) {
        if (started) throw new IllegalStateException("Generated director already started");
        started = true;
      }
      if (!deadlineHandler.postDelayed(deadline, 45000))
        throw new IllegalStateException("Generated director deadline unavailable");
      new Thread(this::execute, "DocSafe-generated-director").start();
    }
    void detach(WorkerProbeActivity activity, boolean changing, boolean finishing, int mask) {
      synchronized (slot) {
        if (ui.get() == activity) ui = new WeakReference<>(null);
        observerDestructions++; observerChangingConfig = changing;
        observerFinishing = finishing; observerConfigurationMask = mask;
      }
      // Public test controller is application-scoped. A recreated/destroyed
      // observer neither grants nor releases a worker. Explicit revoke cases,
      // client Binder death and the watchdog still control admission. The
      // Handler is not a hard scheduling bound; the host also owns teardown.
    }
    final class Binding {
      ServiceConnection connection;
      boolean settled, accepted, cancelled, unbinding, released;
      IBinder observed;
    }
    boolean bind(Binding binding, Intent intent) {
      synchronized (slot) { bindings.add(binding); }
      // Ownership precedes the call; an exceptional/unsettled call stays owned.
      boolean accepted = context.bindService(intent, binding.connection, Context.BIND_AUTO_CREATE);
      boolean cancel;
      synchronized (slot) {
        binding.settled = true; binding.accepted = accepted;
        if (!accepted && binding.observed == null) { binding.released = true; bindings.remove(binding); }
        cancel = aborted || binding.cancelled;
      }
      if (cancel) unbind(binding);
      return accepted;
    }
    void unbind(Binding binding) {
      synchronized (slot) {
        binding.cancelled = true;
        if (binding.released || binding.unbinding || !binding.settled || !binding.accepted) return;
        binding.unbinding = true;
      }
      try {
        context.unbindService(binding.connection);
        synchronized (slot) { binding.released = true; bindings.remove(binding); }
      } finally {
        // A thrown/uncertain unbind retains the exact connection for handoff.
        synchronized (slot) { binding.unbinding = false; }
      }
    }
    void attach(WorkerProbeActivity activity) {
      synchronized (slot) { ui = new WeakReference<>(activity); }
      show();
    }
    void show() {
      final WorkerProbeActivity activity;
      final String value;
      synchronized (slot) { activity = ui.get(); value = status; }
      if (activity != null) activity.runOnUiThread(() -> activity.text.setText(value));
    }
    void require(boolean condition) {
      synchronized (slot) {
        if (!condition || aborted) throw new IllegalStateException("Generated lifecycle assertion");
        assertions++;
      }
    }
    final class Owner {
      final IBinder binder;
      final Wire.Identity identity;
      final CountDownLatch died = new CountDownLatch(1), started = new CountDownLatch(1), done = new CountDownLatch(1);
      final ArrayBlockingQueue<Packet> packets = new ArrayBlockingQueue<>(8);
      final Map<Long, Request> requests = new HashMap<>();
      final Binding binding;
      boolean admitted, revoked, dead, released, deathRegistered;
      int lateRejected;
      final class Request {
        final CountDownLatch started = new CountDownLatch(1), done = new CountDownLatch(1);
        int stage;
        boolean settled, accepted;
      }
      boolean receive(Packet packet) {
        synchronized (slot) {
          Request request = requests.get(packet.request);
          if (!identity.same(packet.identity) || packet.worker != binder || request == null ||
              (request.settled && !request.accepted) ||
              (packet.stage == Wire.STARTED ? request.stage != 0 :
               packet.stage != Wire.DONE || request.stage != Wire.STARTED)) return false;
          request.stage = packet.stage;
          if (current != this || !admitted || revoked || dead || released) lateRejected++;
          else if (!packets.offer(packet)) throw new IllegalStateException("Generated callback bound");
          if (packet.stage == Wire.STARTED) { started.countDown(); request.started.countDown(); }
          if (packet.stage == Wire.DONE) { done.countDown(); request.done.countDown(); }
          return true;
        }
      }
      boolean await(long id, int stage) throws InterruptedException {
        final Request request;
        synchronized (slot) { request = requests.get(id); }
        return request != null && (stage == Wire.STARTED ? request.started : request.done).await(10, TimeUnit.SECONDS);
      }
      final IBinder.DeathRecipient death = () -> {
        synchronized (slot) {
          dead = true; admitted = false; revoked = true;
          // Exact owner only; a late callback cannot release another worker.
        }
        died.countDown();
      };
      final Binder callback = new Binder() {
        @Override protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) throws RemoteException {
          if (code != Wire.CALLBACK) return super.onTransact(code, data, reply, flags);
          Wire.boundary(data);
          Wire.Identity received = Wire.Identity.read(data);
          IBinder remote = data.readStrongBinder(); long request = data.readLong(); int stage = data.readInt();
          Wire.end(data);
          if (!receive(new Packet(received, remote, request, stage)))
            throw new SecurityException("Generated callback owner/request/stage");
          return true;
        }
      };
      Owner(IBinder binder, IBinder client, Binding binding) {
        this.binder = binder; this.binding = binding;
        identity = new Wire.Identity(nextGeneration++, UUID.randomUUID().toString(),
            UUID.randomUUID().toString().replace("-", "") + UUID.randomUUID().toString().replace("-", ""), client);
      }
    }
    boolean mayBegin() { synchronized (slot) { return current == null && !aborted; } }
    Owner bindWorker(IBinder client) throws Exception {
      require(mayBegin());
      CountDownLatch connected = new CountDownLatch(1);
      AtomicReference<Owner> result = new AtomicReference<>();
      AtomicReference<Throwable> failure = new AtomicReference<>();
      Binding binding = new Binding();
      ServiceConnection connection = new ServiceConnection() {
        boolean seen;
        @Override public void onServiceConnected(ComponentName name, IBinder binder) {
          synchronized (slot) {
            binding.observed = binder;
            if (seen) return; // Automatic reconnect never supplies new authority.
            seen = true;
            if (current != null || aborted || binding.cancelled || binding.released) {
              failure.set(new IllegalStateException("Retained worker owner")); connected.countDown(); return;
            }
            Owner candidate = new Owner(binder, client, binding);
            current = candidate; result.set(candidate); // Before death registration.
          }
          try {
            Owner candidate = result.get();
            binder.linkToDeath(candidate.death, 0);
            synchronized (slot) { candidate.deathRegistered = true; }
          } catch (Throwable error) { failure.set(error); }
          connected.countDown();
        }
        @Override public void onServiceDisconnected(ComponentName name) {
          // Disconnect/unbind is not exact death, release or admission.
        }
      };
      binding.connection = connection;
      require(bind(binding, new Intent(context, IndexWorkerService.class)));
      require(connected.await(10, TimeUnit.SECONDS));
      if (failure.get() != null) throw new IllegalStateException("Worker binding failed");
      Owner owner = result.get();
      synchronized (slot) { require(current == owner && owner.deathRegistered && !owner.dead); }
      return owner;
    }
    int call(Owner owner, int code) throws RemoteException {
      synchronized (slot) { lastRpc = code; lastReply = -1; }
      int result = Wire.call(owner.binder, code, owner.identity::write);
      synchronized (slot) { lastReply = result; }
      return result;
    }
    void open(Owner owner) throws Exception {
      require(call(owner, Wire.QUERY) == Wire.REFUSED);
      require(call(owner, Wire.BOOT) == Wire.OK);
      byte[] generated = new byte[32]; Arrays.fill(generated, (byte)0xa7);
      try {
        require(Wire.call(owner.binder, Wire.TRANSFER, out -> {
          owner.identity.write(out); out.writeByteArray(generated);
        }) == Wire.OK);
      } finally { Arrays.fill(generated, (byte)0); }
      synchronized (slot) {
        require(current == owner && !owner.dead && !owner.revoked);
        owner.admitted = true;
      }
    }
    int queue(Owner owner, long request, int mode) throws RemoteException {
      final Owner.Request entry;
      final boolean duplicate;
      synchronized (slot) {
        duplicate = owner.requests.containsKey(request);
        if (!duplicate) {
          if (owner.requests.size() >= 5) throw new IllegalStateException("Generated request bound");
          owner.requests.put(request, owner.new Request());
        }
        entry = owner.requests.get(request);
      }
      synchronized (slot) { lastRpc = Wire.QUEUE; lastReply = -1; lastRequest = request; }
      int result = Wire.call(owner.binder, Wire.QUEUE, out -> {
        owner.identity.write(out); out.writeStrongBinder(owner.callback);
        out.writeLong(request); out.writeInt(mode);
      });
      synchronized (slot) { lastReply = result; }
      if (!duplicate) synchronized (slot) { entry.settled = true; entry.accepted = result == Wire.OK; }
      return result;
    }
    boolean accepts(Owner owner, Packet packet) {
      synchronized (slot) {
        Owner.Request request = packet == null ? null : owner.requests.get(packet.request);
        return current == owner && owner.admitted && !owner.revoked && !owner.dead && !owner.released &&
            packet != null && request != null && request.accepted &&
            owner.identity.same(packet.identity) && packet.worker == owner.binder;
      }
    }
    void revoke(Owner owner) {
      synchronized (slot) { owner.admitted = false; owner.revoked = true; }
    }
    void killAndJoin(Owner owner) throws Exception {
      revoke(owner);
      // Remove auto-create binding before death, retaining the exact owner.
      // Unbind is not release; destruction also requests dedicated-process exit.
      unbind(owner.binding);
      try { call(owner, Wire.TERMINATE); } catch (RemoteException uncertain) {
        // A killed worker may not reply. Still await its exact registered death.
      }
      require(owner.died.await(10, TimeUnit.SECONDS));
      synchronized (slot) {
        require(current == owner && owner.dead && !owner.admitted);
        owner.released = true; current = null;
      }
    }
    void normal() throws Exception {
      Owner owner = bindWorker(new Binder()); open(owner);
      require(queue(owner, 1, 0) == Wire.OK);
      require(owner.done.await(10, TimeUnit.SECONDS));
      Packet queued = owner.packets.peek(); require(accepts(owner, queued));
      require(!owner.receive(new Packet(owner.identity, owner.binder, 999, Wire.STARTED)));
      synchronized (slot) { step = "normal.queue-delayed"; }
      require(queue(owner, 4, 2) == Wire.OK);
      synchronized (slot) { step = "normal.await-delayed-start"; }
      require(owner.await(4, Wire.STARTED));
      revoke(owner); require(!accepts(owner, queued));
      require(call(owner, Wire.DELIVER) == Wire.OK);
      require(owner.await(4, Wire.DONE));
      synchronized (slot) { require(owner.lateRejected > 0); }
      int closed = call(owner, Wire.CLOSE);
      for (int i = 0; closed == Wire.PENDING && i < 10; i++) closed = call(owner, Wire.CLOSE);
      require(closed == Wire.CLOSED);
      require(call(owner, Wire.CLOSE) == Wire.CLOSED); // Lost close reply is reconcilable.
      require(!mayBegin()); // This probe consumes each worker process once.
      killAndJoin(owner); groups++;
    }
    void blocked() throws Exception {
      Owner owner = bindWorker(new Binder()); open(owner);
      require(queue(owner, 2, 1) == Wire.OK);
      require(owner.started.await(10, TimeUnit.SECONDS));
      require(queue(owner, 3, 0) == Wire.OK);
      require(queue(owner, 3, 0) == Wire.REFUSED);
      revoke(owner);
      require(call(owner, Wire.REVOKE) == Wire.PENDING);
      require(call(owner, Wire.QUERY) == Wire.REFUSED);
      require(call(owner, Wire.CLOSE) == Wire.PENDING);
      require(!mayBegin());
      for (Packet packet : owner.packets) require(!accepts(owner, packet));
      killAndJoin(owner);
      for (Packet packet : owner.packets) require(packet.request != 3 && packet.stage != Wire.DONE);
      groups++;
    }
    void clientDeath() throws Exception {
      CountDownLatch connected = new CountDownLatch(1), clientDied = new CountDownLatch(1);
      AtomicReference<IBinder> client = new AtomicReference<>();
      Binding binding = new Binding();
      ServiceConnection connection = new ServiceConnection() {
        @Override public void onServiceConnected(ComponentName name, IBinder value) {
          synchronized (slot) { binding.observed = value; }
          if (client.compareAndSet(null, value)) connected.countDown();
        }
        @Override public void onServiceDisconnected(ComponentName name) {}
      };
      binding.connection = connection;
      require(bind(binding, new Intent(context, ClientLifeService.class)));
      require(connected.await(10, TimeUnit.SECONDS));
      IBinder life = client.get(); life.linkToDeath(clientDied::countDown, 0);
      Owner owner = bindWorker(life);
      require(call(owner, Wire.QUERY) == Wire.REFUSED); // Restart is empty.
      require(Wire.call(life, Wire.CLIENT_ATTACH, out -> {
        out.writeStrongBinder(owner.binder); owner.identity.write(out);
      }) == Wire.OK);
      require(call(owner, Wire.QUERY) == Wire.OK);
      revoke(owner);
      try { Wire.call(life, Wire.CLIENT_EXIT, out -> {}); } catch (RemoteException uncertain) {}
      require(clientDied.await(10, TimeUnit.SECONDS));
      require(owner.died.await(10, TimeUnit.SECONDS));
      synchronized (slot) {
        require(current == owner && owner.dead);
        current = null; owner.released = true;
      }
      unbind(owner.binding); unbind(binding);
      groups++;
    }
    void save() throws Exception {
      JSONObject value = new JSONObject();
      synchronized (slot) {
        value.put("status", status); value.put("run_nonce", nonce);
        value.put("groups", groups); value.put("assertions", assertions);
        value.put("cleanup_pending", current != null || !bindings.isEmpty());
        value.put("pending_bindings", bindings.size()); value.put("actual_sqlite_jni_keys", "NOT_RUN");
        value.put("phase", phase); value.put("failure_class", failureClass);
        value.put("step", step); value.put("failure_origin", failureOrigin);
        value.put("last_rpc", lastRpc); value.put("last_reply", lastReply); value.put("last_request", lastRequest);
        value.put("activity_cancelled", activityCancelled); value.put("failure_was_aborted", failureWasAborted);
        value.put("failure_owner_dead", failureOwnerDead); value.put("failure_owner_revoked", failureOwnerRevoked);
        value.put("deadline_expired", deadlineExpired); value.put("observer_destructions", observerDestructions);
        value.put("observer_changing_config", observerChangingConfig); value.put("observer_finishing", observerFinishing);
        value.put("observer_configuration_mask", observerConfigurationMask);
        value.put("ownership_model", "application-owned");
        value.put("production_ui_lifecycle", "NOT_RUN");
      }
      File folder = context.createDeviceProtectedStorageContext().getFilesDir();
      File temporary = new File(folder, "index-worker-result.tmp");
      File destination = new File(folder, "index-worker-result.json");
      try {
        try (FileOutputStream out = new FileOutputStream(temporary)) {
          out.write(value.toString().getBytes(StandardCharsets.UTF_8)); out.getFD().sync();
        }
        if (!temporary.renameTo(destination)) throw new IllegalStateException("Public result publication");
      } catch (Exception unavailable) {
        value.put("status", "RESULT_UNAVAILABLE");
        throw unavailable;
      } finally {
        // Generated counts/status/nonce ONLY. Never port this public diagnostic
        // channel to actual metadata, documents, keys or provider credentials.
        Log.i("DocSafeWorkerProbeResult", value.toString());
      }
    }
    void cancelIfRunning(boolean fromActivity) {
      final Owner owner;
      final List<Binding> ownedBindings;
      synchronized (slot) {
        if (finished) return;
        activityCancelled |= fromActivity;
        aborted = true; owner = current;
        ownedBindings = new ArrayList<>(bindings);
        if (owner != null) { owner.admitted = false; owner.revoked = true; }
      }
      for (Binding binding : ownedBindings) {
        try { unbind(binding); } catch (RuntimeException retainedFailure) {}
      }
      if (owner != null) new Thread(() -> {
        try { call(owner, Wire.TERMINATE); } catch (RemoteException ignored) {}
      }, "DocSafe-generated-revoke").start();
      // Static Run retains uncertain owner; Activity recreation never resets it.
    }
    void execute() {
      try {
        synchronized (slot) { phase = "normal"; }
        normal();
        synchronized (slot) { phase = "blocked"; }
        blocked();
        synchronized (slot) { phase = "client-death"; }
        clientDeath();
        synchronized (slot) { phase = "complete"; }
        synchronized (slot) {
          require(current == null && bindings.isEmpty() && groups == 3 && !deadlineExpired);
          status = "PASS_BINDER_SIMULATION"; finished = true;
        }
      } catch (Throwable error) {
        synchronized (slot) {
          status = "INCONCLUSIVE_OR_FAILED"; failureClass = error.getClass().getSimpleName();
          failureWasAborted = aborted;
          failureOwnerDead = current != null && current.dead;
          failureOwnerRevoked = current != null && current.revoked;
          StackTraceElement[] trace = error.getStackTrace();
          if (trace.length > 0) failureOrigin = trace[0].getClassName() + ":" + trace[0].getLineNumber();
        }
        cancelIfRunning(false);
      } finally {
        synchronized (slot) { finished = true; }
        deadlineHandler.removeCallbacks(deadline);
        try { save(); } catch (Throwable error) { synchronized (slot) { status = "RESULT_UNAVAILABLE"; } }
        show();
      }
    }
  }
}
