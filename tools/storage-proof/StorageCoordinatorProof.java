import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import dev.docorg.docorg.storage.ExperimentalStorageCoordinator.Lease;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.channels.FileChannel;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.MessageDigest;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;

/** Public synthetic bytes only; host process-exit evidence, not power-loss evidence. */
@SuppressWarnings("try")
public final class StorageCoordinatorProof {
    static final String OLD = "00000000000000000000000000000001";
    static final String NEW = "00000000000000000000000000000002";
    static final byte[] OLD_BYTES = new byte[] {1, 2, 3};
    static final byte[] NEW_BYTES = new byte[131072];
    static final List<String> STEPS = Arrays.asList("object_created", "object_chunk",
            "object_synced", "object_closed", "object_directory_synced", "head_synced",
            "head_renamed", "head_directory_synced");

    static void sync(Path root) throws IOException {
        try (FileChannel directory = FileChannel.open(root, StandardOpenOption.READ)) {
            directory.force(true);
        }
    }
    static Lease acquire(Path root) throws IOException {
        return ExperimentalStorageCoordinator.acquire(root, StorageCoordinatorProof::sync);
    }
    static byte[] head(String id, byte[] bytes) throws Exception {
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
        byte[] result = new byte[64];
        System.arraycopy(id.getBytes(java.nio.charset.StandardCharsets.US_ASCII), 0, result, 0, 32);
        System.arraycopy(digest, 0, result, 32, 32);
        return result;
    }
    static void verify(Lease lease) throws IOException {
        byte[] current = lease.readHead();
        if (current == null || current.length != 64) throw new IOException("Invalid synthetic head");
        String id = new String(current, 0, 32, java.nio.charset.StandardCharsets.US_ASCII);
        try (InputStream input = lease.readObject(id)) {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] chunk = new byte[65536];
            for (int count; (count = input.read(chunk)) != -1;) digest.update(chunk, 0, count);
            if (!MessageDigest.isEqual(digest.digest(), Arrays.copyOfRange(current, 32, 64)))
                throw new IOException("Committed synthetic object corrupt");
        } catch (java.security.NoSuchAlgorithmException error) { throw new IOException(error); }
    }
    static Process child(Path root, String action) throws IOException {
        return new ProcessBuilder(Path.of(System.getProperty("java.home"), "bin", "java").toString(),
                "-cp", System.getProperty("java.class.path"), "StorageCoordinatorProof",
                root.toString(), action).redirectError(ProcessBuilder.Redirect.INHERIT).start();
    }
    static void expectFailure(Throwing action) throws Exception {
        try { action.run(); } catch (IOException expected) { return; }
        throw new AssertionError("Expected safe failure");
    }
    interface Throwing { void run() throws Exception; }
    static void require(boolean value) { if (!value) throw new AssertionError(); }
    static void clean(Path root) throws IOException {
        try (java.util.stream.Stream<Path> paths = Files.walk(root)) {
            for (Path path : paths.sorted(java.util.Comparator.reverseOrder()).toList()) Files.delete(path);
        }
    }
    static void seed(Path root) throws Exception {
        try (Lease lease = acquire(root)) {
            lease.publish(OLD, new ByteArrayInputStream(OLD_BYTES), null, head(OLD, OLD_BYTES),
                    () -> {}, step -> {});
        }
    }
    public static void main(String[] args) throws Exception {
        if (args.length == 2) {
            Path root = Path.of(args[0]);
            String action = args[1];
            try (Lease lease = acquire(root)) {
                if (action.equals("try")) return;
                if (action.equals("hold")) {
                    System.out.println("READY"); System.out.flush();
                    System.in.read(); return;
                }
                lease.publish(NEW, new ByteArrayInputStream(NEW_BYTES), head(OLD, OLD_BYTES),
                        head(NEW, NEW_BYTES), () -> {}, step -> {
                            if (step.equals(action)) Runtime.getRuntime().halt(73);
                        });
            } catch (IOException expected) { System.exit(74); }
            return;
        }
        int passed = 0;
        for (String step : STEPS) {
            Path root = Files.createTempDirectory("docsafe-publication-proof-").toRealPath();
            try {
                seed(root);
                Process process = child(root, step);
                require(process.waitFor(20, TimeUnit.SECONDS));
                require(process.exitValue() == 73);
                try (Lease lease = acquire(root)) {
                    verify(lease);
                    boolean committed = step.equals("head_renamed") || step.equals("head_directory_synced");
                    require(Arrays.equals(lease.readHead(), committed ? head(NEW, NEW_BYTES) : head(OLD, OLD_BYTES)));
                    lease.recoverTemporary(() -> verify(lease));
                    require(lease.recoverTemporary(() -> verify(lease)) == 0);
                    require(Files.exists(root.resolve(OLD + ".enc")));
                }
                passed++;
            } finally { clean(root); }
        }
        Path root = Files.createTempDirectory("docsafe-coordination-proof-").toRealPath();
        try {
            seed(root);
            try (Lease lease = acquire(root)) {
                CountDownLatch denied = new CountDownLatch(1);
                Thread contender = new Thread(() -> {
                    try (Lease ignored = acquire(root)) { throw new AssertionError("Concurrent admission"); }
                    catch (IOException expected) { denied.countDown(); }
                });
                contender.start();
                require(denied.await(5, TimeUnit.SECONDS)); contender.join();
                Process other = child(root, "try");
                require(other.waitFor(10, TimeUnit.SECONDS)); require(other.exitValue() == 74);
                expectFailure(() -> lease.publish(NEW, new ByteArrayInputStream(NEW_BYTES), null,
                        head(NEW, NEW_BYTES), () -> {}, step -> {}));
                expectFailure(() -> lease.publish(OLD, new ByteArrayInputStream(NEW_BYTES), head(OLD, OLD_BYTES),
                        head(NEW, NEW_BYTES), () -> {}, step -> {}));
                require(Arrays.equals(lease.readHead(), head(OLD, OLD_BYTES)));
                // A pinned reader prevents mutation and release of its lease.
                try (InputStream reader = lease.readObject(OLD)) {
                    expectFailure(lease::close);
                    expectFailure(() -> lease.publish(NEW, new ByteArrayInputStream(NEW_BYTES),
                            head(OLD, OLD_BYTES), head(NEW, NEW_BYTES), () -> {}, step -> {}));
                }
                try (AutoCloseable pin = lease.pinSnapshot(head(OLD, OLD_BYTES))) {
                    expectFailure(lease::close);
                    expectFailure(() -> lease.publish(NEW, new ByteArrayInputStream(NEW_BYTES),
                            head(OLD, OLD_BYTES), head(NEW, NEW_BYTES), () -> {}, step -> {}));
                    try (InputStream reader = lease.readObject(OLD)) { require(reader.read() == 1); }
                    // Snapshot still owns its pin between object readers.
                    expectFailure(lease::close);
                }
                // Missing committed data must retain temporary recovery evidence.
                Path evidence = root.resolve("000000000000000000000000000000ff.stage");
                Files.write(evidence, NEW_BYTES);
                Files.delete(root.resolve(OLD + ".enc"));
                expectFailure(() -> lease.recoverTemporary(() -> verify(lease)));
                require(Files.exists(evidence));
            }
            passed++;
            // OS releases a process's file lock after forced termination.
            Process holder = child(root, "hold");
            require("READY".equals(new java.io.BufferedReader(new java.io.InputStreamReader(holder.getInputStream())).readLine()));
            expectFailure(() -> { try (Lease ignored = acquire(root)) {} });
            holder.destroyForcibly(); require(holder.waitFor(10, TimeUnit.SECONDS));
            try (Lease ignored = acquire(root)) {}
            passed++;
        } finally { clean(root); }
        // Cancellation interrupts at a stream boundary and joins before release.
        Path cancelRoot = Files.createTempDirectory("docsafe-cancel-proof-").toRealPath();
        try {
            seed(cancelRoot);
            try (Lease lease = acquire(cancelRoot)) {
                CountDownLatch reading = new CountDownLatch(1), unblock = new CountDownLatch(1), rejected = new CountDownLatch(1);
                InputStream paused = new InputStream() {
                    @Override public int read() throws IOException {
                        reading.countDown();
                        try { if (!unblock.await(5, TimeUnit.SECONDS)) throw new IOException("Timeout"); }
                        catch (InterruptedException error) { throw new IOException(error); }
                        return 1;
                    }
                    @Override public int read(byte[] bytes, int offset, int length) throws IOException {
                        bytes[offset] = (byte) read(); return 1;
                    }
                };
                Thread writer = new Thread(() -> {
                    try {
                        lease.publish(NEW, paused, head(OLD, OLD_BYTES), head(NEW, NEW_BYTES), () -> {}, step -> {});
                    } catch (IOException expected) { rejected.countDown(); }
                    catch (Exception failure) { throw new RuntimeException(failure); }
                });
                writer.start(); require(reading.await(5, TimeUnit.SECONDS));
                lease.requestCancellation(); unblock.countDown(); lease.invalidateAndAwait();
                writer.join(5000); require(!writer.isAlive()); require(rejected.getCount() == 0);
                verify(lease); require(Arrays.equals(lease.readHead(), head(OLD, OLD_BYTES)));
            }
            passed++;
        } finally { clean(cancelRoot); }
        // Sync errors before/after head replacement have distinct outcomes.
        for (int failAt : new int[] {2, 3}) {
            Path failureRoot = Files.createTempDirectory("docsafe-sync-failure-proof-").toRealPath();
            try {
                seed(failureRoot);
                int[] calls = {0};
                try (Lease lease = ExperimentalStorageCoordinator.acquire(failureRoot, directory -> {
                    if (++calls[0] == failAt) throw new IOException("Injected sync failure");
                    sync(directory);
                })) {
                    expectFailure(() -> lease.publish(NEW, new ByteArrayInputStream(NEW_BYTES),
                            head(OLD, OLD_BYTES), head(NEW, NEW_BYTES), () -> {}, step -> {}));
                }
                try (Lease lease = acquire(failureRoot)) {
                    verify(lease);
                    require(Arrays.equals(lease.readHead(), failAt == 2 ? head(OLD, OLD_BYTES) : head(NEW, NEW_BYTES)));
                    require(Files.exists(failureRoot.resolve(OLD + ".enc")));
                }
                passed++;
            } finally { clean(failureRoot); }
        }
        Path batchRoot = Files.createTempDirectory("docsafe-batch-restore-proof-").toRealPath();
        try (Lease lease = acquire(batchRoot)) {
            byte[] completeHead = new byte[128];
            System.arraycopy(head(OLD, OLD_BYTES), 0, completeHead, 0, 64);
            System.arraycopy(head(NEW, NEW_BYTES), 0, completeHead, 64, 64);
            lease.installObject(OLD, new ByteArrayInputStream(OLD_BYTES), () -> {}, step -> {});
            require(lease.readHead() == null);
            lease.installObject(NEW, new ByteArrayInputStream(NEW_BYTES), () -> {}, step -> {});
            require(lease.readHead() == null);
            expectFailure(() -> lease.commitHead(null, completeHead, () -> {},
                    () -> { throw new IOException("Incomplete dependency proof"); }, step -> {}));
            require(lease.readHead() == null);
            lease.commitHead(null, completeHead, () -> {}, () -> {
                try (InputStream old = lease.readObject(OLD); InputStream added = lease.readObject(NEW)) {
                    require(Arrays.equals(old.readAllBytes(), OLD_BYTES));
                    require(Arrays.equals(added.readAllBytes(), NEW_BYTES));
                }
            }, step -> {});
            require(Arrays.equals(lease.readHead(), completeHead));
            // Metadata-only edits commit without manufacturing a document file.
            byte[] edited = completeHead.clone(); edited[0] = 1;
            lease.commitHead(completeHead, edited, () -> {}, () -> {}, step -> {});
            require(Arrays.equals(lease.readHead(), edited));
            passed++;
        } finally { clean(batchRoot); }
        Path incrementalRoot = Files.createTempDirectory("docsafe-incremental-proof-").toRealPath();
        try {
            seed(incrementalRoot);
            try (Lease lease = acquire(incrementalRoot)) {
                try (Lease.ObjectWrite writer = lease.beginObject(NEW, () -> {}, step -> {})) {
                    writer.write(Arrays.copyOfRange(NEW_BYTES, 0, 65536));
                    expectFailure(lease::close);
                    expectFailure(() -> lease.readObject(OLD));
                    expectFailure(() -> lease.commitHead(head(OLD, OLD_BYTES), head(NEW, NEW_BYTES),
                            () -> {}, () -> {}, step -> {}));
                    writer.write(Arrays.copyOfRange(NEW_BYTES, 65536, NEW_BYTES.length));
                    writer.finish();
                }
                require(Arrays.equals(lease.readHead(), head(OLD, OLD_BYTES)));
                try (InputStream input = lease.readObject(NEW)) { require(Arrays.equals(input.readAllBytes(), NEW_BYTES)); }
                lease.commitHead(head(OLD, OLD_BYTES), head(NEW, NEW_BYTES), () -> {}, () -> {}, step -> {});
                verify(lease);
            }
            passed++;
        } finally { clean(incrementalRoot); }
        Path abortRoot = Files.createTempDirectory("docsafe-incremental-abort-proof-").toRealPath();
        try {
            seed(abortRoot);
            try (Lease lease = acquire(abortRoot)) {
                try (Lease.ObjectWrite writer = lease.beginObject(NEW, () -> {}, step -> {})) {
                    writer.write(new byte[] {7});
                    lease.requestCancellation();
                    expectFailure(writer::finish);
                }
                verify(lease);
                expectFailure(() -> lease.commitHead(head(OLD, OLD_BYTES), head(NEW, NEW_BYTES), () -> {}, () -> {}, step -> {}));
            }
            try (Lease lease = acquire(abortRoot)) { verify(lease); }
            passed++;
        } finally { clean(abortRoot); }
        // Symlink lock and changed lock identity fail closed.
        Path identityRoot = Files.createTempDirectory("docsafe-lock-identity-proof-").toRealPath();
        try {
            Files.write(identityRoot.resolve("other"), new byte[]{1});
            Files.createSymbolicLink(identityRoot.resolve("coordinator.lock"), identityRoot.resolve("other"));
            expectFailure(() -> { try (Lease ignored = acquire(identityRoot)) {} });
            Files.delete(identityRoot.resolve("coordinator.lock"));
            Lease lease = acquire(identityRoot);
            Files.move(identityRoot.resolve("coordinator.lock"), identityRoot.resolve("old.lock"));
            Files.write(identityRoot.resolve("coordinator.lock"), new byte[]{1});
            expectFailure(lease::readHead);
            expectFailure(lease::close);
            expectFailure(() -> { try (Lease ignored = acquire(identityRoot)) {} });
            // Restore identity solely to release the fixture; no product repair behavior.
            Files.delete(identityRoot.resolve("coordinator.lock"));
            Files.move(identityRoot.resolve("old.lock"), identityRoot.resolve("coordinator.lock"));
            lease.close();
            passed++;
        } finally { clean(identityRoot); }
        System.out.println("PASS: " + passed + " host coordination/publication scenarios; no device or power-loss claim.");
    }
}
