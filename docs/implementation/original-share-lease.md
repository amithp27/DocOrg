# Controlled original sharing — Android candidate

12 November2026. Work in progress; real Share remains disabled. This authority narrows the initial single-file original-sharing lane under [privacy actions](../design/privacy-actions.md) and [profile/bulk sharing](../design/profile-sharing.md). It does not enable batch sharing, redaction, email sending or cloud uploads.

Explicit consent and fresh revision-bound vault authentication must prepare and verify the complete selected copy before handing anything to an external app. Vault keys/UI then relock. A separate export lease may expose only that prepared copy, never root/content keys, the private vault directory or arbitrary paths. Results describe chooser/handoff/unknown; they never claim delivery or “Sent.” Recipient copies cannot be recalled.

Initial candidate bounds: one prepared original,16MiB anonymous staging, two reader owners, eight total reader opens and a nonrenewable five-minute monotonic lease starting after verified preparation. These are provisional admission limits, not measured recipient compatibility or a capacity promise. Stored files and explicit Download retain their separate250MiB policy. Larger Share requests must explain the limit before decryption, with no silent truncation, compression or upload fallback. The earlier15-eligible-foreground-minute named-subtree cleanup proposal is not implemented or silently substituted by this candidate.

The Java `ExperimentalShareLease` implements only the ownership/time/range policy. It stores no document bytes/keys and grants no Android permission. Reader owners are reserved before descriptor allocation, and one read permit per reader is reserved before callback IO. Release bookkeeping requires platform acknowledgement; revocation/expiry/close retain pending readers. Clock rollback/failure and arithmetic overflow refuse; reading does not extend expiry. Closing the policy does not prove buffer/grant/process cleanup. A parent process-wide slot must retain the complete resource graph until acknowledged release or exact worker death.

For the next adapter, prefer a read-only seekable proxy over exposing the viewer's duplicated descriptor. Android documents that duplicates share file position; a fresh proxy can route offset-based requests independently. A proxy callback must fill the requested range except at EOF, so bounded scratch reads must loop rather than report arbitrary short reads. These are API contracts, not tested recipient behavior. [Descriptor duplication](https://developer.android.com/reference/android/os/ParcelFileDescriptor#dup(java.io.FileDescriptor)), [seekable proxy](https://developer.android.com/reference/android/os/storage/StorageManager#openProxyFileDescriptor(int,%20android.os.ProxyFileDescriptorCallback,%20android.os.Handler)), [callback contract](https://developer.android.com/reference/android/os/ProxyFileDescriptorCallback#onRead(long,%20int,%20byte%5B%5D)).

