# DocWallet decision log

15 October 2026. Confirmed requirements, provisional design selections, and launch approvals are distinct. Preserve superseded decisions and reasons.

## Confirmed user direction

| ID | Direction / basis |
| --- | --- |
| C01 | New independent project at /Users/mamith/amith/private/project_docwallet; end-to-end plan, not current application construction |
| C02 | Upload/name encrypted documents locally or in a separate user-cloud folder; decrypt/retrieve/share/download |
| C03 | Web, Android and iOS priority; production-ready commercial store release ambition |
| C04 | UI quality and encryption/privacy are the selling points; lightweight/fast/fluid/intuitive experience |
| C05 | Gmail/other login desired |
| C06 | Existing home Mac is the only development machine |
| C07 | Open-source implementation; explicit response allows platform tools, Google/Apple login and user-selected cloud; later wording clarified application implementation restriction |
| C08 | Tracking and setup comparable to the specified family-tree documentation |
| C09 | At least 10–15 research/review iterations after documented design; target 12 focused passes |
| C10 | Pause-ready persistent handoff because travel may interrupt research |
| C11 | Ignore the intervening model-selection request; no model switch claimed |

## Provisional designer selections

| ID | Selection | Alternatives, trade-off and gate |
| --- | --- | --- |
| D01 | Expo/RN/RN Web/TypeScript, platform adapters | Flutter strongest fallback; Capacitor and separate native stacks evaluated; native crypto/PDF/web budget proof before commitment |
| D02 | Local-first, optional Drive narrow-scope visible folder | Hidden appData and other providers deferred; Drive cross-client discovery/verification proof required |
| D03 | Client-side root/content key hierarchy, libsodium secretstream+AEAD; no server vault escrow | AES-GCM platform-specific path plausible, but one interoperable streaming suite reduces divergent formats; wrapper/memory/KDF audit still required |
| D04 | Device passphrase wrappers local only; random recovery-secret wrapper in cloud | Google-only decryption rejected; recovery kit adds friction, reduces cloud password attack surface, comprehension/restore gate |
| D05 | Immutable revision DAG/commit publication/conflict preservation | One shared cloud database/last-writer-wins rejected for offline loss; more objects/listing cost; foreground only |
| D06 | Small Node/Fastify/PostgreSQL API introduced at actual account/cloud-token needs | No default proprietary BaaS or mandatory identity SaaS; local vault has no backend dependency |
| D07 | Bounded PDF/JPEG/PNG and local conversion; no AI/OCR in v1 | Lower bundle/privacy/parser cost; HEIC/scanning subject to demand and separate proof |
| D08 | Native OS share + web file-share capability check/download | No plaintext URL upload and no promise all apps accept every file |
| D09 | Research plan with 12 distinct self-review passes and external audit gate | Iteration count is not completeness/security proof; preserve residual unknowns |
| D10 | Repository task/evidence/status/handoff framework + verified local checkpoints | No PM SaaS or automatic remote; off-device backup still open |
| D11 | Same encryption/recovery quality regardless of payment, existing-file access preserved on lapse | Paid convenience model provisional; pricing/legal/store terms unresolved |

## Clarification history

Initial reading of “strictly open-source only, nothing else” exposed a conflict with iOS tools and proprietary identity/cloud. The user explicitly selected the exception allowing platform tools plus Google/Apple login and user-selected cloud, then clarified that the open-source restriction concerns implementing the app. Current D01/D02/D06 use that interpretation. No requirement was silently dropped and no arbitrary proprietary app library is permitted.

Security language “unhackable” is retained as a user's desired strength, not an approved technical claim. Design translates it into an explicit threat model, authenticated client-side encryption, tested recovery and independent review. UI/privacy positioning remains provisional until implementation evidence supports it.

## RESEARCH-02 — renewed source research and design supersession

User requested thorough re-research and emphasized that this agent will implement the project, including boundary decisions. Three separately authored agent source reports and root identity/operations research are saved in [the dated revision](../research/2026-10-15/README.md), with focused integrated readbacks. They are not external professional audits or runtime acceptance. The original twelve self-review passes remain historical.

