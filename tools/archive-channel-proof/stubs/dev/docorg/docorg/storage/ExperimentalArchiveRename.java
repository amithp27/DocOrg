package dev.docorg.docorg.storage;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;

/** Host-only primitive shim: explicit source consumption, NOT Android evidence. */
public final class ExperimentalArchiveRename {
    public static boolean publish(Path source, Path target) throws IOException {
        Files.createLink(target, source);
        Files.delete(source);
        return true;
    }
}
