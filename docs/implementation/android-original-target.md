# Android original Download target candidate

12 November 2026. Debug-only protocol/native candidate; default OFF. The Android developer launcher has concrete service composition behind a false Dart admission flag; normal/generated launches still admit no original Download service. Nothing in this packet admits real exports, providers, hardware authentication, release builds or Share.

The Dart target registers its exact owner before native selection. One slot per channel/messenger prevents replacement until acknowledged cleanup. It freezes enrollment/store identifiers, checks caller scope, requires one fresh authorization and one begin, limits each write/read reply to64KiB and expected length to1–250MiB, and rejects incomplete/duplicate/malformed IO. Independent readback transfers an owned buffer to the consumer and clears it afterward. Content comparison remains the portable copy workflow's job. Interruption precedes waiting for blocked selection/IO; native acknowledgements must join their work even if individual replies never arrive. Close waits for an outstanding consumer/read-close, retains failed cleanup and never repeats a write or deletes a partial output. Standard messenger/native codec copies are not a physical memory-erasure guarantee.

The native bridge is registered only in the existing debug probe Activity with `admitted=false`. A future admitted selection uses `ACTION_CREATE_DOCUMENT`, `CATEGORY_OPENABLE` and `EXTRA_LOCAL_ONLY`, while the wallet is locked. Android documents creation as non-overwriting (a duplicate name receives a numeric suffix). The returned URI must additionally pass the existing system/local-provider and regular-file descriptor policy. No URI/path crosses into Dart and no persistable grant is requested. See [Android's Storage Access Framework documentation](https://developer.android.com/training/data-storage/shared/documents-files). These platform contracts do not establish that every provider is safe or tested.

Save-dialog suggestions now derive from the encrypted source facts of the exact reviewed head/document/payload and current action, synchronously before confirmation or locking. A stale revision or unknown file refuses before confirmation/selection. The immutable suggestion follows that one chooser request; it grants no key, provider, decoder or content authority. Missing facts use `DocSafe-document.bin`. Matching PDF/PNG/JPEG filename and MIME hints retain a canonical suffix; conflicts and all other MIME hints use `application/octet-stream`/`.bin`. Intake now preserves optional PDF/JPEG/PNG source hints with matching header preflight and rejects conflicts; untyped/unknown sources remain octet-stream. This is not complete content validation or source admission.

The portable projection removes source path prefixes, dots within the stem, forbidden filesystem characters, controls and known hidden direction/format controls. It preserves readable Unicode, prefixes reserved device basenames and bounds the complete suggestion to80 scalars/160 UTF8 bytes without splitting scalars. Android separately checks its allowlisted MIME/suffix, name bounds and forbidden characters/format controls before allocating a picker request. Provider/user edits to the dialog remain user choices; the suggestion never becomes an output path. Declared MIME and headers are not complete content validation, malware detection or permission to launch an external viewer.

Cancellation after the picker creates a file may leave an empty file; cancellation after writing may leave plaintext. No automatic deletion, truncation or overwrite is provided. Exported originals are decrypted files outside the vault's protection.

Fresh authorization calls the existing actual native store-generation/presence checks. The original file helper opens only afterward, borrowing the same selected local capability's retained nontruncating descriptor owners. The Java helper checks empty initial state, identity, exact length, sync, bounded IO and separate structural readback; the Dart copy verifies independent content digests before completion. Root revocation/background closes bound jobs; locked selection owns no document plaintext. A bounded token ledger never evicts retired tokens: cleanup before a queued selection prevents allocation, one active request is admitted, and exhaustion blocks new requests while preserving existing cleanup. Activity destruction retains exact jobs/queues through a process-owned registry and blocks replacement admission until joined cleanup. Raw-close ambiguity remains retained rather than retrying a possibly reused descriptor. This does not establish process-death durability or user-provider acceptance.

## Validation scope

18 mocked-channel cases plus24 related Download/archive cases pass. Cases include owner-before-selection, exact bytes/clearing, cancelled/malformed selection, invalid authorization, length bounds, partial output, malformed/short/oversized readback, consumer failure, failed close/reader close/interrupt retention, blocked selection/write cancellation, held consumer joining and pre-allocation registration/stale-scope failure. These are protocol tests, not Android provider or biometric tests. Initial four fixture/API failures were corrected (repeated fixture signal and synchronous errors from Future APIs). Eight bounded-JVM token proof groups cover invalid budgets/IDs, one active owner, unknown cleanup, non-eviction/exhaustion, cleanup-before-selection and20 concurrent contenders with exactly one admitted. Full app296 and full crypto682 tests pass;9 opt-in workload cases are skipped, not stress passes. App analysis is clean. The native bridge/capability delegation compiles in normal ARM64 debug; final build/check evidence is in the project log.

Next gate: isolated native selected-destination tests covering fresh presence, local-provider denial, pre-existing/changed files, chooser/background/root revocation, blocked opens/read/write/close and Activity recreation/detached retry. Then generated-data application wiring and physical validation last. No software-key fallback or bypass of hardware custody is authorized. Share needs a separate reviewed grant/recipient lifecycle.

12 November filename-hint packet: full portable108, focused metadata/hints25 on Chrome, Download journey21 on VM/Chrome, focused Flutter32 and full Flutter297 PASS. Native token8/hint4 proof groups PASS; all three analyzers clean. Normal ARM64 Android build18.3s PASS, APK `.local/verification/docsafe-original-hints-normal.apk` SHA256 `239ca37a7f238d5c1547b523622c21639313a2619f8cee294207623a5737433b`. Bounded independent source review found no confirmed P1/P2. Logs use `.local/verification/original-hints-*.log`. The earlier generated native provider component save/cancel result is documented in [its evidence](evidence/2026-11-11-original-destination-probe.md); it does not cover the hint-bearing original bridge or its authentication gates. No real exports were enabled.

## Compiled native bridge and buffer cleanup — 12 November

The native handler now clears its decoded append array in `finally`, including refused admission, malformed tokens and oversized input. Asynchronous IO receives a separate owned copy; its existing cleanup remains. This reduces plaintext lifetime in app-owned arrays; codec, OS and physical memory erasure are not guaranteed.

The exact compiled Kotlin bridge/capability and actual Java file owner pass the following generated-host cases. Android scheduling, chooser, provider, presence and codec are explicit shims, never packaged in an APK. Readback uses real generated regular files. Synthetic inode hashes exercise identity policy, not Android `fstat` behavior. Negative pending-future observations follow cleanup-entry signals but do not prove behavior under every scheduler; final refusal, close acknowledgement, descriptor and buffer assertions are also checked.

| Test | Intent |
| --- | --- |
| Closed admission | Refuse selection/write without a chooser and clear refused decoded bytes. |
| Original copy/readback | Check filename/MIME suggestions, actual bytes, independent readback/EOF and exact true acknowledgements. |
| Unsafe filename/token | Refuse allocation and clear decoded bytes on token rejection. |
| Missing authorization | Refuse destination open before presence binding. |
| Expired presence | Refuse stale simulated presence without opening output. |
| Wrong store binding | Refuse a mismatched store before IO. |
| Existing destination | Preserve nonempty files without overwrite/truncation. |
| Picker cancellation | Preserve ordinary cancellation and joined cleanup. |
| Cleanup before selection | Prevent a retired token from allocating later. |
| Untrusted provider | Refuse a nonallowlisted authority before opening. |
| Nonsystem provider | Refuse a non-system fixture provider. |
| Maximum output size | Reject a length above250MiB before opening. |
| Oversized append | Clear refused decoded input and write no output. |
| Changed output | Read actual changed bytes; leave content comparison to the portable copy workflow. |
| Replaced output identity | Refuse a substituted inode and preserve both generated files. |
| Blocked open interruption | Observe cancellation entry, join a late descriptor and refuse cancelled IO. |
| Destroyed Activity replacement | Block replacement during detached IO; allow a fresh owner after cleanup joins. |
| Revoked store generation | Refuse further readback after simulated root generation changes. |
| Background after authorization | Revoke the bound job before later IO. |
| Held read cleanup | Join cleanup and clear the revoked read scratch buffer. |
| Uncertain close retention | In a separate JVM, retain failed cleanup, refuse repeated close/replacement and preserve output; release occurs only when the disposable process exits. |

Final report `.local/verification/original-target-channel-20261111T234942049691Z-73146/report.json`:21 PASS within host-shim scope, exact original/staged bytecode and source hashes retained. The failed-close case intentionally leaves an unresolved owner; joined disposable-process exit is not a native close acknowledgement or production recovery proof. Earlier attempts remain:234722565077Z-73072 inspected shared decoded bytes before the main handler's `finally` returned; the fixture now fences that handler.234923789881Z-73123 passed the20 ordinary cases, then refused a filename collision between two JVM fixture directories; the directories are now separate. Neither failure was hidden or counted as native acceptance.

Both current Android debug targets compile: generated21.297s and normal13.101s. Report `.local/verification/original-target-app-20261111T234602146835Z/report.json`; generated APK SHA256 `a51a7c30948cd15fd307d05813039a1f5fe91838db21caa3f5e93640b5d49107`, normal `e243437fa0437198bbd7d1a8bc46f35208c33254da7a023407e04e9c8f58728b`, each150412694 bytes **debug, not release size**. Normal launcher/output restored. No device install or real exports. The preceding Dart composition retains35 focused/307 full Flutter passes and clean analysis; native-only changes do not convert those into physical tests.

Real original-bridge provider/codec/fresh-authentication, blocked writes, OS Activity recreation, process death and physical admission remain open. Both admission flags stay false. Share still requires its own limited grant/recipient lifecycle.

Independent bounded QA observes all46 current input hashes,12 staged classes, all three successful process steps/exact result strings, both APK hashes, five app input hashes and copied/internal manifest flags. No confirmed P1/P2. This is separately authored source/saved-artifact review, not independent native execution, compiler attestation or physical/provider admission.
