# DocSafe

A personal document wallet for keeping identity and travel documents close at hand, with encrypted local storage as the first product milestone. Android comes first; shared code and ciphertext compatibility across Android, iOS and web are requirements. Accounts and optional cloud replication remain a later roadmap.

## Current status — 10 November 2026

**This is an early development project. The app cannot save or retrieve documents yet. Do not use real documents.**

- Built: a fictional-data clickable wallet preview (currently trying charcoal/champagne gold), portable Dart core, and experimental crypto adapter.
- Verified: Android debug compilation; core VM/browser tests; native macOS and Chrome crypto vectors; widget accessibility checks; and S24 Ultra synthetic authentication, 100 MiB crypto and encrypted temporary-file tests.
- Pending: hardware-backed keys, authentication, canonical encrypted format, import/storage, recovery, physical-phone tests and independent security review. iOS has not been built or run.
- Test phones available: Samsung S24 Ultra and Pixel 6a; S24 Ultra preview installed on Android 16 and visually confirmed by the user. Pixel 6a OS/version checks remain open. Supporting older phones depends on their updated OS and tested plugin support, not release year alone.

Latest update: the storage candidate now coordinates cooperating Android processes and separates immutable ciphertext installation from an atomic catalog-head switch. A bounded portable archive and separate synthetic recovery kit recover a document's name and bytes in a fresh host process; 100 MiB transport streaming also passes on native Dart and Chrome. These are experimental foundations, with production catalog/key integration and review still open. See the [storage checkpoint](docs/implementation/storage-foundation-checkpoint.md) and [project log](docs/project-log.md).

The fictional-data preview currently tries the supplied black/gold reference: charcoal surfaces, champagne-gold actions and a white lock. It includes searchable document types, temporary named trips, traveler/ID samples and family filtering. Credit/debit cards and Google/Apple sign-in remain disabled; files cannot yet be selected or saved.

## View the current app

On this Mac, open the VS Code terminal and run:

```sh
cd /Users/amith/Desktop/Projects/private/project_docwallet/DocOrg
./tools/preview
```

Wait for the build and server message, then open **http://127.0.0.1:8765** in Chrome. Keep the terminal running; press Ctrl+C to stop. This shows the fictional-data clickable wallet preview. The server is accessible only on this Mac. Use `DOCORG_PREVIEW_PORT=8766 ./tools/preview` if the port is occupied.

The older [eight-screen design study](docs/design/samples/index.html) can be opened directly in a browser from VS Code's file explorer. It uses fictional data and an earlier paper/teal design; all actions are simulated. It is separate from the current Flutter preview.

For Android, enable USB debugging, connect a test phone and run from `apps/docorg`:

```sh
../../tools/flutterw devices
../../tools/flutterw run -d <device-id> -t lib/main.dart
```

Replace `<device-id>` with the listed Android ID. This installs/runs the preview. `lib/crypto_probe_main.dart` is a separate developer target, not the wallet UI. Never assume an existing `app-debug.apk` contains the normal app: both targets share build output paths.

## Technology and rationale

| Technology | Role and reason |
| --- | --- |
| Flutter 3.47.9 / Dart 3.13.7 | Shared UI and application code for Android, iOS and web, with narrow platform adapters. |
| Pure Dart `vault_core` | Domain/session rules without Flutter, filesystem or native imports; tested on VM and browser. |
| sodium 4.1.2+1 / libsodium 1.0.22 | Existing cryptographic primitives, native/browser compatibility and test vectors; pinned experimental source override, not a custom cipher. |
| Android SDK 36 / JDK 21.0.13+9 / NDK 28.2 | Current Android build lane; Android minimum API 24 in the shell, pending full dependency/device validation. |
| Existing Xcode 15.4 / macOS 14.5 | Keep the user's host OS unchanged. iOS integration and distribution tooling remain unresolved gates. |
| Python standard library | Documentation, provenance checks and local preview serving; no product backend. |

Exact sources, versions and checksums: [toolchain.json](toolchain.json), [pubspec.lock](pubspec.lock), [dependency notices](dependency-notices.json). SDKs/caches live in ignored `.toolchains/`; a fresh clone does not include them. The preview script expects this Mac's installed project-local SDK and resolved dependencies. See [development guide](docs/development.md) for build/test commands and [setup guide](docs/implementation/prototype-setup.md) for admission checks. Application dependencies must be open source; permitted platform build/signing tools are recorded exceptions.

## Encryption direction and evidence

These choices are the implementation direction, **not a claim that the current app securely stores documents**.

| Algorithm/control | Intended use and reason | Current evidence |
| --- | --- | --- |
| XChaCha20-Poly1305 secretstream | Authenticated document contents, including final-frame verification and ordering. | Bounded 25 MiB in-memory proof plus synthetic 100 MiB streaming round trip tested on macOS/Chrome; no durable storage integration. |
| XChaCha20-Poly1305 AEAD | Authenticate/encrypt metadata and portable key envelopes, binding purpose/object/version context. | Primitive vectors pass; final context codec/envelope format pending. |
| Argon2id13 | Memory-hard passphrase-derived wrapping keys. | Upstream vector and host isolate probe pass; phone calibration and final parameter policy pending. |
| Libsodium BLAKE2b-based KDF | Separate keys for distinct purposes. | Native/browser vectors, including 64-bit key IDs, pass; final domain constants pending. |
| Random 256-bit keys | Root/content/recovery secrets without predictable generation. | Experimental in-process opaque key handles; OS-backed custody and recovery pending. |
| Android Keystore / iOS Keychain adapters | Platform-protected local key access and user-presence controls. | Not implemented or device-verified. |

