# Gated local repair source channel

11 November2026. `docsafe.experimental.local_repair` is registered only in the generated debug Activity; **generated-only native admission is now enabled** after the [owned Recover UI checks](evidence/2026-11-11-local-recover-ui.md). Default constructor/production admission remains false; physical validation is pending. This continues the [repair foundation](local-repair.md). Native host shims and mock Dart transport are separate component evidence, not a composed Android/device proof.

The caller constructs/retains one `ExperimentalAndroidLocalRepairSource` before open. It reserves one owner per channel/messenger and sends a fresh nonzero128-bit capability plus an exact enrollment locator. The native broker derives existing canonical directories from app-private no-backup storage, holds enrollment/store process leases and a head pin through its read-only helper. No URI, path, clock, root/recovery key, plaintext, account or old hardware-key authorization is accepted. Binding is a foreground epoch and byte-source capability, not OS authentication. Actual new-root wrapping must separately authenticate.

| Method | Arguments and result |
| --- | --- |
| open | capability/enrollment:32 lowercase nonzero hex characters. Returns exactly capability,223-byte record,16-byte vault/enrollment/key/store IDs and129-byte head. All public hints remain untrusted until portable proof. |
| head | capability. Revalidates actual pinned head/lease/scope and returns copied129-byte head; no stale cached-head substitution. |
| openObject | capability/id. Opens one bounded immutable ciphertext object by nonzero16-byte identity; no filenames or enumeration. |
| read | capability. One frame of1..65536 bytes or exact EOF null; portable verification still binds length/digest/AEAD and complete history. |
| closeObject | capability. Closes that reader before another object; leaves source leases/pin owned. |
| interrupt | capability. Revokes immediately, then joins regular-file IO and source cleanup; admission remains reserved until close. |
| close | capability. Joins cleanup before releasing exact owner; failed/unknown cleanup retains admission for retry. |

Native open reserves before any filesystem acquisition; failure retains the same job/source until explicit cleanup. One ordinary call/reply in flight bounds queued bytes. Pause/destroy and root invalidation participate in joined lifecycle cleanup; late replies recheck exact owner/epoch before delivery. An interrupt/close for an unknown token tombstones it before acknowledgment, preventing a reordered late open from allocating. Tokens are never reused within the Activity, with a256-token prototype lifetime bound. Foreign-token cleanup cannot close the current owner. API26+ is required for this source helper; the actual new root port has its separate API/auth constraints.

Dart validates exact selection fields, matching enrollment and bounded defensive byte copies, including immutable codec buffers. It freezes object IDs before lazy iteration, closes early-cancelled readers and rejects overlapping/stale operations. Native interrupt acknowledgment settles locally owned IO futures even if an individual transport reply is lost; late codec data cannot revive the source. Only an initial MissingPlugin proves no allocation. Missing cleanup after a known/uncertain open retains exact ownership. Reentrant cancellation reserves the same promise before callbacks; failed key revocation retains the callback and blocks replacement until cleanup succeeds. No plaintext fallback or automatic retry/reset exists.

| Test name | Intent |
| --- | --- |
| Actual compiled broker17 host groups | Gate/API/ID rejection; bounded real host reads, process exclusion, foreign/reused/tombstoned tokens, pause/root-group invalidation, held open, missing/partial state, failed cleanup retry, lost replies and live changed-head refusal. Android/codec are explicit shims. |
| Dart source20 transport cases | Strict hints/frames and readonly copies, one owner, malformed/partial/missing handlers, lost open/read acknowledgment, failed interrupts, early cancellation, frozen IDs, lifecycle/freshness, reentrant close and failed opaque key cleanup retention. |
| Native helper15 | Existing actual regular-file/process-lease source checks, now including copied live-head revalidation. |

Full app234, clean app analysis and generated/normal Android builds PASS. Crypto417VM/398Chrome and repair24 are unchanged prior packet evidence; no redundant rerun for an unimported Dart client/native broker. No phone/emulator/provider/auth/device/durability/security admission. Normal preview/browser/server and user color images are preserved; candidate is local and not installed.

Owned local input/Recover orchestration and explicit separate-wallet Open are now connected; local source release joins before EOF/publication/final root-port cleanup. Continue preservation/scale work and physical validation last. Preserve originals, legacy unknown history and uncertain destinations; physical validation last.
