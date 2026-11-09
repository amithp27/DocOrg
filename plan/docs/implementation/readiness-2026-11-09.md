# DocOrg readiness review — 9 November 2026

Current user direction: **local-only first; retain the larger roadmap; never upgrade this Mac's macOS; aim for 2015-era phones on updated OS versions; share code across Android/iOS/web as far as practical.** This note supersedes older host/first-milestone assumptions. [Project log](../../../PROJECT_LOG.md) owns current session actions and continuation; [decision log](../decisions/decision-log.md) preserves decisions. No app is built or dependency admitted by this review.

## What the plan means

The imported plan is a comprehensive identity/travel wallet proposal, not an existing encrypted app. It includes typed IDs/front-back/PDF sources, manual/reviewed fields, trips referencing canonical documents, concealed previews, deliberate reveal/copy/export, private profile, complete encrypted backup/recovery, optional local OCR, and later accounts/Drive/commercial work. Login and vault unlock have different purposes. Payment cards are references only; tax PAN is a separate identity type. Full browser UI and full payment-card capture remain later work.

The 61-document baseline includes current specifications, historical research, review ledgers and dated test claims. [Inventory](../reviews/2026-11-09-readiness-inventory.json) records paths, sizes, hashes and dispositions. Current authorities take precedence over preliminary dated proposals. This context/readiness review does not independently revalidate every historical link, competitor claim, archived bundle, rendered assertion or dependency source. Some large combined reads were truncated; core authorities were revisited. No claim of an exhaustive line-by-line audit or professional security review.

For the first usable local slice, implement create/unlock -> import PDF/JPEG/PNG -> encrypted durable save -> restart/unlock -> find/view -> deliberate original export -> complete backup/clean restore. Preserve typed identity/trip/profile extension points and shared format; add those workflows in bounded follow-on slices. Accounts, cloud, billing and a production backend do not block this slice. Manual fields work without OCR; secure redaction and bulk mail are later local packets with their existing gates, not mocked functionality represented as complete. Generic concealment is the safe fallback until reviewed real redaction exists.

The original backlog remains the **full programme** (17 parents, 15 planned, two deferred), with its existing forecast. It is not the estimate/dependency schedule for this smaller local milestone. Do not mark all local work complete without the original relevant requirements, or let the old T08 dependency on cloud prevent local-only acceptance. Before construction, derive a bounded local acceptance matrix from T00/T01/T02/T03/T04/T07 and R13; add T16/T14 as explicitly scoped subsequent local slices. Re-estimate after tool/crypto proof; no fabricated percentage saving.

## Actual Mac and tools

Read-only observations on 9 November; these replace the old 48 GiB/macOS 26.7 inventory for this repository.

| Component | Observed | Consequence |
| --- | --- | --- |
| Host | M1 Pro, 10 cores, 16 GB, arm64; macOS 14.5 build 23F79 | Keep this OS. Start with one emulator/simulator at a time |
| Free disk | About 186 GiB | Feasible initial headroom; recheck before SDK/runtime downloads |
| Xcode | 15.4, build 15F31d at `/Applications/Xcode.app` | Per-command DEVELOPER_DIR invocation succeeds; no app compile yet |
| Global developer directory | `/Library/Developer/CommandLineTools` | Full Xcode is installed but not globally selected; avoid changing other projects' selection |
| Flutter/Dart | Not on PATH/checked standard SDK directory | ARM64 Flutter SDK needed; Dart comes with it |
| Android Studio/SDK | Not in checked standard locations | Android toolchain needed; no device/emulator access established |
| Java | Zulu OpenJDK 8u352 | Does not meet proposed AGP's JDK 17 minimum; use a compatible bundled JBR/project-specific JDK |
| Node/npm | 22.12.0 / 10.9.0 | Not required for first Flutter local slice; not admitted as a current backend pin |
| Homebrew | Exists at `/opt/homebrew/bin/brew`, off PATH, owned by another local account | No need to install another copy or change its ownership; not invoked |
| Editor/browser | VS Code, Chrome, Firefox present | Reuse existing tools; no second editor/browser required now |
| Git/Python | Existing command-line tools; Python 3.9 stdlib checks work | No pip/npm install needed for plan verification |

