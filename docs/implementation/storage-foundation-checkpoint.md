# Storage and recovery foundation checkpoint

10 November 2026. Experimental, synthetic-data implementation; production admission remains open. This records the current implementation boundary, not a completed secure-wallet milestone.

Latest bridge continuation: S24 generated normal/background/fresh retry and 100 MiB save/reopen/cancellation pass; keys revoke on Home and native rejects the old token without changing committed head. See [measurements/limits](evidence/2026-11-10-bridge-and-index.md). Session metadata paging/ordering is tested on Dart/Chrome and host 1k/10k/50k workloads; it is neither encrypted persistence nor a final database choice. Hardware root custody, isolated restored-state publication and complete retained dependency closure remain next.

Root/restore continuation: a bound 100-byte Android local envelope, hardware/per-operation policy gate and joined root/catalog probe compile; S24 joined authentication/reopen and pending-auth Home cancellation pass; durable enrollment remains open. Isolated restore now authenticates the recovery envelope/inventory, verifies exact document-asset closure and installed ciphertext after archive EOF, then publishes into a new store. Eight VM/Chrome cases and native host success/truncation/head-sync/head-rename reconciliation pass. This does not complete durable key enrollment, phone restore or full family/profile/trip/history schema. See [evidence](evidence/2026-11-10-root-and-isolated-restore.md).

## Components

| Component | Implemented behavior | Remaining boundary |
| --- | --- | --- |
| Android/JVM coordinator candidate | Shared process admission, one owned OS lock handle, bounded opaque-object I/O, expected-head comparison, snapshot pins and cancellation barrier. Android adapter is debug-only and API 26+. | Final native ownership/path policy, Android lifecycle/100 MB measurements, API 24–25 policy and production Dart bridge. |
| Publication candidate | Install complete immutable ciphertext before switching a bounded opaque head. Separate installation and head commit support a multi-object batch and metadata-only changes. | Actual authenticated wallet catalog, reference closure and root/key custody must be integrated. Callback assertions are not cryptographic proofs. |
| Recovery candidate | Reclaim bounded temporary files only after caller verifies committed dependencies; preserve committed evidence on failure. Keep `.enc` files rather than infer that they are safe to delete. | Reviewed orphan ownership/reclamation, disk-full/device process death and production recovery UX. |
| Portable archive transport | Single-part path-free records, 1,023 transported objects plus recovery envelope, <=64 KiB input chunks/inventory, <=8 GiB object-byte aggregate and per-object candidate bounds; exact completion/EOF checks. | Not a frozen format, multipart export, durable destination finalization or a complete application backup. |
| Recovery integration fixture | One synthetic document, encrypted name/content key, matching independent recovery envelope, authenticated inventory, same-stream payload digest and AEAD verification. Fresh-process test uses only archive and separate kit. | Family/trip/profile/history dependency schema, independently specified vectors, restored encrypted-state publication, phone-to-phone/clean-install evidence and independent review. |

The 100 MiB archive test measures transport streaming only; its bootstrap/catalog are placeholders. Separate small authenticated archive tests and earlier 100 MiB encrypted-stream tests must not be combined into a claim of a tested 100 MiB complete phone backup.

Immutable object installation uses `CREATE_NEW` directly at an opaque object ID and fsyncs the file and directory before any head switch. Atomic payload rename/hard links are unnecessary because the current head alone determines visibility. A crashed write may leave a partial, unreferenced `.enc`; it remains invisible and retained for future authenticated orphan handling. Android rejected the earlier hard-link approach, so it is not used.

## Coordination and failure semantics

All cooperating writers/readers/recovery clients must use one coordinator. Its static admission registry is per JVM class loader; it is not a mutex for arbitrary native code, another class loader, or code that opens/closes the lock independently. An OS lock additionally excludes cooperating processes. Root/lock file keys and `NOFOLLOW_LINKS` detect selected identity changes; they do not close every path-versus-descriptor race or protect against hostile same-UID code. Same-process descriptor ownership remains mandatory. A failed close retains process admission until explicit fixture repair or process restart.

Snapshot pins span gaps between object readers and block publication/recovery/release. The adapter does not delete immutable `.enc` objects, so it cannot delete a snapshot dependency. A future garbage collector needs the same pin/ownership rules and authenticated reachability before any deletion.

Cancellation requests take effect at I/O boundaries. `invalidateAndAwait()` is a worker-thread barrier: on return, an earlier publication has either committed or been rejected. It can wait on a stalled source and is unsuitable for the Android UI thread. Source cancellation and native lifecycle integration are still required.

