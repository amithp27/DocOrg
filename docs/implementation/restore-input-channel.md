# Standalone restore input channel

11 November2026. ABI authority for debug `docsafe.experimental.restore_files`. Registered in the generated Activity, **admitted=true only in generated debug target** after client/UI checks; Dart pair32/full app214 pass. Continues [restore foundation](restore-workflow.md). No production/device admission.

## Trust and ownership

Recovery inputs cannot require an old wallet's device key or provider account. The user explicitly selects local read-only key/archive files while the wallet is locked. Pair binding captures a native foreground/lifecycle epoch; **it is not OS authentication**. A fresh new enrollment must independently authenticate when wrapping its recovered root. Root cancellation, pause and destroy revoke bound input scope; no caller generation/timestamp/URI/path/key authorizes it.

One key and one archive capability coexist. Reserve each opaque nonzero random128-bit token before chooser IO; unique Activity requests4000..4fff never repeat in this Activity, and used tokens are not reused. No descriptor opens before both selections and bind. Only trusted local system-provider regular/seekable read-only descriptors are accepted by the shared capability; no broad permission/persisted grant/write/delete/fallback. Failed raw close remains retained and blocks replacement. Chooser pause may preserve unbound URI selection because no secret has been read.

| Method | Arguments | Result / requirement |
| --- | --- | --- |
| chooseKey / chooseArchive | capability32hex | ACTION_OPEN_DOCUMENT, local-only hint plus actual provider validation; return exact capability + selected boolean. Read-only permission only. |
| bindInputs | key + archive capabilities | Require both selected, unbound exact roles in foreground; return same pair. No file IO or authentication claim. |
| readKey | key capability | One159-byte read/exact EOF; native owned scratch/reply buffers clear on cancellation or after encoding. Dart must clone/wipe its own bounded frame and reject stale replies. |
| openArchive | archive capability | Install owner before opening, return strict native long size59..8GiB+1MiB; one attempt. |
| readArchive | archive capability | At most64KiB ciphertext, null only after exact native EOF/reader close; mutable content still requires portable authentication. |
| interrupt | either capability | Revoke/wipe before IO barriers; signal/join held open/read and late owner, retaining failure. Successful ack can settle a lost individual operation reply. |
| close | either capability | Joined interrupt/helper close/capability release. Unknown already-closed capability acknowledges without deletion authority. Failed owner remains retryable and blocks new selection. |
| revoked (native → Dart) | exact capability | Reject old queued data and join cleanup; never revive a replacement owner. |

Busy admission remains held until the queued main-thread reply is settled, preventing unbounded pending archive frames. Rejected late key output clears before the IO barrier joins. Framework/codec copies cannot be promised erased; a future Dart client must reject/copy/wipe late read-only frames rather than mutating framework storage. Native host proof intentionally demonstrates that a held encoded reply can outlive native cancellation acknowledgment.

## Root invalidation

`ExperimentalJoinedInvalidation` starts all reader/key/archive/handoff/view revocation groups before joining any group. Only after all callbacks finish does the Activity release its underlying store; errors never skip other groups. Source reader invalidation now joins its queued close/open retry. Callback duplication, starter exceptions (including after a synchronous callback), lost completion replies and concurrent callbacks cannot cause duplicate completion. This fixes the previous sequential chain, where a stalled archive close could postpone another group's interruption. Native lifecycle wiring compiles; full Activity/device execution still needs final validation.

## Evidence / next

Actual compiled broker/local-capability/Java helpers pass16 host groups with generated real files, explicit Android/provider/codec shims. Native join helper9 groups/100 callback-race rounds pass. Existing recovery24, handoff17, private publisher10 and selected archive helper16 regressions pass. Initial Kotlin declaration and host fixture constant/URI mapping/held-read signal issues were corrected before final passes; none were credited as pass. Core378VM/359Chrome, app172 and recovery14 are unchanged prior scoped evidence.

Generated/normal ARM64 builds pass; the earlier native-component APK added no Restore UI; current `.local/verification/docsafe-restore-ui-final.apk` includes generated Restore and is not installed. Normal preview output restored; web/server unchanged. Dart pair broker now implements reserve-before-IO ownership, strict one-shot read/length/frame validation, independent foreground binding, joined lost-reply cleanup and stale-frame rejection;32 transport cases/full app204 pass. Initial MissingPlugin proves unallocated only for the chooser invocation; missing cleanup retains the owner. Generated new/existing-device Restore UI now recognizes exact new-port authentication focus (inactive only while its actual authentication is pending; hidden/paused always cancel), then explicit Open of a verified separate wallet. Next: history-budget guard and bounded local enrollment repair. Phone validation stays last.


## Standalone key-only addition — 11 November2026

Generated Recover now uses keyOnly:true and native bindKey({key}) after an actual key selection and foreground return; no archive role or old-root/account is required. Exact {key} reply only, one-use epoch, no mixing with an existing archive role. Original paired bindInputs behavior remains. Unknown cleanup tombstones tokens before acknowledgment, preventing a late chooser allocation;4096 used-token lifetime bound. Final native broker20/client36 pass, including key-only pause/binding/lost-reply cases. Generated [Recover evidence](evidence/2026-11-11-local-recover-ui.md) explains owned local-source/root authentication; physical/production admission remains open.