Path absence is not a full-disk inventory. `sysctl` was denied in sandbox; filtered `system_profiler` supplied hardware facts without exposing serial numbers. `xcodebuild` gave sandbox cache/event-stream warnings but reported its version. Simulator runtimes, signing, physical-phone connections and build performance have not been tested.

## Proposed versions and install order

These are **specific feasibility candidates**, not a tested lockfile or instruction to install all dependencies. Use exact versions after inspecting artifacts; never install floating latest packages merely because documentation recommends them.

| Order | Component / proposed version | Admission / action |
| --- | --- | --- |
| 1 | Existing **Xcode 15.4**, iOS 17.5 SDK | Test existing installation first, with per-command DEVELOPER_DIR; check installed runtime before downloading one |
| 2 | **Flutter 3.47.9 ARM64**, bundled Dart | Official tagged release exists. Verify archive digest/provenance and exact bundled Dart patch before download/install; do not install standalone Dart |
| 3 | **Android Studio Rabbit 2, 2026.2.2 Patch 1 ARM64** | Official download candidate; inspect bundled JBR version and its Gradle compatibility, then pin observed patch |
| 4 | **Android SDK Platform 36**, **Build-Tools 36.0.0**, **NDK 28.2.13676358** | Candidate matches tagged Flutter/AGP source. SDK compile/target level differs from minimum supported phone OS |
| 5 | **Gradle 9.3.1**, **AGP 9.1.0**, **Kotlin plugin 2.4.0** | Values observed in Flutter 3.47.9 tagged templates. Use project wrapper, not global installs; validate generated configuration/native plugins before admitting it |
| 6 | JDK **17 minimum**; prefer compatible Studio bundled JBR | Exact bundled patch unverified. AGP 9.1 documentation gives JDK 17 minimum; existing Java 8 cannot be reused for this build |
| 7 | One **API 36 ARM64 emulator**; one compatible iOS simulator | Android emulator/platform-tools/CLI package revisions and runtime builds must be recorded at setup. Real devices still required |
| Conditional | **Xcode 16.2** + iOS 18.2 SDK/runtime | Apple lists macOS 14.5 compatibility. Only investigate if 15.4 cannot support the admitted slice; no macOS upgrade. Neither version meets current store upload requirement |
| Conditional | CocoaPods + separate Ruby/Bundler; CMake if selected build hook needs it | Inspect exact plugin/SwiftPM support first. No unverified tool versions prescribed; pin only what this proof requires |
| App proof candidates | **sodium 4.1.2+1**, upstream API **libsodium 1.0.22**; **pdfx 2.11.0** | Published metadata only. Inspect native build hooks, actual core source/digest, licences, SDK floors, browser assets and Xcode compatibility before installation |

