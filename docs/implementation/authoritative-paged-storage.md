# Authoritative encrypted paging — implementation contract

17 November 2026. Approved product objective: responsive local storage over years, without data loss during upgrades. This is the next implementation contract, not a delivered capacity increase. The existing limits remain enforced. Root owns source integration; read-only architect `/root/paged_storage_contract` inspected `main` at `c515342` plus local changes and returned the boundary analysis below. No architecture tests were executed by that reviewer.

## Distinct responsibilities

```text
Authenticated wallet head
  → immutable snapshot manifest
    → bounded encrypted document pages
    → encrypted profile / trip / recovery metadata
    → retained parent or explicit incomplete legacy anchor
    → unchanged encrypted originals

Complete retained closure → verified local backup → isolated verified restore
Authenticated source head → disposable search projection
```

The search projection is rebuildable. It must never become the only authority for document keys, family, trips, reminder rules or backup contents. Reuse existing payload encryption and native install-many/compare-and-switch-one publication; do not re-encrypt originals merely to reorganize metadata.

| ID | Invariant | Acceptance evidence required |
| --- | --- | --- |
| AP1 | Bounded pages replace whole-catalog rewrites; current catalog limits cannot simply be raised. | Reopen more than128 generated records and more than64KiB aggregate metadata; one-record edit leaves unaffected pages byte-identical. |
| AP2 | Migrations preserve source bytes, unknown/orphan/zero-byte objects and original head. | Distinct destination, exact enumeration/readback, retained failed/uncertain copy, no automatic source deletion or adoption. |
| AP3 | Complete retained history is part of backup and restore. | Versioned full-closure export/isolated restore, including deleted historical content, metadata pages and exact recovery registration. Missing ancestry refuses completeness. |
| AP4 | An authenticated full closure precedes head publication. | Missing/extra/substituted/duplicate pages, cross-vault replay, stale expected head and lock during IO cannot publish. Crash boundaries reconcile to old/new complete state or explicit uncertainty. |
| AP5 | Old readers refuse paged wallets without modifying bytes. | Explicit new head version and old/new compatibility fixtures; no unsupported-format-to-empty-wallet fallback. |

## Coordinated boundary changes

| Boundary | Existing reusable code | Required change before application adoption |
| --- | --- | --- |
| Head / snapshot | `experimental_wallet_catalog.dart`, native `ExperimentalStorageCoordinator` | New authenticated paged-head version and immutable references; native coordinator already permits bounded opaque heads. |
| Page ownership | Existing catalog-session disposal/context/digest patterns | Vault/page identity, length/digest/kind/version binding; immutable record ranges, unique IDs/counts and collision checks. Decoder alone cannot issue a commit capability. |
| Closure / history | `experimental_retained_history.dart`, `experimental_history_budget.dart` | Typed bounded closure accounting, explicit incomplete legacy anchors; no silent history trimming. |
| Preservation | `experimental_preservation_copy.dart`, native preservation check | Replace129-byte assumptions using an authenticated typed head capability, without accepting arbitrary heads as valid. |
| Backup inventory / archive | `experimental_backup_inventory.dart`, `experimental_backup_archive.dart` | Versioned paged inventories; current1,024entries/64KiB inventory/16-bit count/one-catalog representation cannot express the larger closure. |
| Restore / password routing | `experimental_isolated_restore.dart`, retained backup, password wrappers | Authenticate the new complete object closure, negotiate archive version and preserve legacy paths; no active-snapshot-only success. |
| Controller / query | Existing session-bound metadata index | Read through new authoritative session API; a persistent SQLCipher projection remains disposable and separately admitted. |

## Smallest implementation slice

Freeze canonical manifest/page reference fixtures first, then implement codecs, bounded closure verification and publication together in a generated isolated store. Test129 fictional records, reopen/edit, prior-snapshot retention, unchanged payload bytes and exact-head publication. No migration/discovery/adoption of an existing wallet in that slice. Use existing primitives and portable fixed-width encoding; new context/key-purpose bytes require explicit fixtures and review.

