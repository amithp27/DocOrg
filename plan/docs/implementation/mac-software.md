# Software to install on this Mac

Current observation: 9 November 2026. **No software was installed.** The user forbids macOS upgrade and chose local-only first. [Readiness review](readiness-2026-11-09.md) owns the version/source matrix; [PROJECT_LOG](../../../PROJECT_LOG.md) records commands and outcomes. Flutter remains a feasibility candidate, not an admitted stack.

## What this Mac already has

| Component | Observed |
| --- | --- |
| Host | M1 Pro, 10 cores, 16 GB RAM, arm64, macOS 14.5 (23F79) |
| Free disk | About 186 GiB; recheck before downloads |
| Xcode | Full Xcode 15.4 (15F31d) exists; per-command DEVELOPER_DIR reports version successfully; global selection still CLT |
| Development tools | Git/Python present; Node 22.12.0/npm 10.9.0; Zulu Java 8u352 |
| Homebrew | /opt/homebrew/bin/brew exists, off PATH, owned by another local account; not modified |
| Missing in checked PATH/locations | Flutter/Dart, Android Studio/SDK, CocoaPods; not a whole-disk search |
| Existing editor/browsers | VS Code, Chrome, Firefox; reuse |

The old macOS 26.7/48 GiB inventory describes historical observations, not this host. Test installed Xcode 15.4 first. Optional Xcode 16.2 runs on macOS 14.5 if the admitted proof needs it. Neither meets current Xcode 26+ App Store upload requirements; do not upgrade macOS or assume another host. Use one simulator/emulator at a time. Java 8 does not satisfy the Android candidate matrix.

## Install in this order

| Order | Software / component | Why it is needed | Install route and completion check |
| --- | --- | --- | --- |
| 1 | **Existing Xcode 15.4; conditional 16.2** | iOS compiler, SDK, debugger, signing tools and simulator management | Test the existing installation first with per-command DEVELOPER_DIR. If a plugin requires an upgrade, investigate 16.2 within macOS 14.5; no macOS upgrade. xcodebuild -version must succeed; Command Line Tools alone are insufficient |
| 2 | **One iOS simulator runtime** | Run the fictional prototype on this Mac | Download through Xcode's platform/component settings. Confirm a supported iPhone simulator starts; naming differs across Xcode versions. No iPhone purchase or paid store enrollment needed for this simulator step |
| 3 | **Flutter SDK for Apple Silicon** | Shared mobile framework, command-line tools, Dart and DevTools | Candidate Flutter 3.47.9 ARM64; verify archive integrity and bundled Dart before installing into a user-owned folder. Add its bin to zsh PATH deliberately. Flutter includes Dart; do not install another Dart SDK |
| 4 | **Android Studio for Apple Silicon** | Recommended SDK/emulator manager and Android debugging; can also be the editor | Candidate Android Studio Rabbit 2 / 2026.2.2 Patch 1 ARM64. Its bundled JBR supplies a JDK; verify Flutter/Gradle select a compatible one before adding separate Java |
| 5 | **Android SDK packages** | Compile, package, debug and run Android | Through SDK Manager: selected SDK Platform, Build-Tools, Platform-Tools, Command-line Tools, Emulator, NDK (side by side) and CMake. Pin versions to the admitted project matrix |
| 6 | **One ARM64 Android phone image** | Android emulator on Apple Silicon | Through Android Studio Device Manager. Start one compatible image first; add minimum/current OS and 16 KiB-page test lanes at their later gates |
| 7, conditional | **CocoaPods + maintained Ruby/Bundler** | Only for native plugins needing CocoaPods fallback | Inspect admitted plugins first. Use SwiftPM where supported. If CocoaPods is required, choose one managed Ruby/package-manager route and pin tools; avoid modifying macOS system Ruby |
| 8, conditional | **OSS Chromium** | Automated browser-core fixture/vector tests | Existing Safari/Firefox can manually open a small locally served fixture. Admit Chromium only when automated tooling needs it; record exact build/update policy. Full browser vault remains T13 |