| ID | Current provisional selection / supersession | Evidence and remaining gate |
| --- | --- | --- |
| D12 | Reopen D01/D03 client/suite preference: early Expo AES or owned sodium versus Flutter sodium/pdfx comparison; no stack admitted | Concrete native API/thread/provenance gaps and real challengers; T00/T02 proof before feature construction |
| D13 | Revise D04: immutable RecoveryEnvelope replacement, exact kit pairing/bootstrap binding; old wrappers are not revoked | Cannot recreate unstored random secret; E2 kit doesn't recover E1-only archive offline; T04 complete new backup proof |
| D14 | Revise D05: one authenticated RevisionRecord published last; provider-independent logical refs and pre-generated Drive retry mappings | Reduces redundant marker; no cloud transaction promise; T02/T05/T06 actual codec/provider evidence |
| D15 | Causal integration requires resolved metadata ancestry; availability separate, invalid input before ID authority, authenticated collision repair, generation-bound scans | Bounded model/readbacks plus explicit interleavings; runtime unrun |
| D16 | Revise D07/D08 boundaries: local-only conversion, exact multi-file adapter, isolated Android renderer, complete plaintext inventory and truthful handoff results | Inspected convenience defaults don't satisfy old generic promises; T07 physical/platform proof |
| D17 | V1 encrypted backup whole retained vault only; independent selected encrypted mini-vault deferred, ordinary plaintext sharing preserved | Avoid original root disclosing unrelated authority; T04 snapshot/materialized-dependency archive tests |
| D18 | Account/premium/cloud rights do not block existing-file retrieval/recovery after lapse; token return isn't hard DRM; authoritative purchase jobs/reconciliation | Identity/API + operations sources; T05/T09 behavior tests |
| D19 |108 finite boundary decisions plus machine metadata/reference-model evidence; re-estimate explicit work without treating research as implementation | All product tests/statuses unrun/planned; exact limits in ledger/evidence |

Historical proposal before the explicit reply: Android+iOS first, defer decrypting browser vault and keep support/privacy/deletion website. It was pending then; C12/C13 below record the subsequent confirmation and supersede C03 launch sequencing. Platform exceptions/open-source boundary and Mac-only development remain unchanged.

## Confirmed native-first and portable-code decision

C12: user explicitly selected Android+iOS first with browser vault deferred, then reiterated browser is secondary. This supersedes C03's simultaneous launch sequencing; browser remains a later product. C13: user explicitly requires code-wise browser compatibility. R13 therefore requires portable domain/types/format/workflows, platform interfaces and an early browser-core compile/vector smoke; native adapters need not run unchanged in browsers. Public support/privacy/account-deletion website remains current.

D20: provisional first native proof candidate is Flutter/Dart+sodium+OS PDF adapter/pdfx because current source coverage reduces native crypto/PDF gaps. Expo AES/admitted KDF or owned sodium remains close challenger; a maintained browser implementation/core proof is mandatory for either. This is first experiment order, not a frozen framework or runtime proof.

D21: T13 full browser vault is deferred/unestimated, excluded from current native forecast; browser-compatible core and website evidence stay in current tasks. Earlier pending-scope recommendations/estimates in this log are historical. [Platform scope](../planning/platform-scope.md) is authoritative.

## Subsequent Mac/UI/market research

C14: user requests explicit software to install on the only Mac. C15: UI must feel exceptionally polished/fluid/intuitive; user also requests existing-app USP/features/design research.

D22: provisional first candidate setup is full Xcode+iOS runtime, Flutter ARM64 (Dart included), Android Studio+SDK/NDK/CMake+one ARM64 emulator. Reuse compatible bundled Java; CocoaPods/managed Ruby only if exact plugins require fallback; current48 GiB RAM probe supersedes earlier unknown. No installation performed. Software guide owns detail.

D23: original Paper Atelier and Precision Index static concepts compare personal warmth with retrieval density. Favor a warm, readable approach provisionally; final navigation/branding comes from equivalent-task studies, not this drawing. Immediate feedback, state continuity, clear storage/copy outcomes and accessible motion define polish; no engagement-pressure mechanics.

D24: ten-product-family desk research disproves treating encrypted documents/local/BYO cloud as novel by themselves. Keep the combination as a positioning hypothesis; validate against Ente Locker/Docutain and current user tools. Camera/OCR/Legacy/public links/AI are competitive observations, not newly approved v1 requirements. No vendor security superiority or product-market fit claimed.

