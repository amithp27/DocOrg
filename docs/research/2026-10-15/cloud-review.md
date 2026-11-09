# Independent cloud, storage and consistency re-research

Reviewed 2026-10-15 (Asia/Kolkata). Reviewer: delegated Codex agent; independent of the original twelve self-review passes, but not an external security audit. Scope: planning only. This reviewer made no repository writes; no installs, accounts, credentials, provider transactions, application builds, device runs or runtime fault injection. Findings below are reasoned design review and primary-source inspection. Proposed choices remain provisional.

Read: repository AGENTS.md, README, RESUME, decision log, requirements, storage-sync, LLD, HLD, security, technology, implementation entry/status/tracking, work packages/backlog and source register. The baseline does already recognize immutable publication, conflict preservation, incomplete listing, recovery limitations, browser persistence and no automatic historical GC. The findings are gaps in executable semantics and cost/feasibility admission, not assertions that these issues were wholly ignored.

## Overall judgment

Local-first encrypted storage plus an optional visible user-owned Drive folder is plausible. A multi-device encrypted revision DAG is a substantial distributed data system, not a small upload adapter. The present prose is not sufficient to implement safely: causal acceptance, availability, provider locators, complete backup, restore semantics and growth limits need sharper contracts before T02/T04/T06. Actual Google project/client access and platform durability remain separate evidence gates.

The confirmed user requirements do not explicitly demand a general multi-writer history system. Multiple-device foreground replication is a provisional v1 selection. Preserve it as the current baseline while comparing a backup-first release explicitly; do not silently replace one with the other.

## Prioritized findings and concrete corrections

### C01 — P0: separate authenticated metadata, causal integration and payload availability

Affected: storage-sync publication steps 3–5; LLD DocumentRevision/CommitMarker and error states; T02/T04/T06.

The reader algorithm says fetch missing objects and verify, but does not distinguish what must exist before catalog integration from what must be downloaded before opening content. Requiring every historical payload before accepting a revision defeats demand-download/unpinning and can stall new-device restore on an irrelevant missing historical payload. Conversely, ignoring missing ancestry can manufacture conflicts or suppress a valid old head without proof.

Proposed contract: maintain distinct states for discovered transport item; authenticated complete metadata; unresolved causal dependencies; causally integrated revision; content unavailable; content downloaded but not verified; content verified. Only a complete authenticated metadata record with resolved same-document ancestry participates in authoritative head reduction. Payload download is required for opening/exporting/verifying that payload, not for learning current metadata. A current metadata head whose content is unavailable remains current-but-unavailable; old content must not silently become current. Tombstones require no payload. Missing bytes, failed hashes and 404s never create a tombstone.

Counterexample: A → B → D(delete), but arrival order is A,D,B. Until B is authenticated, the receiver cannot prove whether D dominates A. Keep trusted A with a pending update/dependency state, not a settled A/D conflict or settled deletion. On B arrival, recompute and converge to D. If local B was superseded before upload, the publishing job must still publish its required causal metadata (or an explicitly admitted authenticated causality certificate); queue coalescing cannot silently remove ancestry.

Gate: bounded documentation model now, cross-device/property tests later, with every delivery permutation, missing nodes, duplication and invalid nodes. Such a model tests the stated abstract rules, not Drive, storage durability, cryptography or a shipping implementation.

### C02 — P0: define tombstone transitions and stale-child behavior exactly

Affected: delete/restore/conflict rules and merge cap; T02/T06.

Two different cases must remain distinct. D(delete,parent A) and B(update,parent A) are concurrent: a late B creates a visible edit/delete conflict and neither silently wins. If D(delete,parent B), late arrival of B is an ancestor and must never resurrect it. Timestamps cannot distinguish these cases. A client that has observed D must not publish an ordinary same-document update with D as parent and thereby restore the old document; baseline restoration creates a new document ID with explicit provenance. Specify whether any same-ID post-delete operation other than a merge tombstone is valid; default to rejecting it pending an explicit format decision.

KeepDeleted creates a tombstone referencing all reviewed heads, possibly through explicit bounded merge nodes. Restore creates another document identity and the required new payload context; selecting a historical version is not a secret parent rewrite. Parent references must be same-vault/same-document, unique and acyclic; equal logical IDs with divergent authenticated bytes are corruption, not last-arrival wins. Enforce a canonical immutable mapping from logical revision ID to authenticated record digest.

