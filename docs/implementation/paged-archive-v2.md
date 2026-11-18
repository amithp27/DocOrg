# Paged archive v2 — A3 implementation contract

18 November 2026. Authorized four-workstream completion; root owns implementation. Read-only architecture assessment completed against52a1dd4 plus the A2 source. No cloud, new user inputs or payload re-encryption. Existing archivev1 remains readable and unchanged. This contract is not a completed implementation or acceptance claim.

## Decision

| Perspective | Decision / tradeoff |
| --- | --- |
| Product | Preserve complete authenticated history and existing recovery/password experience. Migration keeps the original wallet. |
| Engineering | New grouped inventory avoids enlarging the legacy64KiB inventory; immutable installs, complete destination verification, CAS and readback remain mandatory. |
| UX | Keep current Backup/Restore controls. Clearly distinguish incomplete/uncertain restore; never report success from copied bytes alone. |
| UI | Reuse current cards, dialogs and location/status components; no extra screen or visual system. |

Prefer groupedv2 over a larger monolithicv1 inventory. Prefer exact mixed legacy ancestry over rewriting historic catalogs. Revisit when measured closure-proof memory/history budgets constrain capacity. Transport buffers are bounded, but current closure metadata is O(objects), not constant memory.

## Wire contract

- Header281bytes: `DSBA`+version2, vault16, selected recovery-envelope ID16, recovery envelope111, paged head129, object count big-endian u32.
- Canonical raw-ID ordering; count1..1,000,000. Groups contain exactly min(512,remaining) descriptors.
- Descriptor53bytes: kind1, ID16, ciphertext length u32, BLAKE2b digest32. Kinds1–8 represent paged closure; reserved explicit legacyCatalog9 is required for mixed migration. Reject zero IDs, unknown kinds, invalid object lengths and collisions.
- Group prefix: ciphertext length u32, fresh nonce24, encrypted descriptors plus tag16. Root-derived libsodium key context`DSPINV02`,subkey0; XChaCha20-Poly1305 AAD binds full header, group ordinal and encoded ciphertext length. No document re-encryption.
- Each group is followed by exact objects in its authenticated descriptor order. Independently hash actual emitted/received bytes, enforce lengths and a declared aggregate budget. Selected envelope is deliberately duplicated in header and exact closure object.
- Completion: versioned terminal marker plus header digest, then exact EOF. No completion on partial/error/cancellation. Neither terminal nor inventory alone grants publication authority.

## Restore and key ownership

Caller lends root/recovery keys. Restore owns recovered root, inventory key and sessions; register revocation before asynchronous work. Check liveness after every I/O and before publication. Attempt all cleanup and retain retryable owners if disposal fails.

Restore into a new empty owned destination. Verify terminal+EOF, then recompute complete destination ancestry/payload authentication and require exact descriptor-set equality. Separate restore commit accepts only a live destination-bound full proof, CAS(null,restoredHead), exact readback. Normal edit publication still requires parent==expectedHead. Unknown commit/cancellation retains destination and returns reconciliation-required; never blindly retry, delete or adopt.

## Migration dependency

Current head2 verifier refuses legacy ancestry. Add explicit legacyCatalog9 and version-dispatch at a trusted migration boundary, reusing existing full legacy-history verification and its missing-history refusal. Issue a source/destination/head-bound migration capability only after exact opaque preservation copy and readback. Preserve all source objects, including unknown/orphan/zero-byte objects. Objects outside authenticated history remain preservation evidence, not authenticated archive dependencies. No active guard increase/adoption until mixed-history export/restore and preservation tests pass.

## Required gates

511/512/513 group boundaries; >1,024actual objects; cross-vault/group replay; reordered/duplicate/extra/missing entries; ciphertext/footer/truncation/trailing data; complete historical-only payloads; legacy ancestry refusal/preservation; input chunk reuse/oversize; revocation at I/O boundaries; nonempty/stale destination; commit uncertainty; retryable cleanup; VM/Chrome interoperability and serialized native coordination. Applicable full-app/phone acceptance follows integration.

## 18 November implementation assessment (not executed)

Mixed legacy anchors now prove the borrowed root derives the current paged head key, verify the existing retained legacy chain and include exact catalog objects as kind9. Migration first checks a distinct empty target namespace, authenticates source history, copies and reads back every opaque object, re-verifies target legacy history, creates a paged root retaining the exact old head, verifies complete mixed closure and only then CAS-publishes in the isolated target. Source stays unchanged; no automatic adoption/deletion. Existing preservation4096-object/8GiB and legacy128-history bounds remain explicit refusals, not increased app capacity.

Read-only assessment found legacy password-header omission, delayed nested-key revocation and missing headless-target emptiness checks. Source fixes compare every historical header, propagate immediate retryable nested key cleanup for both source and externally registered revocation, and require target enumeration. Remediation inspection reports scoped findings resolved. Prepared tests cover wrong root/source, missing ancestry, opaque/zero-byte preservation, mixed backup, uncertainty, headless target and stalled-I/O cancellation. Runtime validation remains NOT_RUN due memory pressure2. These candidates must not be adopted until tests and native adapter gates pass.
