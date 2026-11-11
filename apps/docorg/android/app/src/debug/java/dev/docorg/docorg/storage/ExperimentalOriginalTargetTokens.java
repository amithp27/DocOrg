package dev.docorg.docorg.storage;

import java.util.HashSet;
import java.util.Set;

/** Bounded Activity-lifetime opaque requests. Never evict a retired token:
 * an unknown cleanup arriving before selection must prevent late allocation.
 * Exhaustion blocks NEW requests, not cleanup of an existing active owner.
 */
public final class ExperimentalOriginalTargetTokens {
    private final int maximum;
    private final Set<String> retired = new HashSet<>();
    private String active;
    private boolean exhausted;
    public ExperimentalOriginalTargetTokens(int maximum) {
        if (maximum < 1 || maximum > 4096) throw new IllegalArgumentException("Token budget");
        this.maximum = maximum;
    }
    private static void valid(String token) {
        if (token == null || !token.matches("[0-9a-f]{32}") || token.equals("00000000000000000000000000000000"))
            throw new IllegalArgumentException("Opaque original token");
    }
    public synchronized boolean admit(String token) {
        valid(token);
        if (active != null || exhausted || retired.contains(token)) return false;
        active = token;
        return true;
    }
    public synchronized void retire(String token) {
        valid(token);
        if (token.equals(active)) active = null;
        if (retired.contains(token)) return;
        if (retired.size() == maximum) exhausted = true;
        else retired.add(token);
    }
}
