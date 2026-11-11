# Shared UI review and broader self-review

11 November 2026. Root self-review, not an independent security audit.

The localhost review now uses the same enrolled wallet/account/document/trip pages as the Android developer application. Its only entry is `lib/ui_review_main.dart`: fictional generated PNGs, simulated providers/unlock/destination and encrypted RAM catalog/store; refresh discards data. A notice stays above every route. No user files, real provider accounts, external download or production key protection are enabled. Share stays unavailable.

| Area | Finding and disposition |
| --- | --- |
| UI clarity | Replaced oversized account bars with square adjacent Google/Apple/Recovery cards and bounded content width. Trip Edit/Delete sit beside the title; title is bounded to two lines with full tooltip/accessibility, dates are compact local values with exact-time tooltips. |
| Family search | Typed member-name search already existed, but the shared enrolled page lacked a dedicated filter. Added stable member-ID filter plus visible selected chip/clear, combined query/sort and reset on lock. Duplicate display names cannot combine selected owners. Fixed blank no-results state when unrelated trips exist. |
| Responsive/accessibility | Whole-card account targets, accessible captions/tooltips, 390px card alignment/200% wrapping; trip header/date and editor checks at320px/200%. Sample trip IDs are linked through travelers rather than duplicated as explicit attachments. Live browser visual automation was unavailable; user screenshots supplied actual preview feedback. |
| Isolation | New source check traces normal main, Android enrolled main and probe main:2/22/4 app files, no fictional-review imports. Explicit review entry/root reject non-debug builds. This is source-boundary evidence, not a security guarantee. |
| Rendering/memory | Shared renderer interface removes Android coupling. Sample PNG decoder now checks descriptor dimensions before allocating a decoded frame, with2MiB encoded/2MP frame bounds and30s revocation. No real document input or native privacy claim. Native renderer contract unchanged. |
| Keys/replay/cleanup | Review root is explicitly ordinary simulated RAM custody. Native protected custody, exact catalog/current-action replay, retained reader/target cleanup and original-copy verification unchanged. Native original target/channel, process/engine failure and opened-provider fault admission still open. |
| Preservation/recovery | No format, cipher, dependency or migration change. Real backup/restore admission, legacy preservation, upgrade/downgrade/space matrix and paged encrypted index remain open. No runtime data or images committed. |
| Capacity/performance | This sample UI is not the100k-document acceptance run.128-document/history and related bounds still apply. Amith S01–S10/P01–P24 remain scoped by the execution ledger; no unsupported case credited. All heavy jobs guarded/serialized, no emulator or phone started. |

## Checks

54 affected widgets initially passed. Three new layout/filter cases were then added: the expanded run passed56 with one trip test failing because it inspected a lazy/offscreen date (and initially tapped before scroll settlement). The test was corrected, and a real long-title usability issue was fixed with bounded lines/full-name tooltip. Final focused review/trip run:10 passed; account card layout and six account regressions passed in the expanded run. Controller24 passed on VM and Chrome. App and crypto analysis clean. Core import21/provenance195/platform-branding/review-boundary checks and plan validation pass. Web debug build passed21.1s; HTTP200/no-store/exact-byte checks passed for index/bootstrap/main/runtime/license. Browser-control host unavailable; no live automated browser pass claimed.

Evidence logs: `.local/verification/ui-layout-widgets.log`, `ui-layout-final-widgets.log`, `ui-layout-boundary-final.log`, `ui-family-controller-{vm,chrome}.log`, `ui-review-ux-analysis.log`, `ui-family-core-analysis.log`, `ui-review-ux-web-build.log`, `ui-review-ux-http.json`. Frozen per-file inventory: `.local/verification/20261111-ui-review-inventory.json` (890 paths; current delta/historical/support/user-reference dispositions). It covers tracked/pending source before this evidence/checkpoint, not every generated artifact or independent audit.

Next: native original target/channel integration and admitted local destination, then Share/intake, metadata migration/indexing and remaining end-to-end gates. Physical validation stays last; no OAuth registration is available. Keep memory-safe serialized checks and update evidence before acceptance.
