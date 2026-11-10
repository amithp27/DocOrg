import dev.docorg.docorg.source.ExperimentalGeneratedSource;
import java.io.IOException;
import java.io.InputStream;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;

public final class GeneratedSourceProof {
    interface Action { void run() throws Exception; }
    static void require(boolean value) { if (!value) throw new AssertionError(); }
    static void refuses(Action action) throws Exception {
        try { action.run(); throw new AssertionError("Expected refusal"); } catch (IOException expected) { }
    }
    public static void main(String[] args) throws Exception {
        Path root = Path.of(args[0]).toRealPath();
        for (long size : new long[]{1, 65536, 65537, ExperimentalGeneratedSource.MAX_BYTES}) {
            ExperimentalGeneratedSource source = ExperimentalGeneratedSource.create(root, size, () -> true);
            Path file = source.file(), directory = file.getParent();
            require(Files.getPosixFilePermissions(file).equals(java.nio.file.attribute.PosixFilePermissions.fromString("rw-------")));
            long total = 0;
            try (InputStream input = Files.newInputStream(file)) {
                byte[] block = new byte[65536]; int count;
                while ((count = input.read(block)) != -1)
                    for (int i = 0; i < count; i++, total++) require((block[i] & 255) == total % 251);
            }
            require(total == size); source.close(); source.close(); require(!Files.exists(directory));
            refuses(source::file);
        }
        refuses(() -> ExperimentalGeneratedSource.create(root, 0, () -> true));
        refuses(() -> ExperimentalGeneratedSource.create(root, ExperimentalGeneratedSource.MAX_BYTES + 1, () -> true));
        refuses(() -> ExperimentalGeneratedSource.create(root, 5, () -> false));
        AtomicInteger checks = new AtomicInteger();
        refuses(() -> ExperimentalGeneratedSource.create(root, ExperimentalGeneratedSource.MAX_BYTES, () -> checks.incrementAndGet() < 5));
        try (var entries = Files.list(root)) { require(entries.findAny().isEmpty()); }
        Path link = root.resolve("link"); Files.createSymbolicLink(link, root);
        refuses(() -> ExperimentalGeneratedSource.create(link, 5, () -> true)); Files.delete(link);
        List<ExperimentalGeneratedSource> held = new ArrayList<>();
        for (int i=0;i<4;i++) held.add(ExperimentalGeneratedSource.create(root,1,()->true));
        refuses(() -> ExperimentalGeneratedSource.create(root,1,()->true));
        for (var source:held) source.close();
        var source = ExperimentalGeneratedSource.create(root,5,()->true);
        Path directory = source.file().getParent(), extra = directory.resolve("unexpected");
        Files.write(extra,new byte[]{9}); refuses(source::close); require(Files.exists(extra));
        Files.delete(extra); source.close();
        source = ExperimentalGeneratedSource.create(root,5,()->true);
        directory = source.file().getParent(); Path moved = root.resolve("held-original");
        Files.move(directory,moved); Files.createDirectory(directory);
        Path foreign = directory.resolve("input.bin"); Files.write(foreign,new byte[]{8});
        ExperimentalGeneratedSource owned = source; refuses(owned::close); require(Files.readAllBytes(foreign)[0] == 8);
        Files.delete(foreign); Files.delete(directory); Files.move(moved,directory); source.close();
        System.out.println("PASS: generated source exact pattern/bounds, cancellation, private modes, orphan cap, symlink/refused replacement and retryable nonrecursive cleanup");
    }
}
