# Recovery envelope experiment

9 November 2026. This is a synthetic proof, not an operational backup, recovery kit or production-admitted format.

The user requested new-phone migration without requiring a cloud account. The longer-term design keeps encrypted document ciphertext plus an independently generated random recovery secret and a matching authenticated recovery envelope. A clean installation on another phone would import a user-selected complete encrypted backup, obtain that separate recovery secret, authenticate the matching vault/envelope identities, recover the vault root, authenticate the backup inventory, and verify files before offering publication. Device-bound biometrics/Keystore/Keychain are convenience unlock mechanisms, not the sole recovery method. No implementation of the full workflow exists yet. Without the old vault or a usable backup plus its corresponding recovery secret, encrypted data cannot be recovered.

`ExperimentalRecoveryEnvelope` is an isolated fixed-size proof wrapping a synthetic random 256-bit root using a separate synthetic 256-bit recovery key and libsodium XChaCha20-Poly1305. Its candidate header binds a domain, version, suite, purpose, vault ID, envelope ID and random 24-byte nonce as AEAD additional data. Unwrap requires separately supplied expected IDs from trusted recovery material, exact supported length/version and successful authentication before returning a secure-key handle. It rejects equal root/recovery key bytes and does not write anything to storage. The temporary decrypted byte buffer is cleared best effort; managed/native copies, crash cleanup and hardware protection are not guaranteed.

Tests pass on native Dart and Chrome: random round trip; a fixed public vector generated independently through the native C API; single-bit mutation of every envelope byte; wrong recovery key, identities, length and unsupported header; and replacement-key semantics (a new key cannot open an old envelope). `python3 tools/check_recovery_vector.py` reproduces the fixed vector with the locally built libsodium C implementation. This is independent of the Dart binding path, but uses the same underlying cryptographic library and is not an independent cryptographic implementation or audit. All fixed keys/nonces/data in the fixture are public test-only values; the actual experiment generates random nonces.

Remaining gates: reviewed immutable envelope/kit and archive specification, authenticated inventory/bootstrap, recovery secret generation/encoding/save/reimport, passphrase envelope and Argon2id calibration, bounded parser/fuzzing, cancellation/session/cleanup, atomic clean-device restore, cross-device/platform migration, kit replacement and old-backup compatibility, real-phone hardware behavior and independent review. No user data must be entrusted to this experiment. [Security](../../design/security.md) and [backup](../../design/backup-format.md) remain authoritative.