Official installation references, accessed 2026-10-15: [Flutter manual/ARM64 installation](https://docs.flutter.dev/install/manual), [Flutter iOS setup](https://docs.flutter.dev/platform-integration/ios/setup), [Xcode compatibility](https://developer.apple.com/xcode/system-requirements/), [Flutter Android setup](https://docs.flutter.dev/platform-integration/android/setup), [Android JDK selection](https://developer.android.com/build/jdks). Platform distributions use the user's explicit exception; do not describe all Xcode/Android SDK binaries as open source.

Flutter's current [SwiftPM guide](https://docs.flutter.dev/packages-and-plugins/swift-package-manager/for-app-developers) says SwiftPM is default since 3.44, with CocoaPods fallback for unsupported plugins. Its general iOS setup guide still recommends CocoaPods. Resolve this from exact plugin support, including the proposed PDF/key-storage adapters. The guide also identifies the forthcoming CocoaPods registry read-only transition; assess update ownership before freezing a fallback. [CocoaPods guidance](https://guides.cocoapods.org/using/getting-started.html) recommends a separate Ruby and supports Bundler pinning. Accessed 2026-10-15.

## Keep the setup small

Use the current editor or Android Studio with admitted Flutter/Dart support. A second paid IDE is unnecessary. Homebrew is an optional OSS installer helper, not a project requirement. Do not separately install global Dart, Gradle, Kotlin, Swift, Java or system libsodium by habit: Dart comes with Flutter; the project uses a Gradle wrapper; Java selection starts with Android Studio's compatible bundled JDK; Xcode supplies the Apple toolchain. App crypto packages must produce admitted iOS/Android binaries; a Mac libsodium installation does not supply phone artifacts.

Node/npm and PostgreSQL arrive at T05 for the proposed account/cloud-token API, or earlier only if the Expo challenger is actually chosen. Podman is optional for a local backend VM/container; direct local services are another route. Docker Desktop, EAS, Firebase, a hosted builder, Redis, Kubernetes, paid PDF software and an AI API are not prerequisites. Licence/advisory tools are introduced with their evidence gates, not all downloaded for the first screen.

The confirmed identity/travel launch adds manual fields, linked trips, private profile and native ID/email handoff; it does not require server OCR or an email-sending service. Google/Apple account tools and separate Drive consent appear only at their gates; no-login local use still works. Reference-only cards require no payment-data scanner or full payment PAN/image stack. T13 full browser and T15 full payment cards remain deferred.

Optional T14 OCR/capture may need source-built Tesseract/Leptonica/codecs and pinned language data; CMake/NDK are already in the candidate Android tool set. A desktop Tesseract/OpenCV install is not a phone binary, and no global OCR/Homebrew package is mandatory now. Admit the exact iOS/Android source/model/binary chain before extra utilities: current research found archived SwiftyTesseract, Vision defaults and vendored archives in plausible wrappers. Keep supported manual fields if the optional route fails. T16 mail/clipboard/presence adapters need source and physical-target evidence, not another hosted account or SDK subscription. [Dated technical review](../research/2026-10-16/platform-ocr-ui.md)

## Avoid the common setup traps

- Use ARM64 tool and emulator downloads. Add Rosetta only if a specific admitted tool demonstrably requires it; it is not a default workaround.
- Select full Xcode explicitly after installation; merely having xcodebuild on PATH proves nothing. Review platform licences during setup; no auto-accept script is prescribed.
- Installing an IDE plugin does not install the Flutter SDK. Record the exact SDK folder and restart terminal/editor after PATH changes. Preserve existing shell configuration.
- Verify the JDK actually used by Flutter and the Gradle daemon; IDE and terminal choices can differ. Set project-specific selection when needed rather than replacing system-wide Java blindly.
- Download one iOS runtime and one Android image initially. Android's published RAM/disk figures cover its own tools, not the complete combined Apple/Flutter/cache footprint. Keep storage headroom and close unused emulators.
- Do not paste app secrets or recovery kits into environment files. Local UI/native feasibility needs no Google/cloud/store account.

## Verification after installation, not performed yet

Run each step only when its prerequisite exists; this is not a one-shot installer:

```sh
xcode-select -p
xcodebuild -version
flutter --version
dart --version
flutter doctor -v
flutter emulators
flutter devices
```

Use Android SDK Manager and flutter doctor guidance to resolve licenses and components. Inspect and redact doctor output before committing it because it may include local device/account identifiers. Then prove one minimal Android build, one iOS simulator build and a small browser-core fixture. A healthy doctor report is tool readiness, not proof encryption, PDF isolation, sharing or device security works.

T00 records exact Flutter/Dart, Xcode/runtime, Android Studio/JBR, SDK/NDK/CMake, Gradle/AGP and plugin versions with source/digest/licence and actual build results. Mutable latest documentation is not that compatibility manifest. Simulator work can happen entirely on this Mac; real Android and iPhone testing remains a release gate.