The resulting slice is not application capacity acceptance. Application adoption waits for complete backup/restore, byte-preserving legacy migration, low-space/interruption/uncertain-destination handling and meaningful independent integration/QA gates. Pruning and compaction must not discard retained source history; policy/implementation follows closure preservation. Full user S01–S10/P01–P25 scenarios run against the integrated application, with unsupported workloads explicitly reported.

## Isolated manifest-encryption candidate — 17 November

`experimental_paged_manifest_cipher.dart` is an unwired prototype around the canonical root/branch codec. It does not create a wallet head, verify a complete closure, publish objects or increase application limits. No existing wallet bytes are migrated or rewritten.

| Candidate field | Bytes / rule |
| --- | --- |
| Domain/version | `DSPG`, version 1 |
| Manifest kind | 1 byte: root 1, branch 2 |
| Vault and immutable object identities | 16 bytes each, nonzero |
| Random nonce | 24 bytes from libsodium |
| Encrypted body | Canonical manifest, at most 65,536 plaintext bytes |
| Authentication tag | 16 bytes; XChaCha20-Poly1305 authenticates the complete 62-byte header |

Root key is borrowed only to derive a 32-byte session key with libsodium purpose context `DSPAGE01`, subkey 0. This candidate context is distinct from existing catalog/head purposes; it is not a newly admitted production format. Ciphertext references use a 32-byte libsodium generic hash (BLAKE2b). A hash is not authentication: the expected identity/kind/length/digest must come from an authenticated parent/head, and AEAD verification remains mandatory even after a digest matches.

Seal/open bound memory before allocation, copy caller-owned buffers, clear temporary plaintext and revoke operations immediately on close. Close can retry a failed owned-key disposal. An opened manifest proves only this object's authentication/canonical decoding; it grants no commit or backup-completeness capability. Remaining prerequisites: reviewed format fixtures, authenticated paged head, record/metadata pages, full closure/ancestry verification, publication, backup/restore and preservation migration.

Candidate evidence: `paged-cipher-20261117T151407Z` passed analyzer and 21 checks on each of Dart VM and Chrome, with unchanged source hashes. `tools/fixtures/paged_manifest_kdf_vector.py` independently derives the fixed public seed/context vector using Python BLAKE2b; the Dart/Chrome tests decrypt session output with that independently computed key. Tampering with a recomputed digest still fails AEAD; wrong vault/type/object/key, malformed sizes and post-close use are rejected. Read-only reviewer inspected codec/cipher/tests against `db93a0a` plus this candidate, found no confirmed source defect and explicitly withheld closure/publication/capacity acceptance. Reviewer ran no tests. Root reconciled actual executions; this remains isolated prototype evidence.

## Authenticated head candidate

The unwired session now owns a second key under `DSPHED01`, subkey0, independent of page encryption. Candidate head2 retains129bytes: 45-byte authenticated header (`DSWH`, version2, vault16, nonce24) and encrypted68-byte root reference plus16-byte tag. The body binds snapshot16, root object16, ciphertext length4(big-endian) and digest32. Only this live session's sealed root can create a candidate head; opened proofs belong to that exact live session. `openRoot` verifies referenced size/digest/type/object and matching snapshot. Authentication still does not prove descendants, ancestry, retained payloads or publication readiness. No native adoption or old-wallet migration.

Two key disposals are joined even after a failure; successful disposals are not repeated. Partial setup retains an exact retryable cleanup owner if derivation and disposal both fail. Fixed Python BLAKE2b vectors pin page/head contexts. `paged-cipher-20261117T155426Z`: analyzer and34VM/34Chrome checks PASS, input hashes stable. Read-only review found no confirmed defect in the head boundary; reviewed hash53dd8bed… differs from final1d5a3fac… only by removing an analyzer-redundant nonnull assertion, independently hash-reconstructed. Later tests add branch rejection, authenticated snapshot disagreement and proof revocation. No reviewer-executed tests.

