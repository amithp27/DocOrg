# Local storage and encrypted cloud replication

Scope: [Android/iOS first with browser-compatible core](../planning/platform-scope.md). Full browser vault behavior below is deferred T13; portable core/codec browser proof and support/account website remain current.
Revised 15 October 2026. This owns provider mapping, publication, causality/conflicts, scan state and deletion. [Backup](backup-format.md) owns portable archive completeness; [runtime](runtime-boundaries.md) owns local durability; [identity](identity-api.md) owns token grants. No Drive/provider transaction has run.

## Scope, destinations and immutable identity

Current provisional v1 retains foreground multi-device replication. Backup-first self-contained snapshots are a serious simpler challenger, but they do not silently replace per-document cloud retrieval/cross-device behavior. [Cloud review](../research/2026-10-15/cloud-review.md) compares costs/UX. No background-always-running guarantee.

Start with one personal Drive destination per vault: visible app-created DocWallet folder and random vault child. Reject shared-drive/other-owner/mixed arbitrary folders until separately admitted. Use narrow drive.file permission at explicit Connect Drive, distinct from app login. Same production app/project identity is fixed across supported client arrangements. New install/web/iOS/Android discovery must actually be proven, including revocation, duplicate names, rename/move/copy and another account. Selecting a parent folder does not automatically prove recursive access to all copied children. No full-drive escalation by default. Optional provider picker requires isolated auth surface; no third-party script in vault origin throughout its lifecycle.

| Identity | Authority |
| --- | --- |
| vaultId/docId/revisionId/payloadId | Random logical identity bound into authenticated context; provider independent |
| CipherObjectRef | logical object ID + expected ciphertext digest/length + payload-origin context where relevant |
| ProviderLocator | provider/account/destination/fileId; replaceable transport mapping, not semantic identity/authenticity |
| ArchiveObjectAddress | path-free logical object ID/digest; independent of old provider IDs |

Names/MIME/tags/original hashes/keys are encrypted. Provider may see neutral object kinds/IDs/linkability, sizes/counts/timing and identity. Do not put filenames or private labels into appProperties/descriptions. Map an expected logical object to an available transport locator only after exact ciphertext verification. Copies may give several locators for the same verified immutable bytes; divergent same-ID authenticated content is a repair condition, not last-arrival wins.

## Publication and retries

Revised v1 chooses **one authenticated encrypted RevisionRecord uploaded last**, combining the earlier manifest and separate commit marker. It binds operation/revision identity, parent IDs, metadata, exact logical payload/thumbnail refs/digests/lengths/context and content keys. It is the publication record; no separate marker file is required without a new protocol reason. No user data exists to migrate from the earlier paper format. This reduces metadata objects/calls but does not create a multi-object provider transaction.

1. Commit encrypted local content/record/job durably. Local UI says Saved on this device even if cloud is unavailable.
2. Allocate/persist exact provider locator mappings before create. For Drive binary objects/folders, prove pre-generated IDs; retry the same ID after response ambiguity.
3. Upload already-committed immutable payload and mandatory thumbnail bytes. Read back/verify exact lengths/digests/authentication before marking publisher dependencies verified. Re-encryption uses fresh content key/state; resumable transport is only over fixed ciphertext.
4. Upload the immutable RevisionRecord last, then read back and authenticate it. Only then mark this publisher operation cloud-confirmed at that observation time.
5. Readers authenticate publication metadata, resolve ancestry, integrate causal state, and fetch body bytes on demand. Missing body is availability, not absence/deletion or invalidation of authenticated metadata.

