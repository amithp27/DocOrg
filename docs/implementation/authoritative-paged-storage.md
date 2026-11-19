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

## Paged history budget — 19 November

Product:128 user commits cannot serve a long-lived wallet, and a complete128-snapshot
legacy source must remain migratable. Engineering: bounded leaf ownership, iterative
complete traversal, context-safe local dedup and grouped archives now remove the eager
key ceiling; retain explicit object/byte budgets and legacy limits. UX/UI: no new
inputs, automatic deletion, source overwrite or history trimming. Existing capacity
failures stay explicit and preserve data. This budget change is not compaction.

Candidate: separate paged traversal/history budget from the legacy128 limit; preserve
all parent links and test migration of the complete128-snapshot legacy chain plus its
new paged root, then more than128 ordinary metadata commits and backup/restore. Existing
object/resource budgets continue to constrain effective capacity. Native app rollout
still waits for integrated preservation/adoption and storage validation. No arbitrary
legacy limit increase or deletion is authorized by this decision.

History boundary evidence: `paged-history-budget-20261119T034744Z` analyzer26VM/26Chrome;
200 ordinary paged edits retain201snapshots, full128legacy migration+edit+backup/restore
retains130. Recovery follow-through `paged-recovery-directory-20261119T035421Z`
analyzer55VM/55Chrome, scoped review+independent6VM/2Chrome. Recovery-kit setup uses full
traversal/retired identity roles; kit verification/backup preflight read metadata only;
selected Download retains one independent replay key after its leaf closes. These are
memory-provider component gates, not native admission or100000-snapshot capacity.

### Compaction decision — 19 November

Product: preserve every historical document and recovery registration. Engineering:
current parent links still reference old immutable pages, so neither copying them nor
starting an unauthenticated new genesis reclaims history safely. UX/UI: no automatic
history deletion, resets or misleading “space freed” result. Read-only architecture
assessment confirms existing archive format cannot preserve unknown/zero-byte objects
as an opaque pack. Physical packing needs a new versioned native representation,
bounded verified inventory, duplicate/offset checks, durable atomic switch, reopened
full verification and explicit retirement rules. New-genesis historical checkpoints
would instead require a new authenticated history protocol. Both remain pending;
current source preservation and successful migration must not be called compaction.

### Native paged preservation — 19 November

Product: a10k wallet must remain migratable, including unknown/empty canonical objects.
Engineering: new128-row namespace cursor pins the exact lease/head, rejects unsupported
artifacts/duplicate IDs/nonprogress and native+external cancellation; resources remain
owned after errors until joined close. Explicit copy/target budgets accept up to100000
objects/8GiB; legacy API defaults stay4096. UX/UI: no added input or silent deletion;
capacity/uncertain cleanup remains an explicit failure, not an empty wallet.

Actual host gate `paged-inventory-20261119T040801Z` enumerated10000objects/79pages and
created/read back10000nativepreservationobjects, with20099assertions (not20099tests).
Portable/mocked integration041113Z: analyzers44VM42Chrome33Flutter20Javaowner PASS.
Review found source-pair allowlist missing continuation/close; fixed and actualcompiled
Activity routing041833Z passed20owner18pair32hostchecks. Independent frozen QA repeated
10k native proof+1portablecopy+5adapter cases and separately32Activityroute assertions.
Host lifecycle/IPC/sync shims and tinygeneratedobjects do not certify Android admission,
real low-storage/power-loss or full-capacity acceptance. Remaining temporary-directory
4096 cleanup refusal is preserving, not silent deletion; handling still needs work.

### Incremental append decision — proposed, not implemented

Product: ten-thousand sequential imports cannot pay for rereading the entire history
on every save. Engineering: a distinct session-local construction proof can reuse a
prior full proof ONLY within an explicitly continuously owned immutable native lease,
exact head lineage and retained key-free role/descriptor/reference ledger. Every changed
leaf and its payloads must be reverified; unchanged refs must match authenticated prior
refs exactly. Uncertain CAS/cleanup, lock, restart or new lease invalidates reuse. Full
backup/restore/health verification still rereads the complete closure; selected View/
Download authenticates actual bytes. Such append success is not a new full media-health
scan. UX/UI: no new prompts or background audit loops; preserve explicit corruption and
recovery outcomes. Current source does NOT implement this proof or lift16384 operational
object guards. Existing local traversal memo is within one invocation only.


### Preferred-wallet selection prerequisite —19 November

Product: preserve every retained wallet across upgrades and avoid hiding changes made
by an older app. Engineering: keep the223-byte enrollment unchanged; add a separate,
MAC-authenticated1716-byte selection record with exact predecessorSHA256, target
binding and up to16 canonical retained-source guards. Native code performs syntax,
private journal locking and exact-byte CAS only; portable crypto verifies the MAC
and target/root/enrollment/head after unlock. Preunlock hints never authorize access.
UX/UI: keep the single-wallet home; surface an explicit compact recovery/conflict
choice for ambiguous/unavailable/divergent sources. No newest/first-locator fallback.

