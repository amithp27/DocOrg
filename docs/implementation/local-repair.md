# Local repair after old device-key loss

11 November2026. The native read-only helper and portable authenticated repair transport are implemented and tested separately. The [gated channel/client](local-repair-channel.md) now pass separate component checks; the [owned input/restore reuse](local-repair-owned-input.md) also passes; [generated Recover UI](evidence/2026-11-11-local-recover-ui.md) is also connected; **physical/production admission and legacy preservation migration remain pending.** Normal enrollment loading requires the old Keystore key and must not be used as the repair bootstrap. Repair needs the separate saved recovery key and intact local encrypted data/public wrapper; it cannot recover missing bytes or a lost key with no other recovery path.

## Native read capability

`ExperimentalLocalRepairSource` is constructed before any acquisition and retained after failure. Its native-owned app root and one bounded opaque enrollment locator resolve existing canonical enrollment/store directories. No caller paths, key/secret arguments, creation/reset/deletion, object enumeration, plaintext or Keystore API exists. Coordination lock files can be created/synced; vault data is read-only. The helper holds enrollment and store process leases plus the exact head pin until cleanup joins. Public reservation/record/head fields are syntax hints, not authenticity. Regular-file object reads are at most64KiB; exact head/lease identity and lifecycle scope are checked before and after IO. Caller separately authenticates object length/digest/AEAD/EOF.

Cancellation marks access revoked immediately, then a worker joins regular-file IO and exact handles/pin/leases. Partial acquisition, failed reader/lease cleanup and changed identities remain owned; no replacement admission is implied. A stalled filesystem can delay cleanup; there is no arbitrary provider stream or hard IO deadline claim. This capability is not a hostile-same-UID defense or anti-rollback anchor.

## Portable proof and isolation

`ExperimentalCiphertextSource` is a read-only subset of the existing store contract; retained backup now accepts that subset without adding mutation authority. `writeExperimentalLocalRepairArchive` defensively freezes selection/kit identities, checks the current head, reads the bounded matching cached111-byte wrapped root, unwraps with the independent recovery key and authenticates the exact223-byte enrollment/reservation/store context. The old device key and original root handle are unnecessary.

The existing retained writer authenticates all current/historical catalogs and payloads, including deleted originals, before the first archive byte. It then streams ciphertext over the unchanged archive format. The existing isolated restore independently verifies the actual streamed bytes and complete EOF before publishing a separate fresh enrollment; the native fresh-root adapter must require real OS authentication. Original enrollment/store bytes are never rewritten or automatically adopted. Legacy untracked/missing/corrupt/over-budget history refuses complete transport; no active-only fallback or invented genesis.

A cached selected wrapper can be authenticated even if its registration was absent from the recovered current catalog, as can occur with a separately selected archive wrapper. Matching kit→root→enrollment→head→complete history proves recovery. This path does not invent a registration, timestamp or assertion that setup completed. New backup setup continues its registered-envelope requirement.

The caller owns the borrowed kit secret and pinned source until stream cleanup joins, independently interrupts source IO on lock and retains failed cleanup. Temporary root/derived keys revoke synchronously; failed opaque root cleanup retains both exact revocation closures for retry rather than unregistering a live owner. A completed byte stream is neither a durable backup nor a user-facing repaired wallet.

| Test name | Intent |
| --- | --- |
| Native local source15 host groups | Actual generated regular files, bounded/copied output, process exclusion, missing/aliased/future/mismatched state preservation, cancellation during acquisition, stale-head refusal and exact failed-cleanup retry. |
| Portable local repair24 VM/Chrome | Recover separate enrollment after original-root destruction; preserve profile/family/trip/current/deleted bytes; reject wrong keys/context/corruption/legacy/bounds/late reads and revoke safely across public stream boundaries. |
| Opaque cleanup faults | Retain failed root revoker for retry without dereferencing freed memory; restore prior source callback after unregister failure. |
| Retained transport regression14 | Preserve existing retained-chain archive, cancellation, isolation, EOF and legacy refusal behavior with the narrower read contract. |

Full crypto417VM/398Chrome, app214, clean crypto/app analyzers and generated/normal ARM64 builds PASS. Native source15 and existing enrollment-journal eight process-exit checks PASS; the native fixture uses placeholder AEAD explicitly, while portable tests use actual crypto and no surviving old root. Neither separate component replaces a composed native-channel/device/Keystore proof. Generated APK is preserved locally and not installed; exact hash/checkpoint in the project log. Current Amith seven-executed/two-unsupported workload results remain prior scoped evidence, not rerun for this read-only packet.

Cost: local repair adds full retained verification plus the isolated restore's independent streamed verification and writes a separate destination, retaining originals and possibly partial destinations. Working storage can approach another retained wallet; native coordination, cached-wrapper reads and small enrollment metadata add minor costs compared with payload/history IO. It adds no document cipher layer. Prototype128-snapshot/8GiB,128-document/512-asset/64KiB bounds and repeated historical payload checks still apply. No long-duration/device performance promise.

Next: context-aware retained proof reuse, legacy byte-preservation migration and scalable encrypted paging; generated Recover UI is connected. Preserve originals, uncertain reservations and legacy history throughout. Phone validation stays last.