References: [libsodium XChaCha20-Poly1305](https://doc.libsodium.org/secret-key_cryptography/aead/chacha20-poly1305/xchacha20-poly1305_construction), [libsodium password hashing](https://doc.libsodium.org/password_hashing/default_phf), [Android Keystore](https://developer.android.com/privacy-and-security/keystore), [Apple device-only keychain items](https://developer.apple.com/documentation/security/ksecattraccessiblewhenpasscodesetthisdeviceonly).


## Passphrase envelope follow-up

Added `ExperimentalPassphraseEnvelope`, a synthetic synchronous proof with a byte-exact password, random 16-byte salt, explicit Argon2id v1.3 profile (64 MiB, 3 operations, 32-byte output), random 24-byte nonce and XChaCha20-Poly1305 AEAD. Version/suite/purpose/profile, vault/wrapper IDs, salt and nonce are included in authenticated data. Exact size and supported profile/expected IDs are checked before the expensive KDF; password input is bounded at 1–1024 bytes for the proof. Unknown profile does not request attacker-controlled memory/CPU parameters. Caller owns its password buffer; internal copies and plaintext buffers are cleared best effort. This synchronous API must never run on the app/UI thread or handle real secrets.

Native C independently reproduces the public synthetic Argon2id+AEAD fixture through `python3 tools/check_passphrase_vector.py`; native Dart and Chrome unwrap it and test random round-trip, malformed/unsupported profile, wrong identity/password, altered salt/nonce/ciphertext and input bounds. This exercises the same underlying libsodium library, not an independent cryptographic implementation. Full native+Chrome regression suites each PASS 35 tests; analyzer, source hash and C-vector checks PASS. The profile is a candidate, not production-calibrated on either phone. Unicode/byte policy, isolate/worker execution, serialization, cancel/race handling, secret-memory limitations and independent review remain open.


## Native KDF isolate experiment

`ExperimentalPassphraseWorker` uses a native isolate and an explicit `SecureKey` isolate result for synthetic Argon2id derivation. A heartbeat demonstrates that the host main isolate continues to run, a second job on the same worker instance is rejected, and a stale session check disposes the finished derived key instead of returning it. Input copies are cleared best effort; Argon2 cannot be interrupted while running by this proof. This single-flight constraint is per instance, not a global memory scheduler. An actual app must own a global bounded queue and prove isolate/process cleanup on lock and crash.

The sodium browser binding's `runIsolated` executes the callback on the same thread, so the conditional browser implementation intentionally raises UnsupportedError rather than falling back to synchronous work. A separately reviewed web worker remains required. Full regression 36 native and 36 Chrome tests PASS, native vector/heartbeat/lock/single-flight and browser fail-closed coverage included. Analyzer and pinned-source hashes PASS. No Android/iOS timings, memory measurements, safe production worker integration or real passphrases tested.


Follow-up: the experimental native guard now shares one in-flight KDF slot across worker instances within a single Dart isolate, verified with two workers. It still does not coordinate separate Dart isolates or app processes; a production-wide resource scheduler remains required.


## Bounded synthetic migration chain

A single-document test builds an in-memory synthetic recovery envelope and encrypted inventory containing candidate document/payload IDs, content key and ciphertext digest. It disposes the original in-process root/content keys, recovers root using the separately held recovery key, authenticates the inventory under a purpose-derived key, checks the ciphertext digest, then authenticates/decrypts the entire fictional document. Wrong recovery key, altered inventory, different archive identity and missing ciphertext are rejected or detected. PASS on native Dart and Chrome. This is a focused same-process cryptographic flow with test-only metadata, not an archive implementation, separate process, actual clean-phone restore, independent cross-platform archive interoperability, multi-document closure or production format.


## Authenticated inventory experiment

`ExperimentalBackupInventory` seals a bounded, sorted synthetic object inventory using XChaCha20-Poly1305 and an externally supplied inventory key; the AAD binds candidate version, vault, snapshot, selected recovery-envelope identity and random nonce. The candidate lists exactly one recovery envelope and one catalog, plus optional payload objects, each with opaque ID, ciphertext length and 32-byte BLAKE2b digest. The 1,024-object limit and record types are test values, not product commitments. It authenticates before interpreting entries, bounds lengths/counts, rejects duplicate/noncanonical IDs, wrong recovery envelope and invalid kinds, then hashes supplied ciphertext incrementally. Completion requires one token per object, with tokens scoped to an irreversibly invalidated test session; a later unlock cannot revive earlier tokens.

Four focused tests PASS on Dart and Chrome: complete and missing sets, altered/short/long/foreign objects, duplicate tokens, identity substitution, every encoded inventory byte modified, authenticated but malformed inventories, excessive counts and lock during hashing. Full regression: 43 native tests (including native spool) and 41 Chrome tests PASS; analyzer/provenance PASS. This is a prototype, not a complete archive or restore operation. Digest verification does not replace object AEAD/context validation, does not verify the catalog's full dependency closure, and does not pin object bytes against changes after checking. Nor does this model establish durable staging, cross-process locking, crash cleanup, atomic publication, replay freshness or independent review. An old authentic snapshot may be stale. No real data.


## Same-stream payload follow-up

`verifyAndDecryptPayload` now hashes the exact ciphertext chunks fed into the streaming parser and authenticated decryption, and does not issue a payload verification token until both AEAD/final-tag checks and the inventory digest/length agree. Plaintext remains in the experimental quarantine; hash mismatch or failure discards it. Generic hash-only verification rejects payload objects so callers cannot obtain a payload token without the decryption check. Tests cover valid data, digest mismatch after successful decryption, ciphertext alteration, and lock during staged output, including non-revival after reopening. Native/Chrome focused inventory tests PASS (5 each); full regression 44 native and 42 browser tests PASS, analyzer, provenance and both C fixtures PASS.

This resolves a same-stream verification gap in the proof only. It does not establish authenticated recovery-envelope/catalog dependencies, complete manifest closure, immutable quarantined bytes, cleanup after crashes or atomic session-aware publication; those remain mandatory before real use.


## 10 November: linked recovery and inventory proof

The synthetic single-document migration test now uses the experimental authenticated multi-object inventory end to end, including verification tokens for the recovery envelope and encrypted catalog plus same-stream digest/AEAD verification for the payload. It rejects a different snapshot identity, substituted catalog, incomplete payload, incomplete inventory and proof reuse after session invalidation. Native Dart and Chrome focused tests PASS. This is still one in-process synthetic scenario; the test itself constructs the catalog and does not establish a portable archive, full dependency closure, independent implementation, clean device, crash-safe staging or safe publication.


## 10 November: synthetic catalog-reference closure

The experimental inventory can now authenticate a synthetic catalog-reference object and require its sorted payload ID set to match the inventory exactly. The catalog hash is checked against the authenticated inventory, and vault/snapshot/catalog identity and catalog bytes are AEAD-authenticated before interpreting references. A session-scoped catalog proof must accompany object verification tokens for the explicit inventory-and-catalog check. Focused native Dart and Chrome tests PASS for exact set, missing/extra/duplicate references, altered catalog, wrong key/snapshot, foreign proof and lock/reopen.

This candidate catalog contains only payload identifiers, not real document metadata, keys, revisions, derived assets or all backup dependencies. It is not a complete catalog, admitted format, durable archive or production restore. File pinning, per-object authentication, complete dependency graph and session-atomic publication remain required. Existing `requireComplete` checks object tokens alone; callers must not mistake it for full restore readiness.
