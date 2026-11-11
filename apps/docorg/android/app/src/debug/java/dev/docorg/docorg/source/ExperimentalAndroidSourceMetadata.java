package dev.docorg.docorg.source;

import android.content.ContentResolver;
import android.database.Cursor;
import android.net.Uri;
import android.os.CancellationSignal;
import java.util.concurrent.atomic.AtomicReference;

/** Exactly one cancellation-aware query; no getType or projection retry. */
public final class ExperimentalAndroidSourceMetadata {
    public static ExperimentalSourceMetadata read(ContentResolver resolver, Uri uri,
            CancellationSignal signal, ExperimentalSourceMetadata.Owner owner, long maximum, Runnable current) throws Exception {
        Runnable active = () -> { signal.throwIfCanceled(); current.run(); };
        return ExperimentalSourceMetadata.read(() -> {
            // Preallocate/register the wrapper before query() can allocate or
            // block. Early close must not lose a cursor returned afterward.
            return new ExperimentalSourceMetadata.Row() {
                private final AtomicReference<Cursor> cursor = new AtomicReference<>();
                private Cursor cursor() {
                    Cursor value = cursor.get();
                    if (value == null) throw new IllegalStateException("Metadata cursor unavailable");
                    return value;
                }
                @Override public boolean first() {
                    signal.throwIfCanceled();
                    Cursor value = resolver.query(uri, new String[] {ExperimentalSourceMetadata.NAME,
                        ExperimentalSourceMetadata.SIZE, ExperimentalSourceMetadata.MIME}, null, null, null, signal);
                    cursor.set(value);
                    return value != null && value.moveToFirst();
                }
                @Override public int column(String name) { return cursor().getColumnIndex(name); }
                @Override public boolean isNull(int index) { return cursor().isNull(index); }
                @Override public String text(int index) { return cursor().getString(index); }
                @Override public long number(int index) { return cursor().getLong(index); }
                @Override public void close() {
                    Cursor value = cursor.get();
                    if (value != null) { value.close(); cursor.compareAndSet(value, null); }
                }
            };
        }, owner, maximum, active);
    }
    private ExperimentalAndroidSourceMetadata() {}
}