Sources checked 9 November: [Flutter tagged release](https://github.com/flutter/flutter/releases/tag/3.47.9), [Flutter Android defaults](https://raw.githubusercontent.com/flutter/flutter/3.47.9/packages/flutter_tools/gradle/src/main/kotlin/FlutterExtension.kt), [Gradle/AGP/Kotlin defaults](https://raw.githubusercontent.com/flutter/flutter/3.47.9/packages/flutter_tools/lib/src/android/gradle_utils.dart), [Flutter Xcode checks](https://raw.githubusercontent.com/flutter/flutter/3.47.9/packages/flutter_tools/lib/src/macos/xcode.dart), [AGP compatibility](https://developer.android.com/build/releases/agp-9-1-0-release-notes), [Studio download](https://developer.android.com/studio), [Android host requirements](https://developer.android.com/studio/install), [sodium](https://pub.dev/packages/sodium), [pdfx](https://pub.dev/packages/pdfx). Candidate package pages expose different cached/search versions; the opened sodium page reports 4.1.2+1, not the older indexed 4.1.0+1. Actual selected artifacts must resolve this with metadata/integrity checks.

AGP's current 9.1 page describes patch 9.1.1 while Flutter's inspected template selects 9.1.0; record patch disposition rather than silently claiming they match. Flutter's Xcode validator accepts 15 and recommends 16 at this tag; that is a tool check, not proof every native package builds on Xcode 15.4. Exact Dart patch, download SHA256, JBR patch, CLI/emulator/platform-tools revisions, CMake/Ruby/CocoaPods choice and complete plugin pins remain unresolved. The official macOS manifest fetch returned HTTP 404 after an initially sandbox-denied request; do not invent checksums or copy third-party release numbers as verified facts.

Install only the proof slice after setup/construction is requested. No backend/PostgreSQL, Google/Apple login, Drive project, cloud runner, Docker, hosted auth, analytics or OCR engine is needed to begin. Do not change global Java/Xcode/Homebrew or shell settings without inspecting existing configuration.

## Device support and the fixed Mac constraint

User clarified old **hardware running updated OS**, not every historical OS. Current [Flutter deployment support](https://docs.flutter.dev/reference/supported-platforms) lists Android API 24+ (Android 7) and iOS 15+ for Flutter 3.47. These are candidate framework floors; plugins, codecs, architectures and memory can narrow the intersection. Every phone released in 2015 is not promised: some cannot update to the required OS. Obtain actual phone models/OS before freezing the support list. Unsupported/unpatched systems also retain OS risks that app encryption cannot repair.

Apple's [Xcode matrix](https://developer.apple.com/xcode/system-requirements/) lists Xcode 15.4 on Sonoma and Xcode 16.2 on macOS 14.5. Current [App Store requirements](https://developer.apple.com/news/upcoming-requirements/) require Xcode 26+ and iOS 26 SDK for uploads since 28 April 2026; those tools need a newer macOS. **Local prototype work and current App Store distribution are different gates.** Do not upgrade macOS, assume a new Mac, use hosted builds, or imply a local sideload is a store release. Distribution remains unresolved within this fixed-machine constraint. An alternative build/signing environment would require a future explicit user decision.

## Crypto decision and useful security layers

Implementation target: **one portable libsodium suite**, not repeated independent ciphers over every document. This selects algorithm direction now; exact byte format/library artifacts and production approval remain gated by T00/T02 and external review. No silent switch to AES on one platform.

| Purpose | Selected design target |
| --- | --- |
| Source document / encrypted derivative files | `crypto_secretstream_xchacha20poly1305`, fresh random 256-bit content key for every new payload origin |
| Private metadata, content-key protection and root-key envelopes | `crypto_aead_xchacha20poly1305_ietf`, 256-bit keys, fresh random 192-bit nonces; authenticated context binds vault/object/kind/version/purpose |
| Passphrase -> local wrapping key | Argon2id v1.3, explicit `ARGON2ID13`, random 16-byte salt, 32-byte output. Starting benchmark profile: 64 MiB, opslimit 3; record actual libsodium semantics/vectors rather than assume an arbitrary Argon2 library's settings are interchangeable |
| Purpose keys from random vault root | libsodium `crypto_kdf` (BLAKE2b based), 256-bit subkeys, fixed eight-byte contexts and exact integer key IDs; registry frozen in codec proof |
| Recovery | Independent random 256-bit recovery secret wraps the vault root; exact immutable envelope/kit pairing; whole-vault backup physically contains its dependencies |
| Device convenience unlock | Authentication-bound Keychain/Keystore adapter; OS-specific wrapping/custody separate from portable format, no unprotected fallback |

Sources: [secretstream](https://doc.libsodium.org/secret-key_cryptography/secretstream), [XChaCha AEAD](https://doc.libsodium.org/secret-key_cryptography/aead/chacha20-poly1305/xchacha20-poly1305_construction), [pwhash](https://doc.libsodium.org/password_hashing/default_phf), [purpose KDF](https://doc.libsodium.org/key_derivation), rechecked 9 November. Secretstream manages stream nonces/rekeying; application must require final-tag/whole-file completion and reject extra/missing/reordered frames. Random recovery/root keys do not need password stretching; Argon2id is for low-entropy passphrases. No passphrase normalization/trimming, fixed IV, timestamp RNG or homemade cipher/framing substitute.

Do **not** stack AES + XChaCha on each document as a blanket strength claim. Envelope encryption already separates document keys from vault authority and unlock factors; OS disk encryption, auth-bound device keys, sandboxing and later TLS add distinct protections. Extra ciphers do not fix an exposed unlocked key, weak password, plaintext cache, malicious update, lost recovery kit or recipient copy. Key wrapping is not '512-bit strength'. Streaming rekeying is not archival forward secrecy while root/content keys remain recoverable. Native/browser implementations must decode identical bytes; browser key memory is more exposed to malicious same-origin code, so platform agnostic does not mean identical threat models.

Security remains the product highlight through verifiable controls: encrypted names/fields/thumbs as well as sources; no keys in logs/backend; parser bounds; no unmasked original beneath a blur; authenticated complete reads; relock/late-callback invalidation; protected temp files/OS backup exclusions; crash-safe save; independent known vectors and no-network clean restore. Measure Argon2id on oldest supported devices without silently weakening it. External security review is required before real-user/production security claims. Never describe the product as unhackable.

## Platform agnostic code acceptance

Shared pure Dart packages own models, validation, source/revision semantics, portable codec, key-purpose/context rules, recovery inventory, trip policies and application workflows. No `dart:io`, Flutter widgets, SQLite, Keychain/Keystore or provider SDK imports in that core. Native and browser crypto adapters may use different bindings to the same primitives/bytes; no incompatible storage format. Storage, key custody/presence, lifecycle, PDF/image rendering, picker, clipboard and share/mail have typed interfaces and platform-specific implementations.

Before feature expansion: compile shared core to browser JavaScript, run representative domain tests in browser and native VM, and demonstrate native->browser->native encryption/decryption and recovery vectors. Keep browser crypto/WASM self-hosted and pinned; don't run the PDF plugin's suggested CDN installer on a vault origin. A web compile does not prove worker threading, durable browser storage or UI accessibility; those are explicit later web gates. Flutter native `compute`/isolate behavior is not a browser worker. Shared presentation is preferred where feasible; no 100% UI-sharing promise overrides native accessibility or secure OS integration.

## Gaps and next proof packet

| Priority / gap | Needed before proceeding |
| --- | --- |
| Immediate / dependency compatibility | Actual Flutter archive/Dart/integrity, Xcode 15.4 build, Android matrix, exact package/source/licence/native build admission |
| Immediate / device matrix | Actual Android/iPhone models and OS, minimum/current device lanes; plugin floors and low-memory/KDF measurements |
| Before real vault data / crypto format | Frozen suite/header/AAD/purpose/KDF/chunk rules, independent known vectors, corruption/truncation/swap tests, native/browser interoperability |
| Before reliable save / storage | Private ciphertext repository + encrypted metadata, atomic publication/journal, fsync/SQLite behavior, disk-full/crash recovery and OS backup exclusions |
| Before sole-copy reliance / recovery | Strong passphrase/recovery UX, exact kit/envelope pairing and clean offline restore from physical archive bytes; no support reset bypass |
| Before preview/share / plaintext boundary | Bounded hostile-file renderer, authenticated source, lifecycle/generation invalidation, alias/cache/grant cleanup on actual OS targets |
| Before redaction/OCR/mail | Existing T07/T14/T16 geometry/output/source/licence/clipboard/composer proofs. Preserve manual fields and whole-source concealment meanwhile |
| Before store release | Resolve build-host conflict without macOS upgrade; real-device evidence, external security assessment and relevant store/privacy/signing decisions |
| Continuity | Imported plan is untracked and root README deletion predates work. Choose reviewed commit/import and private off-device protection later; old archive refs are historical |

No unresolved commercial question blocks a fictional local proof. Actual device identities are still unknown. Recovery model is already proposed in the plan; usability must verify the user understands unrecoverable loss without keys/backup. Do not silently add server escrow.

## UI reference and verification

Treat the user's attached screenshot as color/style guidance: near-black navy, violet/purple accents, rounded cards, strong white headings and restrained borders. Proposed starting tokens (visual estimates, not sampled exact values): background `#100F1F`, surface `#1B182C`, accent `#8B5CF6`, text `#F5F3FF`, muted `#B7B1CA`. Validate actual contrast/focus/large-text states before admission; use dark text or another verified pairing on bright accent buttons if needed. Avoid decorative gradients behind small sensitive labels. Existing eight paper/teal samples remain unchanged historical studies. A finance screenshot does not authorize payment/card-number features.

Existing plan validators and both symbolic models passed on this host. Their counts and boundaries are in PROJECT_LOG. No native build, real crypto, phone, fresh UI harness, accessibility or penetration test ran. Readiness is sufficient to define a bounded feasibility packet, not to claim secure storage already exists.
