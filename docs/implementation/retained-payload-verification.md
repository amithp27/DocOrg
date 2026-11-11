# Retained-only payload verification reuse

11 November2026. Complete retained-history walks now decrypt each exact unique payload context once per pinned source operation. Every catalog/head/ancestor, ownership/link policy, recovery registration and actual wrapper/content key is still authenticated and parsed. Normal current-catalog publication and selected private viewing retain their full verification paths. The retained verifier returns no plaintext or publication proof.

## Equivalence and scope

`ExperimentalRetainedPayloadVerifier` binds one immutable pinned read source and vault. A private per-walk random32-byte salt and domain separate its ephemeral tags. Each tag covers the complete effective stream framing/AAD context (including version/suite/purpose and vault/document/payload IDs), exact ciphertext length and digest. The MAC key is derived from the actual opened content key using ephemeral candidate KDF purpose `DSRPRF01`, subkey0/32 bytes, then keyed BLAKE2b-256. This extends the internal proof-purpose registry only; no file/catalog/archive version, serialized tag, stored key or document cipher changes. Content keys are not reused directly as MAC keys, and raw content/root key bytes are not copied into tag messages.

A hit requires all fields plus content-key equivalence. A file ID/digest alone is insufficient. Distinct catalog wrappers for the same actual key/context can match. Every miss reads/decrypts the complete file, verifies framing/final/EOF/length/digest and discards the private sink before a tag is added. The per-operation set is bounded to1022 entries, matching the inventory's1024 minus wrapper/catalog. Tags/salt never persist or leave the verifier. Derived proof keys close synchronously before any payload IO awaits; failures retain exact handles and permanently revoke the verifier until cleanup joins. Source/scope revocation and closed/foreign catalog sessions reject cache hits too.

The source must remain immutable under its cooperating process lease/head pin. This is not a hostile-same-UID or future disk-health guarantee. The actual later transport still independently verifies ciphertext bytes/digests, and isolated restore verifies its complete actual input/EOF before publication. A deliberately changed source after preflight fails transport/restore publication; emitting a prefix is never a complete backup. New source/operation means a new verifier and full first-read verification.

## Cleanup corrections

Retained history/writer now revoke/join owned keys before unregistering their revokers; failed cleanup remains reachable. Catalog close revokes access immediately, attempts every handle and retains only failures for retry, without re-disposing successes or reviving the session. Malformed-catalog parsing also retains failed temporary handles, attempts independent cleanup and clears the decrypted plaintext buffer in an unconditional finally. Injected failure tests use guarded handles rather than dereferencing freed native memory.

## Tests

| Test name | Intent |
| --- | --- |
| Same context/rewrapped key | Verify identical payload bytes once across independently sealed catalogs. |
| Normal publication | Require a fresh complete read even after retained success. |
| Selected private viewing | Require fresh full verification; retained reuse grants no plaintext sink. |
| Different content key | Reject identical IDs/length/digest with a different key. |
| Different document | Reject valid ciphertext transplanted to another document context. |
| Different payload | Reject valid ciphertext transplanted to another payload context. |
| Digest/length bindings | Require both fields exactly, without a false hit. |
| Foreign vault/catalog owner | Refuse reuse across vault/session ownership. |
| Closed session/verifier | Refuse old successes after revocation. |
| Independent source | Re-read and detect altered data in another source operation. |
| Held IO revocation | Reject late bytes and avoid recording a failed proof. |
| Scope revocation | Reject a hit after external freshness ends. |
| Overlapping requests | Reject a competing verification while joining the owned one. |
| Derived-key lifetime | Close purpose keys before await, including hit computation. |
| Failed transient disposal | Retain exact key/owner and prevent overwrite/reuse until cleanup. |
| Truncated input | Reject missing bytes and poison the failed verifier. |
| Full retained chain | Seven snapshot references to current/deleted files need two unique payload reads. |
| Proof capacity | Verify1022 proofs and reject an additional proof before reading it. |
| Walker cleanup ownership | Keep the failed transient revoker reachable through actual retained traversal. |
| Late source corruption | Prevent separate restore head/enrollment publication after changed transport bytes. |
| Catalog close retry | Attempt every handle, retain failures and skip successful disposals on retry. |
| Malformed catalog cleanup | Clear captured plaintext even when temporary-key disposal fails. |

Final22 verifier/cleanup cases plus catalog11/retained14/owned-input17 =64 focused PASS. Full crypto459VM/440Chrome, app247 and clean analysis PASS. Generated/normal ARM64 builds pass; candidate is local and not installed. Native handlers are unchanged and retain prior scoped evidence; no device/security admission is inferred.

## Costs and next gap

A per-reference purpose KDF/keyed hash replaces repeated file IO/decryption only on exact hits. At most1022 compact tags/salt persist during one walk; only one transient proof key exists synchronously. Every catalog still decrypts/parses/unwraps referenced keys, every unique context still fully verifies, and transport/readback/publication add their own passes. The7→2 fixture counts actual component reads, not filesystem/device/release latency or battery savings. Current import/publication verification remains full and unchanged.

Newly identified gap: the128-snapshot mutation preflight does not yet bound unique retained ciphertext against the separate8GiB archive policy. Address metadata-derived aggregate/entry capacity and streamed import overflow before further intake admission. Reject before publishing a head, preserve originals/staged encrypted bytes and never trim history. Legacy byte-preservation migration, scalable encrypted paging/product capacity and physical/security review remain open. Continue through the checkpoint; phone last.
