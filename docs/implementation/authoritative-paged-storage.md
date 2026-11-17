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
