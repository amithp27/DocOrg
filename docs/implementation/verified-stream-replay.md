# Authenticated stream replay candidate

11 November 2026. Primitive foundation for bounded original-file Download. **Catalog binding is now implemented separately; native external target and user Download/Share actions remain unconnected.** Real intake and external plaintext actions remain disabled.

## Two passes, bounded state

Preparation fully authenticates/decrypts the first stream without releasing plaintext. It records BLAKE2b256 fingerprints of the exact owned ciphertext frames used by authentication, including header/order/final frame. A one-use replay requires each frame to match before decryption; existing authenticated framing, chunk/file limits and final-tag checks remain. The shared private validator serves ordinary quarantine decryption too; its public quarantine contract is unchanged.

The proof is not catalog identity, expected digest, user consent, fresh presence or target authority. The [catalog binding](catalog-bound-replay.md) now binds the exact authenticated asset/digest and accepts an owning current-action check. The application must still enforce its current reviewed revision. The destination workflow must own all late acquisition, IO, readback, cancellation and retryable failures. Private-view proofs and encrypted archive target contracts must not be reinterpreted as plaintext export permission.

There is no whole-file plaintext buffer or new plaintext cache file. Proof payload is32 bytes per frame plus one protected32-byte key copy; frame count is bounded by the existing250MiB stream profile. Dart objects/list overhead, SDK state/copies and IO/decoding buffers are additional. The8MiB test retained fewer than8KiB of digest data; this is not a total-process RAM measurement or250MiB device proof. This adds a second complete read/decrypt and fingerprints on both passes; external target readback adds further IO/hashing. No new document cipher/schema or stronger-security-by-stacking claim.

## Key ownership and failure

The first draft retained a borrowed SecureKey between passes. A deliberate original-key-disposal test crashed native libsodium at a freed-memory access; it is failed evidence, not an accepted run. The pinned SDK has no portable disposed-state query. Preparation now copies a valid scoped key into protected memory before its first await and registers the exact new owner for scope revocation. No raw key getter is added. Callers must supply a live key and retain the registration/owner until cleanup succeeds.

Revocation blocks replay before cleanup, clears fingerprints/context and disposes only the owned copy. Failed disposal remains retryable; a failed preparation returns a cleanup-only capability if release fails. Concurrent/reentrant admission cannot start another replay. Synchronous close does not join an outstanding append/source operation: the caller must also await its replay/IO barrier. Borrowed plaintext chunks are cleared when append settles, with normal managed/OS memory limits.

A late source or destination failure may leave an authentic prefix outside the vault. That is not completion, cannot be universally recalled, and must not trigger automatic truncation/deletion/retry. Extra/truncated second-pass data never produces a successful result.

## Evidence and next integration

Nineteen replay tests plus existing primitive/framing/fragmentation tests (50 focused cases) PASS on VM/Chrome: exact replay, first-pass corruption/truncation, wrong key/context, changed/reordered/extra/truncated second pass, caller mutation, original disposal/explicit revocation, output failure/clearing, slow-sink backpressure, reentrant admission, early scope revocation, failed-cleanup retention/retry and8MiB bounded digest state. Full regression outcomes/builds are recorded in the project log. No Android-native replay, real provider, external file/share or hardware acceptance follows from these tests.

Next bind the proof to the authenticated catalog/current action, add an independently checked new-empty plaintext destination and explicit original-data confirmation/fresh unlock, then wire Download. Share separately needs a narrowly scoped grant that survives only its deliberate handoff without leaving the whole vault unlocked. The separately reviewed [detached-source correction](detached-source-cleanup.md) retains failed owners across Activity destruction; broader provider/opened-source failure cases remain open.

Primary platform references reviewed11 November2026: Android [SAF document access](https://developer.android.com/training/data-storage/shared/documents-files) describes user-selected creation; [file sharing](https://developer.android.com/training/secure-file-sharing/share-file) describes content-URI read grants; [ContentProvider](https://developer.android.com/reference/android/content/ContentProvider) documents read pipes and provider-dependent open modes. These APIs do not themselves prove DocSafe's crypto, local-only provider selection, no-overwrite identity, lifecycle or cleanup behavior.
