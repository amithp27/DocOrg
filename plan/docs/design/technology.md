# Stack selection and dependency admission

Scope: [Android/iOS first with browser-compatible core](../planning/platform-scope.md). Full browser vault behavior below is deferred T13; portable core/codec browser proof and support/account website remain current.
Revised 16 October 2026 for the identity/travel wallet. **D01/D03 preferences are reopened; no stack/suite is admitted.** Research found real missing APIs in an obvious RN sodium package and concrete alternatives. Do not keep calling its gaps unknown until installation. No dependency/install/build/benchmark has occurred. Mac is the development host; OSS implementation plus approved platform/login/user-cloud exceptions remains mandatory.

## Fair shortlist for this vault

| Candidate | Source-backed advantages | Specific costs and failure gate | Position |
| --- | --- | --- | --- |
| Expo/RN/RN Web/TypeScript + bounded Expo AES-GCM | Existing native/web AES byte/AAD/key import-export route; DOM-oriented web path; shared TS/domain, binary file APIs | Separate Argon2id/root KDF and memory/copy/thread proof; whole-message <=25 MiB; multi-file share and isolated native PDF bridge still needed | Close native/browser-core challenger, no automatic selection |
| Expo + narrow native sodium bridge + WASM | Mature streaming primitive and bounded content buffers | Must own off-thread KDF/stream/key/state/IO/cancel/provenance; inspected serenity-kit wrapper is not a complete drop-in | Streaming challenger if budget/requirements justify owned module |
| Flutter + sodium + pdfx | Documented native+JS crypto API coverage, native isolation API, pdfx uses intended platform PDF engines/PDF.js | Web compute runs on main thread; need actual worker/asset path; viewer semantics/startup web artifacts; native PDF isolation remains | First native-first proof candidate; browser-compatible core is mandatory |
| React DOM + Capacitor | One DOM UI, conventional browser worker/PDF.js route, multi-file native Share plugin | Chunk filesystem API still uses base64 native boundary; secure native keys/binary pipeline and viewer boundaries need plugins or WebView acceptance | Credible web-first challenger, not proven simpler native security |
| SwiftUI + Compose + React web | Direct platform scheduling/renderer/file/share control | Three presentation/accessibility/release stacks and shared byte-format discipline | Escalation if adapter ownership dominates, not default |

Given the confirmed native-first release, Flutter/sodium/OS PDF is the provisional first proof candidate; Expo remains the close challenger. No option is selected by popularity, AI familiarity or a benchmark from another app. [Crypto review](../research/2026-10-15/crypto-review.md) and [platform review](../research/2026-10-15/platform-review.md) contain dated primary source links, tag/main distinctions and retrieval limits. Flutter's package advantage is real source evidence; its performance advantage is not established. Next.js, a proprietary BaaS and paid PDF SDK are not a meaningful single combined challenger: Next/React is OSS and remains possible, while unnecessary SSR/proprietary services do not solve this private local-vault workflow.

## Specific package evidence that changes the plan

- `serenity-kit/react-native-libsodium` v1.7.0: native secretstream absent, synchronous JSI pwhash, binary-AAD overload mismatch, and vendored binary archive/provenance work. Reject unchanged for the original streaming contract. Existing web API names do not establish native parity.
- `expo-crypto`: AES-GCM is a concrete native/web candidate with binary AAD/key serialization. Latest inspected main metadata is not a stable pin; review typed-array/bounds fixes and independent vectors. No documented streaming or Argon2id. AES is not universally weaker/stronger than XChaCha.
- `react-native-pdf`: PDFium/blob-util path, not evidence for the proposed small isolated Android OS renderer. Review exact binaries/patch ownership or use an owned OS-renderer module; do not enable URL downloads/trust-all-certificates defaults.
- Expo Sharing takes one outgoing URI, while v1 promises up to ten images. Compare audited react-native-share/narrow OS module versus Flutter share_plus. Direct browser File-based sharing remains separate.
- Expo Metro worker support is documented alpha; prove exported production worker/WASM/PDF assets/CSP. A reproducibly built same-origin worker asset or separate web entry/bundler can be a bounded fallback; neither changes the shared format/domain by itself.
- Flutter sodium supports native and JS primitives, but `compute()`/native isolate helpers do not supply a browser Worker. `pdfx` is closer to OS renderer choice; `pdfrx` defaults to PDFium/WASM with a larger engine/patch surface, not a free universal simplification.
- Picker defaults can create plaintext cache/native copies and web base64 strings. Runtime policy must include them; exact-source source memory is not established by a public API signature.

