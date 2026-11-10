# Durable device enrollment candidate

10 November 2026. Debug-only, generated-root implementation. Real intake remains disabled. This is the bounded restart/key-ownership step before the first functional local document flow; it does not require completing every family/trip/cloud feature first.

The public 72-byte reservation binds random enrollment/vault/key/store IDs and is written exclusively, file-flushed and directory-flushed before key creation is permitted. A separate durable generation-start marker consumes a single in-process permit before Android KeyStore generation. Restarting a pending journal never grants that permit. Existing/partial/unsupported data blocks re-reservation; nothing automatically regenerates, overwrites or deletes a key/vault.

A 223-byte candidate enrollment record binds the existing 100-byte OS-wrapped root to exact vault/enrollment/key IDs and an encrypted local store ID, UTC creation time, wallet schema and minimum reader. XChaCha20-Poly1305 authenticates the complete public bootstrap and wrapper. The derived key uses candidate eight-byte purpose `DSENRL01`, subkey 0. This extends the experimental purpose registry; no primitive or final production format is introduced. Untrusted bootstrap IDs are used only for a bounded owned-key lookup; the recovered root must authenticate the exact record before accepting the store binding. The public reservation is not a proof, anti-rollback anchor or deletion authority.

Native journal publication reuses process-wide admission, one OS lock handle and expected-null atomic head publication. Any ambiguous publication is retained for reconciliation. Native code checks syntax/context and a live session; Dart authenticates the exact record. A complete record is never rewritten during reopen. Missing evidence, missing/invalidated keys, unsupported versions or failed authentication require recovery/repair; they never mean “empty vault.” Root wrapping does not substitute for a separately verified portable backup/recovery kit.

The Android debug bridge adds explicit enrollment creation, publication, discovery and load. Enrollment keys use a separate `docsafe.synthetic.enrolled.<id>` namespace excluded from earlier synthetic orphan repair. Session cleanup/destruction closes handles and retains enrollment keys/files. Explicit creation persists ownership before generating a fresh key and refuses an existing alias. Loading only retrieves an existing key, rechecks policy and cannot generate one. Prototype limits: at most 16 retained enrollment directories and 512 scanned app-private entries; these are test bounds. There is no general key/vault cleanup or automatic garbage collection.

The developer target `lib/storage_bridge_probe_main.dart` offers prepare and reopen actions. Prepare authenticates once, seals/verifies/publishes the record, disposes the root and closes ownership handles. Reopen loads an exact locator, authenticates once and verifies the record with a newly recovered root. An explicit locator is required if more than one fixture exists; no largest-timestamp/latest guess. Existing own-auth focus, foreground result withholding, cancellation and managed IPC-copy limitations remain. Prepare now verifies/commits a new encrypted empty document catalog before publishing enrollment; reopen authenticates the exact stable store and catalog. Real user data remains disabled.

Build from `apps/docorg`:

```sh
../../tools/flutterw build apk --debug --target-platform android-arm64 --no-pub -t lib/storage_bridge_probe_main.dart
```

Developer launch uses `.CatalogBridgeProbeActivity` with `--ez runSynthetic true --es mode enroll_prepare`; after READY and force-stop use `--es mode enroll_reopen --es enrollment <exact-locator>`. Do not launch either authentication flow while the user is unavailable. Keep the phone USB-awake temporarily and restore its captured preference afterward. S24 prepare and forced-process-restart reopen now pass, as does the subsequent generated-document save/restart/verify/logical-delete flow. No Pixel enrollment or full-vault recovery result is implied.

Verification commands:

```sh
python3 tools/probe_enrollment_registry.py
```

From `packages/vault_crypto`, run the device-enrollment and synthetic-enrollment-probe tests on VM and Chrome. Eight journal process-exit boundaries pass on the host, including incomplete reservation, generation barrier, simulated key creation and head sync/rename; the marker simulates key existence rather than Android KeyStore. Four record tests cover every byte mutation, swapped contexts/root, malformed lengths and authenticated unsupported schema/reader values. Five orchestration tests cover transferred-root cleanup, independent reopen, missing/corrupt/wrong-root refusal, revocation failed publication without retry and a missing store without recreation. Browser timestamps use two explicit uint32 words; native-only uint64 access initially failed Chrome and was corrected. The new journal initially rejected the host's symlinked temporary path; the fixture now resolves its own root before acquisition, preserving the coordinator's strict path check.

Open gates: Pixel/lifecycle/key-invalidation coverage beyond the completed S24 retained-root/document restart, managed secret-handoff assessment, enrollment/lock changes, independent format review, migration interruption and complete retained-wallet recovery. An authenticated record is not proof that document dependencies are present. The next functional lane is unlock → select/capture → encrypted save → persisted list/search/view/delete, followed by private family/profile data and provider login; provider identity remains separate from vault unlock.

Sources checked: [Android Keystore](https://developer.android.com/privacy-and-security/keystore), [AtomicFile limitations](https://developer.android.com/reference/android/util/AtomicFile). Atomic rename alone does not supply process coordination or key ownership; the existing coordinator and explicit journal are retained.

Stable-store follow-up: root authentication issues a native generation-bound enrollment/store binding. Enrolled store acquisition rechecks it after locking; write/publication callbacks recheck the same generation. Root cancellation immediately revokes authority and joins both journal and store publisher workers before acknowledgment. The legacy scratch-fixture reopen route refuses retained stores. Activity cleanup cannot delete retained store directories. Initial setup commits/verifies the empty store before the enrollment pointer; restart with a missing committed store reports recovery instead of initialization. S24 retained-store/process-death authentication and generated-document restart pass; key/enrollment changes, Pixel and production custody remain open.

Recovery continuation: the shared retained-archive orchestrator can wrap a recovered root through a fresh creation port and publishes enrollment only after complete installed history/payload verification and head publication. Test-port fresh reopen/cancellation/uncertain publication pass; native hardware/root wrapping and incomplete-enrollment repair remain unadmitted. Existing enrolled records/keys are never reset by this workflow. See [retained evidence](evidence/2026-11-10-retained-history.md).