An error after atomic head replacement is an **ambiguous commit**, even if the directory flush reports failure. Reopen/reconcile the authenticated current state; do not blindly retry or delete the new object. Host process-exit tests establish observed old-or-new behavior on this filesystem, not power-loss durability or Android filesystem guarantees.

## Verification commands

From repository root:

```sh
python3 tools/probe_storage_coordinator.py
```

From `packages/vault_crypto`:

```sh
../../tools/dartw test
../../tools/dartw test --platform chrome
../../tools/dartw analyze
```

Build the normal debug app from `apps/docorg` with `../../tools/flutterw build apk --debug --no-pub`. Its debug-only `StorageCoordinatorProbeActivity` binds a non-exported service in `:storage_proof`, tests denial while another process owns storage and admission after release, then checks synthetic publication/interruption/recovery. No real files, keys or wallet state are used. Device results and diagnosed failures belong in the project log.

On the explicitly connected S24 Ultra, the corrected separate-process probe passed. `python3 tools/probe_android_publication.py --serial <authorized-device-id>` then passed eight controlled force-stop/restart points with 128 KiB public generated bytes. All pre-head-switch exits retained the old complete state; post-switch exits retained the new complete state. Repeated temporary recovery and original-object preservation passed. The first restart harness run reached successful state verification but failed cleanup because its allowlist omitted `head.enc`; correcting that harness and recovering the retained fixture preceded the successful full run. No power-loss, 100 MB coordinated-device or encrypted production-catalog claim follows.

Host coordinator: 15 scenarios passed. Full crypto regression: 67 native Dart tests and 55 Chrome tests passed; analyzer, source-boundary/provenance checks and Android debug build passed. Regenerated release manifest contains none of the debug probe activities/services.

## Source review

- [Android FileLock](https://developer.android.com/reference/java/nio/channels/FileLock): JVM-wide lock semantics and the warning that another channel close can release locks.
- [Android Os](https://developer.android.com/reference/android/system/Os): native `open`, `fstat` and `fsync`; Android directory sync uses an owned descriptor and checks its type.
- [Android AtomicFile](https://developer.android.com/reference/android/util/AtomicFile): atomic file helpers require callers to supply their own threading protection. They do not provide a multi-object transaction.

## Exact next gate

Subsequent 10 November progress: the bounded experimental document catalog/head now authenticates names, owner references, UTC creation dates, content keys and asset identity/length/digest. Its verification discards plaintext test sinks and issues a session/catalog-scoped proof; a different head, missing/substituted payload or closed session cannot reuse that proof. Native/Chrome tests also cover malformed authenticated fields and serialization limits. A host Dart/Java integration retains the owned native lease while verifying installed ciphertext, then exercises commit/cancellation and head-sync/head-rename process exits with authentic old/new heads. Root/content keys never enter Java or the filesystem. This is not a production mobile channel or full family/trip/profile/history catalog.

Source intake now coalesces fragments into 64 KiB blocks; 100 MiB from 8 KiB events and byte-bounded backpressure pass native/Chrome. Full crypto regression is now 78 native and 65 browser tests, analyzer passes. Pixel 6a (observed Android 17) also passes separate-process coordination and all eight generated-byte publication restart points; the new catalog/normalization has not yet been physically tested on either phone. See [cost measurements](evidence/2026-11-10-crypto-costs.md) and [collection scalability constraints](performance-and-longevity.md); the 128-record catalog proof is not a final wallet capacity.

Further implementation: the [bounded Android channel](android-catalog-bridge.md) now exists as a debug-only adapter. Native incremental writes preserve the preceding checkpoint boundaries and increase host coordinator coverage to 17 scenarios. The actual crypto save/reopen orchestration passes three tests on VM/Chrome, host authenticated-native publication integration is rechecked, and six Flutter channel tests plus existing preview tests pass. Both developer and normal Android APKs build and the regenerated release manifest excludes all probes. New bridge/foreground-epoch/worker behavior needs physical validation; prior phone checks are not acceptance of this version. No production hardware root adapter or real-data path was enabled.

Integrate reviewed authenticated wallet catalog/reference proofs and key/session custody with the byte coordinator, then test full encrypted restore into an isolated destination. Cover Android background/authentication transitions, coordinated 100 MB memory/performance and Pixel 6a. The synthetic S24 process-stop checks above do not replace those gates. Retain real intake disabled until format/key/restore review and device gates pass.
