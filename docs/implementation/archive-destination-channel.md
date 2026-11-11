# Candidate owned-archive channel contract

11 November 2026. Flutter port and `ExperimentalArchiveDestinationBridge.kt` now implement this candidate protocol; the handler is registered in the debug enrolled-wallet Activity with root/pause/destroy cleanup. Nothing is wired into user backup flows. MissingPlugin fails without a file/provider fallback. `ExperimentalOwnedArchive.java` is the separately tested native file owner. This page owns the candidate channel ABI; [backup format](../design/backup-format.md) owns completeness and [security](../design/security.md) owns keys/presence.

## Identity and admission

Channel `docsafe.experimental.archive_destination`, StandardMethodCodec. Dart generates a random128-bit client capability and reserves one owner per channel/binary messenger before invoking create. `registerOwner` runs synchronously before allocation, allowing cancellation to own a late result. Enrollment/store values are frozen and validated; no path, URI, plaintext filename, key or native generation is a caller argument. The native implementation must key its reservation by the supplied destination capability, including pending-create cancellation; a malformed reply cannot erase cleanup authority.

Native create must capture the actual authenticated enrollment/store generation from the existing root bridge, require fresh initial action presence, and validate it before/after operations. Long foreground encrypted backup work may use that same live generation; background/root revocation cancels it. A UI boolean or supplied timestamp is not native authentication. Root/directory must be application-owned no-backup storage separate from wallet source, with private directory modes/identities. Only a generated-only review entry may be wired initially. Physical filesystem/presence/lifecycle and all user-backup admission remain open.

## Methods

| Method | Arguments | Result and obligation |
| --- | --- | --- |
| create | destination32hex, enrollment32hex, store16bytes | Reserve request before queueing I/O; return exactly destination echo and native random archive32hex after owned stage creation. Retain pending/failed ownership. |
| append | destination, bytes1..65536 | Bounded serialized encrypted write. No whole-archive allocation. |
| seal | destination | Finish writes, file/directory flush and joined writer close. |
| openRead | destination | Independently reopen exact sealed stage; one reader. |
| read | destination | bytes1..65536, or null only after exact EOF and joined reader close. |
| closeRead | destination | Join exact reader close; idempotent after EOF. Failed close retains ownership. |
| publish | destination | Require sealed/full readback, native live scope and trusted caller crypto proof; no-overwrite publication/directory durability. Lost acknowledgement is uncertain. |
| interrupt | destination | Revoke before waiting; interrupt current/late handles and join pending creation/I/O/publication. It must not merely cancel an already-open reader or wait behind a stalled operation before requesting close. |
| abort | destination | Join deletion/flush of this exact incomplete owned stage only; refuse after physical publication attempt. Never delete older/unknown files or infer ownership from a filename. |
| release | destination | Close handles/lease; preserve attempted or sealed read-back reconciliation candidate. A failed abort-directory flush must finish before release. |
| revoked (native→Dart) | exact destination string | Revoke that owner before a queued acknowledgement can produce success. Must also cancel/join native ownership; notification alone is insufficient. |

Native interruption can arrive before create completes. Preserve a reservation/cancellation record for that exact request, close a late owner and return creation error only after cleanup joins. Known closed requests need idempotent cleanup acknowledgements so Dart and native lifecycle cancellation can converge. Unknown requests cannot authorize deletion. Failed cleanup retains the exact native owner/token for retry; never clear its map entry on failure. All file work/barriers run off the UI thread; acknowledgements return on main after work joins. Do not abandon a pending result because its Activity lost focus.

The Dart broker retains admission until successful release, including malformed response and failed late-create cleanup (`ExperimentalNativeArchiveCleanupRequired.owner`). A successful native interrupt acknowledges that pending creation/earlier I/O have joined; it can settle cancelled operations even if their individual replies are held/lost. Late replies cannot revive a released owner. A MissingPlugin response proves this create had no handler/allocation and clears local reservation without inventing a native file owner. Other failures remain conservative and invoke exact cleanup. Source pins are held by the higher-level export operation until destination cleanup succeeds.

## Publication boundary

`ExperimentalArchiveExport` authenticates its trusted retained producer and compares exact written/read-back bytes before asking the destination to publish. A native callback/interface by itself cannot prove crypto/history completeness. Dart marks publication intent **before** queued freshness checks. If the queue is revoked after that caller boundary, release preserves the already sealed/read-back native stage for reconciliation even if linking never started. It is not a completed backup. Native `close` permits only that verified-stage retention or acknowledged abort/publication; failed abort flush still retains admission. Fresh ownership cannot delete a retained old stage.

No automatic publication retry, no abort after attempted publication, no overwrite, arbitrary provider path, plaintext staging, unbounded Blob or partial-as-complete fallback. App-owned intermediate storage is not phone-loss protection. Recovery-kit readback/reimport, external encrypted handoff/readback, native repair and real-device validation must precede user backup readiness.

The portable enrolled session/controller now accept an owned destination factory through `ExperimentalAcquiredArchiveDestination`. It reserves ownership before external work, interrupts before joining creation and retains malformed/failed acquisition for exact cleanup. The session owns its kit-secret copy and source pin; a failed destination close blocks underlying store/port release. This is tested orchestration, not a wired native user workflow. See [session evidence](evidence/2026-11-11-session-export.md).

## Current checks

Sixteen mock-channel tests pass, adding held create/write reply cancellation to the preceding14 cases. Actual native helper host proofs have nine boundary groups, including retaining a verified candidate and refusing to erase it after fresh acquisition. The actual Android-compiled Kotlin handler passes eight host-harness cases with explicit authentication/Android/message shims and real host file/lock/flush operations. Source/class hashes and freshness are recorded. Neither test establishes physical native authentication, Android transport/filesystem behavior, kit readiness or a user backup flow. See [native-channel evidence](evidence/2026-11-11-native-archive-channel.md).

## Native publication-to-handoff continuation

Successful private publication now records a bounded one-use native read continuation bound to exact archive/enrollment/store/live native generation. Root revocation clears it; replay or old archives require actual fresh presence. No timestamp/generation is accepted from Dart, and this grants no key/plaintext/deletion authority. Ten actual compiled-handler host cases pass, extending the preceding eight with consumption/revocation/fresh fallback. See [handoff ABI](archive-handoff-channel.md); user export remains unwired/gated.