Gate: include stale-child, known-delete update rejection, concurrent delete/edit, duplicate/divergent IDs, and >16-head resolution in the abstract model and T06 scenarios.

### C03 — P0: full backup must materialize a frozen dependency inventory

Affected: portable backup, remote-only documents, archive import; T04/T06.

An authenticated list of cloud locators is not a portable backup. To call an archive a complete retained-vault backup, it must contain every selected committed revision's required metadata/ancestry, payload, thumbnail or explicitly optional thumbnail treatment, bootstrap/recovery envelope, object framing information and exact ciphertext dependencies. Full backup after unpinning must fetch remote-only dependencies, bound and authenticate their bytes, and stream them into the archive. Offline/missing/cancelled/rate-limited fetches leave an incomplete export, not a successful backup. Do not silently omit deleted history while claiming the entire retained vault: v1 says that history is retained.

Define a snapshot cut in a local metadata transaction, including the treatment of pending local-only saves. Pin its immutable dependencies against local cleanup for the export lifetime; concurrent new saves belong to a later backup. Include snapshot ID, exact selected revision IDs, inventory digest, part count/lengths/digests and an authenticated terminal completion record. Multipart output must reject missing, repeated, reordered or cross-snapshot parts and truncation. A clean restore must work after deleting local state and disconnecting Drive, using only complete archive parts plus kit. It must not accidentally succeed because the old local repository or provider filled gaps.

Selected-document archives need an independent export key/envelope. Including the original VRK to decrypt only selected manifests can disclose unrelated vault metadata and content keys to anyone who later acquires other original manifests. Specify whether selection is current-version-only or full selected-document history. Rewrap/re-encrypt into a defined export format without the source VRK; preserve source payload context only via an explicitly designed authenticated import rule, or decrypt/re-encrypt for the new context. Do not improvise this at import time.

Gate: model inventory closure and export pinning now; T04 later proves remote-only clean restore, incomplete parts, concurrent save/unpin/delete, no-network restore and selected-export isolation.

### C04 — P0: logical object identity must not be a provider file ID

Affected: LLD payload object ID/key/header, CommitMarker locators, ProviderPort, portable archive and cross-provider restore.

