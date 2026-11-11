# Recovery setup workflow and file ownership

11 November 2026. Continues [encrypted registration](recovery-registration.md) and [kit format](recovery-kit-candidate.md). User requires continuous implementation through milestones, with broader self-review about every three hours of active work. Phone validation remains last; owned login configuration is absent.

## Implemented core and UI

`ExperimentalRecoverySetup` chooses a new destination while the wallet is locked, waits for foreground and a fresh vault unlock, then creates the kit. It saves/closes the writer, independently reads/reimports the exact saved kit, stages/reads back the public wrapped-root envelope, registers encrypted metadata and joins file closure before success. No unlocking secret crosses a system picker. The port must return an owned mutable readback copy, not framework-owned memory. All transient owned secret copies clear synchronously on wallet lock; failed transient revokers remain owned and block replacement unlock until an explicit retry.

Late chooser results remain owned until closed. Cancellation interrupts before joining pending IO. Corrupt readback cannot register. Failed close after registration locks the wallet, retains cleanup and reports reconciliation rather than creating another file. An exported or partly written file may remain after cancellation; cancellation is not revocation of an already exported key. No automatic deletion/overwrite of older or uncertain files.

`User → Recovery` opens without Google/Apple login. Signed-out users still see the requested provider choices first. Key/Check/Backup/Restore use existing small-caption icon actions; key material never appears in a text field or rendered message. Fresh unlock, confirmation, Back, background cancellation and cleanup retry are connected. External action callbacks must report cancellation separately from verified success and provide joined cancellation. **Generated-only Android key saving is now connected** after the adapter checks below. Check/Backup/Restore remain gated; disabled actions do not simulate completion. Physical provider/authentication validation remains last.

## Public recovery-envelope materialization

The source store installs only the encrypted111-byte root wrapper under its exact random envelope ID. An uncertain create keeps that attempted identity; retry reads and verifies it without rewriting. Registration confirms actual stored bytes before publishing metadata. V5 isolated restore reconstructs registered public wrappers from authenticated metadata and independently reads them back before head publication, retaining local repair material without storing a plaintext recovery secret. These small caches are derived from embedded authenticated bytes, not separately required source payload inventory entries.

Retained history now rejects dropped/changed registrations and recovery/catalog/payload identity collisions across ancestors. The memory test store enforces the same immutable-install contract as native. Standalone pre-registration restore now also retains its authenticated selected outer envelope before publication. It does not fabricate a V5 registration/time. Wrapper writes/readback and identity collisions are checked, and corrupt/failed/revoked writes prevent publication while preserving the original source. Local repair still needs its native orchestration.

## Native kit-file owner

`ExperimentalRecoveryKitFile.java` is a reusable debug helper accepting a trusted opener, live-scope validator and exactly159-byte plaintext kit. It owns/clears the input, refuses nonempty destinations without truncating them, flushes/closes the writer and independently opens the same identity/exact length/EOF. It returns actual readback bytes; the Dart kit parser/pairing performs content authentication. It is not a cipher or a provider implementation.

Cancellation wipes active write/read arrays before waiting, signals pending open, closes before IO barriers and joins late handles. A failed descriptor close stays retained; it never guesses that a numeric FD is safe to close again. Trusted native adapter still must validate new user-chosen local regular/seekable capability, scope/fresh presence, provider open/stream ownership, stale callbacks and root/pause/destroy joins. No new permission or exported component is added by this helper.

Android's [Storage Access Framework](https://developer.android.com/training/data-storage/shared/documents-files) provides user-selected file access. [ContentResolver](https://developer.android.com/reference/android/content/ContentResolver) documents provider-backed descriptors/modes; URI selection alone is not evidence of a durable seekable local file. A local app-owned archive or same-phone key/backup pair is not phone-loss protection. Provider/cloud behavior, actual Android auth/transport/filesystem and independent security review remain admission gates.

## Validation and self-review

| Test name | Intent |
| --- | --- |
| Recovery setup ordering | Lock before selection; unlock after return; save/reimport/register and wipe owned buffers. |
| Recovery cancellation | Join late picker/held write and prevent stale output or success after lock. |
| Saved-key corruption | Preserve original wallet/head and refuse registration. |
| Cleanup/revocation retry | Keep exact failed owner, block replacement and avoid another file write. |
| Retained registration integrity | Refuse changed/dropped registrations, preserving old committed state. |
| Wrapped-root materialization | Verify actual immutable cache bytes and restore them before publication. |
| Recovery UI account separation | Reach recovery signed out; keep private account fields gated and secret strings hidden. |
| Recovery UI text/lifecycle | Check200% text on320×640, background cancellation and explicit cleanup retry. |
| Native kit-file owner | Exercise actual Java owner with real host files: new save, previous-file refusal, actual readback, identity/size changes, held open/write, failed close and scope revocation. |

