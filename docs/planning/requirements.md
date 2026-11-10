# Requirements: identity and travel wallet

**9 November 2026 sequencing/compatibility update:** first milestone is local-only; accounts/Drive/commercial requirements remain in the longer-term roadmap. No macOS upgrade is allowed. Support intent is 2015-era phones on updated OS versions, subject to measured framework/plugin/device floors. Code must be as platform agnostic as possible across Android/iOS/web, with shared domain/format/workflows and narrow adapters; early browser compatibility is mandatory. See [readiness review](../implementation/readiness-2026-11-09.md). Original full-roadmap acceptance/estimates below do not define the smaller local milestone schedule.

Revised 16 October 2026. C=confirmed user direction;P=provisional design decision;Q=unanswered choice. [Product scope](product-scope.md),[platform scope](platform-scope.md),[data model](data-model.md) and concept authorities own detailed behavior. No application acceptance is complete.

| ID | Requirement | Acceptance owner/evidence still needed |
| --- | --- | --- |
| R01 | Android+iOS launch first;browser vault later | Independent native release matrix;T13 deferred browser product |
| R02 | Add/name source images and documents, including user-named custom documents without a preset | File/photo intake,front/back attachments,retry/cancel,immutable original;T03/T07 |
| R03 | Strong client-side authenticated encryption locally/in cloud | Private keys/metadata/fields/masks/derivatives,reviewed suite+format,vectors and external assessment;T02/T10 |
| R04 | Local storage and optional user-selected cloud | Explicit Drive destination/grant and private policy;no backend document access;T03/T05/T06 |
| R05 | Find,view,download/share original or appropriate image/PDF | Verified preview,deliberate original/redacted export and real native targets;T07 |
| R06 | Attractive,intuitive,fluid UI is a selling point | Fictional concepts+critical-state click-through,novice/large-text/screen-reader/motion evidence;T01/T08 |
| R07 | Lightweight, fast and usable with long-lived document collections | Complete cold journey,memory/assets/input/frame distributions, protected paged/incremental indexing and multi-year growth/migration evidence on reference devices;T00/T03/T08 |
| R08 | Account lifecycle and offline continuity | Google/Apple identity,link/logout/delete,existing local/recovery access during outage/lapse;T05/T09 |
| R09 | Sale-ready store product | Actual purchase/deletion/restore/privacy/support/release outcomes,independent assessment;T09–T12 |
| R10 | Existing Mac is the only personal development workstation | Staged exact tools/SDK builds,software guide,no extra personal computer assumed;T00 |
| R11 | OSS implementation/development/operations dependencies | Exact source/native/model/asset licence/provenance and notices,explicit platform/login/cloud exceptions;T00/T10 |
| R12 | Private document processing with honest AI claims | No server OCR/LLM,document training/session replay/secret telemetry;optional local OCR disclosed and source/model admitted;T02/T10/T14 |
| R13 | Browser-compatible code and portable encrypted format now | Pure domain/codec independent of native plugins;early browser fixture/vector proof;T00/T02/T03/T06/T08 |
| R14 | Core identity wallet for DL,passport,Aadhaar,tax PAN | Typed items,front/back/page sources,template facts and no issuer-verification implication;T03/T07 |
| R15 | Useful sensitive fields can be entered/reviewed,revealed and copied | Manual always works;local extraction proposals require review/source binding;leading zeros/date precision/clipboard/action gates;T03/T07/T14 |
| R16 | Named travel folders containing multiple visas, tickets, coupons, stay/cab details and linked IDs | Add files or link wallet items; one-level membership/no duplicate passports; safe cloud projection, offline version tuple, unlink versus delete; T03/T06/T08 |
| R17 | Concealed sensitive image/details with deliberate access/share | Safe derivative or whole-page concealment,source-bound masks including QR/MRZ,local presence,background relock,redacted export separate from original;T02/T07/T10 |
| R18 | Small per-document local/cloud indicators with clear meaning | Known-device/pending/Drive-observed/remote/uncertain states,labels/a11y+details and aggregate trip counts;T06/T08 |
| R19 | Only Google or Apple account sign-in for now | Fixed provider allowlist,reject unsupported starts/callbacks;no app email/password login;local vault passphrase/recovery is separate;T05 |
| R20 | Payment-card placeholders with full-image handling deferred | Current credit/debit choices disabled;later requested full images require separate review;no CVV/PIN/OTP/track feature;T03/T10,optional T15 |
| R21 | Encrypted private user profile | Optional name/contact/address/date fields separate from account metadata;no auto-overwrite of ID facts;T16 |
| R22 | Bulk ID sharing with email as a destination | Explicit selection/format/source review,bounded attachments,native composer capability/recipient review,truthful handoff and cleanup;no server email;T16/T07/T10 |

R11 exceptions remain the user's permitted platform build/signing/store tools,Google/Apple login and chosen cloud. OSS wrappers don't admit proprietary OCR engines or unaudited binary archives. Existing macOS is the host. Account-free local first use and reference-only payment-card launch are explicitly confirmed by the user;product scope records the decision. Existing offline access never depends on an active account session.

