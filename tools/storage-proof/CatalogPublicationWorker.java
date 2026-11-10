import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.IOException;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;

/** Host-only controlled fixture bridge. Carries ciphertext; never vault keys.
 * The Dart test authenticates/verifies under this held lease before commit.
 * Not a production Android channel, native session identity or proof verifier.
 */
public final class CatalogPublicationWorker {
    private static byte[] bounded(Path path) throws IOException {
        if (Files.size(path) < 1 || Files.size(path) > ExperimentalStorageCoordinator.MAX_HEAD_BYTES)
            throw new IOException("Head fixture bounds");
        return Files.readAllBytes(path);
    }
    public static void main(String[] args) throws Exception {
        if (args.length != 3) throw new IllegalArgumentException("Synthetic fixture arguments");
        Path store = Path.of(args[0]).toRealPath(), fixtures = Path.of(args[1]).toRealPath();
        String stop = args[2];
        ExperimentalStorageCoordinator.Checkpoint checkpoint = step -> {
            if (step.equals(stop)) Runtime.getRuntime().halt(73);
        };
        try (ExperimentalStorageCoordinator.Lease lease = ExperimentalStorageCoordinator.acquire(store, root -> {
            try (FileChannel directory = FileChannel.open(root, StandardOpenOption.READ)) { directory.force(true); }
        })) {
            BufferedReader input = new BufferedReader(new InputStreamReader(System.in));
            System.out.println("READY"); System.out.flush();
            for (String command; (command = input.readLine()) != null;) {
                try {
                    if (command.startsWith("install ")) {
                        String id = command.substring(8);
                        if (!id.matches("[0-9a-f]{32}")) throw new IOException("Invalid fixture ID");
                        try (InputStream bytes = Files.newInputStream(fixtures.resolve(id + ".cipher"))) {
                            lease.installObject(id, bytes, () -> {}, checkpoint);
                        }
                        System.out.println("INSTALLED");
                    } else if (command.equals("commit")) {
                        Path previous = fixtures.resolve("expected.head");
                        byte[] expected = Files.exists(previous) ? bounded(previous) : null;
                        lease.commitHead(expected, bounded(fixtures.resolve("next.head")), () -> {}, () -> {}, checkpoint);
                        System.out.println("COMMITTED");
                    } else if (command.equals("cancel")) {
                        lease.invalidateAndAwait(); System.out.println("CANCELLED");
                    } else if (command.equals("quit")) { return; }
                    else throw new IOException("Unknown synthetic command");
                } catch (IOException failure) {
                    // Commit may be ambiguous after head rename. Parent reconciles
                    // authenticated head; this message never authorizes retry/GC.
                    System.out.println("REJECTED");
                }
                System.out.flush();
            }
        }
    }
}
