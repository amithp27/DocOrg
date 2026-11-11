# Isolated preservation destination and composed host proof

11 November 2026. The native debug coordinator now reserves a fresh private, headless namespace for opaque-byte preservation. This completes the source/copy/destination **component** path; version migration, enrollment/head publication, native channel/UI integration and physical/security admission remain open.

## Destination ownership

`Lease.createPreservationTarget` requires a held process lease, live scope and directory containing only the checked coordinator lock. Existing heads, objects, interrupted staging and unknown artifacts refuse intact. One target owns that namespace until all writers/readers close. Ordinary writes, head commit, snapshot pin, temporary recovery and lease release are blocked while it is active.

The target exposes immutable object creation/readback/close only. It permits empty opaque objects without relaxing the ordinary encrypted-payload writer/reader policy. Frames stay at most 64 KiB; created-object and reserved-byte counters include failed/uncertain attempts conservatively, with the same 4,096/8 GiB/per-object preservation bounds. `CREATE_NEW` prevents overwrite. Scope/head checks continue through writer boundaries and reader read/skip. Cleanup remains possible after cancellation; target/lease release refuses while IO handles remain owned. Partial bytes are never deleted or treated as a fresh restart.

There is no head/enrollment publication method on the target. The original root/ciphertext is not sent to this native owner; all native fixture transport carries opaque bytes and IDs, never keys. A future migration controller must authenticate the source, verify supported semantics and adopt/publish a separately verified destination explicitly.

## Tests

| Test name | Intent |
| --- | --- |
| Fresh target and exact readback | Create/read ordinary and zero-byte opaque objects without a head. |
| Existing head/object/staging/artifact | Refuse reuse without changing original contents. |
| Existing directory | Refuse unsupported destination entries. |
| Exclusive target capability | Block duplicate targets, ordinary writes, publication, pinning, temporary cleanup and lease release. |
| Immutable duplicate | Never overwrite an already created object. |
| Held writer/reader | Retain ownership until exact handles close, including retryable close. |
| 4,096-object bound | Accept the exact native maximum and refuse another creation. |
| IO-boundary exceptions | Retain objects through injected created/chunk/synced/closed/directory-synced failures. |
| Invalid write frames | Reject empty/oversized chunks without publishing or erasing partial bytes. |
| Cancellation and scope revocation | Reject further write/finish/read/skip while allowing cleanup. |
| Unexpected destination head | Refuse continuation and preserve that head. |
| Closed/partial target restart | Reject stale handles and refuse a nonfresh namespace. |
| Opaque identity bounds | Reject zero, traversal and malformed IDs. |
| Composed schemas 1–5 | Copy actual native source bytes through portable hashing into a native target; reopen/authenticate current payloads and preserve supported profile/family/trip metadata. |
| Legacy scope after copying | Continue refusing unknown ancestry for schemas1–3; do not invent genesis or label the receipt a complete backup. |
| Composed process exits | At five object IO checkpoints, retain original files/head and partial destination with no published head; refuse fresh-target restart over its bytes. |
| Composed IO failure/corruption | Detect injected write failure/actual destination corruption without losing originals or showing success. |

Native target23 and source21 host groups pass. Twelve composed VM host cases cover five unchanged source schemas plus seven fault/exit/corruption cases over actual native process leases/readers/writers and portable AEAD/hash verification. They are **same-schema preservation tests**, not upgrades between every supported version, genuine disk exhaustion, physical power loss, Android channels/providers or device acceptance. The generated worker's text protocol is host fixture infrastructure, not an admitted app parser. Initial host fixtures correctly failed for an oversized plaintext input frame; input was corrected to bounded generated chunks before the twelve passes. Root cleanup is unconditional around fixture shutdown.

Full crypto524VM and clean analysis pass. Prior portable493Chrome/app247 scopes are unchanged; generated/normal ARM64 builds pass with the new native owner. Existing coordination17, repairsource15/channel17 and durable publication8 exits/five races pass. Candidate `.local/verification/docsafe-preservation-target.apk`, SHA256 `f4e1a2e01dc7fd3a2333467dc855de48991e96bfd4da7e9b3e11dad47a428fa4`, remains local/uninstalled; normal output restored. No cipher/schema/dependency/account change. Original [copy/source authority](preservation-copy.md) and its27 portable cases retain their scope.

## Next work

Trace unsupported/newer-format and discovery errors end to end before migration publication, ensuring an older app never treats an unreadable wallet as new/empty or resets it. Then add explicit version-migration/adoption and crash/space/restart reconciliation, retaining original bytes and honest legacy uncertainty. Persistent encrypted paging/resource indexing, real intake/provider configuration/platform validation remain open. Physical validation stays last; continue through source checkpoints.