The provider must be nonexported with narrow read-only URI grants; exact URI/mode/permission checks, safe metadata, private preparation-only IPC and a generic filename remain required. No vault subtree or named plaintext cache is exposed. New reads must check the live lease. Already returned bytes/framework caches or recipient copies remain outside recall. Android requires a fresh returned descriptor for each open and supports custom content-provider streaming/proxy implementations. [ContentProvider contract](https://developer.android.com/reference/android/content/ContentProvider#openFile(android.net.Uri,%20java.lang.String)), [read grant guidance](https://developer.android.com/reference/androidx/core/content/FileProvider).

Provider/process ownership, explicit vault-lock handoff, slow/hostile recipients, chooser cancellation, injected native close faults, exact worker death, URI-grant revocation and app integration are NOT_RUN. The generated buffer/proxy evidence below does not discharge these gates. No provider, manifest permission or new dependency has been added. The policy alone is not a secure sharing feature or an authentication boundary.

## Implemented policy and callback evidence

Policy21 host groups pass: `.local/verification/share-lease-host-20261112T000208802527Z-73527/report.json`. Independent review found and resolved a P2 where a reentrant clock could revoke/close during activation and then restore admission. Sampling guards, post-clock state/reader checks and tests make revocation sticky. The initial16-group report and intermediate19-group report retain their earlier scopes. The clock adapter must still be nonblocking; the policy cannot enforce execution time of arbitrary injected code.

The actual Android SDK-compiled `ExperimentalShareReadCallback` passes16 host groups: `.local/verification/share-callback-host-20261112T001153395668Z-74527/report.json`. Exact requested ranges loop through at most64KiB scratch; EOF clips the result. Failure/expiry/revocation clears copied output and scratch, including fatal-source unwinding. Read-only mode, serialized release and reentrant release refuse late data/metadata. Independent review found a metadata-return reentrancy P2; the post-size release check and combined fault regression fix it. The earlier15-group report retains its historical scope. Android parent/source fixtures are explicit shims, not an actual provider.

`ExperimentalPrivateViewBuffer.readAt` adds bounded positional reads from the sealed buffer without giving an external app its raw descriptor. SDK compilation and the generated actual API35 runtime below pass. The initial disposable APK001313 artifact is historical; the final fixture includes the corrected independent-position control. Actual URI grants, recipients, complete app flow and physical acceptance remain separate.

| Test names | Intent |
| --- | --- |
| Policy bounds/preparation/token scope | Reject malformed IDs, unverified copies and invalid size/time budgets without allocating readers. |
| Reader limits/open inventory/concurrent contenders | Retain exact owners, cap two concurrent/eight total opens and prevent replacement by20 simultaneous contenders. |
| Exact ranges/EOF/late permits | Bound arithmetic and preserve exact request semantics; old cleanup cannot clear a later read. |
| Pending close/revocation/expiry | Deny new work immediately while retaining active reads/readers until explicit release. |
| Clock rollback/failure/overflow/reentrancy | Keep revocation sticky without publishing private exception text or resurrecting released owners. |
| Callback exact and short backend reads | Fill complete requested ranges with bounded scratch and correct positional offsets. |
| Callback EOF/zero/invalid input | Return EOF correctly and refuse invalid sizes/offsets. |
| No-progress/IO/runtime/fatal-source failure | Refuse invalid progress and clear partial output/scratch on every unwinding path. |
| Callback expiry/revocation/read-only | Deny late bytes and reject write/fsync operations. |
| Held IO and reentrant release/size | Join release, retain failed policy acknowledgement and refuse late data/metadata. |

These tests hold no vault keys and do not perform cryptographic authentication, OS grant validation or recipient delivery. Parent buffer/grant/process cleanup is not discharged by policy closure or callback release alone.

## Actual generated Android buffer/proxy evidence

Final APK build `.local/verification/index-worker-build-20261112T001444469284Z-74667/report.json`:90509bytes, SHA256 `8b651ffec9017e0d8c675c4afe6fe060ad71229628a5521405be2945b9a3d322`,13 pinned sources, all nine build steps exit0. Independent review caught that seeking before each read would hide shared offsets; the final fixture interleaves sequential reads without seeks, then proves one proxy's explicit seek does not move the other. Existing javac source17/system-module/deprecated notes are retained.

Actual run `.local/verification/index-worker-emulator-20261112T001558771246Z-74724/report.json`: **4 groups/185 assertions PASS_SHARE_PROXY_BUFFER_ONLY**, pending proxies0, no cleanup or watchdog expiry. Public generated bytes are verified before sealing/activation; this is not AEAD authentication of a user document. Existing memfd support makes this candidate API30+, without changing the application shell minimum or admitting older-device features.

| Native test | Intent |
| --- | --- |
| Independent seekable proxies/read-only mode | Check actual positional bytes, sizes, interleaved file positions, isolated seeks and OS write refusal. |
| Revoked proxy | Force an uncached callback read after revocation; refuse it without reading the sealed source. |
| Retained reader closure | Refuse policy close while a proxy remains, then join actual release before closing the buffer. |
| Monotonic expiry | Read successfully, wait beyond the real elapsed-time lease, then refuse an uncached callback read. |

Owners are reserved before allocation; uncertain buffer/proxy outcomes remain retained. Callback thread join, package/process removal, sync, awake restoration to1 and owned emulator stop are verified. Independent saved-evidence QA checks one nonce/UID10149/time-bound result, all13 source hashes, installed APK hashes and teardown. Thirteen host runner guards pass. This is not an independent emulator replay, app/phone/authentication or provider/grant acceptance.

Next: dedicated nonexported provider/process and private control IPC, strict URI/mode/read-grant checks, parent/worker cleanup/death, then the portable application journey. Preparation requires same-UID checks both at provider.call and every Binder transaction. Anonymous MIME lookup must reveal nothing; query/type/open require published/live state and an exact read grant. Publication requires complete source-bound verification and acknowledged vault locking. Cancellation/parent death/uncertain replies forbid publication. Revocation/worker termination must not depend on the callback or preparation queue. This separately reviewed architecture is a code direction, not runtime admission; no provider or live grant exists yet.

## Private control transport and independent revocation

The lease now revokes through an atomic flag without waiting for the lease/clock monitor. Cleanup still joins and retains readers. Policy22 groups pass `.local/verification/share-lease-host-20261112T002916654561Z-75083/report.json`, including revocation while a clock operation is held. SDK callback16 groups pass against this delta in `share-callback-host-20261112T004204434065Z-75236`. Independent bounded source review found no additional confirmed P1/P2; this is not an independent runtime replay.

`ExperimentalShareControl` is a private Binder transport, not the provider/backend or an authentication proof. It checks the exact app UID before parsing or descriptor metadata, rejects FD-bearing/oversized frames, bounds payloads to64KiB and requires synchronous acknowledgements for preparation. Request headers bind stage/generation/request; BEGIN freezes bounded opaque enrollment/store/head129/document/payload/digest32 context. These bytes are not keys and do not authenticate themselves. A trusted coordinator must supply authenticated source context and acknowledge complete verified preparation/vault locking before publication. Header bounds do not implement replay protection; the backend must enforce its sequence and irreversible states.

Incoming arrays clear on parse/operation failure and dispatch return. Readback arrays transfer to the transport, serialize into the reply and then clear. A malformed partial reply resets before a generic uncertainty error; observers cannot defeat final clearing. Revocation/termination dispatch is separate from preparation, but an accepted control request is not proof of joined cleanup or exact process death. Parcel/kernel copies are outside these working-array guarantees. There is no backend, provider or live grant yet.

The actual Android local Binder/Parcel experiment adds:

| Codec test | Intent |
| --- | --- |
| Bounded source binding and snapshots | Preserve exact opaque context and refuse malformed parent/size/duration/media. |
| APPEND/CONFIRM input ownership | Clear nonzero decoded inputs while preserving caller-owned input. |
| Readback serialization | Preserve returned copies while clearing the transferred working array. |
| Invalid frames and uncertain dispatch | Refuse oversized/mismatched/trailing fields, clear failed input/output and report generic uncertainty. |
| Separate control dispatch | Route revoke/terminate without preparation dispatch and reject one-way APPEND. |

Final APK build004402363881Z-75290:106893bytes,15 pinned sources, SHA256 `dbcade6324a4e3d56da32659ff8294d2d39a880ed439cb5cb10ffaba717d9dbb`, nine steps exit0. Actual run `.local/verification/index-worker-emulator-20261112T004602197561Z-75348/report.json`: **5 groups/285 assertions PASS_SHARE_COMPONENTS_ONLY**, combining the four buffer/proxy groups and this codec group. Cleanup/awake1 restoration/package/process removal/emulator join pass. Independent saved QA checks one UID10149/time/nonce-bound result, all15 current source hashes and installed hashes before/after. Thirteen runner guards pass. Existing javac notes remain.

The local codec test does **not** prove foreign-UID rejection or remote backend lifecycle. Its marker explicitly keeps `private_control_cross_uid` and provider/grants `NOT_RUN`. A different-UID recipient/adversary and the actual provider/process backend remain the next implementation/validation boundary. No actual wallet/phone, root keys or source files were used, and Share remains disabled.