Selection journal preserves immutable operation records and uses the existing
file-sync → atomic head rename → directory-sync protocol. Rename/sync uncertainty
requires exact readback; neither exception nor a missing hint authorizes deleting
source/target/history. Guard comparisons must carry prior migrations forward.
Candidate host tests include abrupt JVM termination/restart at object write/sync and
head sync/rename. Synthetic sync/no-space faults are not actual full-disk/power-loss
or Android validation. Native Root routing/adoption and compaction remain unfinished.


### Physical packing candidate —19 November

Accepted candidate framing: big-endian DSPK header44bytes (magic/version,store16,
generation16,reserved0); opaque payloads; strict ID-sorted64byte TOC entries
(id16,offset8,length8,SHA25632);88byte footer(DSPF,count,TOClength,contentSHA256,
TOCSHA256,footerlength,reserved0). Bounds100000objects,8GiB payload, per-object
preservation limit. Source ciphertext, histories, orphan/unknown and zero-byte objects
are preserved; every byte is read back. Hashes require an external authenticated
layout binding; candidate self-consistency is not authentication.

1250b4e implements standalone builder/reader, not an authoritative store. Hostgate
060036757461Z passes10kobjects/20076assertions; proof-only Channels qualifier and runner
__file__.resolve fixes follow source review. No Android/adoption/deletion/reclamation
claim. Fresh target layout needs root-MAC and new packed-capable enrollment admission
so supported older readers refuse BEFORE opening. One atomic layout must select head
AND packs; separate pointers are unsafe. Native readers retain generation ownership;
failed close cannot free a generation. Full opaque namespace backup requires an
explicit preservation transport extension. Existing source/enrollment remain intact,
so packing a replacement does not itself reduce total device usage.

### Incremental append admission —current implementation contract

New session-owned append state must seed from FULL traversal under one explicit,
continuously owned immutable process lease. Keep head2 unchanged; use a distinct
private append-proof type. Retain key-free roles/descriptors/counts/current facts and
exact authenticated topology. Authenticate every changed root/branch/leaf/metadata,
compare inherited references exactly to owned topology and fully authenticate every
payload occurrence in changed leaves. No cross-operation content-key fingerprints.
Close borrowed keys before proof; exact owner/lease/source/head/parent CAS+readback
before advancing state. Failed/uncertain publication invalidates carried state.

Full traversal stays required for seed/reopen/backup/restore/health. Unchanged historical
bytes are inherited, not freshly reread/declared healthy on each append; detected
corruption revokes state. Other writes must invalidate/reseed. First slice inherits
metadata exactly; linked-trip/reminder deletions needing metadata edits must use full
path. Optional captureAppendFacts defaultsOFF, incrementally bounded64MiB. Initial
implementation is isolated/not integrated; native lease plumbing, controller/index
deltas and operational object budgets are subsequent gates. Current full-list reloads,
role-map copies and16384-object guard prevent claiming fast10k sequential imports.
The native index's4096 unique-owner process budget also needs scale admission.


## 19 November — explicit app paging pilot and native longevity

Product: preserve the ordinary wallet until migration/recovery gates pass; allow a
strict debug-only paged-storage pilot to exercise the actual client. Engineering:
fresh-wallet creation selects head2 and the controller forwards opt-in append into
the enrolled session; no legacy file is rewritten and no guard is blindly raised.
UX: no extra user input or changed wallet journey. UI: existing components and finite
50-row home pages remain. Flags are technical admission controls, not a capacity claim.

`native-longevity-20261119T073149814162Z` PASS_NATIVE_COMPONENT_ONLY,97.235s:
10,000 distinct encrypted originals (~41.24MB plaintext), full integrity for five-
and ten-year profiles, 128 selected decrypted SHA256 checks in each of four phases,
641 metadata queries per phase. First usable authenticated RAM metadata0.264–0.371s;
query p950.301–0.306ms; selected original p957.614–8.965ms on this Mac. Native Java
filesystem/coordinator and libsodium are real; RAM index, generated fixture assembly,
OS caches uncontrolled. Not10k sequential imports, device UI/battery, migration or
fullP24/P25. Hard128-key reader budget; peak live key count unmeasured. Owned workers
joined and source hashes unchanged. No before/after speed claim.

Adoption core18 VM/18 Chrome PASS (`wallet-adoption-20261119T073043Z`). Separate native
metadata callback cleanup follows actual sourceStore close ACK and precedes target
root shutdown; a failed join retains its exact retryable owner. Native retained-reader
SDK/host gate072827Z:51 selection +26 reader +28 reconciliation cases PASS with explicit
Android/authentication shims. Flutter adapter37 cases PASS on rootrun32487. Actual
Session/Android adoption integration remains the next gate, not delivered acceptance.