Full crypto266 VM/247 Chrome and app118 PASS; analyzers clean. Native Java owner9 host groups PASS (`python3 tools/probe_recovery_kit_file.py`), plus actual native retained publisher/cache checks PASS. Nine prior expensive opt-in workloads and unchanged domain71+71 remain separately scoped. The first large-text test missed an offscreen RawTooltip; the test now scrolls to a hit-testable target. No product overflow was found, and the corrected full suite passes. Native host proofs simulate platform/provider/auth boundaries; no phone or real secret/document was used.

Broader self-review at11November07:13IST inspected changed UI/core/native boundaries, source/key ownership, cancellation, registration/history, mutation/migration preservation and unresolved gates. Fixed forgotten transient revocation and in-flight owned-buffer clearing. This is self-review, not independent security review. The next review is due roughly10:13IST during active work; exact timestamps/findings are in the project log and ignored `recovery-review-state.json`.

Generated APK `.local/verification/docsafe-recovery-workflow.apk` SHA256 `7a6869833aba37215b5fd40a7be4839849ea5667185f3b5c81d65c5642aea626`, not installed. Generated and normal ARM64 debug builds PASS; normal output restored. Source checkpoint resolves Git HEAD/verified ignored manifest. Continue with Android recovery-file bridge/adapter and generated-only wiring, then key checking, external encrypted archive handoff/restore/local repair, legacy migration, source/re-upload/share and scalable indexing. Source checkpoints are local-only and exclude runtime keys/files.

## Android recovery-file channel and generated wiring

`ExperimentalRecoveryFileBridge.kt` is debug-only, default-off unless explicitly enabled by the generated-wallet Activity. `docsafe.experimental.recovery_files` accepts a client-generated128-bit nonzero opaque destination capability; no caller path/URI/root is accepted. The broker reserves it before `chooseKitDestination`. Native reserves a unique never-reused Activity request code before ACTION_CREATE_DOCUMENT, requests a new local text file and validates a system local documents authority. URI stays native. No broad permission, persisted URI grant, deletion, cloud upload or overwrite fallback is added. Some local providers/filesystems may be unsupported; selection is not a cloud/durability guarantee.

Only after foreground/fresh vault unlock does `saveKit` bind actual native authenticated enrollment/store generation and30-second initial presence. The reusable Java owner requires an empty regular seekable non-truncating descriptor, writes159 bytes, syncs/closes and independently reopens the same identity/exact length/EOF. The portable parser authenticates exact kit pairing before registration. The public plaintext recovery key is a deliberate user-held secret; anyone possessing it and a matching backup can recover. The UI explains this before saving. Do not place both only on the same phone or treat a local file as phone-loss protection.

Dart copies input and read-only IPC replies, wipes owned secret arrays before cancellation waits, never retries uncertain writes and retains admission after failed interrupt/close. Native revocation wipes tracked buffers before joining pending opens/queued IO; late opened descriptors close before acknowledgment. Root invalidation, pause/destroy and stale request IDs join exact owners. A raw failed descriptor close is retained for reconciliation, not retried by numeric FD. Late/lost individual replies settle only after a successful native joined-cancellation acknowledgment. Framework/OS copies cannot be guaranteed erased. Empty/partial chosen files may remain after cancellation; no automatic external deletion occurs.

Checks:17 Flutter transport cases;16 actual Android-compiled Kotlin handler/Java owner host groups (`tools/probe_recovery_channel.py`) using real generated temporary files and explicit tools-only Android/provider/auth/message shims; Java owner9 groups. Initial host test failed because its Intent/Context shim signatures differed from Android; corrected shims before16 final passes. Initial two Flutter fixture failures were duplicate completion on replacement selection, fixed in test fixture. Full app135, crypto269VM/250Chrome and clean analyzers pass. Standalone outer-wrapper failure cases pass on both runtimes. Nine opt-in expensive workloads and domain71+71 are prior separately scoped results. No actual provider/device/authentication/file chooser or real document was exercised.

Generated ARM64 review artifact is `.local/verification/docsafe-recovery-files.apk`; its exact digest/checks are in the ignored artifact manifest. Normal output is restored after preserving it. Next: key checking with an owned read-only selected key source; external encrypted backup readback/handoff, account-independent native restore/local repair, honest legacy-history migration and scalable encrypted indexing. Continue after the source checkpoint; no quota/phone calls.
