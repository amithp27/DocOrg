# Portable encrypted backup and recovery contract

Scope: [Android/iOS first with browser-compatible core](../planning/platform-scope.md). Full browser vault behavior below is deferred T13; portable core/codec browser proof and support/account website remain current.
Revised 15 October 2026; implementation note added 10 November. This owns backup snapshot/completeness/portability rules; [security](security.md) owns keys and recovery envelopes. Exact canonical container bytes and independent vectors are a T02/T04 gate before real document use. A [synthetic single-part archive and fresh-process one-document restore](../implementation/storage-foundation-checkpoint.md) now run; the complete retained-vault product contract below remains unimplemented/unaccepted.

## Scope and authority

V1 encrypted archive is a **whole retained-vault backup** for the owner. It includes retained branches/tombstones/history, locally committed saves whether cloud-uploaded or not, all mandatory immutable payload dependencies and the selected exact recovery envelope. Ordinary selected-document sharing remains explicit plaintext original/PDF/image export. Selected encrypted archives are deferred: they must use independently keyed mini-vaults with new IDs, not an original-root wrapper that grants unrelated vault access.

Snapshot: take a local transactionally consistent cut of the fully integrated trusted metadata, record snapshot ID/version/suite/vault ID/selected revision IDs/inventory digest, and pin its immutable dependencies. Concurrent edits belong to a later snapshot. A required unresolved ancestor or known missing history prevents complete-backup success. Ignore/quarantine unrelated unauthenticated provider junk with warnings; it is not accepted vault history. Pending local imports not yet committed are excluded explicitly; committed local-only revisions are included.

Materialize **bytes**, not provider locators. Unpinned remote-only payloads/history must be fetched, authenticated and streamed into the archive. Cloud/account quotas, offline operation, missing/corrupt history, disk full or cancellation can prevent completion; report that and preserve the previous good backup. Optional thumbnails may be omitted only if inventory marks them regenerable/omitted; mandatory manifest/content dependencies cannot be omitted while claiming complete. A full retained-vault backup may grow far beyond live-file size; preview estimated bytes and transfer needs before starting.

## Container semantics

Use path-free logical object IDs plus ciphertext digest/length; no provider-specific file IDs in authenticated portability references. The archive embeds immutable vault bootstrap, kit-selected RecoveryEnvelope, trusted encrypted revision records with ancestry closure, payloads and authenticated inventory. A clear public header is bounded and interpretation fields are authenticated; no names/plaintext hashes/recovery secrets leak through it. Original content keys remain inside encrypted records; kit secret stays separate.

Multipart output binds snapshot ID, part index/count, bounded object frames/lengths, exact ciphertext digests, final inventory commitment and terminal completion record. Reject mixed snapshots, reordered/missing/repeated parts, extra trailing data, duplicate logical IDs with different bytes, traversal names, unsupported version/suite and declared lengths beyond limits. Avoid compression for encrypted payloads. Use a reviewed canonical encoding and audited AEAD/KDF; designing a container is not permission to invent a cipher.

Archive export is a state machine: estimating -> frozen/pinned -> fetching/verifying -> writing parts -> finalizing inventory/completion -> complete; canceled/failed never becomes complete. Export pins release only after closing/aborting all readers/writers. Local deletion/unpin/cleanup cannot remove an actively required dependency. No automatic remote GC exists in v1. Provider deletion/withholding can still prevent fetching a not-yet-local dependency.

Native streams to a user-chosen destination with bounded buffers and close/finalization proof. Browser uses a proven writable-file sink where available; otherwise a bounded multipart fallback only within tested memory/download/user-activation limits. A large unsupported browser backup must explain the limit and offer native app/compatible sink, not allocate an unbounded Blob or silently omit history. Browser FileSystem Access support is a capability gate, not universal. Choose concrete part and aggregate fallback limits at the export spike based on actual artifacts/reference browsers, before exposing large-vault backup claims.

## Import and recovery

