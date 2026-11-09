# macOS setup and prototype admission checklist

**Current update — 9 November 2026:** [Readiness review](readiness-2026-11-09.md) and [project log](../../../PROJECT_LOG.md) supersede older host/first-milestone assumptions below. Local-only first; no macOS upgrade; retain the full commercial roadmap without treating its forecast/dependencies as the local milestone schedule. No application task accepted. Shared Android/iOS/web core and early browser interoperability remain required.

Revised 16 October 2026. Current authorization is research/documentation, fictional design samples and bounded models, not installs/scaffolding or product construction. No DocWallet app build or dependency installation has run. The stack/suite remains unadmitted, so this guide has common steps and candidate branches; an Expo recipe is not a requirement for the first Flutter proof candidate.

## Observed host and unknowns

Current read-only inventory (9 November 2026): M1 Pro, 10 cores, 16 GB RAM, arm64, macOS 14.5 (23F79), about 186 GiB available. Full Xcode 15.4 is installed and responds using per-command DEVELOPER_DIR, while CLT remains globally selected. Node/npm and Java8 exist; Homebrew exists off PATH. Flutter/Dart/Android Studio/SDK/CocoaPods were not found at checked locations. No simulator/native build has run. User forbids macOS upgrade. [Readiness review](readiness-2026-11-09.md) owns candidate versions, current store-tool conflict and verification limits; [software guide](mac-software.md) owns staged setup. Historical October host observations do not describe this Mac.

Confirmed scope: [native first, browser-compatible code](../planning/platform-scope.md). Flutter is the provisional first native proof candidate; Expo is a close challenger. Full browser serving instructions below are for later T13 or tiny core-compatibility fixtures, not a full browser-wallet launch dependency.

Current product is the [identity/travel wallet](../planning/product-scope.md): manual fields/front-back sources, concealed actions, trip links, private profile and reviewed bulk ID/email handoff. No-login local first use and reference-only payment cards are confirmed. T14 owns optional local OSS OCR/capture admission and manual fallback; full payment PAN/images are deferred T15. R01–R22 span 17 tasks (15 planned/two deferred); [backlog](backlog.json) owns numeric scope.

## Design samples need no toolchain install

The [offline HTML samples](../design/samples/README.md) use system fonts, original SVG/CSS, fictional in-memory values and mock actions. Existing Firefox can open them directly; a browser-render check does not require Flutter, Xcode, Android Studio, Node, an account or a native SDK. No file intake, OCR, clipboard, email, provider or encryption operation is admitted by opening the samples. Record actual browser checks separately; native acceptance remains unrun.

## Common checklist

- [ ] Read AGENTS/RESUME/status, product/data/privacy/profile-sharing authorities, technology/security/runtime/backup and [current scope research](../research/2026-10-16/README.md) plus the earlier stack reports. Inspect Git/owned files and authorization before changing tools.
- [ ] Record CPU/OS/RAM/free disk, existing full Xcode/CLT, Android SDK/JDK/emulator availability and supported current tool versions. Do not require another development computer/hosted runner; device beta access is separate.
- [ ] Compare exact source API coverage and decide bounded experiment scope; incomplete RN sodium wrapper is not a troubleshooting/install task. Admit only dependencies of this proof slice, not every future app package.
- [ ] For iOS install/use a supported full Xcode+simulator/CLT; for Android use admitted SDK/emulator/JDK/Gradle/NDK set. These are explicit platform-tool exceptions. Check memory before emulator use; sequential lanes cannot prove insufficient RAM adequate.
- [ ] Download verified architecture-matched supported tools from official sources/existing trusted manager; record exact versions/digests/licences/scripts/native artifacts. No blind remote shell installer or paid builder required.
- [ ] Scaffold in an empty staging directory, inspect generated files and merge deliberately without replacing docs/AGENTS/.git/history. No unpinned latest/ignored peer errors as a reproducibility recipe.
- [ ] Build the smallest chosen-candidate native/web proof using fiction only: binary crypto/AAD/key import+KDF scheduling/memory, private verified PDF first page, native multi-file handoff and a minimal browser-core compile/format-vector smoke. Full web worker/storage/UX is T13. Choose one v1 suite; do not assume streaming if evaluating whole-message AES.
- [ ] Inspect native/wasm/core versions, provenance, mutable-main vs published stable metadata, `.so`16KiB ELF/ZIP alignment and runtime compatibility. Owned modules/config must survive native regeneration reproducibly.
- [ ] Inventory new camera/image/clipboard/user-presence/capture/mail bridge responsibilities without installing them all. Generic Flutter Clipboard/local_auth and an OSS wrapper badge do not establish sensitive flags, auth-bound key reads, redacted output or attachment capability. Keep typed fields/geometry/trip/profile/batch rules portable.
- [ ] Record each failed/unrun gate and stop at packet budget. Reforecast/compare another candidate instead of weakening encryption, changing scope silently or generating all screens.
- [ ] T00 closes compile/simulator feasibility only; physical Android/iOS crypto/biometric/memory/share/accessibility and minimum/current OS acceptance remain release gates. No phone purchase/account implied.

## Candidate-specific branches

