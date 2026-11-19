package dev.docorg.docorg.storage;

import java.io.IOException;
import java.util.Set;
import java.util.HashSet;
import java.util.Arrays;
import java.util.UUID;

/** One bounded pair; Activity remains sole allocator/admission owner. */
public final class ExperimentalMigrationPair<T> {
    private final String token = UUID.randomUUID().toString().replace("-", "");
    private final String sourceToken, targetToken;
    private final T source, target;
    private boolean preservationStarted, preservationFinished;
    private static final Set<String> SOURCE_METHODS = new HashSet<>(Arrays.asList("head", "pinPreservationSource",
        "enumeratePreservation", "nextEnumeration", "closeEnumeration", "openPreservationSourceRead", "read", "closeRead",
        "finishPreservationSource", "close", "cancel"));
    public ExperimentalMigrationPair(String sourceToken, T source, String targetToken, T target) throws IOException {
        if (source == null || target == null || source == target || sourceToken == null ||
                targetToken == null || !sourceToken.matches("[0-9a-f]{32}") ||
                !targetToken.matches("[0-9a-f]{32}") || sourceToken.equals(targetToken))
            throw new IOException("Distinct exact migration members required");
        this.sourceToken = sourceToken; this.source = source;
        this.targetToken = targetToken; this.target = target;
    }
    public String token() { return token; }
    public T source() { return source; }
    public T target() { return target; }
    public T member(String pair, String member) throws IOException {
        if (!token.equals(pair)) throw new IOException("Foreign migration pair");
        if (sourceToken.equals(member)) return source;
        if (targetToken.equals(member)) return target;
        throw new IOException("Foreign migration member");
    }
    public T cleanupMember(String pair, String member) throws IOException {
        // A lost allocation reply still has the original exact source owner.
        if (pair == null && sourceToken.equals(member)) return source;
        return member(pair, member);
    }
    public void preservationBegan() { preservationStarted = true; }
    public void preservationFinished() throws IOException {
        if (!preservationStarted) throw new IOException("Preservation never began");
        preservationFinished = true;
    }
    public void checkMethod(T member, String method) throws IOException {
        if (member == source && !SOURCE_METHODS.contains(method))
            throw new IOException("Migration source is read-only");
        if (member != source && member != target) throw new IOException("Foreign migration owner");
        if (member == target && "beginPreservation".equals(method) && preservationStarted)
            throw new IOException("Preservation phase already allocated");
        if (member == target && Arrays.asList("beginWrite", "openRead", "commit").contains(method) &&
                !preservationFinished) throw new IOException("Preservation phase must finish first");
        if (member == target && Arrays.asList("pinPreservationSource", "enumeratePreservation",
                "openPreservationSourceRead", "finishPreservationSource").contains(method))
            throw new IOException("Migration destination cannot be a source");
    }
    public interface Join { void run() throws Exception; }
    /** Attempt both independent owners even if the first release fails. */
    public static void join(Join source, Join target) throws Exception {
        Exception failure = null;
        try { source.run(); } catch (Exception error) { failure = error; }
        try { target.run(); } catch (Exception error) {
            if (failure == null) failure = error; else if (failure != error) failure.addSuppressed(error);
        }
        if (failure != null) throw failure;
    }
}