These are admission findings about inspected sources, not full vulnerability audits or proof packages are malicious. Actual stable published versions, native archives, transitives and licences remain a freeze task.

## Candidate inventory by responsibility

| Responsibility | Candidate software | Admission boundary |
| --- | --- | --- |
| Shared UI/domain | TypeScript/React/Expo/RN/RN Web/Router or Dart/Flutter | One chosen product client foundation; strict pure domain, platform adapters, actual a11y/native controls |
| Crypto | Upstream libsodium/native+WASM, or Expo AES plus admitted Argon2id/KDF | One reviewed v1 suite/encoding, binary context parity, off-critical-thread jobs, independent vectors/provenance |
| Persistence | Expo SQLite/private files or admitted Flutter native SQLite/files; browser IndexedDB | Encrypted metadata, effective durability/backup rules; no needless SQLCipher just to store encrypted records |
| Rendering/conversion | PDF.js web; isolated Android PdfRenderer and iOS platform renderer; pdfx/owned bridge candidates | Parser engine/containment explicit; local verified bytes only; image-only PDF creation need not parse/rewrite arbitrary PDFs |
| Sharing | Native multi-file module; browser Web Share File/download | Result/lease/alias/grant semantics in runtime authority; no proprietary social/PDF SDK |
| Account/API | Supported Node LTS/Fastify/TypeBox/OpenAPI, PostgreSQL/Drizzle/pg, maintained openid-client candidate | RP toolkit != complete session/account system; server holds no vault keys; one small modular deployment |
| Billing | Expo Module/openiap or admitted RN bridge; Flutter official in_app_purchase alternative; OSS Apple server library candidate | Exact moved repositories/SDK licences verified; store protocols within allowed platform exception, no RevenueCat requirement |
| Testing | Compatible Jest/Expo tools and Playwright, or Flutter test/integration tooling; focused pure-model framework | Minimize duplicate frameworks; physical and web a11y/performance evidence separate |
| Operations | Git, npm/Flutter tools, lint/format, Syft/OSV-Scanner/Gitleaks, Caddy/PostgreSQL backups/restic/Podman on Linux | Exact licence/transitive/binary audit; no mandatory hosted build/auth/monitor/PM service |

Do not introduce Redis, object store, Kubernetes, push, cloud AI/OCR, search service or queue server for v1. Durable SQL billing/deletion jobs suffice at commercial integration. Source-code/product licence remains a business decision; OSS dependencies do not authorize publishing the product repository. Free/source-available is not automatically OSI-compatible.

## Local Mac and toolchain constraints

Current host (9 November 2026): M1 Pro/16 GB/arm64/macOS 14.5; about 186 GiB available. Full Xcode 15.4 exists but CLT remains selected globally. Flutter/Android SDK not found in checked locations; Node/npm and Java 8 exist, Homebrew exists off PATH. User forbids macOS upgrade. Test existing Xcode before considering host-compatible Xcode 16.2. Current store upload tooling cannot run on this macOS; distribution remains an explicit unresolved gate. Use one simulator lane initially. [Readiness review](../implementation/readiness-2026-11-09.md) owns exact candidate versions, source links and limits; old dated host reports are historical.

Local feasibility builds are candidates on this Mac; current App Store release builds need a separately resolved tooling path. No EAS/cloud-CI/Docker Desktop/paid PDF SDK required. Prefer direct local Node/PostgreSQL or Podman machine when needed. Keep owned native modules outside generated directories; current Expo prebuild cleanup semantics require reviewed generation and reproducible native module/config ownership. New Architecture (Expo55+) means an old legacy-only wrapper is not a durable escape hatch. Native `.so` libraries require Android16 KiB-page ELF/ZIP/runtime compatibility; a new NDK does not repair an old binary.

## T00 decision experiment and stop rules

