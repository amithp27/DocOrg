import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;

/** Host-only generated archive finalization proof. Isolated fixture directory,
 * no Android/SAF admission, no keys/plaintext, and no overwrite fallback.
 * The harness owns this directory; no concurrent same-UID writer is allowed.
 */
public final class ArchiveDestinationWorker {
    private static Object identity(Path path, boolean directory) throws IOException {
        BasicFileAttributes attrs = Files.readAttributes(path, BasicFileAttributes.class,
                LinkOption.NOFOLLOW_LINKS);
        if ((directory ? !attrs.isDirectory() : !attrs.isRegularFile()) || attrs.fileKey() == null)
            throw new IOException("Unsupported generated fixture identity");
        return attrs.fileKey();
    }
    private static void sync(Path directory) throws IOException {
        try (FileChannel channel = FileChannel.open(directory, StandardOpenOption.READ)) {
            channel.force(true);
        }
    }
    private static void checkpoint(String actual, String stop) {
        if (actual.equals(stop)) Runtime.getRuntime().halt(73);
    }
    public static void main(String[] args) throws Exception {
        if (args.length != 3) throw new IllegalArgumentException("Generated fixture arguments");
        Path root = Path.of(args[0]).toAbsolutePath().normalize();
        if (!root.equals(root.toRealPath())) throw new IOException("Aliased fixture directory");
        Object rootKey = identity(root, true);
        Path stage = root.resolve("candidate.pending"), output = root.resolve("candidate.dsafe");
        Object stageKey = identity(stage, false);
        long size = Files.size(stage);
        if (size < 1 || size > 8L*1024*1024*1024+1024*1024)
            throw new IOException("Generated archive bounds");
        if (args[1].equals("seal")) {
            try (FileChannel channel = FileChannel.open(stage, StandardOpenOption.WRITE,
                    LinkOption.NOFOLLOW_LINKS)) { channel.force(true); }
            if (!rootKey.equals(identity(root,true)) || !stageKey.equals(identity(stage,false)))
                throw new IOException("Fixture identity changed");
            sync(root);
            System.out.println("SEALED");
        } else if (args[1].equals("publish")) {
            if (!rootKey.equals(identity(root,true)) || !stageKey.equals(identity(stage,false)))
                throw new IOException("Fixture identity changed");
            // Atomic createLink refuses existing files/symlinks. A lost reply
            // retains both names for reconciliation; there is no rename fallback.
            Files.createLink(output, stage);
            checkpoint("linked",args[2]);
            sync(root);
            checkpoint("link_synced",args[2]);
            if (!stageKey.equals(identity(output,false)) || !stageKey.equals(identity(stage,false)))
                throw new IOException("Publication identity changed");
            Files.delete(stage);
            checkpoint("stage_removed",args[2]);
            sync(root);
            checkpoint("published",args[2]);
            System.out.println("PUBLISHED");
        } else throw new IOException("Unknown generated operation");
    }
}