On 409/existing-ID, fetch and verify expected bytes/context/ownership before treating create as satisfied. Wrong-content conflict is corruption/repair. Retries reuse one logical operation and exact ciphertext; legacy/provider copies still need duplicate handling. No filename/time-based de-dup deletion. Cloud readback is a point-in-time observation, not permanent backup guarantee. [Drive create](https://developers.google.com/workspace/drive/api/guides/create-file), [generateIds](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/generateIds), accessed 2026-10-15.

## Receiver states and ancestry

Transport discovery -> authentication/structural validation -> authenticated metadata pending dependencies -> causally integrated -> content unavailable/downloading/verified/corrupt. Payload availability is orthogonal to catalog/head state. Unauthenticated garbage is quarantined as transport input and cannot claim a trusted logical ID, create a collision or invalidate a valid root. An authenticated divergent logical ID or multiple creation roots is explicit read-only repair; preserve original bytes, do not silently roll current state back.

A revision enters the authoritative graph only when all required same-vault/same-document metadata parents are authenticated/valid/resolved. Reject duplicate/self/cyclic/cross-context parents, unsupported operation/schema and >16 parents. A missing parent is pending, not proof of concurrency. Example A->B->D(delete), receiving A,D leaves trusted A with pending-update indication until B arrives; then head D hides ancestors. The publisher must not coalesce away required ancestor metadata simply because its old payload is no longer current.

For resolved valid records, heads are exactly nodes with no accepted descendant. Timestamps display only; arrival order and payload cache do not choose winners. Concurrent live heads need explicit review; common rename/tag edits are full metadata revisions reusing original payload context. A current record with unavailable content remains current-unavailable; older content may be offered only as explicitly labelled history, never a silent fallback current value.

Delete is an authenticated tombstone with parents and no payload. A dominating tombstone hides ancestors, including late arrivals. Concurrent delete/edit remains conflict; Keep deleted creates a merge tombstone over all reviewed heads. Keep/restore content creates a **new document ID** and re-encrypts payload for the new context. Same-ID update descending from any tombstone is invalid; merge tombstone can join deletion/live heads. >16 concurrent heads require explicit intermediate merge records preserving reachability; never truncate the head set. Preserve all versions until a reviewed resolution.

## Scan state, growth and limits

Persist scan generation/query identity/current cursor/processed authenticated additions/completion marker together as appropriate. Exact root/space/corpus and explicit fields/trashed policy are fixed per scan. Follow nextPageToken on empty pages; incompleteSearch or budget exhaustion is incomplete. A rejected cursor restarts an idempotent generation without clearing trusted records. A completed paginated walk is not a transactional cloud snapshot; repeat refresh for eventual discoverability. No absence during partial/full scan creates a tombstone. A previously trusted missing object raises availability/rollback warning.

Keep exact authenticated seen-membership or a specified no-false-negative checkpoint; one high-water timestamp cannot summarize concurrent history. New devices without trusted freshness state can receive an older authentic view. Incremental changes may be added only with a gap-free bootstrap/checkpoint proof; no push service needed. [files.list](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/list), [changes](https://developers.google.com/workspace/drive/api/guides/manage-changes), accessed 2026-10-15.

Individual bounds (64 KiB metadata/16 parents) do not bound history. Admission fixtures must cover 1,000 docs, 10,000 revisions, long chains, >=17 concurrent heads, invalid-object flood and increasing seen sets. Those are performance envelopes to prove, not destructive retention caps. A vault beyond the measured envelope enters explicit incremental/read-only/degraded operation rather than discarding valid history. Each foreground run has bounded object/byte/time work and cancellation, with durable continuation and visible incomplete state. Exact safe budgets/concurrency are frozen in T06 from measured devices/provider responses; one expensive crypto job at a time. Never implement an unbounded full-history main-thread loop.

No automatic remote historical GC in v1. Metadata edits and replacements can grow indefinitely; show retained bytes/history and manual verified export/new-vault migration. Logical delete does not promise reclaimed cloud space. Future compaction requires offline-device/tombstone/branch retention and trusted checkpoint design, not a time-based delete script.

## Disconnect, purge and storage cost

Disconnect stops jobs and revokes grant without deleting local ciphertext. Changing destination/account needs visible consent and kit check; no silent upload elsewhere. Cloud deletion is a separate destructive request while grant exists; revoke first only if user chose disconnect rather than erase. Purge freezes this device's writes, enumerates exact authenticated app-owned objects and reports incomplete/moved/duplicate-root failures. Other offline devices may still publish; remote purge is not cryptographic device revocation. Do not recursively delete an arbitrary selected folder by name. Provider trash/permanent-delete/backups differ, so no erasure-from-all-copies guarantee.

Browser local storage can be evicted/cleared by browser/OS even though the app protects sole copies from intentional eviction. Show sole-browser-copy/persistence status and encrypted backup path; normal/private/home-screen modes differ. Native durability/OS backup exclusions are in runtime boundaries.

User-owned Drive still has developer project quotas and possible future over-threshold charges. Current guide/release-note egress wording differs; actual project console and release terms are a gate. Do not invent a price. Initial upload + full readback doubles device payload traffic approximately, and a new device/full remote-only backup adds full reads. A 1,000 x5 MiB live corpus is 4.88 GiB before overhead/history; 12 retained content versions are 58.59 GiB. Metadata publication object count is lower with the revised one-record design, but calls, retries, scans, thumbnails and history still count. [Usage limits](https://developers.google.com/workspace/drive/api/guides/limits), [release notes](https://developers.google.com/workspace/drive/release-notes), accessed 2026-10-15; detailed observations/limits are in the cloud report.

The bounded [causal reference model](../tools/check_causal_model.py) exercises abstract metadata/availability/snapshot/scan rules. It does not implement encryption, Drive, disk durability, arbitrary-graph proof or malicious-provider liveness. All product tests remain unrun.

Scan callback admission requires the captured scan generation token as well as query/cursor. A delayed callback from a rejected/restarted generation cannot apply results or mark a newer scan complete merely because query/cursor values happen to match. Authentication and local schema bounds are checked before a claimed ID participates in collision/root handling; malformed input is not authoritative identity evidence.

## Identity/travel/profile replication scope (16 October supersession)

Document becomes typed WalletItem with multiple immutable source/derivative refs and encrypted fields/masks;Trip and PrivateProfile are metadata-bearing aggregate kinds with their own revision graphs,not payload-bearing documents. Parent context must match vault/record/kind;Trip/profile create can have no source assets. The existing causal documentation model covers its older document/payload subset only;it does not implement new typed serialization or cross-record policy. Exact codec is T02.

[Data model](../planning/data-model.md) owns cloud eligibility and device overlays. A cloud TripRecord contains only explicitly eligible member IDs and no local-only membership-derived counts/titles/thumbs/subject labels/hashes/search text. Recheck this allowlist at durable outbox creation and before publication,retries,restore and UI-driven changes;folder membership/login cannot promote an item. PrivateProfile has its own explicit local/cloud choice,no implicit sync from account login. A deliberate full encrypted backup can include local-only items/profile/overlay;the UI must say so.

Per-item promotion is explicit and durable before publishing;pending means cloud-requested,not device-only. Baseline offers no promise to make previously published records universally local-only again. Disconnect stops this device's activity;offline devices/copies/history may remain. Restoring an old backup cannot prove a stable item ID wasn't uploaded later or downgrade newer known publication/policy. Residency glyph says known current-device state and observed cloud status,not global absence/freshness.

Trip offline completion binds current Trip head(s),overlay generation,member item revisions,asset IDs/digests/context and verified committed local bytes. Changed/deleted/added source or stale callback invalidates it. Unresolved conflict/pending parent never yields complete. Removing a trip link releases only that trip's pin after other pins/readers/backups are checked;never deletes a canonical item or silently substitutes same-name data. All source bytes/fields/masks/profile metadata stay encrypted;provider property names contain no private type/identifier labels.
