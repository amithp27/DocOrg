# Legacy byte-preservation foundation

11 November 2026. A future storage migration must preserve unknown and unreferenced originals as well as the current catalog. This packet implements a bounded opaque-byte copier and native pinned enumeration/read capability. It does **not** implement/admit a complete migration, complete legacy backup, new schema or usable new enrollment.

Extension: the native pinned-copy matrix now includes [catalog6 source facts/custom types](document-file-metadata.md), with exact source/destination bytes and decoded values preserved. Thirteen focused host cases pass. Headless copy remains separate from migration adoption/publication and physical upgrade acceptance.

## Portable copy boundary

`copyExperimentalPreservationObjects` borrows an immutable private source and isolated immutable-create target. The target interface has no head/enrollment publication, deletion, overwrite or external export. Caller owns both process leases and must already authenticate the reviewed source head; this component checks exact byte equality/freshness, not wallet authenticity.

The complete enumeration is checked before copying: at most 4,096 unique nonzero opaque IDs, each size between zero and 262,228,106 bytes, aggregate at most 8 GiB. This is a **preservation-copy policy**, distinct from archive bundle/entry accounting. Empty interrupted objects are retained. Unsupported/capacity-limited sources refuse intact rather than truncate. Source/target scope identities must differ; the native adapter must establish that they represent genuinely separate private namespaces.

Copying owns each bounded 64 KiB frame across destination IO, computes BLAKE2b-256 and then independently reads the installed object back to verify exact length/digest/EOF. No root/content key is allocated, plaintext produced or whole object buffered. The final enumeration must match IDs/lengths and the reviewed head must remain unchanged. Cancellation rejects late frames/completion and restores the prior listener without replacing another owner's registration.

The receipt contains copied opaque object descriptors/digests and a copied source head. It grants no publication or backup authority and must stay private. A receipt relies on the source adapter's immutable/comprehensive enumeration contract; memory ports cannot prove it. Hostile same-UID modification is outside the cooperating lease model. Originals and partial/uncertain destination objects remain untouched on error; no automatic overwrite, cleanup or retry is authorized.

## Native source boundary

The debug storage coordinator now provides `preservationObjects` and `readPreservationObject`, requiring an existing process lease, snapshot pin, exact 129-byte reviewed head and live scope. Enumeration checks all directory entries. Only checked `coordinator.lock` and `head.enc` control files are excluded. Canonical `.enc` objects include unreferenced/unknown-format and empty files; unknown names, `.stage`/`.pending` artifacts, links, directories, zero IDs and out-of-budget objects refuse the entire operation without deleting or skipping them. Further artifact-preservation handling remains open.

Native enumeration returns sorted immutable descriptors; readers recheck pin/head/scope around read/skip, retain normal reader-count ownership and permit late close after cancellation. The original ordinary reader still rejects empty encrypted payloads. Methods are **not** registered on an Android channel/UI. Enumeration does not decrypt/authenticate bytes, validate old formats or admit migration. The caller still owns native completeness/durability and eventual publication.

## Test names and intent

| Test name | Intent |
| --- | --- |
| Opaque/empty copy and receipt | Preserve all listed bytes, including unknown zero-byte objects, with immutable copied descriptors. |
| Separate namespace | Refuse source/target aliasing before IO. |
| Reviewed head | Refuse stale or malformed head input before copying. |
| Missing namespace | Refuse instead of inventing a new empty wallet. |
| Duplicate enumeration | Reject ambiguous object identities before staging. |
| 4,096 / 4,097 objects | Preserve the exact supported maximum; reject overflow without truncation. |
| Aggregate overflow | Refuse oversized declared namespaces before object IO. |
| Source frames/EOF | Reject empty, short, overlong and oversized frames; preserve originals/partial target. |
| Destination frames/EOF | Reject empty, short, overlong and oversized readback. |
| Corrupt readback | Refuse a changed destination digest. |
| Early destination completion | Require complete joined input consumption. |
| Uncertain immutable creation | Do not repeat a failed acknowledgement, overwrite or erase bytes. |
| Existing destination object | Preserve its original contents. |
| Changed source head | Reject completion after source revision changes. |
| Added/replaced/resized object | Require the complete final namespace to match. |
| Held/cancelled IO | Reject late source/readback and retain prior lifecycle ownership. |
| Descriptor bounds | Reject malformed IDs and invalid lengths. |
| Native pin/scope checks | Require exact leased/pinned head and reject stale, released or cancelled scopes. |
| Native all-entry checks | Reject links/directories/unsupported artifacts without deleting them. |
| Native empty/ordinary readers | Permit opaque empty preservation while retaining normal payload refusal. |
| Native bounds | Test 4,096/4,097 real files and sparse per-object/aggregate length limits. |
| Native reader ownership | Block writes/commit/lease release while pins/readers are active; join readers after cancellation. |
| Native separate process | Exclude a second process from the source namespace. |

Twenty-seven portable cases pass on VM/Chrome. Twenty-one compiled native host groups pass over generated files/processes; sparse lengths are metadata-limit tests, **not actual 8 GiB copying**. These remain separate component scopes, not composed native-to-portable migration or physical admission.

Full crypto 512 VM / 493 Chrome and clean analysis pass. App 247 remains the previous unchanged Dart/UI scope; generated/normal ARM64 builds pass with new native methods. Existing coordination17, repair source15/channel17, durable publication8 exit points/five races and core20/pinned195 checks pass. Candidate `.local/verification/docsafe-preservation-source.apk`, SHA256 `66847901411d748875d283ff92c22abdebb99f96a0adcdf61cad417b215c9176`, is local/uninstalled; normal output restored. Source/native logs and hash report stay ignored under `.local/verification`.

## Cost and next steps

Preservation requires destination space for **all** opaque objects while retaining the original store. It adds one source copy/hash pass and one independent destination read/hash pass, plus head/namespace checks and storage flushes. Memory is bounded by 64 KiB frames and at most 4,096 descriptors/digests; target/OS buffers and future enrollment/migration overhead remain separate. There is no performance/device benchmark or free-space guarantee yet.

Next: isolated native staging target that preserves empty objects without publishing a head, a composed generated host copy/readback test, then crash/disk-full/restart reconciliation and explicit version-migration integration. Native channel/Android/iOS/web adapter admission, handling unsupported artifacts, encrypted persistent paging and complete legacy-history reconciliation remain open. Never invent genesis or relabel this receipt a complete backup. Continue through checkpoints; phone last.
