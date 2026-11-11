package dev.docsafe.indexworkerprobe;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.Binder;
import android.os.Bundle;
import android.os.CancellationSignal;
import android.os.OperationCanceledException;
import android.os.ParcelFileDescriptor;
import android.os.Process;
import android.provider.OpenableColumns;
import android.provider.DocumentsContract;
import java.io.FileNotFoundException;
import java.util.Arrays;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

/** Nonexported separate-process metadata fixture. No document bytes or keys. */
public final class MetadataFixtureProvider extends ContentProvider {
    static final String AUTHORITY = "dev.docsafe.indexworkerprobe.metadata";
    private static final String NAME = OpenableColumns.DISPLAY_NAME, SIZE = OpenableColumns.SIZE;
    private static final String MIME = DocumentsContract.Document.COLUMN_MIME_TYPE;
    private final AtomicInteger queries = new AtomicInteger(), cancels = new AtomicInteger();
    private final AtomicInteger active = new AtomicInteger(), cursors = new AtomicInteger(), closes = new AtomicInteger();
    private final AtomicInteger types = new AtomicInteger(), opens = new AtomicInteger(), signals = new AtomicInteger();
    private final AtomicInteger ready = new AtomicInteger();
    private volatile String mode = "valid_png";
    private volatile CountDownLatch release = new CountDownLatch(1);
    private static void owner() {
        if (Binder.getCallingUid() != Process.myUid()) throw new SecurityException("Generated provider owner");
    }
    @Override public boolean onCreate() { return true; }
    @Override public Bundle call(String method, String arg, Bundle extras) {
        owner();
        Bundle result = new Bundle();
        if ("setup".equals(method)) {
            if (active.get() != 0 || cursors.get() != 0) throw new IllegalStateException("Fixture query cleanup pending");
            if (arg == null || !Arrays.asList("valid_png", "valid_jpeg", "valid_pdf", "missing_mime", "nulls",
                "invalid_name", "unknown_type", "negative_size", "large_size", "projection_reject",
                "cancel_honor", "cancel_ignore").contains(arg)) throw new IllegalArgumentException("Fixture mode");
            mode = arg; release = new CountDownLatch(1);
            queries.set(0); cancels.set(0); closes.set(0); signals.set(0); types.set(0); opens.set(0); ready.set(0);
        } else if ("release".equals(method)) release.countDown();
        else if (!"stats".equals(method)) throw new IllegalArgumentException("Fixture control");
        result.putInt("queries", queries.get()); result.putInt("cancels", cancels.get());
        result.putInt("active", active.get()); result.putInt("cursors", cursors.get()); result.putInt("closes", closes.get());
        result.putInt("types", types.get()); result.putInt("opens", opens.get()); result.putInt("signals", signals.get());
        result.putInt("provider_pid", Process.myPid()); result.putInt("provider_uid", Process.myUid());
        result.putInt("ready", ready.get());
        return result;
    }
    @Override public Cursor query(Uri uri, String[] projection, String selection, String[] args, String sort,
                                  CancellationSignal signal) {
        owner(); queries.incrementAndGet(); active.incrementAndGet();
        final String selected = mode;
        final CountDownLatch gate = release;
        try {
            if (!AUTHORITY.equals(uri.getAuthority()) || !"/metadata".equals(uri.getPath()) ||
                selection != null || args != null || sort != null ||
                !Arrays.equals(projection, new String[] {NAME, SIZE, MIME}))
                throw new IllegalArgumentException("Fixture query contract");
            if (signal == null) throw new IllegalArgumentException("Cancellation signal missing");
            signals.incrementAndGet();
            signal.setOnCancelListener(() -> {
                cancels.incrementAndGet();
                if ("cancel_honor".equals(selected)) gate.countDown();
            });
            if (selected.startsWith("cancel_")) {
                ready.set(1); // Listener installed; this query owns the blocked gate.
                try {
                    if (!gate.await(30, TimeUnit.SECONDS)) throw new IllegalStateException("Fixture release deadline");
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt(); throw new OperationCanceledException();
                }
                if ("cancel_honor".equals(selected) && signal.isCanceled()) throw new OperationCanceledException();
            }
            if ("projection_reject".equals(selected)) throw new IllegalArgumentException("Projection rejected");
            String[] columns = "missing_mime".equals(selected) ? new String[] {NAME, SIZE} : new String[] {NAME, SIZE, MIME};
            AtomicBoolean closed = new AtomicBoolean();
            MatrixCursor cursor = new MatrixCursor(columns, 1) {
                @Override public void close() {
                    super.close();
                    if (closed.compareAndSet(false, true)) { closes.incrementAndGet(); cursors.decrementAndGet(); }
                }
            };
            Object name = "invalid_name".equals(selected) ? "bad\nname" : "Generated metadata.png";
            Object size = "negative_size".equals(selected) ? -1L : "large_size".equals(selected) ? 262144001L : 196625L;
            Object mime = "valid_pdf".equals(selected) ? "application/pdf" : "valid_jpeg".equals(selected) ? "image/jpeg"
                : "unknown_type".equals(selected) ? "text/plain" : "image/png";
            if ("nulls".equals(selected)) { name = null; size = null; mime = null; }
            cursor.addRow(columns.length == 2 ? new Object[] {name, size} : new Object[] {name, size, mime});
            cursors.incrementAndGet();
            return cursor;
        } finally { ready.set(0); active.decrementAndGet(); }
    }
    @Override public Cursor query(Uri uri, String[] projection, String selection, String[] args, String sort) {
        throw new IllegalStateException("Uncancellable fixture query refused");
    }
    @Override public String getType(Uri uri) { owner(); types.incrementAndGet(); throw new UnsupportedOperationException("getType forbidden"); }
    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        owner(); opens.incrementAndGet(); throw new FileNotFoundException("No fixture document bytes");
    }
    @Override public Uri insert(Uri uri, ContentValues values) { throw new UnsupportedOperationException(); }
    @Override public int delete(Uri uri, String selection, String[] args) { throw new UnsupportedOperationException(); }
    @Override public int update(Uri uri, ContentValues values, String selection, String[] args) { throw new UnsupportedOperationException(); }
}
