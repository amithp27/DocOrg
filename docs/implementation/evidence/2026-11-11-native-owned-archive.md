# Native owned archive destination candidate — 11 November 2026 (continuation started 10 November)

Implemented reusable debug-only `ExperimentalOwnedArchive.java` under the app's storage adapter, using the existing process/OS lock lease and file/directory flush contracts. It accepts opaque ciphertext only; no key, plaintext source, provider URI, arbitrary path from Dart, new permission or exported component was added. Caller must supply a separate app-private archive directory and keep the returned owner even if creation/I/O fails. It is an intermediate local archive destination, **not an off-device backup or enabled user export flow**.

The owner exclusively creates a private0600 stage, bounds writes to64KiB/8GiB plus transport allowance, seals/closes/flushes and independently reopens exact stage identity/length. Complete EOF must join the reader close before publication. The caller still verifies the BLAKE2b digest/authenticated retained history; a callback/interface is not an authentication boundary. No helper API can rewrite a sealed archive. Publication uses atomic no-overwrite hard-link creation, directory flush, exact stage removal and another directory flush. Unsupported filesystems reject; no overwrite/rename fallback. Any visibility attempt remains uncertain after failed acknowledgement and is never automatically aborted/retried/deleted.

Revocation closes exact channels outside the operation monitor, then joins its barrier, including late-open channels. Failed abort-directory flush keeps process admission even if unlink already happened; exact retry finishes the flush before release. Root/lock/stage identity changes prevent reading, deletion and release. Foreign stages and existing outputs are preserved. No directory scan, recursive cleanup, missing-wallet recreation or inferred ownership from a filename exists.

## Checks

| Test name | Intent |
| --- | --- |
| Actual native owned-archive boundaries | Check private mode, bounded calls, premature/early-close readback refusal, exact final bytes and no premature publication. |
| Existing/foreign/colliding names | Preserve prior outputs and unowned stages; retain attempted publication for reconciliation. |
| Stage/lock substitution | Refuse symlink/inode replacements without touching the replacement or outside sentinel. |
| Truncated sealed stage | Catch same-inode length changes before completion/publication. |
| Failed flush cleanup retry | Retain process lease until failed directory flush/abort is explicitly retried. |
| Joined native cancellation | Keep interruption pending while an append owns its monitor; reject late write acknowledgement and release only exact owners. |
| Nine process-exit boundaries | Preserve previous-good bytes and exact partial/full stage/output across create/chunk/data-sync/seal/pre-link/link/link-sync/unlink/final-sync exits. |

Two new VM host tests compile the **same Java implementation included in Android** with pinned JDK21 and `-Xlint:all`, then run eight boundary groups (including root-lock substitution) plus normal completion/nine forced exits in isolated generated directories. Exit73 is intentional; after each exit the Dart harness independently opens remaining files and checks exact expected bytes. All temporary generated directories are removed at test end. Test size196625 bytes demonstrates boundaries, not an8GiB performance/capacity measurement or power-loss simulation.

Reproduce from `packages/vault_crypto`: `../../tools/dartw test test/experimental_owned_archive_host_test.dart --reporter expanded`; host log `.local/verification/owned-archive-close-retry-host.log`. Full crypto198 VM/179 Chrome pass before the final stricter close guard; the final actual-helper host rerun passes afterward. Existing17 coordination/publication cases pass via `python3 tools/probe_storage_coordinator.py`. Crypto analyzer is clean. Generated/normal Android compilation and final artifact digest are in the project log; no phone/emulator/auth prompt was used.

Review caught two ownership boundaries before admission: cancellation may race late channel installation, so interruption closes late exact channels after joining; abort unlink success followed by failed directory flush may not release the lease until cleanup retry succeeds. Explicit helper checks/regressions cover both the ownership barrier and retained flush state. No failed test was represented as a pass.

## Remaining integration

The opaque native channel, lifecycle/store-generation binding, kit setup/readback/reimport UI, external encrypted copy handoff/readback, native restore/repair and physical filesystem/cancellation evidence remain pending. Current helper contracts trust the private root, cooperating lease users, directory sync and caller crypto proof; they do not defeat hostile same-UID code or prove Android/iOS/provider durability from Mac evidence.

Later port review adds a ninth boundary group: the higher-level caller can cross publication before a queued native call is revoked. Native close may retain an already sealed/full-readback stage for reconciliation without publishing it. Fresh acquisition still cannot erase that foreign pending stage. Failed abort-directory flush remains nonreleasable until retry. The actual-helper two-test rerun passes; [Flutter port contract](../archive-destination-channel.md) adds14 mock-channel cases and the full app suite reaches109 PASS. The native MethodChannel handler is not implemented/registered yet; the Flutter port is not imported into the app. Android builds compile the updated Java helper, not an enabled backup workflow.

[Android's Storage Access Framework documentation](https://developer.android.com/training/data-storage/shared/documents-files#create-file) states that Create Document does not overwrite existing files. That alone does not establish future provider availability, directory durability or kit/archive recovery readiness. Keep the verified app-owned intermediate and external handoff semantics distinct; do not display a successful picker result as a completed recoverable backup. No SAF implementation/admission was added here.
