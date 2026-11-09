# Platform scope and browser-compatible code

**9 November 2026 sequencing/compatibility update:** first milestone is local-only; accounts/Drive/commercial requirements remain in the longer-term roadmap. No macOS upgrade is allowed. Support intent is 2015-era phones on updated OS versions, subject to measured framework/plugin/device floors. Code must be as platform agnostic as possible across Android/iOS/web, with shared domain/format/workflows and narrow adapters; early browser compatibility is mandatory. See [readiness review](../implementation/readiness-2026-11-09.md). Original full-roadmap acceptance/estimates below do not define the smaller local milestone schedule.

Confirmed 15 October 2026: **Android and iOS first. Browser vault is secondary and deferred. Code must remain browser-compatible.** This supersedes the original simultaneous three-product launch plan; it does not cancel the browser product permanently. This document owns platform sequencing and portable-code acceptance.

## Current release

Two native mobile applications, local encrypted wallet, optional encrypted Drive integration, login, native preview/conversion/share, complete backup/recovery and commercial/store readiness. A simple support/privacy/terms/account-deletion website is required where the account/store policy requires it; it is not a decrypting browser wallet. Development/builds run on the existing Mac, physical Android/iPhone access is required before release.

Full browser-vault screens/navigation, browser persistence/durability, browser vault login sessions, web preview/export/share/PWA/service worker and browser end-user performance/a11y acceptance are **T13 deferred/unestimated**, not hidden native launch dependencies. Account-support website authentication/deletion still has normal web security requirements at T05/T09. Future web threat/browser-eviction findings remain documented to avoid locking in incompatible code.

## Browser-compatible foundation required now (R13)

- Pure domain rules/data types/revision reduction/backup inventory and versioned codec have no OS/filesystem/SQLite/Keychain/UI/provider-client imports. In Dart avoid dart:io in portable packages; in TypeScript avoid native/Node-only globals such as Buffer/path in portable code.
- Use bounded byte inputs/outputs and platform interfaces for storage, crypto execution/key custody, identity UI, document rendering, picking, sharing and lifecycle. No provider file IDs or native absolute paths define authenticated portable identity.
- Native secrets/files/biometrics/PDF/OS share remain native adapters. They are not expected to run unchanged in browsers. Shared screens/tokens may be reused where supported; no 100% UI sharing guarantee.
- Chosen native suite must have a maintained documented browser implementation and identical key/AAD/encoding/purpose/KDF/container semantics. Browser typed-array/codec/core known-vector decode/roundtrip smoke is an **early T00/T02 gate**, using fictional fixtures and no real user vault.
- T03/T06 domain/model tests run on a browser-compatible core target as well as native VM/runtime where supported. No browser-worker performance/security claim follows from compilation; production web worker/storage/UX remain T13.
- CI/local verification records portable-core browser compilation and sample compatibility before accepting changes. A future web build must not require redesigning canonical records, root/recovery envelope or archive semantics.

Browser compatibility means tested portable core + viable future adapters, not secretly shipping a browser vault or making every native library universal. Never choose an unsupported/native-only cipher/serialization dependency that cannot decode the same portable bytes in a browser.

## Stack consequence

Provisional **first native proof candidate: Flutter/Dart + sodium + OS PDF adapter/pdfx**, because native-first scope weights its documented crypto/PDF bindings and UI/animation consistency more heavily. Expo/RN with current AES/KDF or narrow sodium bridge remains the close challenger, especially if TypeScript/DOM reuse makes the portable browser path materially simpler. No framework is admitted until native compile/byte/KDF/private-PDF feasibility and browser-core compatibility proofs pass. This is a reasoned source-based first experiment, not a measured benchmark or irreversible product implementation.

If either candidate cannot prove browser-compatible core without a native-only leak, reject/revise it before feature expansion. The later browser client may use a distinct presentation/adapter implementation while preserving the same domain/format contracts. Any such split needs an explicit cost/ownership decision; do not promise it is free.

Primary evidence checked 2026-10-15: Flutter supports a [web build target](https://docs.flutter.dev/platform-integration/web/building), and the sodium binding documents [VM/JS support](https://github.com/Skycoder42/libsodium_dart_bindings). This supports testing a portable foundation; it does not prove our bytes or dependencies interoperate. [Flutter concurrency](https://docs.flutter.dev/perf/isolates) explicitly places web compute on the main thread, so native isolates do not satisfy the later browser-worker boundary. No toolchain/build was run.

16 October scope refinement: current native wallet now includes typed identity/travel items,trip links/device overlays,manual fields and optional on-device OCR decision,private profile and reviewed bulk ID mail handoff. R14–R22/T14/T16 are current;reference-only payment cards are confirmed and full card capture T15 is deferred/unestimated. These records,policy rules and fixtures must also remain portable;new native OCR/mail/capture adapters do not remove R13.
