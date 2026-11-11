# Native boundary and source-metadata self-review

Completed 2026-11-11T23:01:16.093468+00:00. Broader cross-layer delta self-review, not an exhaustive or independent security audit. Independent source/QA work is separately scoped in the cited evidence.

Frozen NUL-decoded inventory `.local/verification/20261111-binder-metadata-review-inventory.json`:956 tracked/pending paths,54 delta paths against4fc7416. Four user PNGs are preserved/uninspected, not hashed. Ignored runtime files, keys, caches and vaults are excluded. New review/contract documents created afterward are not retroactively covered by that count. Unchanged supporting source reuses applicable evidence; counts do not establish audit coverage.

| Boundary | Finding and disposition |
| --- | --- |
| Encryption/key ownership | Document cipher/envelopes unchanged. Owned SQL reference excludes legacy entropy fallback and hides SQLite/LTC exports; normal and actual combined-denial cases pass. Binder simulation joins exact client/worker death with bounded queues and retained ownership. It is not keyed JNI/SQLite or production UI-lifecycle admission. Sodium reproduction/notices, internal-lock/blocked-entropy/16KiB/iOS runtime gates remain. |
| Metadata/cancellation | Extraction exposes a cursor-close ownership gap inherited from the inline query. Fixed with source-owned query reservation, preowned wrapper, retained failed-close cursor and release checks at source retirement. Independent focused review resolves P2; ten host fake-row groups pass. Actual Android provider/cursor/epoch integration still pending. |
| Provider test independence | Fixture initially reused the helper's column constants, which could mask a common typo. Changed fixture to Android OpenableColumns/DocumentsContract constants. Actual provider IPC tests are being prepared, not counted as passed. |
| Preservation/recovery | No cipher/catalog/head/backup migration or capacity guard change. New hint policy uses the same bounds and intentionally falls back for malformed UTF-16. Legacy preservation/version/low-space/recovery matrix remains open; no reset/recreate fallback. |
| UI/auth/platform | Product widgets unchanged; shared fictional review still current. Actual Google/Apple configuration remains absent. Real Select/Capture/Download/Share admission stays off. Emulator hardwareAuth=false is not bypassed; physical validation last. Translation/OCR/iOS/browser-vault remain open. |
| Scale/performance |128-document and other prototype guards unchanged. Native reference and three Binder groups are component evidence, not wallet throughput/longevity acceptance. Full Amith S01–S10/P01–P25, mixed250MiB and15-minute/two-hour soaks stay after workflow/capacity readiness. |
| Resources/continuity | Heavy jobs serialized under shared lease, no foreign processes stopped. Memory observation61% free; guarded readiness confirms normal pressure/no recognized heavy tools, not peak evidence. Four source checkpoints/bundles since prior review are verified locally, not off-device/runtime backups. |

Checks: portable import boundary25, pinned sodium195, generated branding/white lock, UI-review entry boundaries and diff checks pass. Prior137 domain VM/Chrome,26 focused integration VM/Chrome and702crypto/298Flutter results retain their scopes; native app changes need fresh Android compilation, not a redundant full Dart run. Source metadata policy host report `.local/verification/source-metadata-host-20261111T225113443030Z-70958/report.json` passes ten groups.

Independent review/QA evidence: [owned C/entropy](2026-11-12-owned-index-source.md), [Binder simulation](2026-11-12-index-worker-binder.md). Current pending helper/provider code is not admitted from those passes.

Efficiency corrections: freeze untracked Git paths once per inventory rather than issuing a query for each path; retain compact current handoff and refer to dated evidence for history; keep one source helper shared by bridge/tests; diagnose observed failures before further SDK runs. Initial direct sysctl status read was sandbox-denied; the normal guarded readiness check succeeded without lock bypass. No quota/model-cost numbers are inferred.

Next: build the generated provider suite using the exact helper, then Android normal/generated compilation and targeted integration. Continue implementation after checkpoint, phone last. Next broader review due 2026-11-12T02:01:16.093468+00:00 during active work.