Drive supplies opaque file IDs. Its API also supports pre-generated IDs for binary files and folders; repeated successful creates with the same generated ID return 409 rather than create another file. This supports a simpler retry strategy. [Create/manage files](https://developers.google.com/workspace/drive/api/guides/create-file), [generateIds reference](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/generateIds), accessed 2026-10-15.

Define at least logical document/revision/payload IDs; immutable ciphertext digest/length; provider locator `(provider, account/destination, fileId)`; and archive-local object address as separate fields/types. Bind logical payload context and digest cryptographically, while transport mappings remain replaceable. Otherwise restoring the same authenticated manifest into a new folder/account/provider leaves embedded old locators unusable, or forces mutation of a supposedly immutable signed record. A provider locator alone is never integrity or authorization.

Proposed Drive adapter: obtain IDs, persist their mapping in the durable job before any upload, upload exact already-committed ciphertext, retry the same provider ID after uncertainty, and on 409 fetch/check the expected object rather than equate conflict with success. Retain fallback duplicate/corruption handling for legacy records and explicit copies. No content deduplication by plaintext hash is needed.

Gate: T02 defines provider-independent object references and archive remapping; T05/T06 prove create-response loss/retry, wrong-content 409, account mismatch and copy/restore. No generated-ID provider transaction was run here.

### C05 — P1: evaluate combining manifest and commit marker

Affected: publication protocol and provider call/object count; provisional simplification.

The manifest and separate AEAD commit marker both carry authenticated revision/dependency information. The current design has not justified two small cloud files per metadata edit. Consider one immutable authenticated revision record containing metadata, parent references and exact dependency digests, uploaded last after payload/thumbnail verification. Treat this record as publication, with incomplete/invalid bytes unusable. The last object still cannot make the provider transactional; readers still need dependency and availability states.

Keep the separate marker if it serves a demonstrated protocol need, but name that need and compare object count, requests, duplicate handling, causal completeness and recovery logic. Avoid inventing a custom binary pack solely to save a request. This is an engineering alternative, not a settled finding that Drive atomically publishes all dependencies.

### C06 — P0 feasibility gate: narrow scope does not prove cross-platform discovery

Affected: D02, provider selection/folder recovery; T05.

Google describes `drive.file` as access to app-created or explicitly opened/shared files and recommends it as non-sensitive. Picker's application ID is the Cloud project number. These support a narrow-scope design; they do not by themselves prove this application's new-install/web/Android/iOS discovery and restore. [Drive scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth), [Picker application ID](https://developers.google.com/workspace/drive/picker/reference/picker.pickerbuilder.setappid), accessed 2026-10-15.

Freeze a single production application/project identity and exact client-flow arrangement, with separate dev/staging/production projects as required by Google's OAuth policies. An isolated project may not automatically see files created by another project. Do not mistake selecting a parent folder for documented recursive app authorization over arbitrary existing child files. Existing app-created ciphertext is the principal case to prove; user-restored provider copies and folder moves need separate cases. [OAuth policies](https://developers.google.com/identity/protocols/oauth2/policies), accessed 2026-10-15.

Admission matrix: each platform creates root/bootstrap/objects; each other clean platform reconnects with only narrow scope and kit, discovers the exact same authenticated vault, lists/gets/creates/deletes; repeat after revocation/reconsent, reinstall, folder rename/move, duplicate root names, account switching and provider-side copy. Reject shared-drive/other-owner folders for initial personal-vault scope unless separately admitted. Recovery should carry or accept a non-secret destination hint/root locator, but it is never trusted without bootstrap authentication and never assumed to grant access.

If discovery fails, investigate a supported narrow-scope user-selection flow before wider scope. Google's Picker is a proprietary remote UI/library: using it on the unlocked vault origin also conflicts with the baseline's no-third-party-script boundary. Isolate any admitted Picker flow on a separate locked/non-vault surface and record the dependency/exception; do not casually add Google scripts to the secret-holding origin. Native picker experience is a separate feasibility gate, not an assumed equivalent of the web component.

The appData alternative is hidden, app-specific and user-deletable; Google documents removal when the app is uninstalled from My Drive and restrictions on moving, sharing and trashing its files. It does not satisfy the same visible-folder semantics and is not automatically a safer backup. [Application data](https://developers.google.com/workspace/drive/api/guides/appdata), accessed 2026-10-15.

### C07 — P1: listing completion and freshness need explicit generation semantics

Affected: ReplicaCheckpoint, cursor continuation, reconnect rollback; T06.

Drive documents that list page tokens can be rejected and should then restart from page one; they are generally valid for hours, and additions/removals can change results. `incompleteSearch` may indicate missing results; fields and trash filtering must be explicit. A completed paginated walk is not a transactional cloud snapshot. [files.list](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/list), accessed 2026-10-15.

Persist a scan generation, query identity, durable page progress, authenticated seen-set additions and completion state atomically. Never delete trusted records because an intermediate page did not contain them. Token rejection restarts an idempotent generation without clearing trusted heads. Budget exhaustion is paused/incomplete, not empty/complete. Repeated full scans cannot promise convergence while a provider indefinitely withholds data; the precise liveness condition is eventual discoverability plus eventual successful finite retrieval under bounded work.

Seen operation membership supports rollback detection but a scalar high-water timestamp cannot summarize an arbitrarily concurrent DAG. Preserve exact authenticated membership or a specified checkpoint commitment with no false negatives for deletion detection. Comparing presence requires an applicable complete scan, not a partial listing. Previously observed operations missing from a later complete view are an availability/rollback warning; timestamps and a newer isolated revision do not prove freshness.

An incremental feed can later reduce repeated listing. Google provides a start token and paginated changes; the final `newStartPageToken` should be committed only with successfully processed changes. A gap-free bootstrap should obtain a token before the initial full walk and reconcile changes afterward, with the narrow-scope semantics proved. No push/webhook service is needed for foreground polling. [Retrieve changes](https://developers.google.com/workspace/drive/api/guides/manage-changes), [changes.list](https://developers.google.com/workspace/drive/api/reference/rest/v3/changes/list), accessed 2026-10-15.

### C08 — P1: no-GC history is safe against accidental deletion but unbounded

Affected: conflict UX, retained history, local catalog/seen set, purge; T04/T06/T08.

Manifest <=64 KiB and <=16 parents bound individual records, not retained revisions, concurrent heads, startup work, conflict choices or storage. Metadata-only changes add history forever; every content replacement adds another full payload. Define supported workload and graceful limits for revisions, conflict heads, malformed object discovery, seen-set growth and export size, with resume/cancel that preserve previously trusted data. Test 17 simultaneous heads as a minimum because it crosses the documented parent cap; add a long-chain fixture independently of the 1,000-document UI fixture. Do not approve a numeric total-history cap without workload evidence.

Drive currently documents a 500,000-child limit per non-root My Drive folder and 500-million created-item limit per user. These are hard provider boundaries, not sensible mobile performance targets. [Folder limits](https://developers.google.com/workspace/drive/api/guides/folder), accessed 2026-10-15.

Keep automatic remote GC deferred. Any future compaction needs causal/tombstone retention, stale offline device policy, trusted checkpoint semantics and reference closure over every retained branch. A timestamp retention period alone is unsafe. Add history-byte accounting and a manual encrypted export/new-vault migration path; do not promise that logical delete reclaims space.

Purge needs precise language: root enumeration alone misses objects moved outside the root, duplicate roots and old exports, while offline devices may publish again after the purge. Restrict to exact authenticated app-owned objects, report failures and incomplete scans, and freeze known write jobs. Do not delete by opaque filename alone or recursively delete an arbitrary user-selected folder. Google distinguishes trash (automatically removed after 30 days) from permanent delete; provider-side changes may take time to appear. [Trash/delete](https://developers.google.com/workspace/drive/api/guides/delete), accessed 2026-10-15.

### C09 — P0 product boundary: browser local-only storage is not equivalent to native durable files

Affected: R04, local-only/browser UX, import acceptance, T03/T04/T08.

WebKit documents that best-effort origins may be evicted under storage pressure, overall quota or inactivity; quota estimates do not guarantee writable capacity. Persistence is granted heuristically. Its tracking-prevention documentation describes a seven-day no-interaction cap on script-writable storage, including IndexedDB, and an exemption for home-screen web-app first-party domains. Home-screen app data is also isolated from Safari. Private Browsing storage is ephemeral. [Storage policy](https://webkit.org/blog/14403/updates-to-storage-policy/), [Tracking prevention](https://webkit.org/tracking-prevention/), accessed 2026-10-15.

Therefore distinguish “the application never evicts the sole copy” from browser/platform eviction. Show actual persistence result and sole-browser-copy status; provide an immediate encrypted backup path. Do not market local browser-only storage as a permanent sole archive. Test ordinary Safari, installed home-screen mode, private mode, storage pressure, cleared site data and origin migration independently. The app cannot reliably detect every private browsing case; use observed storage capability and honest general browser limits rather than invasive detection. Native application remains a real priority, not replaced by a PWA installation hint.

IndexedDB completion is required for success; strict durability is a hint that can reduce power-loss exposure rather than a universal fsync guarantee. Import's earlier staging-chunk transactions matter too: making only the final pointer transaction strict does not specify crash recovery for all earlier chunk writes. Define final publication only after the required data transactions complete and verify the selected browser's observed behavior. [IndexedDB 3.0](https://w3c.github.io/IndexedDB/), [Storage standard](https://storage.spec.whatwg.org/), accessed 2026-10-15.

### C10 — P0 feasibility gate: native file durability and metadata durability must be ordered

Affected: native staging/rename/SQLite commit; T00/T03.

The present “flush/close as supported” is honest but not a reproducible durability contract. Prove that the chosen OSS filesystem bridge exposes the required file-write completion/flush, same-filesystem atomic rename and directory persistence behavior for each target platform; a Promise or close alone is insufficient evidence. Expo FileSystem reference inspection did not reveal an explicit fsync primitive in the retrieved API reference; this is a capability question, not proof of absence. A narrow native durability adapter may be required. [Expo FileSystem](https://docs.expo.dev/versions/latest/sdk/filesystem/), accessed 2026-10-15.

For durable metadata SQLite documents that WAL+NORMAL can lose the latest committed transaction on power loss; WAL+FULL adds a sync per commit, with hardware/OS caveats. Explicitly freeze/query the real settings and wrapper behavior. Files are outside SQLite's transaction, so payload persistence must precede catalog visibility; orphan cleanup must never race an active writer or export. [SQLite synchronous](https://www.sqlite.org/pragma.html#pragma_synchronous), [SQLite corruption/durability caveats](https://www.sqlite.org/howtocorrupt.html), accessed 2026-10-15.

Test process death separately from OS/power-loss assumptions, fault every stage and verify last-good content, journal visibility, DB WAL recovery and temporary-file cleanup. Do not copy only a live database file as the portable vault format. Free-space planning must allow source input, ciphertext staging, current ciphertext, quarantined decrypted output and export output to coexist under bounded jobs; no extra workstation or database service is required.

Android backs up most private app files by default and uses distinct rules for cloud/device transfer. Keep local-only passphrase wrappers, sessions, temporary plaintext and install markers out of unintended backups; define intentional ciphertext backup policy explicitly. Inspect generated native configuration and test restore, rather than equate “private app storage” with “never uploaded by the OS.” [Android Auto Backup](https://developer.android.com/identity/data/autobackup), accessed 2026-10-15.

### C11 — P1: authenticated ciphertext does not prove latest or available

Affected: security claims, recovery UI, checkpoint/kit format.

The baseline correctly admits fresh-device rollback/withholding risk. Preserve that limit through UI/status wording: “authentic snapshot observed at …” or “verified upload at …” rather than an unqualified “latest safe backup.” Stream authentication detects corruption/truncation in a stream when correct final framing is enforced; replaying an entire older authentic vault view is a different problem. [libsodium secretstream](https://doc.libsodium.org/secret-key_cryptography/secretstream), accessed 2026-10-15.

An offline kit may optionally carry a trusted snapshot digest/head commitment as a lower-bound checkpoint. That helps detect omission of a known snapshot, but a static old kit cannot prove no newer state exists. Refreshing a checkpoint requires a trusted surviving device/user action; no timestamp, provider `modifiedTime`, or key-derived MAC alone removes the absence of trusted freshness state. Do not add a server document index/log solely to imply freshness without designing its threat model and availability cost.

Readback validates a remote copy at the observation time; external deletion, expired authorization or provider failure can later make an unpinned document unavailable. Unpin should disclose this and preferably encourage an independent complete backup. In-app cloud replication, cloud archival snapshots and off-provider/off-device backup are distinct recovery strengths; one Drive account can lose them together.

### C12 — P1: update economics for current Drive rules and actual byte amplification

Affected: HLD growth/cost, operations, T05/T06/T08/T12, forecast uncertainty.

As retrieved, the current new-project Drive guide lists 1,000,000 units/min/project, 325,000 units/min/user/project, 1 TB/day/project egress and a 400M-unit daily billing threshold. Examples are 5 units/read, 100/list, 200/files.download, 50/update, 5/generateIds. Standard usage remains no-additional-cost; exceeding thresholds is planned to be billable later in 2026. The May release note labels 1 TB/day as a user limit, unlike the guide's project wording. Treat this discrepancy and actual project quotas as an explicit gate, not a resolved universal number. [Usage limits](https://developers.google.com/workspace/drive/api/guides/limits), [Release notes](https://developers.google.com/workspace/drive/release-notes), accessed 2026-10-15.

The standardized-model announcement says future over-threshold pricing and billing-enabled quota increases receive notice; no exact launch price was available in the retrieved material. Do not manufacture a price or assume user-owned Drive means no developer quota/operating cost. [Workspace standardized model](https://developers.google.com/workspace/tools-safety), accessed 2026-10-15.

Own arithmetic, not observed performance: 1,000 files × 5 MiB = 4.88 GiB of live payload. Initial upload plus full readback verification moves 9.77 GiB across the device. One clean new-device download makes cumulative traffic 14.65 GiB; a later full backup with all payload remote-only adds another 4.88 GiB. At the 25-MiB boundary, 1,000 live files alone total 24.41 GiB before ciphertext overhead, thumbnails and history. Twelve retained full versions of the 5-MiB corpus total 58.59 GiB. Metadata renames reuse payloads but still accumulate revision objects.

For N revisions and mean payload S, forecast payload upload and mandatory verification separately, plus retained-version bytes, demand reads, backup reads, list pages, manifest/marker fetches, retries and abandoned objects. Foreground full listing plus two separate metadata objects means startup work grows with history even if the visible document count stays fixed. Measure account/project call mix and byte quotas after provider authorization; use bounded concurrency, jittered backoff and quota/error-specific UX. API/backend traffic may avoid document egress through the app server, but devices still pay bandwidth/time/battery and the provider may apply project-level thresholds.

The binary download path can use files.get with alt=media, whereas files.download is a distinct long-running-operation API. Do not apply one guessed “download request” unit cost to both; inspect actual chosen endpoint accounting. [Download methods](https://developers.google.com/workspace/drive/api/guides/manage-downloads), accessed 2026-10-15. Google Testing-mode refresh tokens with Drive scopes expire after seven days, so that expected test behavior must not be mistaken for a durable production grant or handled as destructive cloud disappearance. [OAuth token lifetime](https://developers.google.com/identity/protocols/oauth2), accessed 2026-10-15.

## Substantially simpler backup-first alternative

Provisional scope challenger, not an approved replacement for multi-device foreground replication.

Ship the local encrypted import/name/find/view/export product across web/Android/iOS with a reviewed interoperable recovery/archive format. Add explicit immutable whole-vault snapshots saved by the user to their chosen folder/provider, with snapshot date/ID, exact inventory and a clean restore flow. Each device is an independent vault replica restored from a chosen snapshot; do not automatically merge edits from multiple devices. Never overwrite a single shared snapshot; preserve divergent snapshots with visible identity and deliberate retention. A single coherent snapshot still needs bounded multipart completion and authentication, but it removes causal head reduction, edit/delete convergence, provider change feeds and remote history GC from the first release.

Two variants: manual file export/import through browser/OS file interfaces (no Drive grant or token backend for backup), or explicit upload/restore through drive.file after a separate cloud admission. Manual saving to Drive is not equivalent to active per-document cloud storage and cannot satisfy the current provisional replication journey unchanged. Google/Apple login and commercial account features remain explicit confirmed requirements for the overall product; they are not erased by a local milestone or backup interface.

Benefits: less distributed correctness surface, portable recovery earlier, fewer provider objects and fewer dangerous “up to date” claims. Costs: potentially repeated whole-vault uploads/downloads, no automatic cross-device updates, explicit restore-choice friction and careful retention UI. A later snapshot package may reference shared immutable chunks for efficiency, but doing so immediately recreates dependency/GC complexity; start with self-contained snapshots if this scope is selected. Backup-first does not magically solve weak recovery material, malicious updates, parser security or sole-browser-copy loss.

Decision gate: compare the confirmed cloud-folder intent against explicit multi-device usage research, expected vault sizes/changes, acceptable manual transfer, paid value and owner support capacity. Record the precise R04/J03–J06 changes, kept login/store requirements and a reforecast before adoption. No quantitative hours saved are supported by this review. If current replication scope is retained, address C01–C12 before broad cloud implementation and use C05 only if it survives protocol review.

## Bounded documentation model: exact invariants and counterexamples

Suitable for a Python stdlib model with fictional IDs only. This model can be implemented as documentation validation before application construction, provided evidence is labelled abstract, bounded and independent of provider/runtime security.

State: immutable authenticated revision map; quarantine map; unresolved-parent map; integrated nodes; trusted heads; per-payload availability/verification; durable local pending jobs; scan generation/completion; retained inventory/export pins. Use a reference graph reduced from the complete authenticated set and an incremental receiver under every delivery order. Do not implement cryptographic primitives; auth/digest checks are explicit mock predicates.

Invariants:

1. Identity/context: a revision ID maps to one canonical authenticated digest; cross-vault/document parents, self-parent, cycles, duplicate parents and unknown required operation/version do not enter trusted state.
2. Missing ancestry: a node with unresolved required causal metadata does not suppress existing trusted heads or become a settled ordinary concurrent head. It is visibly pending. New payload availability does not supply missing causal proof.
3. Head reduction: among fully resolved valid nodes, h is a head iff no other integrated node has h as a strict ancestor. Wall clocks and arrival order are irrelevant.
4. Convergence: once the same complete valid finite set has arrived, every permutation/duplicate schedule gives the same heads, conflict classification and tombstone effect. Incomplete schedules preserve evidence and remain incomplete.
5. Delete: a resolved tombstone hides only ancestors. A concurrent update remains a conflict; a late ancestor never resurrects. Missing/corrupt payload, rejected scan token and 404 do not delete.
6. Restore: ordinary same-ID updates descending from a tombstone are rejected under the baseline rule; explicit restore creates a new doc ID and new content context. KeepDeleted merges all reviewed heads with a tombstone.
7. Availability: deleting a payload from the available set changes availability, not authenticated document identity/history or authorized delete state. Rendering/export succeeds only for verified complete required bytes.
8. Publication: local-save success needs local commit; cloud-confirmed needs verified dependency writes and final publication readback. A crash at each intermediate state leaves previous local data plus durable pending/retry state. Authenticated remote publication with unavailable content is not “empty.”
9. Scan: only a fully processed applicable generation advances completion; interruption/rejected cursor never clears trusted operations or settles absence. Duplicate pages are idempotent.
10. Backup: a successful artifact's exact selected inventory is closed over required metadata and ciphertext dependencies and all parts are present/authenticated. Remote locators alone do not satisfy closure. Exports protect their selected dependencies from cleanup, do not include concurrent later saves and fail closed on a missing dependency.

Minimal traces:

| Trace | Expected |
| --- | --- |
| A→B→D(delete), deliver A,D then B | A remains trusted/pending until B; final head D; no fabricated settled conflict |
| A→D(delete) and A→B(update), deliver D then B or reverse | B/D conflict, no implicit resurrection or automatic discard |
| A→B→D(delete), deliver D,B,A or A,D,B | Final D only, late B never restores |
| A→D(delete)→U(update same doc) | U invalid under restore-as-new baseline; new-doc restore allowed with provenance |
| A→B(rename reuses A payload); payload temporarily unavailable | B is current once metadata resolves; content unavailable; no fallback-current A or tombstone |
| Two authenticated records share B ID but differ in parents/body | Quarantine collision, never choose by arrival/time |
| Scan page 1 sees D; page 2 interrupted/rejected | No deletion inferred from absence; no completed scan marker; restart idempotently |
| Full backup chooses A/B metadata and remote-only P, then P fetch fails | No complete-backup result; previous valid backup preserved |
| Backup snapshot S starts, then new revision C and unpin happen | S remains stable; its required bytes pinned/materialized; C explicitly outside S |
| Seventeen concurrent heads and bounded merge sequence | No head silently lost to 16-parent cap; explicit merge records preserve reachability |

Explore all arrival permutations for 3–6-node traces plus repeated delivery and injected omission. Test byte-presence sets independently from graph-delivery sets. Report exact bounds/schedule counts and negative mutations the model rejects; do not describe passing as a proof for arbitrary graphs, cryptographic soundness or a runtime data-loss test.

## Work-package/evidence changes recommended

- T00/T03: native durability bridge proof, effective SQLite settings, browser mode/persistence matrix and staged-data crash boundary before promising durable save.
- T02: provider-independent IDs/locators, canonical revision digest mapping, precise tombstone transitions, bounded parser and causal contract; evaluate one-record publication.
- T04: frozen full/selected backup inventories, independent selected-export key, remote-only materialization, multipart terminal completion, no-network clean restore and export cleanup pins.
- T05: exact production OAuth application/client identity, narrow-scope cross-platform access matrix, isolated picker decision, actual quota/verification policy record; no accounts/provider testing in current research packet.
- T06: missing ancestry/availability states, all delivery orders, stale-child cases, pre-generated-ID retries, paginated scan generation, explicit liveness assumptions and long-history/conflict fixtures.
- T08/T12: observed history-dependent startup/bytes/battery/time with bounded foreground jobs and support recovery states; update forecast from evidence rather than assume the existing reserve covers reopened specification work.

No task is accepted by this report. Source inspection is not runtime validation, policy approval, full dependency audit or production security assurance. Relevant source retrieval failures: two guessed Drive change-log overview URLs failed; the actual `manage-changes` guide and changes.list reference were successfully read. No claim relies on the failed pages. Runtime gates above remain open.
