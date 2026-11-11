package dev.docorg.docorg.source;

import java.nio.charset.StandardCharsets;
import java.util.Arrays;

/** Untrusted source hints only, not content/decoder or provider authority. */
public final class ExperimentalSourceMetadata {
    public static final String NAME = "_display_name", SIZE = "_size", MIME = "mime_type";
    @FunctionalInterface public interface Query { Row query() throws Exception; }
    public interface Row extends AutoCloseable {
        boolean first() throws Exception;
        int column(String name) throws Exception;
        boolean isNull(int column) throws Exception;
        String text(int column) throws Exception;
        long number(int column) throws Exception;
        @Override void close() throws Exception;
    }
    /** One query reservation. Retains the exact row until acknowledged close.
     * close() revokes/attempts cleanup; released() additionally requires that
     * the query has finished. Caller joins its IO queue before retirement. */
    public static final class Owner implements AutoCloseable {
        private Row row;
        private boolean reserved, querying, revoked;
        synchronized void begin() {
            if (reserved || revoked || row != null) throw new IllegalStateException("Metadata owner occupied");
            reserved = true; querying = true;
        }
        synchronized void install(Row value) {
            if (!querying || row != null) throw new IllegalStateException("Metadata query owner");
            row = value; // Also retain a late acquisition after revocation.
        }
        synchronized void current() {
            if (revoked) throw new IllegalStateException("Metadata owner revoked");
        }
        private void closeRow() throws Exception {
            if (row != null) {
                row.close(); // A thrown close keeps the exact row for retry.
                if (!querying) row = null;
            }
        }
        synchronized void finish() throws Exception { querying = false; closeRow(); }
        @Override public synchronized void close() throws Exception { revoked = true; closeRow(); }
        public synchronized boolean released() { return !querying && row == null; }
    }
    public final String name, mediaType;
    public final Long sizeHint;

    private ExperimentalSourceMetadata(String name, Long size, String mediaType) {
        this.name = name; this.sizeHint = size; this.mediaType = mediaType;
    }
    public static ExperimentalSourceMetadata read(Query query, Owner owner, long maximum, Runnable current) throws Exception {
        if (maximum <= 0) throw new IllegalArgumentException("Source size policy");
        owner.begin();
        String name = "Document", mime = null;
        Long size = null;
        Throwable failure = null;
        try {
            owner.current(); current.run();
            Row cursor = query.query();
            owner.install(cursor);
            owner.current();
            if (cursor != null && cursor.first()) {
                int type = cursor.column(MIME), label = cursor.column(NAME), length = cursor.column(SIZE);
                if (type >= 0 && !cursor.isNull(type)) {
                    String value = cursor.text(type);
                    if ("application/pdf".equals(value) || "image/jpeg".equals(value) || "image/png".equals(value)) mime = value;
                }
                if (label >= 0 && !cursor.isNull(label)) name = cursor.text(label);
                if (length >= 0 && !cursor.isNull(length)) size = cursor.number(length);
            }
        } catch (Exception | Error error) { failure = error; throw error; }
        finally {
            try { owner.finish(); }
            catch (Exception | Error cleanup) {
                if (failure != null) failure.addSuppressed(cleanup);
                else throw cleanup;
            }
        }
        // Late metadata never becomes a returned capability; cursor cleanup
        // precedes this check, and caller retains its query owner until joined.
        owner.current(); current.run();
        if (!safeName(name)) name = "Document";
        if (size != null && (size < 0 || size > maximum)) throw new IllegalArgumentException("Source size hint bounds");
        return new ExperimentalSourceMetadata(name, size, mime);
    }
    private static boolean safeName(String value) {
        if (value == null || value.isEmpty() || value.length() > 240) return false;
        boolean blank = true;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (c < 32 || c == 127) return false;
            if (!Character.isWhitespace(c) && !Character.isSpaceChar(c)) blank = false;
            if (Character.isHighSurrogate(c)) {
                if (++i >= value.length() || !Character.isLowSurrogate(value.charAt(i))) return false;
            } else if (Character.isLowSurrogate(c)) return false;
        }
        if (blank) return false;
        byte[] bytes = value.getBytes(StandardCharsets.UTF_8);
        try { return bytes.length <= 480; }
        finally { Arrays.fill(bytes, (byte)0); }
    }
}
