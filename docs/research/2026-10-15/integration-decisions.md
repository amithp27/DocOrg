# Integration decisions and readiness

15 October2026. Root integration after three separate agent reports, root identity/operations research and focused readbacks. Findings are source-backed design evidence; choices below are provisional documentation decisions, not implemented security/release approvals. Original twelve-pass ledger remains historical.

| ID / evidence | Disposition in authoritative specification | Required proof still open |
| --- | --- | --- |
| IN01 / CR01–03, platform crypto/worker comparison | Reopened stack/suite; unchanged inspected RN sodium wrapper rejected for missing native streaming/sync KDF/AAD/provenance contract. Expo AES and Flutter sodium/pdfx are early concrete challengers | T00/T02 exact stable artifacts, off-thread ABI/bytes/memory/worker/local builds |
| IN02 / CR02/06/07/09 | One chosen v1 suite, explicit purpose KDF/context/nonce/Argon2 semantics and complete-file acceptance; no implicit defaults/custom segmented AES/archival-forward-secrecy claim | Independent vectors, source/binary provenance, reviewer-approved key lifetime/format, physical behavior |
| IN03 / CR04 + crypto readback | New immutable RecoveryEnvelope for replacement kit, no original-secret regeneration or old-key revocation; explicit E1/E2 archive pairing and bootstrap/context matching | T04 replacement crash/readback/reimport, new E2 backup/no-network clean restore |
| IN04 / CR05,C03 | Whole-vault encrypted backup only; frozen causally closed retained snapshot, actual remote-only bytes, selected envelope/pins/terminal record; selected encrypted root-bearing subset deferred | T04 bounded archive parser/sink/parts/closure/clean profile+no-network proof |
| IN05 / C01,C02 | Authenticate/schema validate before semantic IDs; missing-parent pending, payload availability separate; no silent stale-current fallback | T06 real interleavings; bounded model runs now but no runtime crypto/provider coverage |
| IN06 / C02 | Tombstone hides ancestors; concurrent delete/edit explicit; same-ID post-delete update invalid; KeepDeleted merge and new-ID content restore; >16 heads use bounded explicit merges | T06 arbitrary schedules/property/fuzz/runtime; model covers small graphs and17-head trace |
| IN07 / C04 | Logical identities/digests independent of provider locators/archive addresses. Persist pre-generated Drive IDs, verify existing bytes on409/retry | T05 actual provider/scopes/create-loss/copy/restore behavior |
| IN08 / C05 | Combine manifest+marker into one authenticated RevisionRecord published last; no provider transaction claim | T02 format/T06 publication fault injection and transfer measurements |
| IN09 / C06/C07 | Fixed production app identity/narrow scope; exact scan query and generation token, cursor restart preserves trust; hosted picker only distinct auth origin | T05 clean cross-platform discovery/new-install and T06 real pagination/liveness assumptions |
| IN10 / C08/C11/C12 | No unbounded main-thread history work/auto-GC; data beyond measured envelope degrades visibly. Readback isn't permanent/fresh backup. Quota/cost discrepancy explicit | T06/T08 workload budgets and real project quota/transfer data; no invented price |
| IN11 / C09/C10 | App sole-copy protection distinguished from platform eviction. Explicit picker/native file+SQL/IDB durable ordering/OS backup exclusions | T03 native adapter/crash/power-loss and physical tests; browser modes T13 |
| IN12 / platform lifecycle/picker/memory | Inventory native picker/share aliases; web base64 disabled, bounded bytes; redact/invalidate generation on lock, system prompts have explicit return path | T02/T03/T07 native race/artifact/foreground cleanup and memory; browser base64/storage/worker tests T13 |
| IN13 / platform PDF source | Isolated Android OS renderer versus PDFium is explicit architecture choice, verified private seekable bytes, bounded decode; preserve original scripts but viewer never executes them | T07 real renderer containment/options/malicious fixtures, iOS different boundary |
| IN14 / platform sharing | Multi-file adapter required; direct browser File Share; dismissed/handedOff/unknown result, no promise recipient consumed/erasure deadline | T07 delayed-recipient/cancel/alias/grant/real installed-target tests |
| IN15 / platform UI/a11y + own math | Darker text teal, per-platform/task study, PDF semantics separate, all eager bytes/cold journey accounting | T01/T08 rendered contrast/novice/a11y/performance; math isn't UI validation |
| IN16 / root identity/commercial | Complete session/grant/API ownership, isolated auth execution, refresh lifecycle, authoritative purchase acknowledgement/reconciliation, existing-cloud content after lapse | T05/T09 API/store/provider/security tests; jurisdiction/retention/price still unresolved |
| IN17 / scoped work review | Estimates widened for explicit adapter/recovery/causal/resource work; source-based planning revisions, not measured throughput | Calibrate at each packet; no deadline/purchase/device assumed |
| IN18 / subsequent explicit user confirmation | Android+iOS first, browser vault later; browser-compatible code required now. R13/core fixture proof retained; full browser T13 deferred/unestimated; Flutter first native proof candidate, Expo challenger | T00/T02/T03/T06/T08 portable-core evidence now; T13 production browser worker/storage/UI later; support/deletion website current |

## Concrete evidence and its limits

The causal documentation model was independently read back, exposing real defects in its early version (unauthenticated-ID poisoning, hidden rollback after collision, source availability mislabeled archive completeness, disconnected scan check, stale generation callback and extra archive inventory). Corrections are included, with explicit negative cases. Current run:120 complete delivery schedules,648 explicit helper-counted expectations and a17-head bounded merge, plus abstract archive/scan negatives. Independent read-only probes also pass malformed-record delivery orders, stale-generation rejection and exact inventory checks. This is bounded design-rule evidence, not a shipping algorithm/security/storage/Drive test.

Own color math: original teal/surface4.4663:1; revised #06727D/surface #F7F8FA5.3256:1; white/revised teal5.6592:1. 25MP RGBA95.367MiB; two12MP surfaces91.553MiB before other memory. Computation supports revised targets, not real-device profiling.

108 known boundary decisions are specified and task-owned; all productVerification states remain unrun. Documentation checker validates shape/coverage/generated view, not semantic completeness. Exact format/suite/client and native binaries are unresolved runtime admissions, not facts silently assumed by source review.

## Remaining admission gates

1. T00 actual Mac RAM/tool state, source-backed compatible stable artifacts and bounded Expo-vs-Flutter/native adapter experiment. No full application before this choice.
2. T02 reviewer-admitted one-suite byte/context/purpose/key lifetime/KDF/framing registry with independent native/web vectors as applicable.
3. T03/T04 real durability, plaintext inventory, exact bounded archive and no-network clean restore, including new-kit/old-archive pairing.
4. T05/T06 real provider identity/scopes/token/discovery/retry/quota, causal/scan concurrency, long history and transfer measurements.
5. T07/T08 renderer containment, multi-file handoff/library caches, lifecycle/OS backup behavior, actual novice/a11y/performance and physical devices.
6. T09–T12 billing/deletion/retention/legal/budget/hosting/audit/release/support/rollback; no source-code checkpoint substitutes for these.

No closed documentation issue proves all future cases have been anticipated. New implementation evidence can reopen these provisional choices; preserve history and update all authorities/fixtures/forecasts together.

Scope followup: user subsequently confirmed Android/iOS first, browser vault secondary/later, with browser-compatible code. [Platform scope](../../planning/platform-scope.md) owns native launch vs portable-core vs later browser boundaries; earlier pending/all-three wording in research is historical. No browser-specific first-release runtime acceptance is inferred.
