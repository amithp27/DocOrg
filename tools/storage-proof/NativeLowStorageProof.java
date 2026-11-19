import dev.docorg.docorg.storage.ExperimentalStorageCoordinator;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.FileStore;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.security.MessageDigest;
import java.util.Arrays;

/** Finite HFS+ mounted-image proof. Runner must independently establish image,
 * device, mountpoint and <=64MiB capacity before invoking this class.
 * No simulated errno, deletion, host-root filler, Android or power-loss claim.
 */
public final class NativeLowStorageProof {
    private static final long LIMIT = 64L * 1024 * 1024;
    private static final String ORIGINAL = "00000000000000000000000000000001";
    private static final String FAILED = "00000000000000000000000000000002";
    private static final ExperimentalStorageCoordinator.ActiveSession LIVE = () -> {};
    private static final ExperimentalStorageCoordinator.Checkpoint QUIET = step -> {};
    private static void require(boolean value, String message) throws IOException {
        if (!value) throw new IOException(message);
    }
    private static String sha(byte[] data) throws Exception {
        StringBuilder result = new StringBuilder();
        for (byte b : MessageDigest.getInstance("SHA-256").digest(data)) result.append(String.format("%02x", b & 255));
        return result.toString();
    }
    private static boolean noSpace(IOException error) {
        for (Throwable e = error; e != null; e = e.getCause()) {
            String message = e.getMessage();
            if (message != null && (message.contains("No space left on device") || message.contains("ENOSPC"))) return true;
        }
        return false;
    }
    private static void syncDirectory(Path directory) throws IOException {
        try (FileChannel channel = FileChannel.open(directory, StandardOpenOption.READ)) { channel.force(true); }
    }
    private static void unchanged(Path root, byte[] head, byte[] original) throws Exception {
        require(Arrays.equals(Files.readAllBytes(root.resolve("head.enc")), head), "Original head changed");
        require(Arrays.equals(Files.readAllBytes(root.resolve(ORIGINAL + ".enc")), original), "Original object changed");
    }
    private static byte[] read(InputStream input) throws IOException {
        try (InputStream owned = input) { return owned.readAllBytes(); }
    }
    private static final class Generated extends InputStream {
        private int remaining = 8 * 1024 * 1024;
        public int read() { if (remaining == 0) return -1; remaining--; return 19; }
        public int read(byte[] target, int start, int length) {
            if (remaining == 0) return -1;
            int n = Math.min(remaining, length); Arrays.fill(target, start, start + n, (byte) 19); remaining -= n; return n;
        }
    }
    public static void main(String[] args) throws Exception {
        require(args.length == 2, "Expected mounted-image path and exact runner permit token");
        Path mount = Path.of(args[0]).toAbsolutePath().normalize();
        require(mount.equals(mount.toRealPath()), "Aliased mount");
        Path token = mount.resolve("runner-permit.txt");
        require(Files.isRegularFile(token, LinkOption.NOFOLLOW_LINKS), "Missing runner permit");
        require(Files.readString(token).equals(args[1]), "Runner permit differs");
        FileStore store = Files.getFileStore(mount);
        require(store.type().equalsIgnoreCase("hfs"), "HFS+ mounted-image filesystem required");
        long capacity = store.getTotalSpace();
        require(capacity > 0 && capacity <= LIMIT, "Mounted filesystem exceeds safe capacity");
        require(!store.equals(Files.getFileStore(mount.getParent())), "Refuse host filesystem");
        Path root = Files.createDirectory(mount.resolve("store"));
        byte[] original = new byte[65536], oldHead = new byte[1024], proposedHead = new byte[65536];
        Arrays.fill(original, (byte) 7); Arrays.fill(oldHead, (byte) 11); Arrays.fill(proposedHead, (byte) 13);
        long filled = 0;
        IOException fillFailure = null, objectFailure = null, headFailure = null;
        try (ExperimentalStorageCoordinator.Lease lease = ExperimentalStorageCoordinator.acquire(root, NativeLowStorageProof::syncDirectory)) {
            lease.installObject(ORIGINAL, new ByteArrayInputStream(original), LIVE, QUIET);
            lease.commitHead(null, oldHead, LIVE, () -> unchangedChecked(root, original), QUIET);
            unchanged(root, oldHead, original);
            Path filler = mount.resolve("bounded-generated-fill.bin");
            byte[] chunk = new byte[65536]; Arrays.fill(chunk, (byte) 23);
            // Cap attempted payload bytes by this already-verified filesystem's
            // capacity; no sparse/truncate trick and no host-volume fallback.
            try (FileChannel output = FileChannel.open(filler, StandardOpenOption.CREATE_NEW, StandardOpenOption.WRITE)) {
                require(Files.getFileStore(filler).equals(store), "Mounted image changed before filling");
                require(store.getTotalSpace() == capacity && capacity <= LIMIT, "Filesystem capacity changed");
                while (filled < capacity) {
                    ByteBuffer bytes = ByteBuffer.wrap(chunk, 0, (int) Math.min(chunk.length, capacity - filled));
                    while (bytes.hasRemaining()) {
                        int n = output.write(bytes);
                        require(n > 0, "Nonprogressing filler write"); filled += n;
                    }
                    output.force(true);
                }
            } catch (IOException error) { fillFailure = error; }
            require(fillFailure != null && noSpace(fillFailure), "Filler did not observe actual OS ENOSPC");
            require(filled <= capacity && filled <= LIMIT, "Filler exceeded bounded filesystem");
            System.out.println("OBSERVED_FILL_OS_ENOSPC filled=" + filled + " usable=" + store.getUsableSpace() + " reason=" + fillFailure);
            try { lease.installObject(FAILED, new Generated(), LIVE, QUIET); }
            catch (IOException error) { objectFailure = error; }
            require(objectFailure != null && noSpace(objectFailure), "Native immutable install did not fail with OS ENOSPC");
            unchanged(root, oldHead, original);
            System.out.println("OBSERVED_NATIVE_INSTALL_OS_ENOSPC reason=" + objectFailure);
            try { lease.commitHead(oldHead, proposedHead, LIVE, () -> unchangedChecked(root, original), QUIET); }
            catch (IOException error) { headFailure = error; }
            require(headFailure != null && noSpace(headFailure), "Native head publication did not fail with OS ENOSPC");
            unchanged(root, oldHead, original);
            require(Arrays.equals(lease.readHead(), oldHead), "Lease head changed under ENOSPC");
            System.out.println("OBSERVED_NATIVE_HEAD_OS_ENOSPC reason=" + headFailure);
        }
        // Reacquire exact native owner while the image remains full. Pending and
        // incomplete files are deliberately retained; there is no deletion retry.
        try (ExperimentalStorageCoordinator.Lease reopened = ExperimentalStorageCoordinator.acquire(root, NativeLowStorageProof::syncDirectory)) {
            require(Arrays.equals(reopened.readHead(), oldHead), "Reopened head changed");
            require(Arrays.equals(read(reopened.readObject(ORIGINAL)), original), "Reopened original changed");
            unchanged(root, oldHead, original);
        }
        System.out.println("RESULT {\"status\":\"PASS_HOST_HFS_OS_ENOSPC_ONLY\",\"filesystem\":\"hfs\",\"capacity_bytes\":" + capacity
            + ",\"filler_bytes\":" + filled + ",\"remaining_usable_bytes\":" + store.getUsableSpace()
            + ",\"original_sha256\":\"" + sha(original) + "\",\"head_sha256\":\"" + sha(oldHead)
            + "\",\"reopened_unchanged\":true,\"fill_os_enospc\":true,\"install_os_enospc\":true,\"head_os_enospc\":true}");
    }
    private static void unchangedChecked(Path root, byte[] original) throws IOException {
        require(Arrays.equals(Files.readAllBytes(root.resolve(ORIGINAL + ".enc")), original), "Dependency differs");
    }
}
