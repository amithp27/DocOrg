package dev.docsafe.indexworkerprobe;

import android.app.Activity;
import android.content.Context;
import android.net.Uri;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.os.Process;
import android.util.Log;
import android.widget.TextView;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import org.json.JSONObject;
import dev.docorg.docorg.source.ExperimentalAndroidSourceMetadata;
import dev.docorg.docorg.source.ExperimentalSourceMetadata;

/** Application-owned generated provider test; Activity is an observer only. */
public final class MetadataProbeActivity extends Activity {
    private static Test retained;
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        TextView text = new TextView(this); text.setTextSize(20); text.setPadding(24, 48, 24, 24);
        text.setText("Generated metadata/provider test. No documents or wallet keys."); setContentView(text);
        String nonce = getIntent().getStringExtra("run_nonce");
        if (nonce == null || !nonce.matches("[0-9a-f]{32}")) return;
        if (retained == null) {
            retained = new Test(getApplicationContext(), nonce); retained.start();
        }
    }
    private static final class Test {
        final Context context;
        final String nonce;
        final Uri uri = Uri.parse("content://" + MetadataFixtureProvider.AUTHORITY + "/metadata");
        final Object lock = new Object();
        final ExecutorService io = Executors.newSingleThreadExecutor();
        final Handler timer = new Handler(Looper.getMainLooper());
        Job current;
        boolean expired, finished;
        int groups, assertions;
        String phase = "initial", failure = "", status = "RUNNING";
        final Runnable watchdog = () -> {
            final Job job;
            synchronized (lock) { if (finished) return; expired = true; job = current; }
            if (job != null) { job.live.set(false); job.signal.cancel(); }
            try { control("release", null); } catch (RuntimeException ignored) {}
        };
        Test(Context context, String nonce) { this.context = context; this.nonce = nonce; }
        void start() {
            if (!timer.postDelayed(watchdog, 45000)) throw new IllegalStateException("Metadata watchdog unavailable");
            new Thread(this::execute, "DocSafe-generated-metadata").start();
        }
        void check(boolean value) {
            synchronized (lock) {
                if (!value || expired) throw new IllegalStateException("Generated metadata assertion");
                assertions++;
            }
        }
        Bundle control(String command, String mode) {
            Bundle result = context.getContentResolver().call(uri, command, mode, null);
            if (result == null) throw new IllegalStateException("Fixture control unavailable");
            return result;
        }
        Bundle stats() { return control("stats", null); }
        void cleanStats(boolean cursor) {
            Bundle value = stats();
            check(value.getInt("queries") == 1 && value.getInt("signals") == 1);
            check(value.getInt("active") == 0 && value.getInt("cursors") == 0);
            check(value.getInt("types") == 0 && value.getInt("opens") == 0);
            check(value.getInt("provider_pid") > 0 && value.getInt("provider_pid") != Process.myPid());
            check(value.getInt("provider_uid") == Process.myUid());
            if (cursor) check(value.getInt("closes") == 1);
        }
        final class Job {
            final AtomicBoolean live = new AtomicBoolean(true);
            final CancellationSignal signal = new CancellationSignal();
            final ExperimentalSourceMetadata.Owner cleanup = new ExperimentalSourceMetadata.Owner();
            final FutureTask<ExperimentalSourceMetadata> task = new FutureTask<>(() ->
                ExperimentalAndroidSourceMetadata.read(context.getContentResolver(), uri, signal, cleanup, 262144000L,
                    () -> { if (!live.get()) throw new IllegalStateException("Metadata test revoked"); }));
        }
        Job begin() {
            Job job = new Job();
            synchronized (lock) {
                if (current != null || expired) throw new IllegalStateException("Metadata owner occupied");
                current = job; // Before scheduling query/allocation.
            }
            io.execute(job.task);
            return job;
        }
        void joined(Job job) throws Exception {
            check(job.task.isDone());
            job.cleanup.close(); check(job.cleanup.released());
            synchronized (lock) { check(current == job); current = null; }
        }
        ExperimentalSourceMetadata read() throws Exception {
            Job job = begin();
            try { return job.task.get(10, TimeUnit.SECONDS); }
            finally { if (job.task.isDone()) joined(job); }
        }
        void fallback() throws Exception {
            phase = "fallback";
            for (String mode : new String[] {"valid_png", "valid_jpeg", "valid_pdf", "missing_mime", "nulls", "invalid_name", "unknown_type"}) {
                control("setup", mode);
                ExperimentalSourceMetadata value = read();
                check(value.name.equals(mode.equals("nulls") || mode.equals("invalid_name") ? "Document" : "Generated metadata.png"));
                check(mode.equals("nulls") ? value.sizeHint == null : value.sizeHint == 196625L);
                String expected = mode.equals("valid_pdf") ? "application/pdf" : mode.equals("valid_jpeg") ? "image/jpeg"
                    : mode.equals("missing_mime") || mode.equals("nulls") || mode.equals("unknown_type") ? null : "image/png";
                check(expected == null ? value.mediaType == null : expected.equals(value.mediaType));
                cleanStats(true);
            }
            for (String mode : new String[] {"negative_size", "large_size"}) {
                control("setup", mode);
                boolean refused = false;
                try { read(); } catch (ExecutionException expected) { refused = true; }
                check(refused); cleanStats(true);
            }
            groups++;
        }
        void projection() throws Exception {
            phase = "projection"; control("setup", "projection_reject");
            boolean refused = false;
            try { read(); } catch (ExecutionException expected) { refused = true; }
            check(refused); cleanStats(false); check(stats().getInt("closes") == 0);
            groups++;
        }
        void entered() throws Exception {
            long deadline = SystemClock.elapsedRealtime() + 5000;
            while (true) {
                Bundle value = stats();
                if (value.getInt("active") == 1 && value.getInt("ready") == 1 && value.getInt("signals") == 1) break;
                if (SystemClock.elapsedRealtime() >= deadline) throw new IllegalStateException("Fixture entry deadline");
                Thread.sleep(10);
            }
        }
        void cancellation(boolean ignored) throws Exception {
            phase = ignored ? "cancel-ignored" : "cancel-honored";
            control("setup", ignored ? "cancel_ignore" : "cancel_honor");
            Job job = begin(); entered();
            job.live.set(false); job.signal.cancel(); job.cleanup.close();
            long observed = SystemClock.elapsedRealtime() + 5000;
            while (stats().getInt("cancels") == 0) {
                if (SystemClock.elapsedRealtime() >= observed) throw new IllegalStateException("Fixture cancellation deadline");
                Thread.sleep(10);
            }
            check(stats().getInt("cancels") == 1);
            if (ignored) {
                check(!job.task.isDone() && !job.cleanup.released());
                boolean refused = false;
                try { begin(); } catch (IllegalStateException expected) { refused = true; }
                check(refused); control("release", null);
            }
            boolean refused = false;
            try { job.task.get(10, TimeUnit.SECONDS); } catch (ExecutionException expected) { refused = true; }
            check(refused); joined(job); cleanStats(ignored);
            groups++;
        }
        void execute() {
            try {
                fallback(); projection(); cancellation(false); cancellation(true);
                synchronized (lock) {
                    check(current == null && groups == 4); status = "PASS_SOURCE_METADATA_QUERY";
                }
            } catch (Throwable error) { status = "INCONCLUSIVE_OR_FAILED"; failure = error.getClass().getSimpleName(); }
            finally {
                try {
                    control("release", null);
                    final Job job;
                    synchronized (lock) { job = current; }
                    if (job != null) {
                        job.live.set(false); job.signal.cancel();
                        try { job.task.get(5, TimeUnit.SECONDS); } catch (ExecutionException expected) {}
                        joined(job);
                    }
                    io.shutdown();
                    if (!io.awaitTermination(5, TimeUnit.SECONDS)) throw new IllegalStateException("Metadata IO cleanup pending");
                } catch (Throwable error) { status = "INCONCLUSIVE_OR_FAILED"; failure = error.getClass().getSimpleName(); }
                synchronized (lock) {
                    if (expired) status = "INCONCLUSIVE_OR_FAILED";
                    finished = true;
                }
                timer.removeCallbacks(watchdog);
                publish();
            }
        }
        void publish() {
            try {
                JSONObject result = new JSONObject();
                synchronized (lock) {
                    result.put("status", status); result.put("run_nonce", nonce); result.put("groups", groups);
                    result.put("assertions", assertions); result.put("phase", status.equals("PASS_SOURCE_METADATA_QUERY") ? "complete" : phase);
                    result.put("cleanup_pending", current != null); result.put("pending_queries", current == null ? 0 : 1);
                    result.put("deadline_expired", expired); result.put("failure_class", failure);
                }
                result.put("ownership_model", "application-owned"); result.put("real_intake_admitted", false);
                result.put("actual_sqlite_jni_keys", "NOT_RUN"); result.put("production_ui_lifecycle", "NOT_RUN");
                Log.i("DocSafeMetadataProbeResult", result.toString()); // Public counts/status only.
            } catch (Exception error) { Log.i("DocSafeMetadataProbeResult", "PUBLIC_RESULT_UNAVAILABLE"); }
        }
    }
}
