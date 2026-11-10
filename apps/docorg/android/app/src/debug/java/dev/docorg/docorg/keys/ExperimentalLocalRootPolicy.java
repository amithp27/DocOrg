package dev.docorg.docorg.keys;

import java.security.GeneralSecurityException;

/** Metadata gate only: native caller must ALSO establish actual unauthenticated
 * operation denial and check hardware security level for its freshly owned key.
 */
public final class ExperimentalLocalRootPolicy {
    private ExperimentalLocalRootPolicy() {}
    /** Debug aliases only: never select production/unknown Keystore entries. */
    public static boolean isSyntheticRootAlias(String alias) {
        return alias != null && alias.matches("docsafe\\.synthetic\\.root\\.[0-9a-f]{32}");
    }
    public static void requirePerOperation(boolean required, int seconds,
            boolean hardwareEnforced, int types) throws GeneralSecurityException {
        // Legacy KeyInfo documentation describes -1; keys created through the
        // API30 zero-timeout builder can report 0 (observed S24 Android16).
        // Neither a positive authorization window nor any weaker type is accepted.
        if (!required || (seconds != -1 && seconds != 0) || !hardwareEnforced || types != 3) {
            throw new GeneralSecurityException("Per-operation key policy rejected");
        }
    }
}
