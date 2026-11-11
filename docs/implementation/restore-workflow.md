# Owned restore foundation

11 November 2026. Portable workflow and native read-only helper are implemented; **native file selection and generated Restore UI are connected**; physical/production admission remains pending. This continues [user backup](user-backup-workflow.md). Generated tests do not admit real documents, physical providers or production recovery.

## Sequence

`ExperimentalUserRestore` locks the existing wallet, chooses both read-only files before reading a secret, and waits for foreground after each picker. It does not require Google/Apple login or the old device key. The selected recovery key is intentionally a portable plaintext secret; possession of it and its matching encrypted backup enables recovery. A new native device-enrollment adapter must require actual OS authentication when protecting the recovered root. Selecting/reading a file or calling the portable workflow is not OS authentication.

The key is decoded into an opaque owned handle; its input bytes are cleared and its file closes before archive inspection. `ExperimentalRestoreArchiveInput` inspects a bounded59-byte public header, retaining at most one64KiB frame plus58 prefix bytes, then replays those exact owned bytes and continues the same stream. Identity getters return copies. Header hints are untrusted and do not authenticate content or authorize a destination. The existing archive reader uses the same header parser; format bytes and old reader rejection rules are unchanged.

The restore engine authenticates the wrapped root and inventory before new destination creation. Once root unwrap finishes, a new optional callback lets the coordinator dispose its recovery-key handle before asynchronous destination work; this is not a whole-archive success signal. Every restored object, historical dependency, catalog, wrapper, completion marker and EOF must verify before head/enrollment publication. The fresh port must reserve a separate enrollment and refuse existing state. No existing wallet is overwritten or automatically adopted. Root transfer bytes and derived keys revoke on cancellation.

Partial destinations, unknown publication and failed cleanup remain for exact reconciliation, with their opaque locator where known. Failed source/port close blocks replacement and explicit cleanup retry never repeats restore. Synchronous root-revocation reentry shares the already-reserved cancellation future. Failed root revokers remain owned. Late cancellation after publication cannot report success. Source key/archive and original wallet are never deleted or rewritten by this workflow.

## Native helper

`ExperimentalSelectedArchiveInput` owns a trusted local read-only descriptor, checks stable identity/size, emits at most64KiB, and requires exact EOF. Bounds are59 bytes..8GiB+1MiB transport, separate from250MiB document policy. Interrupt signals before joining held opens/reads; unknown raw close is attempted once and remains reconciliation-required. Checked and unchecked interrupt failure still attempts reader closure. Same-size content changes remain possible and must fail portable authentication; descriptor checks alone do not prove authenticity. The native chooser/channel and Dart pair client are connected in the generated target; physical validation is pending.

## Tests and limitations

| Group | Intent |
| --- | --- |
| Single-pass restore input | Fragmented/maximum prefix, copied hints, no body prefetch, malformed frames, late errors and held header/body cancellation. |
| Key lifetime | Actual restore after key disposal; callback failure/revocation refuses destination creation. Never dereference freed native keys in tests. |
| Owned user restore | Recover after original-root removal, both picker/foreground boundaries, correct-checksum wrong key, corrupt/truncated archive and existing-port refusal. |
| Restore cleanup/publication | Preserve committed/partial destinations, wipe pending root transfer, retry exact failed owners and reject late/reentrant cancellation as success. |
| Native read-only owner | Generated real host files, exact-size/EOF bounds, same-size mutable content, held opens/reads and uncertain close retention. |

17 input/key-lifetime plus24 workflow cases pass; full crypto379VM/360Chrome and app214 pass; native helper16 real-host-file groups pass. Host evidence does not prove Android provider/authentication/transport/durability. One negative fixture incorrectly attempted to read an already-freed native key and crashed the runner; it was replaced with an ordering assertion and actual successful restore after disposal. That run is not credited as a pass. No pinned crypto dependency was changed.

## Remaining work

Generated read-only selection, new/existing-device Restore UI and explicit verified Open are implemented. Physical provider/authentication/Activity/durability admission remains pending. Continue bounded public-metadata/local ciphertext repair without the old device key; preserve original and uncertain destinations. Legacy untracked ancestry still refuses complete-history backup. Current128-snapshot/8GiB and128-document/512-asset/64KiB catalog budgets are prototype limits; history-growth safeguards, scalable paging, preservation migrations and long-duration performance remain open.
