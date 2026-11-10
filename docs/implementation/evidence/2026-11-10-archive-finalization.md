# Archive finalization and exact readback — 10 November 2026

Implemented a portable `ExperimentalArchiveExport` over a trusted, newly owned incomplete destination. This is a component boundary, not an admitted Android Storage Access Framework adapter or enabled backup UI. The existing retained-history writer authenticates the kit/root pairing and history/payload closure; this new transport does not authenticate arbitrary input as a backup.

The state sequence is writing → sealing → verifying → publishing → releasing → complete. It streams at most 64 KiB per event, hashes written ciphertext with libsodium BLAKE2b-256, closes/seals, independently reopens and compares the exact ciphertext byte count/digest through successful EOF. Only then may a destination publish. Source pins stay held until readers/writers and destination release have joined. No extra document cipher, key exposure or plaintext disk staging was added.

Cancellation revokes synchronously, interrupts both source and destination, joins late input/publication and coalesces repeated requests. Failed interruption/abort/release retains the exact owner and source pins for explicit cleanup retry. A publication attempt can be uncertain even if no acknowledgement returns: retain it for reconciliation, never abort/delete or automatically republish. Even a successful publish followed by failed cleanup does not report complete. Receipt digests are owned copies.

## Tests and reproduction

| Test name | Intent |
| --- | --- |
| Retained archive/readback/restore | Finalize a real generated retained archive, verify receipt and restore exact generated document data with its kit. |
| Changed/truncated/extended readback | Prevent publication when reopened bytes differ; retain prior good backup. |
| Failed source EOF/write/seal | Refuse completion even after a producer emitted footer bytes but then failed. |
| Lost publication acknowledgement | Preserve an uncertain published destination without automatic retry or deletion. |
| Stalled upstream cancellation | Join the actual reader close before releasing source pins. |
| Cancellation during publication | Wait for the late acknowledgement and reconcile rather than claim success. |
| Abort/release/interruption retries | Retain exact owned resources and pins until cleanup succeeds. |
| Release after publication | Retry close only, never republish or erase the candidate. |
| Cancellation during release | Keep pins when interruption failed at the release boundary. |
| Reentrant/repeated cancellation | Reject producer launch after observer revocation and coalesce cleanup before start. |
| Input chunk bounds | Reject empty/oversized transport chunks before publication. |
| Host fsync/no-overwrite/process exits | Independently read actual staged files, preserve existing backup/output, and reconcile four publication-process exits. |

From `packages/vault_crypto`, run `../../tools/dartw test test/experimental_archive_export_test.dart test/experimental_archive_export_host_test.dart --reporter expanded`, plus portable test with `-p chrome`; final full-suite logs are `.local/verification/archive-export-closeout-{vm,chrome}.log`, analyzer `archive-export-closeout-analyze.log`. Thirteen portable tests and one host test were added. The host case covers normal completion, existing-output collision and forced exits after link, directory flush, stage removal and final flush. It compiles `tools/storage-proof/ArchiveDestinationWorker.java` using the pinned JDK and runs only inside a newly generated temporary directory. Private archive fixture files are removed at test end; no phone or user data is touched.

The host-only helper uses atomic hard-link creation (fails if destination exists), file/directory `force(true)`, exact file identities and independent reopened bytes. On a lost reply, both remaining candidate names are retained by the operation. Tests confirm original sentinels and old destination bytes remain unchanged. This is process-death evidence on this Mac, not power-loss, Android filesystem, SAF/provider, cross-device or production durability admission. The host adapter assumes an isolated cooperating fixture directory; hostile same-UID modifications are outside its contract. It is not shipped in the app.

Initial test integration referenced obsolete restore parameter/function names; analyzer rejected it before execution, corrected against the actual API and reran. Review additionally found that simultaneous cancel-before-start could duplicate cleanup; cancellation now installs one shared future before callbacks, with regression coverage. Failed runs are not counted as passes. No existing cipher/KDF/format constants or native app behavior changed.

## Remaining work

Implement/admit native destination ownership, durable readback, recovery kit UX and local recovery entry independent of login. Providers that cannot prove the destination contract must remain unavailable; there is no overwrite, unbounded Blob or partial-backup fallback. Native repair, legacy ancestry reconciliation, production versions/scalable index and physical validation remain open. Pinning/immutability and meaningful cancellation acknowledgements are trusted port requirements, not properties supplied by a Dart interface. A digest match only proves byte equality with the trusted producer; it does not by itself prove history completeness.
