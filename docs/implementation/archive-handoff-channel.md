# Encrypted handoff native channel

11 November2026. ABI authority for `docsafe.experimental.archive_handoff`, continuing [external handoff](archive-handoff.md). Debug registered, **admitted=false** and no user Backup/Restore orchestration yet. Source/target clients and host tests are implemented; physical admission remains last.

## Ownership

Reserve one opaque random128-bit nonzero capability per role before native allocation. One source and one target can coexist; replacement waits for successful joined close. All chooser destinations/key sources must be selected while locked. URI/path/key/native-generation/timestamp is never a caller argument. Source expected length is a strict integer1..8GiB+1MiB, not a file-capacity change. Read/write transport chunks are1..65536 bytes, null means exact EOF plus native reader close.

`ExperimentalLocalDocumentCapability` shares trusted local system-provider/regular seekable non-truncating descriptor validation with Key/Check. Registered stream owners retain uncertain closes, never retry a numeric FD and cannot release the URI while handles/open/unknown-close remain. Helpers wipe secret input buffers before their cancellation wait; handoff buffers contain ciphertext. Shared capability adds no permission, persisted grant, deletion or fallback.

## Methods

| Method | Arguments | Result/obligation |
| --- | --- | --- |
| chooseTarget | capability32hex | Reserve unique Activity request6000..6fff before system create picker; return exactly capability+selected boolean. Other picker ranges remain separate. |
| bindTarget | capability, enrollment32hex, store16bytes | After chooser/fresh unlock, capture actual authenticated native generation/initial presence BEFORE a long private export. No file IO yet; one attempt. |
| beginWrite | capability | Under same live scope, install exact owner before opening; require new empty regular/seekable file and never truncate. |
| append | capability, ciphertext1..65536 | One pending bounded write; no queued unbounded buffers/retry. |
| seal | capability | Check size/identity, sync and close writer before success. |
| openRead | target capability | Independently reopen same identity/exact size. |
| read | source OR target capability | Bounded ciphertext or null after exact EOF and reader close; private source lease remains owned until close. |
| closeRead | target capability | Join reader close, including after revocation; unknown already-closed capability acknowledges without deletion authority. |
| createSource | capability, enrollment, store, native archive32hex, length integer | Reserve before private-directory lease/open. Return exact capability only. Never recreate missing state. |
| interrupt | capability | Revoke/signal before queue barriers; join late open/read/write/acquisition. Successful acknowledgment settles lost individual replies. |
| close | capability | Join helper/lease/descriptor cleanup, then release exact admission. No external/private archive deletion. Failed cleanup remains retained. |
| revoked (native→Dart) | exact capability string | Reject stale queued data/replies and join native lifecycle cleanup. |

The private publisher grants a one-use native-only read continuation after its successful verified publication. It binds enrollment/store/native generation/archive ID, is bounded to64 pending grants and clears on root revocation. This allows the same long foreground export to proceed into ciphertext handoff after the initial30-second presence interval without inventing a timestamp or prompting midway. Replay/older archives need actual fresh native presence; a stale generation cannot authorize access. This is not a plaintext/deletion/key grant or independent crypto proof. Native generation changes before root cleanup; no grant crosses a new unlock.

`createSource` retains its directory lease before constructing/opening the private reader. A raw directory-close failure or suppressed acquisition-cleanup error may precede a returned lease; exact native admission remains reconciliation-required rather than claiming cleanup. Copy/close never resets or deletes source files. `pause`, root invalidation and destroy join source/target groups even when another group fails; unbound empty chooser targets may survive picker pause because no secret/scope is present.

Dart brokers reserve before invoking native methods, expose failed owners for cleanup, freeze identity/store arguments, clone read-only codec frames and enforce exact source EOF/count. Early stream closure interrupts the owned source. MissingPlugin creates no fallback. Binding/begin/append are never automatically retried after uncertain acknowledgment. Native root/scope checks remain authoritative; a Dart boolean is not OS authentication.

## Current checks

25 Flutter client cases and full app168 PASS; app analysis clean. Actual Android-compiled handoff/private-publisher/shared-capability composition passes17 host groups, recovery24 and private-publication10 PASS. Hash/freshness evidence covers changed main classes/source and tools-only shims. Helper14 and portable handoff16 plus full crypto307VM/288Chrome remain previous unchanged scoped results. These use generated host files and simulated Android/auth/provider/codec; no actual device/provider or user backup is admitted. Initial client fixture local-helper declaration order and lint-only issues were corrected before final checks. The first native implementation's null-EOF handling and cleanup-only reader access were fixed before client/final host validation.

Generated/normal ARM64 builds pass; candidate `.local/verification/docsafe-handoff-channel.apk` digest is in ignored manifest, not installed. Normal output restored; browser/server unchanged. Next: choose all capabilities while locked, freshly unlock/bind target, own saved-kit read/proof/private export, dispose transient keys, acquire exact published source and run verified external handoff before UI success. Retain uncertainty/failed cleanup and legacy-history refusal, then native restore/local repair. Continue after checkpoint; phone validation last.
