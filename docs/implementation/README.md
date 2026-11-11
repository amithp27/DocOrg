# Implementation entry point

**Current implementation — 11 November 2026:** use the [active checklist](checklist.md), [status](status.md), [root README](../../README.md) and [resume handoff](../RESUME.md). The generated-data wallet is implemented; real intake/provider/release gates remain open. Latest [emulator capture/intake evidence](emulator-capture-intake.md) covers an actual Android capture-result fix and shared header preflight. The dated baseline below retains historical planning context.

**Implementation authorized 9 November 2026.** Android-first step1 scaffold/build/core-browser checks pass; T00 remains active, not accepted. Actual work and next step2 are in [PROJECT_LOG](../project-log.md). Historical planning-only restrictions below do not override this authorization.

**Current update — 9 November 2026:** [Readiness review](readiness-2026-11-09.md) and [project log](../project-log.md) supersede older host/first-milestone assumptions below. Local-only first; no macOS upgrade; retain the full commercial roadmap without treating its forecast/dependencies as the local milestone schedule. No application task accepted. Shared Android/iOS/web core and early browser interoperability remain required.

Planning baseline revised 16 October 2026. No application task is complete. Current authorization covers documentation, research, fictional design samples and bounded documentation models; application construction, tool installation, accounts, purchases, deployment and store submission remain separate.

Read [product scope](../planning/product-scope.md), [requirements](../planning/requirements.md), [data model](../planning/data-model.md), [privacy actions](../design/privacy-actions.md), [profile/sharing](../design/profile-sharing.md), then [status](status.md), [setup](prototype-setup.md), [tracking](tracking.md), [runbook](agent-runbook.md), [roadmap](roadmap.md), [backlog](backlog.json), [work packages](work-packages.md) and [validation](validation.md). Backlog is the single numeric estimate/status authority; prose forecasts are generated summaries, not a separate task board.

Current scope is an Android/iOS identity and travel wallet: front/back source copies, manual sensitive fields, deliberate reveal/copy, linked trip documents, private profile and reviewed bulk ID/email handoff. Local first use without login and reference-only payment cards are confirmed. Google/Apple are the only account providers; Drive consent and vault unlock remain separate. R01–R22 map to 17 parent packages: 15 planned, T13/T15 deferred. Flutter/sodium/OS PDF remains the first source-based proof candidate, not an admitted stack.

## Phases and gates

| Phase | Outcome | Required evidence |
| --- | --- | --- |
| P0 | Stack/tools and native feasibility | T00: Mac compatibility, exact OSS audit, minimal Android/iOS compile, chosen-suite crypto and PDF simulator feasibility plus browser-core compile/vector smoke; physical security/performance gates stay open; use fiction only |
| P1 | Identity/travel navigation and actions | T01: fictional Wallet/ID/Trips/review/share/settings/profile flows, two visual directions, source/recovery/storage/email comprehension and novice study |
| P2 | Local encrypted identity/travel wallet | T02/T03/T04/T07/T16: interoperable vectors, typed sources/fields/trip links, durable save, kit/backup recovery, concealed preview/reveal/copy, verified redacted/original export, encrypted profile and bounded native email handoff; T14 admits optional OSS extraction or records a tested manual fallback |
| P3 | Accounts and encrypted Drive replication | T05/T06: explicit grants, narrow scope, multi-device offline conflicts, new-device recovery and interrupted upload proofs |
| P4 | Commercial experience | T08/T09: measured performance/a11y, paid entitlement/restore/deletion; existing-file access never held hostage by subscription |
| P5 | Production admission and operation | T10/T11/T12: independent security assessment/remediation, physical beta, verified release/restore/rollback and supported first cohort |

Native technical proofs and a small browser-compatible core/codec smoke start in P0. Full browser vault is deferred T13; full payment PAN/card-image support is excluded from launch and deferred T15. Neither browser-core smoke nor simulator closes native release gates. Authorized design samples can precede toolchain admission: they use fictional in-memory data and simulated security/account/email actions, not an encrypted product or T01 acceptance. Native product tests still use fictional fixtures. No mass generation of modules: each parent becomes bounded packets with evidence gates.

Recommended first packet after construction is requested: T00.1, inspect tools/hardware/support and freeze a compatibility candidate without installs; T00.2 admits installs/scaffold and proves minimal routes; T00.3 proves native crypto/viewer feasibility. If a blocking primitive cannot pass within its allocated spike budget, record the evidence and compare the Expo/native challenger before expanding the application.

Numeric scope/estimates/status are in [backlog.json](backlog.json); run `python3 docs/tools/validate_plan.py` after any change. The check is documentation metadata validation, not product testing.

T14 is a bounded local OCR/capture/source-model/geometry decision and optional integration, not a promise to ship an unproved engine. T08 requires its recorded admission or manual fallback disposition. T16 owns private profile and bulk ID selection/email workflow; T07 owns native prepared-file grants/aliases and T10 reviews their privacy/security. Reference cards contain bank/nickname/last4/expiry only; tax PAN is a separate core ID type. No server OCR, document email/SMTP, app email-password login or full payment-card image route is introduced.

Platform correction: [native first with browser-compatible code](../planning/platform-scope.md) is confirmed. T00/T02/T03/T06/T08 retain portable-core browser checks; full browser UI/storage/worker/login/preview/share acceptance moves to unestimated/deferred T13 after the current mobile cohort. Support/privacy/account-deletion website remains required. T13 does not contribute hours to the current native forecast. Flutter is first native proof candidate, not a frozen dependency decision.