## Packed-layout representation transaction — accepted 19 November

Bounded architecture review accepted a layout-only switch as a narrow exception to
an earlier combined-head/packs proposal: old and new layouts must represent the
same complete canonical namespace and the logical head must remain unchanged.
Under the exact exclusive native lease, block/join other IO and generation readers,
freeze expected layout AND head, inventory all loose/authenticated-packed objects,
verify fresh immutable packs byte-for-byte, then require Core full-closure/base-
ancestry validation through the proposed reader. Native publication rechecks BOTH
expected byte strings under the same barrier, atomically renames the encrypted
layout and syncs/readbacks. Uncertainty forbids retirement. Representation changes
invalidate append authority even when the logical head is unchanged.

Product/UX/UI: fewer filesystem objects without changing document/trip workflows;
no new inputs or competing publication authority. Highest priority remains preserving
history. First native slice keeps all old authenticated pack descriptors plus the new
pack (maximum16) and disables retirement; it is not space-reclamation acceptance.
Future actual retirement must journal old/new layouts, exact redundant file identities
and unchanged head, verify published replacement/no live readers and be restartable.
Never delete original migration source/enrollment or infer obsolete files from absence
in the current head. Unsupported noncanonical artifacts refuse compaction untouched.

Proposed Core wire (candidate8183d5e, runtime NOT_RUN): DSPL v1/suite1/purpose1/reserved0,
AAD84 vault16/store16/layout-generation16/nonce24/cipher-lengthU32BE. XChaCha20-Poly1305
under Root-derived DSPACK01/subkey0. Body162+72N: base logical head129, predecessor
layoutSHA25632, count1,1..16 sorted unique descriptors(store16/generation16/lengthU64BE/
SHA25632). Envelope334..1414bytes, exact lengths and JS-safe integer bounds. Descriptor
hashes require authenticated layout provenance and native complete readback; hashes
alone are not authentication. New DSERv2 packed enrollment keeps223-byte bootstrap/
wrapper but changes public version and authenticated schema/minReader2. Old v1 readers
must refuse before store mutation. Native admission/Session binding remain pending.

Archivev2 remains a logical authenticated-wallet/history transport, not a complete
opaque physical-namespace archive. Unknown/zero-byte objects are preserved by migration
and compaction inventory; stronger backup round-trip needs a separate versioned opaque
transport extension. Source retention costs are measured separately from packed-store
allocated bytes; no guaranteed total-device space-saving claim.

## Packed activation dependency order — 19 November continuation

Product: preserve years of originals/history while removing prototype capacity.
Engineering: immutable packing is representation change, not a new logical wallet
head; current controls and exact source preservation remain mandatory. UX: no
extra user key/export inputs or automatic destructive migration. UI: no new controls
until the native/Core path and recovery are accepted.

1. Native split verification: begin returns one exact candidate view; Core performs
   real layout AEAD and full closure through that view; finish requires exact handle,
   unchanged layout/head and zero open streams. Never block the candidate IO lane
   waiting for Dart. Native cannot authenticate a supplied boolean or descriptors.
2. Fresh reserved target only; retain source/enrollment. Reopen/authenticate packed
   target before DSERv2 enrollment and durable preferred-selection publication.
3. Explicit packed-session read/write capability must bind native lease and layout
   epoch. Legacy methods keep refusing layout.enc. Operation-scoped generation
   readers close before immutable installation and logical-head CAS.
4. DSERv1 remains strict. Registry/Root/Session explicitly dispatch supported v2;
   authenticate layout and prove actual head equals/descends its base.
5. First retirement may remove only redundant loose files in the new target after
   reopened full verification, no live readers/writers, exact identity/length/digest
   match and durable layout. Partial retirement remains readable from pack/loose
   union. Never erase source, controls, unknown artifacts or unverified generations.
6. Replacing old selected packs needs its own restartable retirement protocol; the
   sixteen-pack limit remains until then. Current owner retains old descriptors.

All six are distinct from standalone pack tests. Actual Core/Android activation,
post-pack append, backup/restore and measured reclamation remain open.

### Cold packed-source guard metadata

A distinct native read-only head-control primitive is authorized for retained
DSERv2 guard metadata. It reads only bounded opaque `head.enc` under the actual
exclusive lease, stable path/file identity and live metadata owner. It grants no
packed layout, content, document read or write authority. Existing legacy store
APIs continue refusing `layout.enc`. Do not misuse `checkPackedAdmission`, whose
precondition is already-authenticated Core layout, to bootstrap an untrusted read.
Core must subsequently authenticate enrollment/head and exact selection guard.

Product: lets preserved packed sources participate in future safe upgrades.
Engineering: separate opaque bootstrap from authenticated storage capability.
UX: no additional routine authentication or inputs. UI: no new controls.
Implementation and native delivery/cancellation tests remain gates, not a claim
that packed startup/compaction has been activated in the application.
