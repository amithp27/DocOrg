package dev.docorg.docorg.storage;

import java.io.*;
import java.nio.file.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** Generated host files and actual native capability, no Android lifecycle claim. */
public final class PreservationBridgeOwnerProof {
    private static int cases;
    private interface Attempt { void run() throws Exception; }
    private static void refuse(Attempt attempt) throws Exception {
        try { attempt.run(); } catch (Exception expected) { cases++; return; }
        throw new AssertionError("Expected refusal");
    }
    private static void check(boolean value) { if (!value) throw new AssertionError(); cases++; }
    public static void main(String[] args) throws Exception {
        Path root = Files.createTempDirectory("preservation-bridge-").toRealPath();
        Path source = Files.createDirectory(root.resolve("source"));
        Path destination = Files.createDirectory(root.resolve("target"));
        String empty = "00000000000000000000000000000001";
        String full = "00000000000000000000000000000002";
        byte[] head = new byte[129]; head[0] = 7;
        Files.write(source.resolve("head.enc"), head);
        Files.write(source.resolve(empty + ".enc"), new byte[0]);
        Files.write(source.resolve(full + ".enc"), new byte[65537]);
        AtomicBoolean revoked = new AtomicBoolean();
        ExperimentalStorageCoordinator.ActiveSession active = () -> {
            if (revoked.get()) throw new IOException("revoked");
        };
        try (ExperimentalStorageCoordinator.Lease from = ExperimentalStorageCoordinator.acquire(source, p -> {});
             ExperimentalStorageCoordinator.Lease to = ExperimentalStorageCoordinator.acquire(destination, p -> {})) {
            ExperimentalPreservationBridgeOwner src = new ExperimentalPreservationBridgeOwner(from, source, active);
            ExperimentalPreservationBridgeOwner dst = new ExperimentalPreservationBridgeOwner(to, destination, active);
            check(dst.enumerateNamespace().isEmpty());
            refuse(() -> src.pin(new byte[129]));
            src.pin(head);
            head[0] = 8; // Native source froze the expected bytes.
            check(src.enumerateSource().size() == 2);
            refuse(() -> from.commitHead(null, new byte[]{1}, active, active, p -> {}));
            dst.beginTarget();
            refuse(dst::beginTarget);
            refuse(() -> to.beginObject(full, active, p -> {}));
            for (Map<String,Object> entry : src.enumerateSource()) {
                String id = (String) entry.get("id");
                try (InputStream input = src.readSource(id);
                     ExperimentalStorageCoordinator.Lease.ObjectWrite writer = dst.beginWrite(id)) {
                    byte[] buffer = new byte[65536]; int count;
                    while ((count = input.read(buffer)) >= 0) writer.write(Arrays.copyOf(buffer, count));
                    writer.finish();
                }
                try (InputStream readback = dst.readTarget(id)) {
                    check(readback.readAllBytes().length == ((Long) entry.get("length")).longValue());
                }
            }
            refuse(() -> dst.beginWrite(empty));
            InputStream retained = dst.readTarget(empty);
            refuse(dst::finishTarget); // Failed close retains exact target, then retries.
            retained.close();
            dst.finishTarget(); dst.finishTarget();
            refuse(() -> dst.readTarget(empty));
            try (ExperimentalStorageCoordinator.Lease.ObjectWrite writer = to.beginObject("00000000000000000000000000000003", active, p -> {})) {
                writer.write(new byte[]{1}); writer.finish();
            }
            to.commitHead(null, new byte[]{1}, active, active, p -> {});
            check(to.readHead()[0] == 1);
            Files.write(source.resolve("foreign.pending"), new byte[]{1});
            refuse(src::enumerateSource);
            Files.delete(source.resolve("foreign.pending"));
            Path link = source.resolve("00000000000000000000000000000004.enc");
            Files.createSymbolicLink(link, source.resolve(full + ".enc"));
            refuse(src::enumerateSource);
            Files.delete(link);
            refuse(() -> src.readSource("../escape"));
            InputStream reader = src.readSource(full);
            revoked.set(true); from.requestCancellation(); from.invalidateAndAwait();
            refuse(() -> reader.read());
            refuse(src::enumerateSource);
            reader.close(); src.close(); src.close(); dst.close();
            check(Files.size(source.resolve(empty + ".enc")) == 0);
            check(Files.size(source.resolve(full + ".enc")) == 65537);
            check(Files.size(destination.resolve(empty + ".enc")) == 0);
        } finally {
            try (java.util.stream.Stream<Path> paths = Files.walk(root)) {
                for (Path path : paths.sorted(Comparator.reverseOrder()).toList()) Files.delete(path);
            }
        }
        System.out.println("PASS_PRESERVATION_BRIDGE_OWNER cases=" + cases);
    }
}
