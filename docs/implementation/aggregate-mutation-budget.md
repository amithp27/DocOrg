# Retained aggregate mutation budget

11 November 2026. Imports, profile/family/trip/delete and recovery-registration rewrites now reserve retained archive resources before publishing a new head. Recovery-key setup also reserves maximum candidate metadata space before allocating a kit secret. This is a bounded resource policy, not a complete backup-health or release-admission proof.

The authenticated metadata walk counts every known retained catalog and unique payload, including logically deleted documents. Repeated payload IDs deduplicate only when ciphertext length and digest match. Catalog/payload/recovery collisions reject. Fresh mutation identities avoid all known retained identities. Legacy anchors remain explicitly incomplete; no genesis, lost ancestor or complete-backup status is invented.

## Exact accounting

- Archive aggregate limit: 8 GiB = 8,589,934,592 bytes, counting the catalog bundle and unique payload ciphertext. The selected 111-byte bootstrap wrapper and inventory/transport framing are outside this aggregate, with separate bounded transport rules.
- Catalog bundle: seven-byte header plus each retained 129-byte head, four-byte catalog length and exact encrypted catalog bytes. A candidate mutation reserves another complete head/catalog entry.
- Inventory: at most 1,024 entries, comprising wrapper, catalog bundle and at most 1,022 unique payloads. The separate 128-snapshot, per-object, document/asset and catalog-size policies still apply.
- Import previews exact fixed-width metadata before reading plaintext. The ciphertext stream refuses the first frame that would exceed available space, before yielding it to storage. Final catalog size is checked again before staging/publication. Unknown input size needs no whole-file allocation.
- Failed overflow preserves the committed head, all original objects and any encrypted unpublished staging. Deletion does not free history capacity. Nothing is trimmed/reset automatically.

Every metadata session closes before the next provider read. The full parser validates catalog metadata and unwraps its content keys, but no historical payload bytes are read by this preflight. Revocation is checked around IO; failed derived-key cleanup retains its lower-level revoker. Review identified a separate outer enrolled-session failure path that can discard that child registration; fixing that owner is the immediate next packet, before further admission.

## Checks

| Test name | Intent |
| --- | --- |
| Deleted retained accounting | Count 33 historical payload descriptors and exact bundle overhead without payload reads. |
| Exact aggregate boundary | Permit an import whose declared retained aggregate reaches exactly 8 GiB. |
| Unknown-size one-byte overflow | Refuse another source byte without publishing a head/catalog; keep encrypted staging and originals. |
| Zero candidate room | Reject before plaintext consumption or staging. |
| Negative candidate room | Reject catalog growth exceeding the remaining budget. |
| Metadata at full aggregate | Preserve committed profile/head when another snapshot cannot fit. |
| Logical deletion at full aggregate | Prevent deletion from bypassing retained-history accounting. |
| Exact deduplication | Count repeated length/digest-identical payload references once. |
| Conflicting length | Reject inconsistent historical payload descriptors. |
| Conflicting digest | Reject inconsistent historical payload digests. |
| Historical object collision | Reject a payload aliasing a later catalog. |
| Legacy anchor | Return known resource facts without a complete-history claim. |
| Entry boundary | Refuse an additional import at 1,022 retained payloads before reading plaintext. |
| Overfull entry union | Reject 1,023 retained payloads without modifying committed bytes. |
| Recovery identity collision | Reject an occupied kit ID before allocating its secret. |

These 15 tests use real authenticated catalog metadata with deliberately absent large historical payload objects. They prove resource arithmetic/mutation behavior without allocating 8 GiB; they do **not** establish full payload-health, actual 8 GiB filesystem, native-device or complete-archive acceptance. Existing actual crypto/stream/restore tests retain their separate scope.

Full crypto 474 VM / 455 Chrome, app 247, clean core/app analyzers and generated/normal ARM64 debug builds pass. Candidate `.local/verification/docsafe-aggregate-budget.apk`, SHA256 `99b16a89bb82ff5e6e65ffd2945365d20cb66a56a16e3914a562cc8dfc1370f1`, was preserved locally and not installed. Normal build output restored; browser unchanged. Prior native evidence is unchanged.

## Compute and scale

The seven-executed/two-unsupported Amith host rerun covers 462 generated small files on the Mac native filesystem path. Import p95 ranges 45.471–448.274 ms; metadata-query p95 ranges 0.764–7.016 ms. The 100-document profile/delete writes take roughly 358–482 ms in this run. Full historical metadata parsing increases mutation cost compared with the earlier ancestry-only preflight. This run overlapped local regressions, so it is not a controlled cipher-only comparison, release/device promise or thermal/cold-cache benchmark. Report: `.local/verification/amith-aggregate-budget-20261111.json`; detailed scenario timings remain in the [ledger](evidence/2026-11-10-amith-tests.md).

Persistent encrypted paging, a bounded authenticated resource index, byte-preserving migrations and physical durability/security validation remain open. These prototype bounds are not the intended multi-year product capacity. Continue after the checkpoint; phone validation last.
