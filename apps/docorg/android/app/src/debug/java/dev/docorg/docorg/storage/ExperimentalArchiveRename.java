package dev.docorg.docorg.storage;

import java.io.IOException;
import java.nio.file.Path;

/** API30+ Android publication primitive, loaded only by the gated archive flow. */
public final class ExperimentalArchiveRename {
    private ExperimentalArchiveRename() { }
    private static final class Library {
        static { System.loadLibrary("docsafe_archive"); }
        static void ensureLoaded() { }
    }
    private static native void renameNoReplace(String source, String target) throws IOException;
    public static boolean publish(Path source, Path target) throws IOException {
        try {
            Library.ensureLoaded();
            renameNoReplace(source.toString(), target.toString());
        } catch (LinkageError unavailable) {
            throw new IOException("Archive publication primitive unavailable", unavailable);
        }
        return true; // No fallible work after rename, before the owner's state update.
    }
}