## Current MVP behavior

Single owner/vault with personal devices;IDs and trip folders are primary,ordinary image/PDF documents remain possible. No household membership/recipient account model. Wallet/Trips/Settings navigation with favorites as filter/short shelf. Templates support manual fields;optional local OCR assists but cannot silently commit candidates. Search covers titles,tags,types and trip names while unlocked;full-number/content search is not default. No cloud AI/email itinerary ingestion/issuer lookup.

User-selected file/photo import persists bounded PDF/JPEG/PNG;front/back/related pages belong to one item. Basic photo-capture path is an admission spike,not an automatic scanner/OCR promise. HEIC conversion and protected PDFs remain explicit unsupported/admission cases before exact platform freeze;the Aadhaar use case does not silently override earlier parser limitations. Images/non-protected exports remain the baseline route. Source media and its originating app's copies are distinct from our encrypted vault.

One trip can reference an existing passport and several travel items;local-only membership stays in a device overlay when the trip is cloud-enabled. No automatic upload because a file was added to a folder. Offline pin completion binds current membership/revisions/assets and local durable bytes. Cloud-only source may still have encrypted local metadata;status explains this. The indicator describes known current-device policy/evidence,not a universal no-copy/global freshness proof.

Sharing offers only formats actually supported by verified source/plan. Redacted output is a fresh flattened derivative,not a blur overlay. Original export explicitly includes sensitive data/codes/metadata. Conversion can lose signatures,text/accessibility and official credential properties;no acceptance-for-travel guarantee. Downloads/Save to Files retain current access after subscription lapse.

## Input/output and resource bounds (P)

Current user target is up to 250 MiB (262,144,000 bytes) per source file, superseding the earlier 100 MB/100 MiB and 25 MiB proposals. Experimental import/encryption/native storage use this bounded policy; VM/Chrome and S24 generated-data checks pass. This is not production rendering or real-data admission. Rendering/OCR limits remain separate: provisional <=100 PDF pages,<=25MP/image,<=8 assets and 10 selected files per serial batch, subject to measured admission. Aggregate item/job byte limits require review alongside the new per-file target; historical 25 MiB/100 MiB aggregate assumptions must not silently reject admitted files. Structured metadata/field bounds remain in the data model. Export<=10 selected pages,<=12MP/page and<=25 MiB total encoded output;larger jobs offer smaller selection/original PDF. Safe redaction must never silently omit unreviewed pages. Rendering/OCR input limits do not imply bounded decompression/engine memory;runtime admission owns actual budgets.

Provisional crypto extra-memory target<=100MiB requires revalidation at the current 250 MiB per-file target;the earlier 25 MiB input fixture is historical. Preview/export aggregate target<=200MiB extra on reference devices;OCR has a separate measured cap and cannot overlap expensive crypto/render work. Optional language models/assets are lazy and counted separately,not hidden from installed/cold totals. No framework or OCR latency winner is assumed.

## Performance targets,unmeasured

T00 freezes native reference devices and browser-core fixture target;T08 obtains physical Android/iPhone data. Current host: M1 Pro/16 GB/arm64/macOS 14.5 (9 November 2026); this is not phone-performance proof. Fixture:1,000 fictional items,20 trips,mixed long/duplicate/non-Latin names,25MiB boundary source,front/back identity and10-page5MiB PDF.

10 November extension: retain the 1,000-item baseline and add 10,000/50,000-record metadata workloads with five-plus-year timelines, long/duplicate/non-Latin names, people/types/trips and incremental edits. These are benchmark workloads, not promised capacities. Replace old large-file assumptions with the 250 MiB per-file target/synthetic boundary and report encrypted-versus-plain-copy costs; phone memory, latency and battery remain unmeasured. See [performance and longevity](../implementation/performance-and-longevity.md).

| Metric | Provisional target |
| --- | --- |
| Native delivered size | <=40MiB per-device target for core app;report optional OCR/language payload and complete installed size separately;revisit with evidence |
| Warm list/search | p95<=300ms after unlock for1,000 items;search p95<=100ms after final keystroke |
| Cached verified5MiB PDF first page | p95<=1s after Open;does not promise remote download time |
| Cold native locked/list start | p95<=2s excluding user/OS authentication;report full unlock-to-use separately |
| Motion/input | Immediate next-available-frame press state;target60fps at60Hz;report >16.7ms and>33.3ms distributions,with<1%>33.3ms on fixed trace |
| KDF | Argon2id0.5–1.5s target on admitted low-end reference without weakening fixed memory/parameters silently |
| Durable local5MiB import | p95<=2s excluding picker,source decode/OCR and thumbnail generation;also report complete task time |
| Later web(T13) | <=500KiB compressed JS subbudget,<=1MiB all eager assets;lazy crypto<=1.5MiB target;all renderer/OCR/fonts/worker/cold journeys counted |

All22 requirements trace through task ownership in backlog and concrete boundary cases;[validation](../implementation/validation.md) owns procedures/evidence. Generated counts and forecast are checked,not product conformance. No real identifier/card/QR is used in samples.
