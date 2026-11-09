# DocWallet: platform, package, UI and file-handling re-research

Research/review date: **2026-10-15**. All external links below were accessed on that date. Planning advice, not approved decisions, dependency admission, installation, runtime validation or an independent security audit. No repository files changed; no dependencies installed; no application built; no real documents used.

Read: repository AGENTS, README, RESUME, decision log, requirements, technology, UI, LLD, security, implementation entry/setup/roadmap/backlog/work packages/validation, operations/release and source register. The existing baseline correctly labels uncertainty, but repeatedly postpones several **already discoverable incompatibilities** to T00. Those incompatibilities should now shape the next comparison and forecast.

## Main recommendation

Keep Expo/RN as a candidate, **reopen the preference before freezing it**. Current primary evidence supports a serious Flutter `sodium` + `pdfx` challenger because it has broader documented native streaming coverage and uses the intended OS PDF engines. This is more than framework affinity. Flutter still needs a bespoke browser worker path and explicit web accessibility/startup proof. React DOM + Capacitor is a strong web UI challenger, but only reduces crypto/PDF adapters if the owner accepts WASM and PDF.js inside mobile WebViews; retaining native key/file/parser boundaries restores much of the bridge work.

Do not select three native presentation stacks yet. The expensive unknown is not whether one can draw an attractive file grid: it is secure binary processing, malicious-file isolation, plaintext lifecycle, accessible preview, and release integration on all three products.

## Prioritized findings and corrections

### P0. The obvious maintained RN sodium candidate does not implement the planned native streaming primitive

`serenity-kit/react-native-libsodium` advertises Expo dev-client support, New Architecture examples and MIT licensing, but explicitly describes a subset API. The native exports and C++ implementation inspected contain **no `crypto_secretstream`**; the web implementation reexports secretstream from libsodium.js. Thus the same package's web API does not establish native parity. Its C++ `crypto_pwhash` directly computes and returns inside a JSI host function: inference from the inspected code is that normal invocation blocks the invoking JS runtime for the KDF. Wrapping it in a JavaScript Promise does not move execution. [README](https://github.com/serenity-kit/react-native-libsodium), [native exports](https://raw.githubusercontent.com/serenity-kit/react-native-libsodium/main/src/lib.native.ts), [C++ implementation](https://raw.githubusercontent.com/serenity-kit/react-native-libsodium/main/cpp/react-native-libsodium.cpp), [web implementation](https://raw.githubusercontent.com/serenity-kit/react-native-libsodium/main/src/lib.ts).

