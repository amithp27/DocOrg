package dev.docorg.docorg;
import java.nio.file.Path;
import java.io.IOException;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
/** Host directory-sync shim only; actual coordinator handles real files. */
public final class StorageProofIo {
    public static final StorageProofIo INSTANCE = new StorageProofIo();
    public void sync(Path ignored) {}
    public ExperimentalStorageCoordinator.Lease acquire(Path root) throws IOException {
        return ExperimentalStorageCoordinator.acquire(root, this::sync);
    }
}