## Next bounded implementation handoff

Read-only architecture inspection recommends extracting a shared private record codec in a Dart `part` of `experimental_wallet_catalog.dart`, retaining the existing public models and private content-key access. Do not treat a detached legacy catalog as a paged leaf: its history, global metadata validation and proof semantics describe a complete old snapshot.

Before extraction, capture fixed synthetic plaintext fixtures for catalog V1–V10. Then extract the existing write loop (approximately675–716) and read loop (996–1086) using an explicit legacy/paged layout. Preserve legacy field order, sorted people, immediate decoded-key ownership and all existing128-record/512-asset/64KiB limits. Keep global household/trip/recovery validation after complete snapshot authentication. Next acceptance slice is129 actual records in a generated store, byte-bounded leaves, complete authenticated closure/payload verification, expected-head publication, fresh reopen/edit and unchanged unaffected pages/originals. This handoff is source inspection, not executed implementation or capacity acceptance.

## A4 adoption seam — 18 November

A bounded read-only code map confirms `ExperimentalEnrolledWalletSession` is the integration seam: keep its controller/UI API and DTOs, route format-specific asynchronous work underneath it. A legacy synchronous single-catalog alias cannot load a paged closure. Begin with a shared owned read snapshot inside `experimental_wallet_documents.dart`, then document/metadata mutation and selected-asset replay, grouped backup/password restore, fresh native enrollment adoption, and persistent paged projection.

Product/engineering/UX/UI decision: preserve existing local-wallet journeys and visuals; authentication, reviewed-head checks, key lifetime and uncertain-commit behavior remain owned by the enrolled session. Do not silently select a partially supported paged wallet or advertise higher capacity from read routing alone. Keep format-specific verification tokens distinct. A cache/index must never authorize document publication or bypass payload authentication.

Concrete pending native seams: CatalogBridgeProbeActivity exposes ordinary ciphertext operations, not preservation enumeration/targets; Android root custody has immutable initial enrollment publication, not existing-store adoption. Add explicit adapters rather than using file paths or replacing enrollment bytes. The host migration worker demonstrates native primitives, not Android channel admission.

Scale gates remain: eager paged opening currently retains up to4096keys, whole metadata remains bounded by existing codecs and history defaults128. Persistent query paging/lazy asset-key ownership and localized non-name mutations must precede capacity admission; do not increase the128-document active guard merely because a129-file component test passes.

## Streaming complete verification — 19 November

Product/engineering/UX/UI assessment: keep user journeys and inputs unchanged; remove
eager key pressure internally, retain full original/history validation and existing
progress/cancellation. This improves capacity without asking users to understand keys
or giving search caches authority. No active document/history guard increase yet.

Implement a distinct complete-traversal proof. A required nullable published-source
anchor means exact current head or exact empty destination, never skip comparison.
Private ancestor/candidate directories share that anchor; public selected readers stay
strictly bound to their own published head. Authenticate each leaf and every payload
in its document/key context; close its keys before the next leaf. Keep per-snapshot
collision sets separate from a global historical role ledger, including retired doc
and snapshot IDs. Repeated objects must retain identical kind/length/digest. Preserve
mixed legacy closure, recovery registration/header continuity, household/trip/reminder
references, record counts and range/order checks. No partial proof on cancellation,
resource exhaustion or failed disposal. Proof binds exact live session/source/head,
authenticated parent and anchor; it remains separate from View and projection receipts.
Append publication must match parent and source anchor to expected head; isolated
restore remains a separate admission. Uncertain CAS/readback retains reconciliation
ownership. This removes a key-memory ceiling, not history cost or compaction.
Architecture check completed read-only; implementation and acceptance gates ongoing.