The package manifest also unpacks a bundled native archive in `postinstall`; a JavaScript lockfile cannot establish how that binary was built. Its open-ended RN peer range is not tested support for the future Expo matrix. [Manifest](https://raw.githubusercontent.com/serenity-kit/react-native-libsodium/main/package.json).

**Required correction:** name this rejected-as-drop-in candidate now. T00 must compare (a) a separately maintained complete bridge, (b) a small owned Expo module invoking unmodified sodium off the UI/JS thread with opaque state/key handles and binary IO, and (c) Flutter's existing binding. Extending a wrapper is not implementing cryptographic primitives, but adds ownership, cancellation, memory, build and audit work. A UI animation worklet is not automatically an appropriate host for key handling/KDF work. Ask for no algorithm downgrade merely to fit an incomplete wrapper.

### P0. Metro browser worker support remains an alpha dependency of the proposed security boundary

Current Expo Metro documentation calls its web-worker support alpha, requires bundle splitting/Router or metro-runtime, and says workers each contain their own dependency copies. Native has no corresponding Worker API. Dynamic imports can also share dependencies into an initial web chunk; the splitting heuristic is not generally configurable. [Expo Metro](https://docs.expo.dev/versions/latest/config/metro/).

**Required correction:** prove the **exported production artifact**, same-origin worker paths, CSP, sumo load, PDF worker and cancellation before declaring web architecture frozen. An owned prebuilt worker in `public/` is a documented alternative, but needs a reproducible OSS asset build/integrity pipeline. A separate React DOM web entry with a mature worker bundler is another option if Metro plumbing dominates. Count duplicated workers/assets in transfer and memory budgets.

The libsodium.js maintainer reports approximately 290 KB standard / 375 KB sumo minified+gzip including WASM and JS fallback, and exposes password hashing through the fuller variant. This suggests the 1.5 MiB crypto target is **plausible**, not a known blocker. It does not prove Metro output size or cold KDF latency. [libsodium.js](https://github.com/jedisct1/libsodium.js). Test the admitted exact build with a restrictive CSP, including the needed WebAssembly execution permission, and avoid broad `unsafe-eval` as a troubleshooting shortcut. [CSP specification](https://w3c.github.io/webappsec-csp/).

### P0. The easy RN PDF package does not implement the documented Android platform-renderer architecture

`react-native-pdf` is a plausible MIT viewer with Fabric work, but requires `react-native-blob-util` and uses a PDFium-related Android dependency, including a recorded PDFium downgrade. Expo support is via a custom build/out-of-tree config plugin. The README mixes current guidance with obsolete Expo/native-linking answers; some convenience defaults include trusting all certificates for fetched PDFs. It is not evidence for a small, isolated `android.graphics.pdf.PdfRenderer` bridge. Its changelog records cache/download races and native lifecycle crashes. [Repository/README/changelog](https://github.com/wonday/react-native-pdf).

**Required correction:** compare its exact binaries, parser provenance and lifecycle with an owned OS-renderer module. Pass only verified private local content to a renderer; do not adopt remote URL download/caching code or permissive network defaults. A general-purpose viewer can be useful, but is a separate architecture choice with size, patching and containment costs.

Android's platform renderer needs a **seekable** file descriptor and its constructor can be long running; official guidance recommends a separate isolated process with minimal permissions for untrusted PDFs. A parser background thread alone does not provide that containment. [PdfRenderer](https://developer.android.com/reference/android/graphics/pdf/PdfRenderer).

The planned whole-stream verification before preview and the seek requirement make private plaintext staging a real design requirement, not a rare fallback. Specify the isolated-service IPC/file-descriptor/bitmap lifecycle, kill/restart/cancel behavior and byte/pixel/time budgets. No current package inspection here establishes that all those properties are implemented. In-process iOS PDFKit remains a different trust boundary; do not claim identical isolation.

### P0. Picker defaults conflict with both plaintext-copy and binary-memory ambitions

Expo DocumentPicker defaults to copying native selections into cache; web `base64` defaults true. `size` is optional, and native immediate filesystem access can depend on the cache-copy option. [DocumentPicker](https://docs.expo.dev/versions/latest/sdk/document-picker/).

**Required correction:** explicitly disable web base64, enforce streaming length regardless of reported size, and admit an import quarantine policy covering picker-created plaintext before the app obtains control. Either use narrowly scoped native URI/file access or inventory every cache copy, protect it, journal it and sweep interrupted imports. A statement that rejected files leave no app plaintext copies must cover picker caches and provider downloads, not only our own export directory. Copies in the user's source app remain a distinct boundary.

Expo's FileHandle can read/write bounded byte arrays without whole-file base64; the cited readBytes/writeBytes return synchronously, so scheduling and throughput still require proof. [FileSystem](https://docs.expo.dev/versions/latest/sdk/filesystem/). This is a meaningful positive for Expo, but not proof that passing every chunk through JS/JSI avoids duplication or produces a responsive 25 MiB pipeline.

### P0. Multi-page sharing and truthful outcome reporting need an explicit adapter choice

The requirement permits up to ten selected page images per action. Expo `Sharing.shareAsync(url, options)` accepts **one URL** and returns `Promise<void>`; it does not supply the multi-file outgoing contract. Expo's web URI-sharing path also does not share local `File` objects; its upload-a-URI advice conflicts with DocWallet's no-plaintext-upload boundary. Use an owned web `navigator.canShare({files})`/`navigator.share({files})` path. [Expo Sharing](https://docs.expo.dev/versions/latest/sdk/sharing/).

Possible native alternatives: `react-native-share` exposes multiple files with an Expo plugin and MIT source; a narrow module can use ACTION_SEND_MULTIPLE / multiple UIActivity items. Generic OS sharing needs neither social SDKs nor copied demo package-query lists. The RN share README's base64 option adds external storage permission, which this app must not copy. [RN share repository](https://github.com/react-native-share/react-native-share), [Share.open](https://react-native-share.github.io/react-native-share/docs/share-open).

The current Expo Android source resolves after an activity result without establishing delivery/cancel; the iOS source resolves unconditionally on dismissal. Neither means the receiving app finished consuming a file. UI must say “share sheet closed”/neutral completion rather than “sent”. Source is mutable `main`, not an admitted release. [Android implementation](https://raw.githubusercontent.com/expo/expo/main/packages/expo-sharing/android/src/main/java/expo/modules/sharing/SharingModule.kt), [iOS implementation](https://raw.githubusercontent.com/expo/expo/main/packages/expo-sharing/ios/SharingModule.swift).

**Required correction:** change the directional `ShareOutcome` to express `dismissed/handedOff/unknown/failed`, with platform evidence rather than invented success. Define how ten outputs are handed off; a ZIP or combined PDF is a product change, not an implicit fix. Web Share requires a secure context, a fresh activation and supported data; successful resolution is not proof of recipient delivery. The existing Prepare → Share second gesture is sound. [Web Share standard](https://www.w3.org/TR/web-share/).

### P1. Cleanup must inventory framework-created aliases and distinguish handoff from completion

Current Expo iOS sharing source can create a hard link or copy in its own `expo-sharing-tmp` staging area when declared type/extension differ. Cleanup happens through later calls or initialization. Removing only the application's original ExportLease path may leave that alias/copy. This finding is source-derived, not a claim about the future selected version. [iOS implementation](https://raw.githubusercontent.com/expo/expo/main/packages/expo-sharing/ios/SharingModule.swift).

The existing baseline correctly says OS suspension may defer cleanup and already exempts an active recipient from instant erase. Keep that distinction. Add preview, import, conversion and library-owned caches to the plaintext inventory; restrict FileProvider to a dedicated export subtree; use read-only scoped grants. Do not immediately unlink because a JS Promise resolved. Android's documented permission lifetime and recipient behavior are different from app-owned file lifetime. [Android secure file sharing](https://developer.android.com/training/secure-file-sharing/share-file).

Test slow recipients, cancel after choosing a target, app background/lock during handoff, terminated process, relaunch sweep, recipient opening an already-issued URI, filename/type mismatch and a failed cleanup. A 15-minute target must be an eligible-foreground cleanup target, never a timer-backed deletion guarantee. Keep explicit export filenames readable for recipients while retaining opaque internal quarantine names.

### P1. Current input and memory limits do not prove safe decoding or acceptable UX

Own arithmetic: one 25-megapixel RGBA surface is 100,000,000 bytes (~95.4 MiB). One 12-megapixel surface is ~45.8 MiB. Two such export surfaces already consume ~91.6 MiB before encoded output, source buffers, PDF operator lists, worker heaps and native textures. The proposed <=100 MiB *extra* working memory target is therefore ambitious even with serial pages. Compressed input size/page count limits cannot bound decompressed parser cost.

PDF.js exposes `maxImageSize`, `canvasMaxAreaInBytes`, `stopAtErrors`, XFA and auxiliary asset/worker-fetch settings. Defaults do not equal DocWallet limits; a generic canvas resize option is not a universal heap cap. Current draft API does not list the old `isEvalSupported` option, so do not paste historical mitigation flags into an unverified new release. [PDF.js API](https://mozilla.github.io/pdf.js/api/draft/module-pdfjsLib.html). Mozilla's 2024 arbitrary-JavaScript advisory illustrates why an embedded parser is within the unlocked-origin threat model; its fixed version is historical evidence, **not** an adequate current dependency floor. [Mozilla advisory](https://github.com/mozilla/pdf.js/security/advisories/GHSA-wgrm-67xf-hhpq).

**Required correction:** freeze per-job source/encoded output, decoded dimensions, aggregate live surfaces, CPU deadline and cancellation/termination semantics. Bound thumbnails too; resize during decode where the actual platform supports it. Separate parser memory from crypto/KDF memory and prohibit overlapping expensive jobs. Require original-byte preservation without declaring an original export “sanitized”; active content/EXIF can remain in originals. Converted visual exports can lose signatures, text and accessibility, as baseline already says.

### P1. Image-to-PDF is a maintenance and scope choice, not automatically a safe tiny dependency

`pdf-lib` releases page still presents v1.17.1 as latest; GitHub's rendered date lacked a year in this inspection, so this review does not invent a current release date. This is insufficient evidence of an actively patched parser/converter. [Releases](https://github.com/Hopding/pdf-lib/releases).

For image-only PDF creation, compare bounded platform PDF generation (iOS UIGraphicsPDFRenderer, Android PdfDocument through the already-needed module) and a small currently maintained OSS JS writer. Android documents page-at-a-time native generation and output-stream writing, while warning the class is not thread-safe. [Android PdfDocument](https://developer.android.com/reference/android/graphics/pdf/PdfDocument). Apple's renderer page was discoverable but returned thin JS-dependent content here, so its detailed memory/output semantics remain unverified. [Apple renderer](https://developer.apple.com/documentation/uikit/uigraphicspdfrenderer). Keep arbitrary imported PDF rewriting out of that path. Admission needs actual source/asset/transitive review, cancellation/memory proof and output metadata examination. An OSS repository name alone cannot close T07.

### P1. Accessibility has a viewer-specific gap; the proposed palette has a concrete small failure

Own WCAG relative-luminance calculation using repository colors: teal `#087F8C` against surface `#F7F8FA` is **4.466:1**, narrowly below 4.5:1 for normal-size text. White on teal is ~4.746:1; ink on surface ~15.031:1. Thus teal text links/small labels on the proposed surface need a darker token or separate proof. These are mathematical color checks, not UI testing. [WCAG 2.2](https://www.w3.org/TR/WCAG22/).

The existing app-shell a11y checklist does not decide what screen readers receive **inside a PDF**. Raster-only previews can hide existing searchable text and document structure. No OCR is in v1, so scanned source pages cannot become accessible text automatically. Decide the supported reading experience: readable page/status/zoom controls plus disclosed image-only content, or a text/tag layer where present. Validate tagged/text PDFs and scans separately, text selection/copy on lock, keyboard page navigation and VoiceOver/TalkBack. Do not claim WCAG-conformant documents merely because the wallet buttons are labelled.

## Framework comparison for this app

These are source-backed capabilities plus explicit engineering inferences, not benchmark rankings or approved switches.

| Candidate | What it actually reduces | What remains or gets worse | Provisional position |
| --- | --- | --- | --- |
| Expo/RN/RN Web | Shared TypeScript/domain and much screen composition; accessible DOM route; useful native byte filesystem and secure-store/SQLite families | Native secretstream/off-thread KDF missing in inspected obvious wrapper; intended isolated OS PDF bridge is not an admitted dependency; web Worker pipeline alpha; outgoing multi-file share separate | Retain only if a bounded native adapter proof plus exported web worker/CSP proof succeeds |
| Flutter + Dart sodium + pdfx | Documented secretstream/pwhash VM+JS binding; native isolation API; pdfx uses intended platform PDF engines and web PDF.js, reducing **two real package gaps** | Browser compute does not create a worker; web sodium asset loading must change; canvas/semantics layer; raster viewer a11y; source/toolchain migration; isolated Android PDF service still unproven | Strongest full-platform challenger; compare now, not only after building Expo app |
| Flutter + pdfrx | Rich viewer, maintained unified PDFium engine, manipulation and cache controls | Adds native PDFium and web PDFium WASM; Darwin native CoreGraphics alternative experimental; broader parser/assets surface | Compare only if viewer quality materially justifies weight and patch ownership |
| React DOM + Capacitor | One HTML/CSS/DOM interface across web and WebViews; conventional worker bundling; mature browser PDF.js integration; direct mobile multi-file sharing plugin | Native filesystem bridge uses base64 strings unless separately designed; secure key binding and binary IO/streaming need plugins; WebView worker/CSP/native lifecycle; native renderer still separate if required | Serious web/UI challenger, not an automatic secure-native simplification |
| SwiftUI + Compose + React web | Direct access to OS file/crypto execution, renderer containment and share APIs; fewer cross-framework wrapper failures | Three UIs, separate accessibility/performance and packaging pipelines; shared byte format remains mandatory; native sodium still compiled/distributed | Escalation only if cross-platform glue dominates; no speed or effort claim without evidence |

### Flutter candidate detail that changes the comparison

The current `sodium` repository documents VM+JS secretstream, XChaCha and password hashing coverage, secure-key disposal, native build hooks in v4 and `runIsolated`. Its web helper normally inserts a sodium script before application startup. That default violates the intended lazy worker-owned crypto shape and needs replacement. [Dart sodium](https://github.com/Skycoder42/libsodium_dart_bindings). Treat `sodium_libs`/older Flutter sodium package recipes as potentially superseded; use one admitted current package family rather than copying old integration advice. [sodium_libs](https://pub.dev/packages/sodium_libs).

Flutter's official documentation explicitly says web isolates are unsupported and `compute()` runs on the main thread on web. Therefore native `runIsolated` is not a cross-platform worker solution. [Flutter concurrency](https://docs.flutter.dev/perf/isolates). Flutter web creates an accessible DOM from its semantics tree; accessibility opt-in/default behavior needs explicit setup and testing, not assumptions from native widgets. [Flutter web accessibility](https://docs.flutter.dev/ui/accessibility/web-accessibility).

`pdfx` is MIT and has currently published updates. Its documentation identifies Android PdfRenderer, Darwin CGPDFPage and web PDF.js; it warns to close Android pages, and web render output is always PNG, so the requested JPEG/PNG export parity needs an additional conversion path. [pdfx API](https://pub.dev/documentation/pdfx/latest/), [version history](https://pub.dev/packages/pdfx/versions). Its native isolation, PDF.js asset pin and page semantics still need code inspection/runtime proof. More recent `pdfx_lite` is native-only and claims current-toolchain requirements; it does not solve the three-platform contract. [pdfx_lite](https://pub.dev/documentation/pdfx_lite/latest/).

`pdfrx` is MIT and defaults to bundled native PDFium; its optional smaller Darwin CoreGraphics path is explicitly experimental. [pdfrx](https://pub.dev/packages/pdfrx). Its changelog says PDFium WASM replaced PDF.js on web. [pdfrx changelog](https://pub.dev/packages/pdfrx/changelog). Do not describe this as a free size/security improvement over OS renderers. Rendering engine, worker, fonts and codecs count in startup/lazy transfers even if they are not JavaScript.

Flutter `share_plus` supports multiple files and web share/download fallback, but its own documentation warns generated data can create temporary cache files needing cleanup and targets can reject combinations. Pin its Java/Kotlin/Gradle constraints with the rest of the stack. [share_plus](https://pub.dev/packages/share_plus). `flutter_secure_storage` has distinct auth-required and graceful-degradation options; a convenience fallback must not silently bypass the intended auth-bound unwrap. [flutter_secure_storage](https://pub.dev/packages/flutter_secure_storage). Official `in_app_purchase` is a plausible OSS store bridge; no proprietary billing SaaS follows from choosing Flutter. [in_app_purchase](https://pub.dev/packages/in_app_purchase).

### Capacitor detail that changes the comparison

The current official filesystem plugin has native chunk reading, which corrects an outdated blanket claim that it can only read entire files. Native binary data still travels as strings/base64 through its documented API; write and append require base64. That avoids whole-file base64 only if the app explicitly bounds each chunk and the bridge has backpressure. [Capacitor filesystem](https://capacitorjs.com/docs/apis/filesystem).

The official Share plugin accepts multiple native file URLs and defaults Android file sharing to cache. Its web file-array route is not universal, so direct Web Share/File logic is still required. [Capacitor Share](https://capacitorjs.com/docs/apis/share). The official File Viewer opens native documents and is unavailable on web; an Android “no app to open this file” outcome shows it cannot be assumed to be the desired private in-app renderer. [File Viewer](https://capacitorjs.com/docs/apis/file-viewer).

Community SQLite is MIT but says it includes SQLCipher even for unencrypted native databases and uses sql.js/jeep-sqlite on web. For this app, that is extra complexity relative to a plaintext pointer DB plus encrypted records/IDB; do not pull it in merely to unify API names. [Capacitor SQLite](https://github.com/capacitor-community/sqlite). No maintained complete native sodium plugin was established by this review. WASM inside WebView could avoid one, but moves keys and KDF into that web runtime and does not supply platform-backed secrets, secure binary source access or app lifecycle semantics automatically. Custom plugins are supported, not zero-maintenance. [Plugin authoring](https://capacitorjs.com/docs/plugins/creating-plugins).

## Current framework/toolchain facts to add to setup

1. Expo SDK 55+ cannot disable the New Architecture. Current stable evidence inspected includes SDK57/RN0.86; do not treat SDK54 legacy compatibility as a durable fallback. [Expo architecture](https://docs.expo.dev/guides/new-architecture/).
2. SDK57's official changelog records specific patches fixing Hermes/Reanimated memory and development-startup regressions, `prebuild` now regenerating native directories by default, and conditional scene-lifecycle support for Xcode27. Reconcile generated native sources/owned modules before any prebuild; exact patch selection and SDK58 stability remain the future freeze task. [SDK57 changelog](https://expo.dev/changelog/sdk-57).
3. All candidate frameworks can build locally with Xcode/Android SDK; an EAS account is not inherent to native development. [Expo local build overview](https://docs.expo.dev/guides/local-app-overview/). Current Xcode matrix includes Xcode27 requiring macOS26.6+, while older Xcode16.4 support ends at macOS26.1.x. The recorded macOS26.7 host is plausibly compatible with newer Xcode, but not every old toolchain. This is OS-table compatibility, not installed-build proof. [Apple matrix](https://developer.apple.com/xcode/system-requirements).
4. Android's Mac guidance gives 8GB RAM for Studio alone, 16GB for Studio+emulator minimum and 32GB recommended. Existing RAM is unknown; sequential lanes help but cannot establish it meets the emulator minimum. Require a real inventory result; if insufficient, use a physical Android device, not an assumed hosted workaround. [Android setup](https://developer.android.com/studio/install).
5. Sodium/PDFium/RN/native libraries bring Android 16KB-page compatibility obligations. Verify **every shipped prebuilt `.so`**, ELF and APK/AAB ZIP alignment plus a 16KB runtime lane. New AGP/NDK alone does not repair old prebuilt binaries. [Android page-size guidance](https://developer.android.com/guide/practices/page-sizes).
6. Simulator builds do not prove real biometric/Keystore, hardware memory/thermal behavior, low-end scrolling or installed share targets. Retain existing physical-device release gates and reserve actual device access before committing to a ship date. Test supported minimum/current OS versions, not merely the easiest simulator.

## Billing bridge feasibility, without duplicating commercial policy research

There are plausible OSS Expo-native paths: `expo-iap` as an Expo Module or `react-native-iap` with Nitro Modules. Expo itself currently lists expo-iap alongside RevenueCat; its tutorial is not a requirement to use RevenueCat. [Expo IAP source guide](https://github.com/expo/expo/blob/main/docs/pages/guides/in-app-purchases.mdx).

The old hyochan RN IAP repo is archived **because development moved**, not because the package necessarily stopped. Current ownership/monorepo/licence/receipts/native library build must be audited at that destination. [Move notice](https://github.com/hyochan/react-native-iap), [Expo IAP monorepo](https://github.com/hyodotdev/openiap/tree/main/libraries/expo-iap). Prefer comparing the Expo Module before adding another native runtime/codegen family solely for IAP. No wrapper eliminates authoritative server validation, notification reconciliation, replay handling, restore, refund, account-linking and offline-entitlement work. Required proprietary store SDK/protocol terms must be recorded under the user's explicit exception policy, not called OSS because the wrapper is MIT.

## UI and recovery friction to resolve in planning

The inviting visual direction is reasonable but no design render or interaction evidence exists. Do not label “UI done” after tokens/screens are generated. Test two alternatives focused on **time to find and safely share**, including large text, long/non-Latin duplicate names and a list view at 1,000 records. Default grid versus list is a study question, not a fixed premium aesthetic.

Specific unresolved transitions to specify before implementation:

- System picker, biometric prompt, browser file chooser, OS share sheet, split screen and OAuth can all make an app inactive/hidden. The security baseline already distinguishes export handoff; add a platform lifecycle table so returning from a normal picker does not lose selection or force an endless reauth loop. Preserve only admissible encrypted drafts and explain when a provider URI must be reacquired.
- Web hidden-tab locking means switching to a password manager/recovery instructions can lock the vault. Test an actual mobile autofill/paste/kit-import flow; do not weaken keys merely to remove visible prompts. A kit saved through an OS flow must be verified after round-trip with clear retained encrypted state.
- First-use local continuation with unverified kit must expose the exact sole-copy risk without monopolizing the screen; cloud enablement remains blocked pending verified recovery as already specified.
- Define encrypted-backup completeness when some document bodies are cloud-only. Never show “backup complete” for an archive lacking required content; show fetch space/transfer/cancel and unsupported offline state.
- Give recovery errors useful categories without claiming wrong kit and corrupt ciphertext are always distinguishable. User must know whether retry/reacquire input/help is appropriate.
- Avoid a generic “Download” on native when the meaningful action is Save to Files / choose destination. Cancellation and unsupported-target recovery are successful navigation outcomes, not red failure banners.
- Distinguish empty vault, locked catalog, cloud inaccessible, remote object missing and corrupt local file. Similar-looking empty screens can make users think documents were lost.

These are proposed acceptance cases, not completed usability studies. Existing 5–8 participants can reveal severe problems, but its >=90% completion statistic must be reported by task/platform and include failed/cancelled attempts; an aggregate cannot hide a broken iOS export path.

## Forecast consequences and a bounded next comparison

T00 currently allocates 12–20 hours to host/tool installs, exact OSS/transitive/binary audit, minimal builds on three products, native/WASM streaming+KDF scheduling, CSP/worker size/memory, auth-bound key storage and both native PDF feasibility. On an unprepared Mac, with no admitted secretstream bridge and unproven isolated renderer, that is not a credible bound for all stated exits. T07's 32–56 hours also combines three viewers, format conversion, hostile-file safety, multi-file sharing and temporary-file inspection. This review supplies concrete reasons to revise those packages; it does **not** supply measured replacement estimates.

Use explicit decision packets and reforecast after each; do not hide new bridge construction in the 35% reserve:

| Packet | Evidence needed before proceeding | Failure decision |
| --- | --- | --- |
| Planning comparison (now) | Candidate/API coverage matrix; named unavailable primitives; renderer/isolation/asset/licence trade-offs; user journeys affected | Revise preferred stack/scope provisionally; do not install/build without construction authorization |
| Mac/toolchain admission | CPU/OS/RAM/tool paths; supported Xcode/SDK/JDK/NDK matrix; install source/digests/terms | Resolve local capacity or access dependency |
| Minimal candidate vertical proofs | Web unlock/list/worker under CSP; iOS+Android binary stream/KDF off critical thread; bounded PDF first page/cleanup; only fiction | Compare Expo owned module vs Flutter; allow separate web UI if browser adapter is blocker |
| Native module admission | Buildable source and binary provenance, interfaces/threads/cancellation/state disposal, required package/plugin licence and maintenance proof | Estimate owned module or select another maintained implementation |
| Product performance acceptance | All engine/fonts/worker/WASM transfer, full unlock-to-use latency, delivered mobile artifacts, pathological peak memory, real phone traces | Lower admitted dimensions/concurrency or revise budget with visible UX cost |

Measure **total initial bytes** as well as JavaScript. Excluding PDF/crypto must not exclude a framework renderer or eager fonts from the lightweight claim. Report cold and warm complete journeys, not just list time after KDF and libraries have already loaded. The budgets can remain provisional targets, but they cannot select a framework without comparable artifacts.

## Validation limits and remaining uncertainty

- This review performed read-only repository inspection, primary web/source inspection and a standalone relative-luminance calculation. No product test or dependency audit ran.
- Mutable `main`, latest docs and package listings may disagree; the release/lockfile freeze must reconcile exact packages, commit/tag, integrity, native archives, min OS, peer/tool versions, worker assets, licences, advisories and actual local builds.
- No promise is made that Flutter or Capacitor meets existing size/performance/security budgets. Their concrete package advantages justify a fair proof, not an immediate approved switch.
- No complete maintained RN native secretstream solution or prebuilt isolated Android PDF service was established. This is an evidence gap and owned-module risk, not proof that none exists.
- Official Flutter web renderer URL redirected to a thin general page in this inspection. No unsupported exact CanvasKit/skwasm transfer-size claim is made. Obtain actual release artifacts and the current renderer documentation at freeze.
- The attempted SDK58 stable changelog URL could not be retrieved. SDK57's inspected changelog is positive evidence about that release, not proof that it is the newest stable on this date. Recheck the current release index at freeze.
- Source-level releases/feature tables are not parser safety, phone behavior, security certification, store approval or an exhaustive vulnerability survey.