Kit identifies exact vault/envelope/format/suite and secret. Start from that envelope in the archive without cloud lookup, unwrap VRK, then authenticate inventory and records. Root-encrypted envelope registration is useful to existing devices but cannot be a prerequisite to first recovery. Do not choose an untrusted largest envelope version/timestamp. Recovery-envelope replacement changes kit access, not root-key revocation.

Import into isolated staging. Validate structure/bounds, authenticate all mandatory bytes/context and verify dependency closure before publishing the restored catalog. A new local device wrapper can use a fresh device passphrase; it never changes original immutable payload identities. Provider destination/locator mappings are rebuilt for later upload. Existing valid vault must remain intact on failure; restore to an isolated destination rather than overwrite newer trusted data. Old authentic snapshot can be stale; show observed snapshot identity/time/checkpoint and limits. No “latest” guarantee from timestamps.

A salvage workflow may recover a labelled verified subset after corruption, but it is not v1 complete-restore success and cannot erase the failing original. Define salvage as a later, explicitly reviewed operation, not a hidden permissive parser mode. Unknown required versions fail with retained bytes; future migration must be verified and reversible.

## Mandatory evidence

Clean install/browser profile, no network and no surviving local source state: kit+archive parts recover identical original bytes and names. Test remote-only historical fetch, concurrent save/delete/unpin, kit replacement/envelope inclusion, missing part/history/final record, cross-snapshot part swap, duplicate IDs, wrong kit, huge lengths, disk full, crash/cancel and old-snapshot warning. Review format/key boundaries externally before production. These are product tests still unrun; the documentation model checks a bounded dependency-inventory rule only.

Kit/archive pairing is explicit: archive E1 + new kit E2 alone is not an offline recovery path. Replacement-kit flow must offer a newly completed/clean-restored E2 archive and warn that old archives need their matching prior kit. A surviving unlocked device may still access the old vault and create a new backup; that does not reconstruct the lost E1 secret. Bootstrap interpretation fields must agree with kit-authenticated envelope context. A cloud locator is never a substitute for a missing envelope in an offline archive.

## Identity/travel/profile content and restore policy

16 October scope adds typed item fields,front/back/page assets,reviewed mask plans/derivatives,trips,private profile and source-device overlays/policies to the complete retained snapshot. Metadata-only Trip/profile records have their own kind/context;don't force a fictitious payload or omit them from inventory. Optional regenerable safe previews may be omitted only under declared inventory rules;mandatory source/context/review/profile/overlay data cannot silently disappear. Unconfirmed/rejected OCR values/transcripts aren't durable records by default and aren't exported.

Backup deliberately chosen by the owner can include local-only documents/profile/links;automatic cloud replication remains separate. Preflight says this plainly and never bundles the plaintext recovery kit or sends all IDs by email as an encrypted backup substitute. Import remaps a source-device overlay into a new local namespace while preserving policy;no auto-upload after reconnect. Merge must not downgrade newer known publication/action policy. Old pre-promotion backup is not proof of global never-uploaded history;restore labels uncertainty.

Tests add front/back/source replacement+stale mask,manual/accepted fields,private profile,linked passport without duplication,local overlay,trip/profile tombstones,policy promotion interruption and redacted/original action distinction. Email source batches/recipient drafts and transient clipboard/reveal/OCR state are not backup data. Existing E1/E2 kit pairing,root authority,history closure,complete actual bytes and no-network clean restore rules remain authoritative.

## 10 November retained-schema implementation update

[Retained-history evidence](../implementation/evidence/2026-11-10-retained-history.md) records a V4 linear ancestry catalog, retained bundle V2 and isolated full-chain restore/new-device-port enrollment. It includes implemented profile/family/trip and deleted originals and refuses legacy ancestry gaps without altering source bytes. Native host fsync/CAS exit/reopen checks pass. This does not supersede the whole product contract above: user-selected durable sinks, kit UX, native repair/device admission, legacy reconciliation, branched/overlay/future schemas and scalable retention are still open. No active-only/partial output is admitted as a complete user backup.
