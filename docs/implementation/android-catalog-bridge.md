# Android encrypted catalog/store bridge

10 November 2026. Implemented debug-only bridge and generated-data orchestration; **not production storage, durable key custody or approved real intake**. S24 generated normal/background/100 MiB runs pass; see [measurements and limits](evidence/2026-11-10-bridge-and-index.md). Pixel bridge and production lifecycle acceptance remain open. Earlier S24/Pixel restart results refer to the preceding coordinator version, not this bridge.

## Implemented path

1. Dart generates synthetic root/content keys in memory and derives the experimental catalog/head keys. Native storage receives ciphertext and opaque IDs only; root/content keys do not cross this channel.
2. Native creates a new, isolated app-private test fixture and acquires the coordinator lease. The fixture registry accepts only paths created by this exact debug activity; callers cannot supply filesystem paths.
3. Dart streams normalized authenticated ciphertext through <=64 KiB messages. An owned incremental writer exclusively creates the object; unfinished/failed writes cannot authorize a head commit. Flush/close/directory sync precede completion. Partial unreferenced objects are retained until known test-fixture cleanup.
4. Dart writes the encrypted catalog, reads back installed bytes and verifies its head, exact asset hashes/lengths, payload contexts and final authentication. Verification plaintext is discarded, never sent to native storage.
5. Native performs expected-head comparison and atomic head publication under the same lease. A reported error or stale reply may be an ambiguous commit: `ExperimentalCommitOutcomeUnknown` requires authenticated reconciliation, not automatic retry or deletion.
6. The generated-data probe closes the original catalog session and native lease, disposes the original content key, reopens native storage under a new token, derives a fresh catalog session from its still-in-memory synthetic root and recovers the encrypted name/content keys. It verifies the saved bytes again.
7. It cancels a separate partial write, closes/reopens the native lease and checks the prior committed head is unchanged. It then disposes keys and removes only the owned generated fixture.

This is **same-process key-session/lease reopen**, not app reinstall/process-death recovery of a root key. No synthetic root/recovery kit is persisted. Production wrapping, authentication/enrollment changes, clean-device restore, full retained metadata schema and paged indexes remain separate gates.

## Concurrency and lifecycle rules

- One ordinary native call and one cancellation barrier may be pending. Writes/reads are <=64 KiB; the Dart adapter serializes normal calls and applies backpressure. Native IO runs on a worker, not the UI thread. Release admission before posting replies so a legitimate next call cannot race a stale busy flag.
- Every request carries an opaque lease token. Create/reopen captures a foreground epoch before queueing/acquiring; background/resume cannot revive an older acquire. Native methods reject revoked tokens and an active writer blocks head commit, snapshot pins, reads and release.
- Cancellation signals the native lease immediately, before queued work, then joins the operation and closes owned handles. Cleanup failure retains ownership for retry. Dart rejects late results and prevents a cancelled operation from submitting a later commit.
- Native pause requests cancellation/closes its lease. The developer Dart screen separately revokes its generated keys on inactive/background/dispose, including before native create completes. Native event tokens cannot revoke a different/new Dart session. S24 Home/resume also confirms key disposal and explicit native stale-token rejection; comprehensive lifecycle acceptance remains open.
- Stalled external source cancellation is not solved by a bounded channel alone. The generated source is controlled; real picker/provider/camera cancellation and root-key lifecycle must be admitted before reuse.
- Scope limits: API 26+, one current native session, at most four newly created fixtures and 100 files during owned cleanup. These are debug-test limits, not product/vault capacity. No adapter scans/deletes a general user folder. Debug activity destruction may remove its generated fixtures; this behavior must not be used for a real vault.

## Tests and artifacts

- Host coordinator: 17 synthetic scenarios, including incremental finish/abort and commit/release exclusion during active writes.
- Portable store orchestration: six VM and six Chrome tests cover save/verify/reopen/cancel, installed-byte corruption and key revocation before create. Host authenticated-catalog/native-publication integration rechecked.
- Flutter adapter: eight mocked tests cover bounded writes/source failure, early reader close, cancellation during pending write/late reply, retry after cleanup failure, stale lifecycle events and unknown commit outcomes. All eight adapter tests passed together with the 19 existing preview tests.
- Android developer target builds. An ignored copy is kept at `.local/verification/docsafe-catalog-bridge-probe.apk`; normal `app-debug.apk` is rebuilt from `lib/main.dart` afterward.

Build from `apps/docorg`:

```sh
../../tools/flutterw build apk --debug --no-pub -t lib/storage_bridge_probe_main.dart
```

Install on an explicitly connected/authorized test phone, then launch **`dev.docorg.docorg/.CatalogBridgeProbeActivity`**, not the ordinary launcher. Tap **Start encrypted save/reopen**. Only this debug activity registers `docsafe.synthetic.catalog_store`; launching its Dart target under normal MainActivity does not provide the channel. Restore a normal `lib/main.dart` build after testing. Probe targets share the APK output path and application ID; no production credentials/signing are used.

S24 normal/background/fresh retry and 100 MiB generated runs pass. Next physical checks: Pixel coverage, release-device memory/latency, larger lifecycle interruption, missing/corrupt installed bytes and process death with a separately protected recovery root. The phone may be disconnected until these checks are requested. Release manifest must contain no probe activities/services; normal wallet intake remains disabled.

## Protected-root continuation

The debug target also offers **Start protected-root save/reopen (2 prompts)**. A separate `docsafe.synthetic.root_custody` channel wraps a generated root using the bounded [local envelope](evidence/2026-11-10-root-and-isolated-restore.md); the original root is disposed before unwrap and authenticated catalog reopen. Unlike the ciphertext channel, this channel necessarily transfers a transient 32-byte root to/from the native wrapping operation. Owned transfer buffers are wiped, without a universal managed-memory erasure promise. Android API 30+, hardware-backed/authentication-enforced per-operation key and explicit unauthenticated-use denial are required; no silent fallback. It is a developer proof with an in-memory alias registry, not production persistent enrollment or process-death recovery. Use `--ez runSynthetic true --es mode protected` only while the user is present for both system prompts. Normal release manifest excludes all developer activities.


## Reader ownership correction — 11 November 2026

Object IDs are now frozen before deferred stream listening. Reader cleanup is owned before sending openRead: an open can succeed natively while its reply is lost or becomes stale. closeRead is requested on every attempted open, including those failures. The existing serial token queue and native idempotent cleanup scope bind this to the same session; no automatic open retry or replacement is introduced.

If closeRead fails, the adapter retains a pending-reader marker and token and refuses further reads, head access, writes and commits. Only acknowledged full native-session close clears that marker. The caller must retain/reconcile the session rather than try a replacement read. This is admission blocking, not a new independent native reader-cancellation API. Download's scoped input-reader integration remains open.

Five new mocked-channel cases plus nine existing cases (14 total) pass: selection mutation before listen; uncertain open with cleanup; failed close after successful/failed open; cancelled late open with stale success. Failed close prevents source consumption and all replacement operations. App analysis passes after correcting nine brace-style findings. These are Flutter channel tests; actual Android failure/device/provider coverage is not inferred.