We will not routinely stack AES and XChaCha over every document. Extra cipher layers add key/nonce/format complexity and do not fix exposed keys, weak recovery or a compromised unlocked device. Purpose-separated keys, authenticated context, complete-file checks, hardware-backed access where available and a reviewed recovery design matter more. Platform-local key wrapping may use platform-supported primitives while keeping the portable document format consistent.

### Planned key custody and recovery

The proposed local vault uses random document keys protected by a vault root key. On Android, a device-bound Android Keystore key is intended to protect a stored encrypted copy of the vault root; access will require an appropriate device authentication policy. The wrapping key is intended to remain in Keystore, hardware-backed when supported and verified. The unwrapped vault and document keys must still be available to the app while it works, so a compromised unlocked app/device can potentially access them. Hardware backing and authentication behavior vary by device. On iOS, a separately reviewed Keychain/Data Protection adapter is planned; its behavior must not be assumed identical to Android.

An optional, separate recovery secret and an encrypted vault backup are intended to permit offline transfer to a new device. Anyone with both a usable recovery secret and the corresponding backup can potentially recover the documents, so protect the secret separately. Losing the phone without a working backup and recovery route can mean permanent data loss. No certificate authority or DocSafe server is required for the local vault. The production key store, recovery process and backup do not exist yet; these are design goals, not current guarantees. See [Android Keystore](https://developer.android.com/privacy-and-security/keystore) and [Apple Keychain protection](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web).

See [security authority](docs/design/security.md), [crypto adapter](docs/implementation/crypto-adapter.md) and [actual proof evidence](docs/implementation/evidence/2026-11-09-crypto.md). Source signatures, an independent browser artifact rebuild, production worker boundaries and independent security assessment remain open.

## Security guidelines

- Use fictional documents until storage, key custody and recovery gates pass. Never commit document contents, vaults, plaintext exports, keys, recovery secrets or signing credentials.
- Treat exported/shared copies as plaintext outside the vault's control. Clipboard, capture prevention and memory cleanup have platform limits; never promise universal prevention or zeroization.
- Keep vault unlocking separate from any future account/cloud authorization. Document plaintext and vault secrets must not enter telemetry, AI services or an application backend.
- Android backup is disabled in the development manifest. Complete encrypted backup and clean-device restore are still required before trusting the product with irreplaceable data.
- Never describe the app as unhackable or infer application security from passing primitive tests. A local Git checkpoint is not an off-device backup.

## Tests

The [complete test catalog](docs/implementation/test-catalog.md) lists individual automated and completed device/probe test names and their intent. Results and limitations are recorded in the project log; listing a test does not mean it has passed on every platform.

| Test area | Intent |
| --- | --- |
| Encryption, framing and vectors | Check interoperability, bounded streaming, authentication and rejection of altered or incomplete data. |
| Recovery and inventory | Check synthetic key envelopes, backup object integrity, reference completeness and restore cleanup. |
| Sessions and cancellation | Reject stale results after lock, and exercise cleanup on failures. |
| Private storage and process restart | Check synthetic file I/O, selected interrupted-write scenarios and host writer conflicts. |
| S24 Ultra security and 100 MiB | Exercise synthetic authenticated Keystore operations, large-file crypto and encrypted temporary storage on a phone. |
| Preview and accessibility | Check navigation, custom document naming and large-text layouts using fictional data. |
| Build, provenance and planning | Check debug/release boundaries, pinned crypto sources, compilation and documentation consistency. |

## Development sequence and documentation

1. Continue UI iteration now using fictional data, including custom documents and clear empty/error states.
2. Finish Android vault unlock using device biometric or screen-lock credentials, secure key custody, private storage and crash recovery. Account login is not required for a local vault.
3. Connect select/camera, custom names, encrypted save/retrieve and document actions after the storage and key gates; start with synthetic files. Add parsing with user review and manual correction.
4. Complete encrypted backup/recovery, Google/Apple sign-in and the gated private encrypted user profile. Keep account sign-in separate from vault unlock and cloud save disabled for now. Do not trust irreplaceable real documents until recovery, device tests and independent review are complete.
5. Add iOS adapters and device evidence; full browser wallet and optional user-selected cloud sync come later while preserving core compatibility now.

These are ordered milestones, not calendar promises. The remaining security review, device behavior and iOS tooling must be assessed before reliable dates can be given.

Track the current work in the [implementation checklist](docs/implementation/checklist.md). Read [documentation map](docs/README.md), [resume guide](docs/RESUME.md), [decisions](docs/decisions/decision-log.md) and [project log](docs/project-log.md). Historical research and inventories keep their original dates/paths; [migration inventory](docs/reviews/2026-11-09-documentation-move.json) maps old locations to the new layout. Root `AGENTS.md` remains for agent discovery; third-party and platform asset documentation remains beside its source.

Personal Codex usage checks and checkpoint thresholds are documented in [development continuity](docs/operations/codex-continuity.md). They are workstation preferences, not an application dependency or account-wide ChatGPT configuration.