## SCOPE-03 — identity/travel/profile revision,16 October2026

Confirmed user additions: C16 primary IDs(driving licence,passport,Aadhaar,tax PAN) and trip folders(tickets,visa,bookings),source images/PDFs,optional copied parsed fields,masked sensitive previews and small local/cloud icons. C17 only Google/Apple account login. C18 explicit reply confirms account-free local creation;sign in for account/cloud. C19 explicit reply confirms reference payment cards(bank/nickname,last4/expiry),not full payment PAN/images at launch. C20 private user profile and bulk ID email feature. C21 new sample screens after reconciliation. These refine earlier C02/C05 and supersede incompatible generic-file/no-folder scope,not Android/iOS-first/portable-code or OSS rules.

| ID | Provisional design selection / supersession | Evidence and gate |
| --- | --- | --- |
| D25 | Typed identity/travel items with immutable front/back/page assets,encrypted manual/reviewed fields;tax PAN distinct from payment PAN | Competitive field/source patterns;source provenance/user confirmation/stale review T03/T14. D07 no OCR revised to optional local-only admission/manual fallback,no cloud AI |
| D26 | Wallet/Trips/Settings with favorites within Wallet;one-level Trip links reuse canonical item | D23 generic navigation superseded;user study still required. Delete trip/unlink doesn't delete item |
| D27 | Cloud Trip allowlist plus encrypted device overlay;folder actions never promote local items;one-way explicit item promotion | Adversarial old-backup/offline-peer and projection readback;T06 actual protocol. Badge describes known current-device state,not global never-uploaded |
| D28 | Generic conceal until source-bound reviewed flattened redaction;explicit local-presence-scoped reveal/copy/export | QR/MRZ/hidden PDF threats;30s reveal/45s clipboard are provisional limited targets. T07/T10 physical output/lifecycle evidence |
| D29 | Strict no-asset/manual-allowlist reference-card schema;full payment extension T15 deferred/unestimated | Confirmed C19,market/PCI qualification;generic-secret detection not guaranteed;no compliance/out-of-scope claim |
| D30 | Encrypted PrivateProfile separate from account/provider and ID facts;bulk Share IDs selects canonical identities once | C20;T16 current. No profile/kits/card refs silently included;no account API private data |
| D31 | Explicit native email handoff after frozen selection/output review;<=10IDs/10attachments/6MiB raw across batch + aggregate rendering bounds | Mail platform/source/cache/MIME research. Reject15MiB initial proposal and3-day default cache as-is;no silent mailto/no-attachment/original fallback,no Send/delivery promise |
| D32 | XChaCha20-Poly1305 secretstream file payloads,XChaChaAEAD metadata/envelopes,Argon2id preferred proof target | User algorithm/layering question;rechecked upstream docs. One suite remains gated by T00/T02/native/browser/expert review;AES fallback explicit,no stackedcustomcipher. Extends D20,doesn't claim a build |
| D33 | Refresh design/delivery/boundary fixtures and eight original offline screen studies | New topical source reviews,focused cross-author readbacks and bounded model/render evidence. No app parent accepted or construction inferred |

The[16 October research](../research/2026-10-16/README.md) records competitor wording conflicts and evidence limits. No security superiority,legal clearance,market fit or production readiness follows from desk research. Earlier pending local/card questions are resolved by C18/C19;old dated reports remain historical rather than rewritten as current approvals.

## READINESS-04 — 9 November 2026, current user clarifications

