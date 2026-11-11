# Encrypted recovery registration candidate

11 November 2026. Implements the local registration portion of [security policy](../design/security.md) and [kit setup](recovery-kit-candidate.md). The user explicitly requested continuing all pending implementation without stopping at checkpoints; phone validation remains last and usage tracking remains off. Live providers still require owned account configuration that is absent. No real document or external account is used.

## Storage and preservation

Catalog **V5** adds a bounded recovery registry inside the existing authenticated root-derived catalog encryption. It stores each immutable public recovery envelope, its exact BLAKE2b-256 digest, envelope identity and UTC creation timestamp. No plaintext recovery secret or serialized kit is stored. This reuses the existing catalog cipher/KDF, adding no encryption layer or dependency.

The new registry field appears after household/trip metadata and before the authenticated history-parent marker. V5 retains V4 ancestry semantics. V1–V4 remain readable; a change to a registered wallet preserves V5 and the complete prior head. Unknown version6+ fails without replacing source state. V1–V3 can migrate their actual content into V5, but their untracked ancestry still refuses complete retained backup. Registration cannot turn missing legacy history into a complete archive.

Registry encoding is fixed, bounded candidate bytes: DSRR/version1, vault16, count1, then sorted entries of envelopeID16/UTC milliseconds8/public envelope111/digest32. At most16 registrations (2,694 encoded bytes) is a prototype resource limit, not the final product's lifetime-key capacity. Entries are append-only; replacement does not erase/revoke old keys. Duplicate/foreign IDs, noncanonical order, invalid time/size/version, wrapper-context mismatch and digest corruption fail. Registry IDs cannot collide with current catalog or payload identities; future import/mutation IDs exclude registered IDs. All fields are authenticated by the surrounding catalog.

The session accepts only its own live candidate after saved-copy and envelope checks; it freezes public fields and disposes setup secrets before mutation IO. The existing verified copy-on-write publisher installs a new catalog, independently reopens/authenticates it, verifies assets, performs exact-head CAS and reads back the published head. Failure before publication preserves original head/objects. Any ambiguous commit/readback reports reconciliation without automatic retry or deletion. Import, delete, household and trip changes preserve registry bytes. A registered V5 archive carries wrappers inside authenticated metadata, with its exact selected outer recovery envelope for bootstrapping.

The controller requires a matching current registered envelope by default before allocating an export destination. Standalone synthetic transport tests explicitly opt out; that mode is not user-backup admission. The key-owning session's lower-level API retains this experimental opt-out for legacy vectors. User-facing flows must keep registration enforcement enabled. Preflight-derived keys and owned kit-secret copies are disposed on lock, including a pending metadata read.

## Evidence and limits

| Test name | Intent |
| --- | --- |
| Immutable registration reopen | Preserve exact encrypted envelope/digest/time across lock and reopen without retaining kit secret. |
| Mutation preservation | Keep registrations through imports/deletes, profile/family changes and trip changes/deletion. |
| Replacement pairing | Append a new registration while retaining usability of the old kit/envelope. |
| Setup ownership | Reject unverified, disposed, foreign-session and stale-action setup. |
| Registry parser boundaries | Reject corruption, zero/foreign/duplicate IDs, unsorted records, truncated/oversized bytes and invalid timestamps. |
| V1–V4 migration | Preserve actual document bytes, user metadata, original objects and ancestry limits when registering V5. |
| Failed/ambiguous publication | Preserve originals under corrupt install, revocation, denied commit, lost acknowledgement and post-commit readback failure; never retry automatically. |
| Registered kit-only restore | Recover V5 registry and documents after original in-memory root and source fixture are removed. |
| Native retained publication exits | Exercise the actual Java publisher with V5/seven retained revisions, source removed and normal/forced-exit/truncated archive recovery. |

Full crypto250 VM/231 Chrome and app111/analyzers PASS. Generated ARM64 debug build PASS; normal ARM64 build PASS and output restored. Source checkpoint resolves Git HEAD/verified ignored manifest. The earlier new test compile error used a nonexistent `previousHead` test accessor; corrected to actual `parentHead`, with no failed run credited. Redundant null assertions were removed before final clean analysis. Existing nine opt-in heavy workloads and domain71+71 remain separately scoped.

This closes neither native external kit saving nor user backup/recovery. Input flags alone cannot establish saved-file durability. Native chooser/write/independent readback/reimport, local repair after OS-key loss, archive external handoff, scalable indexing and physical migration/cancellation/authentication remain gates. The registered wrapper bytes are embedded in catalog history; local public-envelope materialization/repair must be explicit and verified, never a plaintext-secret cache. Independent production format/security review is still required. No phone, emulator, live provider, real source or quota calls occurred. Continue implementation after checkpoint rather than wait for another user prompt.

Generated artifact `.local/verification/docsafe-recovery-registry.apk` SHA256 `fde215b11986760d4ac8819ee15598faf8e7ed66f9eb4ad6ebcb71bb993c723c`, not installed. Logs ignored under `.local/verification/recovery-registry-{full-vm,full-chrome,full-app,final-analyze,final-app-analyze,generated-build}.log`; focused preservation VM/Chrome and native retained tests also pass.
