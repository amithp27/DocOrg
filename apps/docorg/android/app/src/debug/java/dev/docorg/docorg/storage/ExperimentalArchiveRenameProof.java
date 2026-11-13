package dev.docorg.docorg.storage;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;

/** Invoked only in the distinct generated-data test UID; no wallet/key inputs. */
public final class ExperimentalArchiveRenameProof {
    private interface Attempt { void run() throws Exception; }
    private static void check(boolean value) { if (!value) throw new AssertionError("Generated rename assertion"); }
    private static void denied(Attempt attempt) throws Exception {
        try { attempt.run(); } catch (IOException expected) { return; }
        throw new AssertionError("Expected no-replace refusal");
    }
    private static String id(int value) { return String.format(java.util.Locale.ROOT, "%032x", value); }
    public static String run(Path parent) throws Exception {
        final Path root = Files.createTempDirectory(parent, "docsafe-rename-proof-").toRealPath();
        final List<Path> owned = new ArrayList<>();
        final ExecutorService pool = Executors.newFixedThreadPool(2);
        boolean cleaned = false;
        long elapsed;
        try {
            byte[] first = new byte[]{1, 2, 3}, second = new byte[]{4, 5, 6};
            Path source = root.resolve(id(1) + ".backup.pending"), target = root.resolve(id(1) + ".dsafe");
            Files.write(source, first); owned.add(source); owned.add(target);
            Object inode = Files.readAttributes(source, java.nio.file.attribute.BasicFileAttributes.class,
                    LinkOption.NOFOLLOW_LINKS).fileKey();
            check(ExperimentalArchiveRename.publish(source, target));
            check(!Files.exists(source)); check(Arrays.equals(Files.readAllBytes(target), first));
            check(inode.equals(Files.readAttributes(target, java.nio.file.attribute.BasicFileAttributes.class,
                    LinkOption.NOFOLLOW_LINKS).fileKey()));
            for (int mode = 0; mode < 3; ++mode) {
                Path pending = root.resolve(id(10 + mode) + ".backup.pending");
                Path existing = root.resolve(id(10 + mode) + ".dsafe");
                Files.write(pending, first); owned.add(pending);
                if (mode == 0) Files.write(existing, second);
                else if (mode == 1) Files.createDirectory(existing);
                else Files.createSymbolicLink(existing, root.resolve("absent-fixture"));
                owned.add(existing);
                denied(() -> ExperimentalArchiveRename.publish(pending, existing));
                check(Arrays.equals(Files.readAllBytes(pending), first));
                if (mode == 0) check(Arrays.equals(Files.readAllBytes(existing), second));
                else if (mode == 1) check(Files.isDirectory(existing, LinkOption.NOFOLLOW_LINKS));
                else check(Files.isSymbolicLink(existing));
            }
            Path a = root.resolve(id(20) + ".backup.pending"), b = root.resolve(id(21) + ".backup.pending");
            Path winner = root.resolve(id(22) + ".dsafe");
            Files.write(a, first); owned.add(a); Files.write(b, second); owned.add(b); owned.add(winner);
            CountDownLatch start = new CountDownLatch(1);
            List<Future<Boolean>> race = new ArrayList<>();
            for (Path contender : new Path[]{a, b}) race.add(pool.submit(() -> {
                check(start.await(5, TimeUnit.SECONDS));
                try { return ExperimentalArchiveRename.publish(contender, winner); }
                catch (IOException expected) { return false; }
            }));
            start.countDown();
            boolean wonA = race.get(0).get(5, TimeUnit.SECONDS), wonB = race.get(1).get(5, TimeUnit.SECONDS);
            check(wonA != wonB);
            check(Arrays.equals(Files.readAllBytes(winner), wonA ? first : second));
            check(Arrays.equals(Files.readAllBytes(wonA ? b : a), wonA ? second : first));
            Path invalid = root.resolve("invalid.pending"), refused = root.resolve(id(30) + ".dsafe");
            Files.write(invalid, first); owned.add(invalid); owned.add(refused);
            denied(() -> ExperimentalArchiveRename.publish(invalid, refused));
            check(Arrays.equals(Files.readAllBytes(invalid), first)); check(!Files.exists(refused));
            byte[] bytes = new byte[8192]; Arrays.fill(bytes, (byte) 7);
            Path repeated = root.resolve(id(40) + ".backup.pending"), installed = root.resolve(id(40) + ".dsafe");
            owned.add(repeated); owned.add(installed);
            long began = System.nanoTime();
            for (int i = 0; i < 250; ++i) {
                Files.write(repeated, bytes);
                check(ExperimentalArchiveRename.publish(repeated, installed));
                check(Arrays.equals(Files.readAllBytes(installed), bytes));
                Files.delete(installed);
            }
            elapsed = TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - began);
        } finally {
            pool.shutdownNow(); check(pool.awaitTermination(5, TimeUnit.SECONDS));
            Collections.reverse(owned);
            for (Path path : owned) Files.deleteIfExists(path);
            Files.delete(root); cleaned = true;
        }
        return "PASS_ARCHIVE_RENAME groups=7 cycles=250 cycle_ms=" + elapsed + " cleanup=" + cleaned;
    }
}