- C22: local-only first; preserve accounts/Drive/commercial roadmap for later. First local slice is not dependent on completing cloud/billing; full-roadmap estimates are not a local-milestone forecast.
- C23: no macOS upgrade. Actual current host is M1 Pro/16 GB/macOS 14.5 with Xcode 15.4 installed. Older host/path claims are historical. Current iOS store tooling conflict remains unresolved; no alternate host/service authorized.
- C24: support intent is phones released around 2015 on updated OS versions, explicitly not original Android 5/iOS 8–9. Framework/plugin/device intersection must be tested; do not promise every such phone.
- C25: code as platform agnostic as possible for Android/iOS/web. Reinforces C13/R13: shared domain/format/recovery/workflows, narrow adapters, early browser compile and native/browser byte vectors. Full web UI remains later.
- C26: attached near-black/purple rounded-card UI color reference supersedes provisional warm paper/teal preference. Existing samples retained as historical studies; no payment-function scope inferred.
- C27: user requests visible thinking/status at least every two minutes during active work. Communicate concise findings, decisions, blockers and next verification; existing about-one-minute updates also satisfy this.
- D34: security remains the highlight. Concrete target: secretstream XChaCha20-Poly1305 files, XChaCha AEAD metadata/envelopes, explicit Argon2id13 passphrase wrapping, BLAKE2b-based libsodium purpose KDF, random 256-bit root/content/recovery secrets. Do not stack AES+XChaCha over every file. Algorithms selected as implementation direction; exact artifacts/format/KDF profile admission and independent review remain mandatory. OS-local wrapping can use platform-supported primitives without changing portable ciphertext.

[Readiness report](../implementation/readiness-2026-11-09.md) records sources, versions, proof gates and actual check limits; [PROJECT_LOG](../project-log.md) records work. No installation, application construction, macOS change or production-security claim follows.

C28 (9 November 2026 implementation steering): user prefers Android first, then iOS, step by step; delegates execution sequence while insisting on Android/iOS/web compatibility. Native launch goals remain, but current execution lane is Android. Keep pure-core VM/browser checks now; defer iOS build/runtime work. Step1 tools/shared core/minimal Android shell; step2 crypto/key proofs; step3 encrypted local document slice; step4 recovery/UI; step5 iOS adapters. No full web product scope or Android-only format implied.

D35 (9 November step2a): pin sodium4.1.2+1 source subset with one owned per-build Darwin SDK selection patch; no primitive/binding source change. Native+browser known vectors and C/JS stream interchange pass, AndroidARM64 developer target compiles. This admits local experimental proofs only, not production key custody/format/artifact security. User test devices are S24Ultra and Pixel6a; OS versions unverified. User requested UI timing: next focused session will provide a fictional-data three-screen dark/purple preview independently of unfinished persistence/hardware-key gates.

10 November visual trial: user supplied additional color references and requested `black-gold.png`. The active fictional preview now uses charcoal blue-black surfaces and muted champagne-gold accents, preserving the white lock and existing workflows. This supersedes the purple palette for the current preview only; it does not change document/security scope. [UI authority](../design/ui.md) owns current tokens and verification limits.


D36 (10 November 2026 larger-file request): raise experimental per-source policy from 100 MiB to 250 MiB (262,144,000 bytes), retaining fixed 64 KiB streaming/backpressure and all authentication/context checks. The cap bounds resource work; encryption itself does not require 100 MiB. Unbounded intake is not selected. Native ciphertext headroom is 252 MiB; portable backup/inventory verification derives its bounds from the shared stream policy. Existing ciphertext/algorithm/header bytes are unchanged; older experimental builds may refuse larger objects and must retain them, never reset. Version/capability migration and final format admission remain open. VM/Chrome and S24 generated 250 MiB checks pass, with exact-boundary/overflow rejection; image/PDF decode, aggregate archive, low-space, device memory and full recovery are separate gates. README/resource authorities/checklist own current limits; dated 100 MiB results remain historical.


D37 (15 November optional trip planning): retain name-only trip creation; add optional calendar start/return, opt-in start reminder and bounded trip-specific tasks. Use purpose-sized modals:60% expandable Tasks sheet, compact action sheets, focused confirmation/form dialogs and calendar dialogs. Preserve charcoal/gold tokens and reduced-motion settings. CatalogV9/registryV3 admit new planning/contextual-reminder semantics; older writers refuse without reset, unchanged trips retain old encoding, and all metadata remains inside existing authenticated encryption. Namespaced opaque native rules contain no names/content. Deletion/completion removes the corresponding projection; unlink preserves originals. Existing32KiB registry/64KiB catalog/128-record prototype limits remain. [Assessment, acceptance and evidence](../implementation/trip-planning-2026-11-15.md). Physical notification delivery, production capacity and independent acceptance remain gates.
