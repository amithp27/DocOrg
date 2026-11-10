package dev.docorg.docorg.source;

import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.channels.FileChannel;
import java.nio.file.DirectoryStream;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.nio.file.attribute.BasicFileAttributes;
import java.nio.file.attribute.PosixFilePermissions;
import java.util.UUID;
import java.util.function.BooleanSupplier;

/** Debug-only public-pattern source, never a copy of a user document.
 * Bounded app-private source fixtures exercise the native reader without
 * admitting external URIs. Process-death orphans are retained and count toward
 * a four-directory test bound; no recursive or prefix-based deletion exists.
 */
public final class ExperimentalGeneratedSource implements AutoCloseable {
    public static final long MAX_BYTES = 4L * 1024 * 1024;
    private static final String PREFIX = "docsafe-generated-source-";
    private final Path directory;
    private final Path file;
    private final Object directoryKey;
    private Object fileKey;
    private boolean revoked;
    private boolean closed;

    private ExperimentalGeneratedSource(Path directory) throws IOException {
        this.directory = directory;
        this.file = directory.resolve("input.bin");
        this.directoryKey = key(directory);
    }
    private static Object key(Path path) throws IOException {
        BasicFileAttributes info = Files.readAttributes(path, BasicFileAttributes.class, LinkOption.NOFOLLOW_LINKS);
        if (info.isSymbolicLink() || info.fileKey() == null) throw new IOException("Unverifiable generated source identity");
        return info.fileKey();
    }
    private static void active(BooleanSupplier check) throws IOException {
        if (!check.getAsBoolean()) throw new IOException("Generated source creation revoked");
    }
    public static ExperimentalGeneratedSource create(Path root, long bytes, BooleanSupplier check) throws IOException {
        if (bytes < 1 || bytes > MAX_BYTES) throw new IOException("Generated source byte bound");
        active(check);
        if (!root.isAbsolute() || !root.equals(root.toRealPath()) || !Files.isDirectory(root, LinkOption.NOFOLLOW_LINKS))
            throw new IOException("Generated source root rejected");
        int scanned = 0, fixtures = 0;
        try (DirectoryStream<Path> entries = Files.newDirectoryStream(root)) {
            for (Path entry : entries) {
                if (++scanned > 512) throw new IOException("Generated source scan bound");
                if (entry.getFileName().toString().matches(PREFIX + "[0-9a-f]{32}")) fixtures++;
            }
        }
        if (fixtures >= 4) throw new IOException("Retained generated sources need explicit repair");
        Path directory = root.resolve(PREFIX + UUID.randomUUID().toString().replace("-", ""));
        Files.createDirectory(directory, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rwx------")));
        ExperimentalGeneratedSource source = new ExperimentalGeneratedSource(directory);
        try {
            Files.createFile(source.file, PosixFilePermissions.asFileAttribute(PosixFilePermissions.fromString("rw-------")));
            source.fileKey = key(source.file);
            try (FileChannel output = FileChannel.open(source.file, StandardOpenOption.WRITE, LinkOption.NOFOLLOW_LINKS)) {
                byte[] block = new byte[65536];
                for (long offset = 0; offset < bytes; ) {
                    active(check);
                    int count = (int) Math.min(block.length, bytes - offset);
                    for (int i = 0; i < count; i++) block[i] = (byte) ((offset + i) % 251);
                    ByteBuffer buffer = ByteBuffer.wrap(block, 0, count);
                    while (buffer.hasRemaining()) { active(check); output.write(buffer); }
                    offset += count;
                }
                output.force(true);
            }
            active(check);
            return source;
        } catch (IOException | RuntimeException error) {
            try { source.close(); } catch (IOException cleanup) { error.addSuppressed(cleanup); }
            throw error;
        }
    }
    public synchronized Path file() throws IOException {
        if (revoked || closed) throw new IOException("Generated source closed");
        if (!directoryKey.equals(key(directory)) || !fileKey.equals(key(file)))
            throw new IOException("Generated source identity changed");
        return file;
    }
    @Override public synchronized void close() throws IOException {
        revoked = true;
        if (closed) return;
        if (!directoryKey.equals(key(directory))) throw new IOException("Generated directory replaced; retain evidence");
        if (fileKey != null && Files.exists(file, LinkOption.NOFOLLOW_LINKS)) {
            if (!fileKey.equals(key(file))) throw new IOException("Generated file replaced; retain evidence");
            Files.delete(file);
        }
        Files.delete(directory); // Unknown extra entries prevent cleanup; never recurse.
        closed = true;
    }
}