| Branch | Tool/configuration contract | T00 native/core proof | Later T13 browser proof |
| --- | --- | --- | --- |
| Expo/RN/RN Web | Supported Node LTS/npm, compatible stable Expo/React/RN/TypeScript; local CLI/Metro, strict portable TS | Exact lockfile/scripts, Android/iOS New Architecture builds, native suite/KDF/PDF/multi-file feasibility, browser core/vector smoke | Exported web worker/CSP/assets, browser UI/storage/viewer/a11y and performance |
| Flutter + sodium/pdfx | Supported stable Flutter/Dart SDK/packages, pub lockfile; local native builds and portable browser fixture target | Native/JS core API/byte parity, native KDF scheduling/private PDF/multi-file feasibility, browser core/vector smoke | Real browser worker (compute is not one), pinned PDF.js, web renderer/startup/a11y, storage and production CSP/assets |
| React DOM + Capacitor challenger | Admitted Node/package/bundler/Capacitor set plus native plugins | Chunk/base64 bounds, native secret/lifecycle policy, deliberate WebView/native parser choice, native multi-file share and core browser vectors | Standalone browser vault, storage/worker/CSP/share/a11y/performance |
| Separate native escalation | Supported Swift/Kotlin, canonical format and browser fixture toolchain | Two native pipelines and portable browser vectors; costs justified by concrete failed shared-adapter proofs | Third UI/release pipeline and full browser adapters |

Node is needed for the proposed account API at T05 even if the client is Flutter; Node/TypeScript/Metro/npm are not blanket Flutter-client prerequisites. PostgreSQL/API run directly on the Mac or via admitted Podman machine at T05, not for the first local UI. Docker Desktop/EAS/hosted auth/PDF SDK/CI are not required. Exact package/API pins must come from supported published source/metadata at execution time.

## Configuration and data contract

Use one chosen client foundation with pure domain, versioned vault-format and platform adapters. Expo branch uses reviewed Expo/Router defaults and explicitly chosen static web output/native modules; Flutter uses its supported generated project and portable browser fixture target (production worker bootstrap is T13); no copying Babel/Metro configuration into Dart. Every app version names its supported format/suite; no default-algorithm or unsupported downgrade. Use system/licensed local assets and fictional documents only. Public OAuth client IDs are not secrets; server tokens/signing/key material never enter client bundles/repository.

No account/API/cloud env needed for local proof. At T05 keep server-only credentials in ignored local config, env.example dummy values only and an explicit public-client config list. Ignore downloads/cache/build/test output/vaults/exports/kits/signing material/checkpoints. Verify generated native backup exclusions and platform auth strings; private storage does not automatically mean no OS backup. Do not infer encryption-export exemption from a SecureStore example when the app also ships document cryptography.

## Serving and local execution

Normal web development binds loopback on one recorded port using the chosen local tool's supported flags (Expo branch equivalent: expo start --web --localhost --port 8081, actual syntax verified from pinned help). At T13, exported browser-vault preview must prove direct-route refresh, worker paths, CSP, artifact splits and no hidden third-party assets. The current core smoke is not a browser-vault preview. Flutter/other branch uses its supported local serve/build equivalent, not invented Expo scripts. Do not kill unrelated port owners or silently switch ports in recorded tests.

Phone browser on trusted LAN is a deliberate separate lane when a phone is available. Arbitrary LAN HTTP is not equivalent to secure localhost; use tested trusted HTTPS where Web Share/storage/crypto APIs require it. No public tunnel/router forwarding needed. Stop owned servers/return loopback after testing. Native custom modules require local development/native builds, not Expo Go. No real provider transaction, signing purchase or store account is needed for documentation readiness.

## T00 exit evidence

Proof-slice tool/dependency manifest with exact source/integrity/licence/native/WASM provenance; minimal chosen-candidate Android/iOS builds and separate browser-core fixture compilation; independent small crypto/context vectors and off-critical-thread KDF/IO/memory evidence; bounded verified PDF/share/cleanup feasibility; native cold journey totals and browser-core compatibility; full browser worker/CSP/assets admission deferred to T13; written stack/suite choice or explicit failure/reforecast. Versioned byte codec closes later in T02. Full shipped SBOM/security/device/commercial gate remains T10/T11. No package/build has passed by writing this guide.

## Later optional adapters are separate packets

T14 first evaluates one source side/language with pinned engine, model, codecs and source-build provenance. The obvious Tesseract wrappers' archived iOS dependency, proprietary Vision defaults, bundled AAR/XCFramework and CDN recipes need explicit resolution; no silent ML Kit/Vision/PDF SDK exception. C/C++/model tooling is installed only for an admitted proof. Physical error/correction, memory/cancel and geometry evidence is required; manual fields and whole-source concealment remain functional if extraction fails admission.

T16 separately admits encrypted profile and reviewed ID batches: attachment-capable composer/Android handoff, per-target capability, source/plan/selection freeze, <=10 actual attachments and <=6 MiB raw email bytes, recipient review and controlled plaintext aliases/leases. No SMTP service, mailto substitution, contacts permission or actual email is needed for a design sample. Existing Xcode/Android build tools can support these native proofs when authorized; no proprietary email service is implied.

Primary references/access2026-10-15: [Node support](https://nodejs.org/en/about/previous-releases), [Expo CLI](https://docs.expo.dev/more/expo-cli/), [Expo native modules](https://docs.expo.dev/workflow/customizing/), [Flutter concurrency](https://docs.flutter.dev/perf/isolates), [Xcode compatibility](https://developer.apple.com/xcode/system-requirements), [Android setup](https://developer.android.com/studio/install). Reports contain source-specific API evidence and retrieval limits.
