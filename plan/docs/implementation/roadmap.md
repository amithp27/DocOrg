# Delivery forecast and contingency

**Current update — 9 November 2026:** [Readiness review](readiness-2026-11-09.md) and [project log](../../../PROJECT_LOG.md) supersede older host/first-milestone assumptions below. Local-only first; no macOS upgrade; retain the full commercial roadmap without treating its forecast/dependencies as the local milestone schedule. No application task accepted. Shared Android/iOS/web core and early browser interoperability remain required.

Revised 16 October 2026. Estimates are provisional human-equivalent focused engineering/design/review hours for an experienced solo developer, including normal testing and documentation. They are not AI runtime/token counts, guaranteed personal capacity or a promised delivery date. No DocWallet throughput has been observed. Design-only HTML samples and documentation models are authorized artifacts; they are not product application construction or native acceptance.

<!-- forecast:start -->
Current mobile release and portable core: **720–1248 focused hours** across 15 estimated packages.
With one 35% reserve: **972–1685 hours**. External waits are additional.
Later browser vault: 1 deferred package(s), **unestimated and excluded** from this forecast.
Later full payment-card extension: 1 deferred package(s), **unestimated and excluded** from this forecast.

| Available focused hours/week | Buffered working weeks |
| --- | --- |
| 10 | 97.2–168.5 |
| 20 | 48.6–84.2 |
| 35 | 27.8–48.1 |

| Task | Base hours | Dependencies | Status | Scope |
| --- | --- | --- | --- | --- |
| T00 | 32–56 | None | active | mobile_launch |
| T01 | 40–64 | T00 | planned | mobile_launch |
| T02 | 56–96 | T00 | planned | mobile_launch |
| T03 | 64–112 | T01, T02 | planned | mobile_launch |
| T04 | 48–80 | T03 | planned | mobile_launch |
| T05 | 40–64 | T04 | planned | mobile_launch |
| T06 | 80–136 | T05 | planned | mobile_launch |
| T07 | 80–136 | T03 | planned | mobile_launch |
| T08 | 56–96 | T04, T06, T07, T14, T16 | planned | mobile_launch |
| T09 | 32–56 | T05, T08 | planned | mobile_launch |
| T10 | 64–112 | T06, T08, T09 | planned | mobile_launch |
| T11 | 24–40 | T10 | planned | mobile_launch |
| T12 | 16–32 | T11 | planned | mobile_launch |
| T13 | Unestimated; excluded | T12 | deferred | later_browser |
| T14 | 48–96 | T00, T03, T07 | planned | mobile_launch |
| T15 | Unestimated; excluded | T10 | deferred | later_sensitive_cards |
| T16 | 40–72 | T03, T07 | planned | mobile_launch |
<!-- forecast:end -->

Independent external security audit fee/lead time, user recruiting, OAuth/provider verification, beta enrollment and store review waits are outside focused hours. Some work can overlap but a single owner is not three developers. Native/device access and Mac compatibility can dominate the critical path. No purchase is made by this forecast.

Use a single 35% program reserve above base ranges; do not add it repeatedly to already-buffered packets. Named draws: crypto/native compatibility 12 percentage points; cloud/recovery/failure semantics 10; UI/device/performance repair 8; store/operations integration repair 5. External waiting time is tracked separately. If a draw exhausts its category, revise scope/forecast and record the change instead of silently borrowing unlimited time.

At each accepted packet record estimated/actual active time, waiting time, reopened defects and remaining uncertainty. Reforecast after T00, T02 and T06 or when actuals exceed packet upper bound by > 25%, a new platform/API dependency appears, or critical requirements change. AI-generated line counts never reduce acceptance work automatically. Personal weekly capacity/budget is unknown; choose a scenario explicitly before making calendar commitments. Do not import the family-tree project's personal availability assumptions.

Fictional design samples can be reviewed before native tooling admission; they do not complete T01's study or form a secure paid MVP. First actual private local identity/travel wallet closes P2, including private profile/bulk-email behavior and T14's OCR admission or manual fallback disposition. Sale-ready Android/iOS closes P5 after external review and store evidence. Full browser vault is deferred T13; full payment PAN/card images are excluded from launch and deferred T15. Encryption, recovery and existing-file access/export remain core if convenience scope is cut.

## RESEARCH-02 scope reforecast

Fresh source review identified owned native crypto/KDF/PDF/share/durability possibilities, an equal early Flutter comparison, exact recovery-envelope/backup closure, causal pending/repair/scan semantics and authoritative purchase reconciliation. Current native scope was re-estimated in backlog for that work; some packages widened while removing full browser delivery reduced others. These replacement ranges are still uncalibrated planning estimates, not time measured by the reviews or a promise to fit custom bridge construction into reserve. Original 444–740 base/600–999 buffered forecast remains historical at 511417b. Reforecast after each small proof; if owned-module scope exceeds its packet, stop feature expansion and choose/revise the candidate. Store/audit/recruitment waits remain outside focused hours.

## Confirmed native-first scope

User chose Android+iOS launch priority and browser vault later, while requiring browser-compatible code now. Reforecast uses current native work plus portable browser-core proofs; full browser T13 is explicitly unestimated/excluded. This supersedes the earlier all-three-first-release scope, not the portability/security requirements. Native-specific adapter/failure-case work remains, so removing full browser delivery does not erase it or supply a measured time-saving percentage. Recalibrate after real proof packets.

## Identity/travel scope reforecast

The 16 October revision adds typed front/back identities, manual sensitive fields, source-bound masks/actions, trip links/device overlays/offline checkpoints, private profile and reviewed bulk ID/email handoff. Local use without login and reference-only payment cards are confirmed. T14 budgets a bounded OSS local OCR/capture proof and optional integration; unsupported extraction falls back to manual fields rather than becoming a late proprietary dependency. T16 owns profile and native email workflow; T07/T10 share its privacy/lease evidence.

[Backlog](backlog.json) now tracks R01–R22 through 17 parents: 15 planned and two deferred/unestimated (T13 browser, T15 full payment cards). Its generated forecast replaces the earlier numeric ranges; do not maintain an independent prose total. Reforecast after typed-format, redaction/clipboard/composer and optional OCR proofs as well as the existing crypto/cloud checkpoints. No sample-browser render estimates native accuracy, latency or bridge construction cost, and no store/mail target is assumed universal.
