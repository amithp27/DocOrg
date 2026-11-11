import dev.docorg.docorg.source.ExperimentalSourceMetadata;
import java.io.IOException;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.concurrent.atomic.AtomicInteger;

/** Actual shared policy with fake rows only; not an Android provider test. */
public final class SourceMetadataProof {
    private static final long MAX = 262144000L;
    private static void require(boolean value) { if (!value) throw new AssertionError("Metadata policy"); }
    private interface Action { void run() throws Exception; }
    private static void refuses(Action action) throws Exception {
        boolean failed = false;
        try { action.run(); } catch (Exception expected) { failed = true; }
        require(failed);
    }
    private static final class Row implements ExperimentalSourceMetadata.Row {
        final Map<String, Object> values = new HashMap<>();
        final String[] columns = {ExperimentalSourceMetadata.NAME, ExperimentalSourceMetadata.SIZE, ExperimentalSourceMetadata.MIME};
        boolean empty, failRead, failClose;
        int closes;
        Runnable entered = () -> {};
        Row(Object name, Object size, Object mime) {
            values.put(columns[0], name); values.put(columns[1], size); values.put(columns[2], mime);
        }
        public boolean first() { entered.run(); return !empty; }
        public int column(String key) {
            for (int i = 0; i < columns.length; i++) if (columns[i].equals(key) && values.containsKey(key)) return i;
            return -1;
        }
        public boolean isNull(int index) { return values.get(columns[index]) == null; }
        public String text(int index) throws IOException {
            if (failRead) throw new IOException("Generated row failure");
            return (String)values.get(columns[index]);
        }
        public long number(int index) { return (Long)values.get(columns[index]); }
        public void close() throws IOException { closes++; if (failClose) throw new IOException("Generated close failure"); }
    }
    private static ExperimentalSourceMetadata read(Row row) throws Exception {
        ExperimentalSourceMetadata.Owner owner = new ExperimentalSourceMetadata.Owner();
        ExperimentalSourceMetadata result = ExperimentalSourceMetadata.read(() -> row, owner, MAX, () -> {});
        require(owner.released()); return result;
    }
    public static void main(String[] args) throws Exception {
        for (String mime : new String[] {"application/pdf", "image/jpeg", "image/png"}) {
            Row row = new Row("परिवार.png", MAX, mime);
            ExperimentalSourceMetadata value = read(row);
            require(value.name.equals("परिवार.png") && value.sizeHint == MAX && value.mediaType.equals(mime) && row.closes == 1);
        }
        // Null/empty and omitted columns remain hints, never content authority.
        require(ExperimentalSourceMetadata.read(() -> null, new ExperimentalSourceMetadata.Owner(), MAX, () -> {}).name.equals("Document"));
        Row empty = new Row(null, null, null); empty.empty = true;
        require(read(empty).sizeHint == null && empty.closes == 1);
        Row omitted = new Row("example", null, "text/plain"); omitted.values.remove(ExperimentalSourceMetadata.MIME);
        ExperimentalSourceMetadata unknown = read(omitted);
        require(unknown.name.equals("example") && unknown.sizeHint == null && unknown.mediaType == null);
        require(read(new Row(null, null, null)).name.equals("Document"));
        require(read(new Row("example", 0L, "application/PDF")).mediaType == null);
        // Valid Unicode survives; invalid/control/oversized names use fallback.
        String emoji = new String(Character.toChars(0x1f512));
        require(read(new Row(emoji.repeat(100), 1L, null)).name.equals(emoji.repeat(100)));
        for (String name : new String[] {"", " ", "\u00a0", "bad\nname", "bad\u007f", "\ud800", "\udc00", "a".repeat(241), "界".repeat(240)}) {
            Row row = new Row(name, 1L, null);
            require(read(row).name.equals("Document") && row.closes == 1);
        }
        for (long size : new long[] {-1, MAX + 1}) {
            Row row = new Row("example", size, null);
            refuses(() -> read(row)); require(row.closes == 1);
        }
        AtomicInteger queries = new AtomicInteger();
        refuses(() -> ExperimentalSourceMetadata.read(() -> { queries.incrementAndGet(); throw new IllegalArgumentException("Projection refused"); }, new ExperimentalSourceMetadata.Owner(), MAX, () -> {}));
        require(queries.get() == 1); // No implicit retry, alternate query or getType.
        queries.set(0);
        refuses(() -> ExperimentalSourceMetadata.read(() -> { queries.incrementAndGet(); return null; }, new ExperimentalSourceMetadata.Owner(), MAX, () -> { throw new IllegalStateException("Already revoked"); }));
        require(queries.get() == 0);
        AtomicBoolean active = new AtomicBoolean(true);
        Row late = new Row("example", 1L, "image/png"); late.entered = () -> active.set(false);
        refuses(() -> ExperimentalSourceMetadata.read(() -> late, new ExperimentalSourceMetadata.Owner(), MAX, () -> {
            if (!active.get()) { require(late.closes == 1); throw new IllegalStateException("Late metadata"); }
        }));
        require(late.closes == 1);
        Row bad = new Row("example", 1L, "image/png"); bad.failRead = true; bad.failClose = true;
        ExperimentalSourceMetadata.Owner retained = new ExperimentalSourceMetadata.Owner();
        try { ExperimentalSourceMetadata.read(() -> bad, retained, MAX, () -> {}); throw new AssertionError("Failed row accepted"); }
        catch (IOException expected) { require(bad.closes == 1 && expected.getSuppressed().length == 1); }
        require(!retained.released());
        AtomicInteger replacement = new AtomicInteger();
        refuses(() -> ExperimentalSourceMetadata.read(() -> { replacement.incrementAndGet(); return null; }, retained, MAX, () -> {}));
        require(replacement.get() == 0 && !retained.released());
        bad.failClose = false; retained.close();
        require(retained.released() && bad.closes == 2);
        ExperimentalSourceMetadata.Owner cancelled = new ExperimentalSourceMetadata.Owner();
        Row acquiredLate = new Row("example", 1L, null);
        refuses(() -> ExperimentalSourceMetadata.read(() -> {
            cancelled.close(); require(!cancelled.released()); return acquiredLate;
        }, cancelled, MAX, () -> {}));
        require(cancelled.released() && acquiredLate.closes == 1);
        System.out.println("PASS_SOURCE_METADATA_POLICY groups=10 android_provider_and_intake=false");
    }
}