1. Inventory/admit local tools and exact candidate sources/licences. Record RAM/tool support; no API account or real file needed.
2. Compare smallest **vertical operations**, not full competing apps: binary AAD/key import/offset/empty/corrupt vectors; pwhash off critical thread; 25 MiB encrypt/decrypt and memory; private verified PDF first page; browser-core byte/format smoke; multiple native prepared-file handoff feasibility. Full browser worker/storage/UX proof is T13. Include complete cold unlock/first-PDF bytes and native delivered-size observations when available.
3. Source-proven missing APIs do not get another open-ended installation attempt. Budget owned bridge work explicitly or compare Flutter. Stop at packet budget and reforecast, not broad dependency/architecture churn.
4. Freeze client/suite from written gate results before feature construction/format lock: no weakening KDF/auth/context/cleanup to hit performance. T00 can establish Mac compile/simulator feasibility; physical security/low-memory/share/a11y acceptance remains required before release.
5. Pin exact stable package/core/WASM/native/tool versions, integrity, build flags/ABI/16KiB alignment, notices/SBOM/advisories and update owner. Do not confuse mutable main version with installed stable artifacts.

Provisional size/latency targets are in requirements; memory/lifecycle is in runtime boundaries. A failed target must change measured implementation/scope/choice openly, not be hidden by excluding required assets. [Setup](../implementation/prototype-setup.md) is the execution checklist. No research-only recommendation is an approved release decision.

## Identity/travel scope: new admission consequences

The client must handle typed front/back/PDF assets,encrypted accepted fields and private profile,trip links/device overlays,source-bound safe raster derivatives,reveal/copy leases and bounded bulk mail. Flutter remains the first native proof candidate,Expo challenger;neither gains automatic admission from the new scope. No separate cloud document/OCR service or broad new infrastructure is justified.

| Responsibility | Concrete source findings / choice | Required proof |
| --- | --- | --- |
| Manual fields/templates | Pure Dart/domain types + encrypted metadata;works without OCR | Leading zeros,Unicode/date precision,stale provenance,review/copy and browser-compatible fixtures |
| Optional local OCR | Upstream Tesseract/Leptonica and local models are OSS candidates;native bindings/build ownership plus browser Tesseract.js later | Exact engine/model/licence/native ABI/accuracy/languages/thread/memory;no network model scripts on vault origin |
| Obvious Flutter OCR wrappers | tesseract_ocr defaults to Apple Vision on iOS;common Tesseract wrappers depend on archived SwiftyTesseract or downloaded XCFrameworks;web examples use third-party script URLs | Reject unchanged as an OSS/local/source-audited shortcut. Own/admit maintained source-based adapter or keep manual fallback |
| Camera/crop/MRZ/QR | OSS camera/OpenCV/zxing/MRZ candidates require exact source/models/API/format/coordinate review | Simple capture isn't issuer verification,all-sensitive-field recognition or free full scanner scope;no chip/NFC/eKYC integration |
| Masked preview/share | Bounded native OS renderer+owned flattened raster/output encoding;shared pure geometry policy | Exact source/page/rotation/crop transform,strip hidden text/metadata,QR/MRZ masks,output verification,no original-under-blur |
| Secure actions/clipboard | Narrow local presence/capture/clipboard native adapter | Actual auth-bound key read;platform sensitive/local-only/expiry flags,late callbacks,detected capture and best-effort limits;no screenshot-proof claim |
| Native mail | Narrow attachment-capable composer/SEND_MULTIPLE or admitted controlled OSS bridge | Recipient review,capability detection,MIME limits,cache aliases,slow reads,result truth. Reject silent mailto fallback and unreviewed3day retention defaults |

The inspected screen-protection wrapper also exposes podspec/source/bundled-XCFramework provenance discrepancies. Prefer supported Android FLAG_SECURE and explicit iOS scene/background/capture policy over a screenshot-proof plugin promise. Generic Flutter clipboard/app-biometric dialogs don't prove the required native flags/auth-bound operations. OCR and mail source evidence is in[platform review](../research/2026-10-16/platform-ocr-ui.md) and[mail review](../research/2026-10-16/profile-bulk-email-review.md),accessed 2026-10-16;mutable package pages/changelogs disagree on versions. No exact stable pins/compatibility/runtime outcome is invented.

T14 closes a bounded optional extraction admission/decision with manual fallback;T16 closes private profile/bulk mail. T00 must prove private render/crypto/source/clipboard/mail feasibility before broad feature construction,not build all services. All data/format contracts remain portable for T13;browser production OCR/worker/memory/UI is deferred. Existing Mac software guide remains staged;native OCR build tools/models are conditional dependencies,not host installs by habit.
