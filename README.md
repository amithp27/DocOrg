# DocSafe

A personal document wallet for keeping identity and travel documents close at hand, with encrypted local storage as the first product milestone. Android comes first; shared code and ciphertext compatibility across Android, iOS and web are requirements. Account identity stays separate from vault unlock; optional cloud storage remains disabled.

## Safety and encryption, explained simply

**Safety is the main product goal:** private documents should stay private, even when someone obtains a copy of the wallet files. The current implementation is an experimental Android developer target; production security validation remains open.

**Each file has its own random key.** Android’s protected key store guards the wallet key that protects those file keys. Google/Apple login is separate.

![Upload, encryption, private storage, verification, decryption and readable download/share](assets/docs/document-safety-workflow.svg)

- **Upload:** stores an encrypted copy. Your original file stays where it was; DocSafe does not delete it.
- **View:** decrypts the selected document for temporary private viewing. It does not unlock every saved original.
- **Download or Share:** intentionally produces a **decrypted, readable copy** outside the wallet. That copy no longer has the wallet's encryption protection. The new Android input pilot wires these actions; S24 generated-file Download and Share-chooser checks passed; generated-recipient read-through and read-only/temporary grant checks now pass on S24 and ordinary/release builds remain gated.

Files and personal metadata are encrypted at rest. Search uses unlocked metadata in memory. Keys are never hardcoded or sent to account providers. See the [technical diagrams](#technical-deep-dive-keys-chunks-and-storage) for the exact key and streaming format.

## Current status — 15 November 2026

**Development only: use fictional files and identities. The browser is a RAM-only UI review; Android has a separate encrypted-wallet developer target. This is not a production-ready document wallet.**

| Area | Current state |
| --- | --- |
| UI and navigation | Wallet, documents, trips/folders, family and profile; universal search/scopes and mixed date sorting. Trip intake now waits for portrait reads instead of closing the form. Wallet selects saved files; Select opens device files; Capture opens the camera. [Latest workflow coverage](docs/implementation/workflow-validation-2026-11-13.md). |
| Login and local profile | Google adapter is configuration-gated; owned Google/Apple registrations are not set up. On first use, the local full-name profile stays the landing page until a name is saved. Later entries open the wallet; **User** opens the profile and saved profiles can add family. Cloud sign-in is optional; Back returns to the local profile. Recovery is inside Preferences; cloud remains disabled. Full name autosaves; first setup has Continue after persistence. Family creation can stage a Select/Capture photo before Save. Portraits update immediately, remain encrypted internal records and stay out of document lists. Gold initials appear when no photo exists. |
| Preferences and reminders | Collapsible Preferences contains language selection, app settings, wallet-backup interval/status, storage/file sizes, default sort and private phone notifications with OS permission status. Eligible documents have shared Add/Edit/details controls for manual expiry/renewal dates, advance notice and recurrence; the home bell lists reminders. First document-reminder Save requests Android notification permission. Denial retains the in-app reminder. Re-upload suspends delivery until the date is confirmed; deletion removes the reminder atomically. New source/host checks are described in [reminder implementation](docs/implementation/reminders-2026-11-15.md); these additions are not in the current APK. |
| Languages | English remains enabled. Hindi and Malayalam each have drafts covering423 catalog messages; the other six translations and complete interface/native coverage remain pending. Bundled offline fonts render nine representative scripts. Draft languages stay disabled until acceptance checks pass. [Current language work and limits](docs/implementation/localization-2026-11-15.md). |
| Trip planning | Optional start/return calendars, start reminder and trip Tasks CRUD in an expandable60% bottom sheet. Completing/deleting tasks removes their rules; trip deletion removes its own rules while preserving original documents. Contextual document reminders now include travel, Property tax and Custom. [Implementation and pending checks](docs/implementation/trip-planning-2026-11-15.md). |
| Document storage | Authenticated streaming and encrypted catalog, retained enrollment, generated import/reopen/delete, private View and recovery are implemented experimentally. S24 evidence includes generated save/View and 250 MiB streaming. |
| Select / Capture | Explicit Android debug input pilot is built separately. First-run encrypted-wallet setup is wired and the pilot compiles; S24 generated native Select/trip-import checks pass; complete provider/Capture validation remains pending. Ordinary/release builds stay disabled. |
| Download / Share | Explicit Android input pilot wires Download to the system destination picker and Share to the system app chooser after verified decryption/readback. S24 Select saved a generated PNG; Download hash matched the source; Share opened the Android app chooser and was cancelled without sending. The permissionless QA receiver read the exact generated PNG; write and persistent grants were denied. Ordinary/release builds stay gated. |
| Indexing | Wallet controller now uses the portable **unlocked-session** metadata index, rebuilt from authenticated catalog data and cleared on lock. No plaintext index is persisted. Encrypted persistent paging/migrations remain unfinished; the 128-record prototype guard is unchanged. |
| Testing | **168 core PASS;749 crypto PASS/10 opt-ins skipped;449 app PASS**, clean analyzer and11 catalog-tool checks. Includes bounded host stress and36 responsive renders. [Latest planning results and limits](docs/implementation/trip-planning-2026-11-15.md). Physical delivery, full-capacity and independent acceptance remain separate gates. |
| Remaining platform work | iOS adapters/runtime validation, persistent browser vault, OCR/manual correction, translations and production-scale storage. Cloud/government integrations and full payment-card images remain deferred. |

Latest update (15 November): trip dates, Tasks and contextual reminders pass the full host integration gate. **Localhost is updated** with fictional trip/task/document/backup reminders; open Sample Kerala trip → Tasks. [Planning evidence and remaining native gates](docs/implementation/trip-planning-2026-11-15.md). Regular APK unchanged. Earlier, six isolated S24 checks passed for reminder creation, first-Save permission timing, real denial preserving the encrypted save, the reminder bell and granting permission from Preferences. Timed notification arrival remains unverified. [Native results and pending cleanup](docs/implementation/native-reminders-2026-11-15.md). Language work now includes offline fonts, Hindi/Malayalam drafts, localized built-in types and explicit admission gates. The new host run passes449 app checks; physical notification delivery remains separate.

Previous verified mobile update (13 November): profile photo/name share a responsive row; tap a saved portrait to enlarge it, use Photo to change it. The smaller gold **+** keeps a64dp touch target; logo/name refresh the wallet without reauthentication. Camera permission is requested automatically on Capture entry when missing. [UX decisions and tests](docs/implementation/ux-followup-2026-11-13.md). S24 backup publication/restore passed after an Android no-replace rename repair; final selected restored-wallet View remains unverified. [Device evidence](docs/implementation/physical-workflows-2026-11-13.md). Initial biometric entry remains; automatic workflow/background locking stays disabled by request.

**Local Android review APK:** `build/DocSafe-android-debug.apk` (about70MB; updated13 November). Normal entry authentication retained. Installed on S24 and copied to Downloads on15 November; hashes match.26 current device cases passed; final post-delete FAB visibility remains unverified. [Device results](docs/implementation/physical-workflows-2026-11-15.md).

**Next release milestone:** [17 platform/store compliance gaps and closure plan](docs/research/2026-11-13/store-compliance-gap-review.md), covering Android, Google Play, Apple App Store, privacy, encryption exports and MASVS. This is a review plan, not a compliance certification.

| Test device | Observed OS | Completed evidence |
| --- | --- | --- |
| Samsung S24 Ultra | Android 16 | Preview reviewed; retained root/catalog, generated-document restart and persisted UI checks, Home cancellation, 250 MiB encrypted bridge/reopen, earlier 100 MiB crypto/private storage, coordination and eight publication restarts; generated JPEG save/fresh-auth View, expiry/background concealment, native17 renderer and bounded source/truncation cleanup. |
| Pixel 6a | Android 17 | Brighter-gold preview installed; synthetic process coordination and eight publication restarts. Hardware-key/authentication and large-file checks remain. |

Supporting older phones depends on their updated OS and the tested dependency intersection, not release year alone. The current coordination prototype requires Android API 26+; the shell's API 24 minimum is not a completed security support promise. iOS has not been built or run.

The earlier read-only Share proxy candidate has separate host and generated Android evidence for reader bounds, revocation and cleanup; it is not the current pilot's FileProvider. The debug pilot uses a private FileProvider and Android Share chooser. Its **14 ordinary separate-app checks** deny ungranted path/provider/private-component access. A separate permissionless QA receiver read the exact generated image on S24; write/persistent grants were denied and readback stayed unchanged. Broader grant-revocation/provider testing remains open. [Current tests and limits](docs/implementation/workflow-validation-2026-11-13.md), [earlier proxy scope](docs/implementation/original-share-lease.md).

## View the current app

If the local preview is already running, refresh **http://127.0.0.1:8765**. Otherwise, open the VS Code terminal on this Mac and run:

```sh
cd /Users/amith/Desktop/Projects/private/project_docwallet/DocOrg
./tools/preview
```

Wait for the build and server message, then open the URL in Chrome. Keep the terminal running; press Ctrl+C to stop. The server is accessible only on this Mac. Current styling uses charcoal surfaces, richer gold #F1CB7F with #FFE3A3 highlights/#B9822D depth, and a white lock; icon actions retain small labels. The default preview is the labelled UI-review mode: every file is a fictional generated image; account, Share and Download dialogs simulate their flows. The encrypted in-memory sample wallet resets on refresh and is not a persistent web vault. Share previews a handoff dialog; it does not send files to other browser apps. Native device behavior is separate. Never enter real personal information. For the older static visual prototype, use `DOCSAFE_PREVIEW_MODE=visual ./tools/preview`. For a build without starting another server, use `./tools/preview --build-only`.

For Android, enable USB debugging, connect a test phone and run from `apps/docorg`:

```sh
../../tools/flutterw devices
../../tools/flutterw run -d <device-id> -t lib/main.dart
```

Replace `<device-id>` with the listed Android ID. This installs/runs the preview. `lib/crypto_probe_main.dart` is a separate developer target, not the wallet UI. Never assume an existing `app-debug.apk` contains the normal app: both targets share build output paths.

### Generated persisted wallet — Android developer target

This is separate from the browser preview and uses only generated bytes. The default generated target uses an existing test enrollment. The explicit input pilot adds first-run creation and requires saving a local profile name before entering the wallet; partial/incompatible wallets are preserved rather than reset. The screen starts locked and requires genuine Android authentication on entry. The new source composition temporarily disables automatic workflow/background locking and repeated View/export authentication; app termination or key/error invalidation can still require unlock. The updated input-pilot phone APK uses this policy.

In the generated-only developer target, **Document → type → optional friendly name → Belongs to → Save** creates a fixed fictional gold-and-white image (the name is only its label). The explicit input pilot also offers Select/Capture. Trip **Document → Wallet** links existing files without copying; Select/Capture imports and links a new file. Creation is saved before selecting a file; cancellation preserves the named collection. A successfully imported file stays in the wallet if linking cannot be confirmed. **Document → Folder** creates a member-tagged collection without Traveller IDs. Expand a trip’s **Traveller IDs → Members** to add/remove travelers and see only their Aadhar, PAN, driving licence and passport IDs. Optional **Trip dates** use calendar dialogs; **Tasks** opens a swipe-down checklist sheet. Completing or deleting a task removes its reminder rule. Tasks/dates remain encrypted trip metadata; no document parsing is needed.

**View** authenticates complete selected ciphertext before bounded private rendering. **Download** uses the system destination picker; **Share** uses the Android app chooser, with an explicit plaintext warning and verified source/readback. S24 Download hash equality, chooser cancellation and exact generated-file delivery to a permissionless QA receiver passed. No personal document or external message was sent. Ordinary/release builds remain gated. User defaults to local full-name profile and offers optional sign-in; real Google/Apple requires owned registrations.

**Recovery:** User → Preferences → Recovery offers Key/Check/Backup/Restore/Recover. Recover uses the selected wallet’s encrypted files on this phone and your saved key; it does not need the old hardware key. Legacy untracked history asks for a storage update, keeping originals/key. Save your key separately from the encrypted backup. Restore chooses key then archive and requests authentication for a new enrollment; only after complete verification and cleanup does **Open** select that separate wallet, which starts locked. No old device key/account is required. With no loaded wallet, use Restore on the entry screen. Uncertain/failed cleanup preserves sources and may need reconciliation; do not reset or erase a wallet. Generated S24 key/check/backup/handoff/separate-restore tests passed. Final selected restored-wallet Open/View identity, broader providers and production release validation remain pending.

The current ignored review APK is saved at `build/DocSafe-android-debug.apk` on this Mac. To install it from the repository root with an authorized phone connected:

```sh
.toolchains/android-sdk/platform-tools/adb install -r build/DocSafe-android-debug.apk
.toolchains/android-sdk/platform-tools/adb shell am start -n dev.docorg.docorg/.GeneratedWalletLauncher
```

If multiple phones are connected, add `-s <device-id>` after `adb`. If multiple test wallets exist, select the exact locator on screen; never guess the latest. To rebuild, run from `apps/docorg`:

```sh
../../tools/flutterw build apk --debug --target-platform android-arm64 --no-pub -t lib/enrolled_wallet_main.dart
```

Install that build's APK, then tap the **DocSafe app icon** or use the launcher command above. Only this developer target enables the debug launcher alias; the normal preview keeps MainActivity and release has no debug alias. This target and the normal preview share APK output paths/package data; the normal output is restored to `main.dart` after verification. Local review APKs are not included in Git/source bundles.

### Explicit Android input pilot

Prepared local APK: `build/DocSafe-android-debug.apk` (about 150 MB, Android ARM64 debug wallet with Select/Capture enabled). `build/DocSafe-android-debug.json` records source and SHA256. These ignored artifacts are development-only; use fictional files. Native Share/Download are enabled only in this explicit debug pilot. Live Google/Apple and ordinary/release intake/exports remain gated.

For controlled fictional-file testing only, build from `apps/docorg`:

```sh
python3 ../../tools/resource_job.py -- ../../tools/flutterw build apk --debug --no-pub --target-platform android-arm64 -t lib/enrolled_wallet_main.dart --dart-define=DOCSAFE_SOURCE_PILOT=true
```

On the pilot, an empty compatible namespace offers **Create encrypted wallet**; Android authentication is genuine. Existing wallets open locked. After unlock, **Document → Select / Capture** follows the shared encrypted intake path. This define is rejected for the wrong debug target; the new source also enables experimental native Download/Share in this debug pilot. It does not enable release intake/exports, OAuth or software-key fallback. The pilot compiles and generated-file intake/Download/Share-chooser checks pass on S24; first-run setup and the complete provider/camera matrix remain subject to physical validation. Never replace an existing signing key/package or clear app data to install a test.

## Technology and rationale

| Technology | Role and reason |
| --- | --- |
| Flutter 3.47.9 / Dart 3.13.7 | Shared UI and application code for Android, iOS and web, with narrow platform adapters. |
| AndroidX CameraX 1.6.2 (debug candidate) | In-memory native capture with compatibility/focus/exposure support; no external camera file or gallery output. CameraX POMs include Apache2.0/BSD3 notices. Six resolved AAR hashes/licenses recorded locally; full transitive admission and live capture tests remain open. |
| Native private renderer (debug candidate) | API30 anonymous sealed FD, separate permissionless decoder process, bounded PNG/JPEG/PDF pixels, EXIF handling and joined decoder death. No new PDF service or plaintext disk fallback. |
| Pure Dart `vault_core` | Domain/session rules without Flutter, filesystem or native imports; tested on VM and browser. |
| sodium 4.1.2+1 / libsodium 1.0.22 | Existing cryptographic primitives, native/browser compatibility and test vectors; pinned experimental source override, not a custom cipher. |
| Android SDK 36 / JDK 21.0.13+9 / NDK 28.2 | Current Android build lane; Android minimum API 24 in the shell, pending full dependency/device validation. |
| Existing Xcode 15.4 / macOS 14.5 | Keep the user's host OS unchanged. iOS integration and distribution tooling remain unresolved gates. |
| Python standard library | Documentation, provenance checks and local preview serving; no product backend. |

Exact sources, versions and checksums: [toolchain.json](toolchain.json), [pubspec.lock](pubspec.lock), [dependency notices](dependency-notices.json). SDKs/caches live in ignored `.toolchains/`; a fresh clone does not include them. The preview script expects this Mac's installed project-local SDK and resolved dependencies. See [development guide](docs/development.md) for build/test commands and [setup guide](docs/implementation/prototype-setup.md) for admission checks. Application dependencies must be open source; permitted platform build/signing tools are recorded exceptions.

Brand colors and launcher composition have one source at [brand.json](assets/brand/brand.json). Regenerate with `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun swift -module-cache-path .local/verification/swift-module-cache tools/render_brand_icons.swift` from the root. This macOS development tool extracts the same existing Material glyphs used in the app; it adds no product runtime dependency. Android adaptive/legacy/round resources, opaque iOS PNGs, web icons, SVG and Dart colors are generated together. The white lock remains white. iOS icon artifacts are validated; iOS has not been built/run.

## Encryption direction and evidence

These algorithms are implemented in experimental components and the Android developer wallet. The evidence below is scoped development testing; independent production security validation remains outstanding.

| Algorithm/control | Intended use and reason | Current evidence |
| --- | --- | --- |
| XChaCha20-Poly1305 secretstream | Authenticated document contents, including final-frame verification and ordering. | Synthetic 100 MiB streaming tested on macOS/Chrome/S24 Ultra; encrypted temporary-file evidence on S24. Production storage integration pending. |
| XChaCha20-Poly1305 AEAD | Authenticate/encrypt metadata and portable key envelopes, binding purpose/object/version context. | Vectors, candidate catalog/head, recovery and identity/tamper checks pass; final format admission pending. |
| Argon2id13 | Memory-hard passphrase-derived wrapping keys. | Upstream vector and host isolate probe pass; phone calibration and final parameter policy pending. |
| Libsodium BLAKE2b-based KDF | Separate keys for distinct purposes. | Native/browser vectors, including 64-bit key IDs, pass; final domain constants pending. |
| Random 256-bit keys | Root/content/recovery secrets without predictable generation. | Opaque in-process key handles and S24 debug OS-wrapped root reopen pass; durable custody remains open. |
| Android Keystore / iOS Keychain adapters | Platform-protected local key access and user-presence controls. | Isolated S24 debug wrap/unwrap and authentication-cancellation checks pass. Joined S24 debug root/catalog authentication, reopen and cancellation pass; retained enrollment/document restart pass on S24; Pixel authentication and production/iOS custody remain pending. |

We will not routinely stack AES and XChaCha over every document. Extra cipher layers add key/nonce/format complexity and do not fix exposed keys, weak recovery or a compromised unlocked device. Purpose-separated keys, authenticated context, complete-file checks, hardware-backed access where available and a reviewed recovery design matter more. Platform-local key wrapping may use platform-supported primitives while keeping the portable document format consistent.

### Technical deep dive: keys, chunks and storage

This section describes the **current experimental Android developer wallet and shared crypto code**, not a frozen production format. Public identifiers, headers and nonces are not secrets. Possession of ciphertext and this description does not supply the keys. iOS custody and a persistent browser vault are still pending.

![Technical key hierarchy: Keystore, root, catalog, head, payload and recovery keys](assets/docs/technical-key-hierarchy.svg)

`K_file` is stored **inside the encrypted catalog**, rather than beside the file as a plaintext key. `K_catalog` and `K_head` are derived on unlock; they are not separately saved as plaintext files. The local AES key wraps only `K_root`; it is not a second encryption pass over every document. A file replacement creates a fresh payload key/identity while the logical document can retain its ID and links. Account provider tokens do not participate in this hierarchy.

| Layer | Exact current construction | What it binds/protects |
| --- | --- | --- |
| Device root envelope | AES-256-GCM; provider-generated 12-byte IV; 16-byte tag; 32-byte root; 100-byte encoded envelope | AAD is `DSLROOT` + version 1 + 16-byte vault ID + 16-byte local key ID. The wrapping key stays in Android Keystore; runtime checks require supported hardware backing. |
| Catalog key | Libsodium BLAKE2b KDF, 32-byte output, context `DSCATA01`, subkey ID 0 | Document metadata, file keys, profile, family, trips and recovery registrations. |
| Head key | Same KDF, context `DSHEAD01`, subkey ID 0 | The selected catalog's ID, snapshot, length and BLAKE2b digest. |
| Catalog AEAD | XChaCha20-Poly1305; fresh random 24-byte nonce; 16-byte tag | Header/AAD contains `DSWC`, format version, vault ID, snapshot ID, catalog object ID and nonce. Payload includes each file's key, ciphertext digest and length. |
| Head AEAD | XChaCha20-Poly1305; fresh random 24-byte nonce; 16-byte tag; 129-byte encoded head | Header/AAD contains `DSWH`, version 1, vault ID and nonce. The 68-byte encrypted body binds snapshot/catalog IDs, catalog length and digest. |
| File encryption | Independent random 32-byte key; libsodium XChaCha20-Poly1305 secretstream | Stateful authenticated frame ordering, authenticated final tag and trusted vault/document/payload context. |
| Recovery envelope | Independent 32-byte recovery secret; XChaCha20-Poly1305; random 24-byte nonce; 16-byte tag | Wraps the 32-byte root, binding `DSRE` version/suite/purpose, vault ID and envelope ID. Current encoded size is 111 bytes. The secret must be stored separately from the archive. |
| Backup inventory | KDF context `DSINV001`, subkey ID 1; XChaCha20-Poly1305 AEAD | The selected backup's object IDs, types, lengths and ciphertext digests. The archive transports already encrypted objects; its public transport framing is not itself authentication. |

Document edit times are also encrypted. Catalog **V7** adds one presence byte per document and eight bytes where Updated is known; original payload encryption/chunk framing is unchanged. Existing V1–V6 files are read without conversion. Older readers refuse V7 while preserving bytes; usable downgrade/migration support is not yet accepted. [Format decision](docs/decisions/document-update-timestamps.md).

#### The 64 KiB chunk format

Provider input can arrive in smaller pieces. The shared pipeline normalizes it into **65,536-byte plaintext chunks**, with a shorter last chunk. A one-chunk lookahead marks the actual last chunk `TAG_FINAL`, including exact multiples of 64 KiB; it does not add a separate empty final frame to a nonempty document. The low-level primitive represents an empty stream with one final frame, but document intake rejects empty files. Current intake bounds are 250 MiB per file.

![64 KiB chunks and authenticated streaming format](assets/docs/technical-stream-chunks.svg)

```text
DSSF v1 payload container (integers below are big-endian)
┌──────────────────────────────────────────────────────────────┐
│ "DSSF" + version 1                                  5 bytes │
│ uint32(24) + libsodium secretstream header           4 + 24  │
│ uint32(cipher_length_1) + encrypted frame 1          4 + P1+17│
│ uint32(cipher_length_2) + encrypted frame 2          4 + P2+17│
│ ...                                                         │
│ uint32(cipher_length_N) + encrypted FINAL frame     4 + PN+17│
│ uint32(0): container terminator                     4 bytes │
└──────────────────────────────────────────────────────────────┘
```

The 17-byte secretstream overhead includes the encrypted message tag and authenticator; the FINAL tag is authenticated, not a trusted cleartext flag. The 24-byte stream header initializes the stream state. A complete full-size encrypted frame is 65,553 bytes; it may be split across bounded storage/channel messages. **An IO message boundary is not an encryption frame boundary.**

Each frame authenticates the same trusted AAD: `DSSF v1 || uint16(context_length) || DSCX context`. The current 55-byte `DSCX` context contains its magic/version/suite/purpose followed by three fixed 16-byte IDs: vault, document and payload. Expected IDs come from the authenticated catalog/session, not blindly from the input file. The decoder rejects unsupported framing, oversize lengths, truncation, duplicate/reordered frames, missing FINAL and trailing input. Parsing a valid header alone establishes no authenticity.

For `P` plaintext bytes, normalized framing takes `P + 37 + 21 × max(1, ceil(P / 65536))` bytes. The 37 fixed bytes are the magic/version, stream-header record and terminator; each data frame adds a 4-byte length and 17-byte authenticated-encryption overhead. Catalog, history, backup and temporary-space costs are additional; see [Storage and compute costs](#storage-and-compute-costs).

#### Upload, publication, viewing and export

![Technical import, crash-safe publication, private viewing and export flow](assets/docs/technical-publication-export.svg)

On Android the current developer storage adapter uses `Context.noBackupFilesDir` with separate opaque `docsafe-enrolled-store-<store-id>` and `docsafe-enrollment-proof-<enrollment-id>` directories. The store has opaque `<object-id>.enc` files, `head.enc`, its coordination lock and transient staging files. Names are not the user's original filenames. Enrollment records contain a **wrapped root**, not the Keystore AES key. This deliberately excludes the private store from ordinary OS app backup; it does not replace an explicit verified wallet backup.

New ciphertext is installed before switching the head; expected-head comparison rejects cooperating stale writers. Publication syncs files/directories and uses atomic head replacement. A crash or lost reply around that switch can leave an **uncertain** result: reopen and reconcile, preserve originals, and do not blindly retry or erase objects. These are tested candidate protocols, not a guarantee against every hardware/power-loss failure or privileged rollback attack. Authenticated hashes do not by themselves prove that a snapshot is the newest one.

Private viewing uses private quarantine/rendering, with complete verification before display. The export candidate verifies the complete source first, then checks frame digests/context during replay to the approved destination. This avoids holding a whole large plaintext document in Dart memory. Partial plaintext/quarantines are not accepted as a completed document. Cancellation, lock, stale action/head, source mismatch and cleanup failures retain their explicit failure/reconciliation paths. A compromised unlocked app/device remains outside the ordinary other-app threat model; managed-memory wiping is best effort, not a mathematical erasure guarantee.

The optional Argon2id passphrase-envelope proof is separate from the current random recovery-key workflow; it is **not** an extra cipher layer applied to every file. Core format review, scalable preservation/migrations, full physical export/recovery and independent production assessment remain open.

Source references: [root envelope](apps/docorg/android/app/src/debug/java/dev/docorg/docorg/keys/ExperimentalLocalRootEnvelope.java), [catalog and head](packages/vault_crypto/lib/experimental_wallet_catalog.dart), [payload context](packages/vault_crypto/lib/experimental_context.dart), [stream encryption](packages/vault_crypto/lib/experimental_stream_encryption.dart), [framing](packages/vault_crypto/lib/experimental_stream_framing.dart), [decryption/replay](packages/vault_crypto/lib/experimental_stream_decryption.dart), [publication coordinator](apps/docorg/android/app/src/debug/java/dev/docorg/docorg/storage/ExperimentalStorageCoordinator.java), [recovery envelope](packages/vault_crypto/lib/experimental_recovery_envelope.dart) and [retained backup](packages/vault_crypto/lib/experimental_retained_backup.dart).

### Locking and app switching

At the user’s request, the new wallet composition keeps initial biometric/device-credential entry but temporarily disables manual Lock controls, app-switch/device-screen-off workflow locks, repeated View/export authentication and the 30-second viewer timeout. Creating a trip, consulting another app and returning preserves the active session. Encryption at rest, complete-file authentication, exact action/head checks, explicit disposal and actual key/error revocation remain. This is a deliberate usability policy: an already unlocked running app can remain accessible after app switching or device re-unlock. It does not provide an automatic inactivity barrier.

Strict lock behavior remains available in low-level components and is tested explicitly; it is not the current wallet default. Process termination still drops live secrets and requires entry authentication. Android supplies the real biometric prompt/sensor location; DocSafe cannot reposition the system fingerprint sensor. The regular phone pilot uses this entry-only policy. A distinct debug-only QA package can omit prompts for generated fixtures; the normal APK cannot enable that bypass.

### Photos, folders and explicit sharing

Profile and family photos are small **48 dp** circular faces (64 dp on the profile hero), with a 10-point name underneath. Missing/unreadable photos use the first Unicode initial in the app’s gold-on-dark palette. Select/Capture accepts a bounded source up to16 MiB/50 million decoded pixels, center-crops it to128×128 and saves a PNG up to64 KiB through the same encrypted document pipeline. Photos are currently tagged custom documents of type `Profile photo`; newer photos take precedence, while old versions remain in preserved history and count toward prototype capacity. In-memory portrait images/bytes are discarded on widget/wallet disposal; managed memory clearing is best effort.

Folders use the collection model, member names and document links, without copying originals or listing Traveller IDs. Existing trip-only records retain their original version1 representation. Adding a Folder writes collection registry version2; older binaries reject that unsupported registry instead of resetting it. This is fail-closed preservation, not a tested downgrade migration.

In the Android input pilot, Share decrypts into an app-private `cache/docsafe-share/<random-token>/` file, verifies readback, then grants the chosen recipient **read access to that file only** using FileProvider and the system chooser. Wallet paths and keys are never provider roots. New opens expire after10 minutes; scheduled cleanup revokes grants/deletes the transient copy, and stale cache directories are cleaned on the next bridge startup if the process died. Cache cleanup is not guaranteed secure erasure. A recipient’s already open descriptor or saved copy cannot be recalled by this deadline. Download likewise produces an ordinary plaintext file in the user-selected location. These export copies intentionally leave the encrypted-wallet boundary; generated recipient read/write/persist checks pass on S24; the complete provider/revocation matrix remains pending.

### Planned key custody and recovery

The proposed local vault uses random document keys protected by a vault root key. On Android, a device-bound Android Keystore key is intended to protect a stored encrypted copy of the vault root; access will require an appropriate device authentication policy. The wrapping key is intended to remain in Keystore, hardware-backed when supported and verified. The unwrapped vault and document keys must still be available to the app while it works, so a compromised unlocked app/device can potentially access them. Hardware backing and authentication behavior vary by device. On iOS, a separately reviewed Keychain/Data Protection adapter is planned; its behavior must not be assumed identical to Android.

An optional, separate recovery secret and an encrypted vault backup are intended to permit offline transfer to a new device. Anyone with both a usable recovery secret and the corresponding backup can potentially recover the documents, so protect the secret separately. Losing the phone without a working backup and recovery route can mean permanent data loss. No certificate authority or DocSafe server is required for the local vault. The production key store, recovery process and backup do not exist yet; these are design goals, not current guarantees. See [Android Keystore](https://developer.android.com/privacy-and-security/keystore) and [Apple Keychain protection](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web).

See [security authority](docs/design/security.md), [crypto adapter](docs/implementation/crypto-adapter.md) and [actual proof evidence](docs/implementation/evidence/2026-11-09-crypto.md). Source signatures, an independent browser artifact rebuild, production worker boundaries and independent security assessment remain open.

## Storage and compute costs

Encryption preserves the original file size approximately; it does not compress it. With the current experimental framing and normalized 64 KiB blocks, a `P`-byte file occupies `P + 37 + 21 × max(1, ceil(P / 65536))` bytes. Actual generated-file output lengths are checked by the [cost probe](packages/vault_crypto/tool/measure_storage_crypto.dart).

| Original file | Added payload bytes | Payload growth |
| --- | ---: | ---: |
| 10 KiB | 58 | 0.566% |
| 1 MiB | 373 | 0.0356% |
| 10 MiB | 3,397 | 0.0324% |
| 100 MiB | 33,637 (about 32.85 KiB) | 0.0321% |
| 250 MiB | 84,037 (about 82.07 KiB) | 0.0321% |

These are logical payload bytes, **not total disk usage or a frozen production format**. Encrypted metadata, content-key envelopes, indexes, file-allocation rounding, thumbnails, retained versions and backups add their own storage. Re-uploading can temporarily retain both old and new payloads; a full backup or isolated restore may require another vault-sized destination. Trip/family links should reuse existing originals rather than duplicate them. Source-provider/gallery copies are outside DocSafe's storage accounting.

The current experimental intake limit is 250 MiB (262,144,000 bytes), a bounded resource policy rather than a cryptographic limit. 250 MiB payload overhead is about 82 KiB. The S24 generated encrypted save/reopen/verification test took 20.929 seconds in a debug build, including repeated verification; this is not an encryption-only or release latency benchmark. Image/PDF decoding needs separate page/pixel/memory limits. Archive aggregate size remains bounded separately at 8 GiB; complete retained-wallet recovery is still an open gate.

Retained walks now fully authenticate every catalog and verify each exact unique payload context once per pinned immutable source. A purpose-separated transient KDF/keyed BLAKE2b tag covers the actual content key, complete stream context, length and digest; IDs alone cannot skip verification. At most1022 private tags live per walk and no derived proof key survives an await. This adds KDF/MAC work per reference while avoiding repeated file reads/decryption on hits. The7→2 component fixture is not a device/release/battery benchmark. Actual archive transport/readback and normal publication/viewing retain their verification passes. See [scope and costs](docs/implementation/retained-payload-verification.md).

The 128-snapshot mutation guard reads bounded authenticated metadata before staging and reserves the complete retained catalog bundle plus unique payload ciphertext within the 8 GiB aggregate and 1,024-entry inventory. Bootstrap wrapper/transport framing have separate bounds. Initial state, metadata edits and deleted historical files still count; effective document capacity can be below 128. Unknown-size import overflow refuses before a head switch, preserving originals and encrypted staging. Read/view/backup retain independent checks. This preflight unwraps historical catalog keys but reads no historical payload bytes; mutation cost grows with history. Preservation migration and encrypted paging remain required for long-term capacity. See [accounting and tests](docs/implementation/aggregate-mutation-budget.md).

A future preservation migration must temporarily hold the original store plus a full isolated copy, including unreferenced and empty opaque objects. The implemented copy component performs one source copy/hash pass and independent destination read/hash pass using bounded 64 KiB frames and up to 4,096 descriptors. It cannot publish a new wallet, and source/destination adapters, free-space/durability and version migration still need integration. See [preservation costs and limits](docs/implementation/preservation-copy.md).

Backup finalization adds one complete independent archive read and BLAKE2b digest pass after writing/sealing. It uses bounded 64 KiB transport buffers rather than a whole-archive allocation; retained catalog bundles currently have a separate roughly 8 MiB bound. Filesystem flush, pinning/history verification and provider copying add further time and temporary storage. The host no-overwrite proof uses a hard link, avoiding a second archive copy there; that behavior is not assumed for Android/provider destinations. See [finalization evidence](docs/implementation/evidence/2026-11-10-archive-finalization.md).

Compared with a buffered normal-file copy, encrypted import adds cryptographic work and framing. The security verification/publication path can add another complete ciphertext read, authentication/decryption and digest pass. Opening a large file can require full-file verification before display. Argon2id deliberately consumes time and memory during passphrase operations; it should not run for every search or ordinary file access. Image decoding, PDF rendering and OCR have separate resource costs.

Download will save a **decrypted original** that other apps can read; the vault original stays encrypted. The user must explicitly confirm this external plaintext copy. DocSafe cannot recall or protect it afterward.

The pilot-connected Download replay path adds a complete authentication pass followed by a second read/decrypt with per-frame fingerprint checks. Its proof data is32 bytes per frame plus a protected32-byte key copy, with additional runtime/IO overhead; it avoids whole-file plaintext buffering. Download streams to the chosen destination; Share deliberately uses a private transient plaintext file for Android recipient compatibility. External destination verification will add further IO. See [scope and costs](docs/implementation/verified-stream-replay.md); these are design/accounting facts, not phone performance measurements.

Initial **Mac-only** measurements, median of three warm streamed I/O rounds including flush:

| File | Normal buffered copy | Encrypt + write | Decrypt + write |
| --- | ---: | ---: | ---: |
| 1 MiB | 1.47 ms | 8.99 ms | 6.96 ms |
| 10 MiB | 8.25 ms | 70.09 ms | 51.29 ms |
| 100 MiB | 74.22 ms | 616.80 ms | 491.31 ms |

These are combined pipeline/I/O elapsed times, not cipher-only CPU costs or phone promises. They exclude unlock/KDF, metadata, the extra verification/publication pass, OCR and backups; small samples/cache/OS scheduling affect them. [Probe evidence and limitations](docs/implementation/evidence/2026-11-10-crypto-costs.md) preserve the exact run.

The pipeline streams bounded chunks; it does not intentionally load an entire 100 MB file. This is not a total process-RAM guarantee. Phone elapsed time, peak incremental memory, CPU use, thermal behavior and battery cost still require measurement. Encryption/decryption runs locally without a per-file cryptographic API/service fee.

Private viewer/capture candidate budgets are separate from document storage: selected-file crypto supports250MiB; private viewing and captured JPEG staging cap originals at16MiB, rendered frames at2MP/1440px, and PDF documents at100 pages. Camera selection is bounded to about12.6MP. Viewing adds native process startup and bounded decoder/RGBA buffers; it does not add a second document cipher. No app-owned decrypted-file fallback is used; OS/framework memory behavior and physical erasure are not guarantees.

## Performance over months and years

Latest 15 November host checks: 500 UI searches had **10.4 ms p95** (6.8 ms median, 39.2 ms maximum); 100 rapid name edits coalesced and 15 portrait updates left one current portrait with all 40 ordinary documents preserved. Peak Flutter test-process RSS was **574.6 MiB** during the full regression/stress run, below the 768 MiB host budget. These are test-host measurements, not Android app RAM/FPS, an equal-workload comparison with older runs, or production capacity promises.

The separate 100-file/10-person encrypted-session run completed 500 mixed cycles in 52.8 seconds, with 3.4 ms query-cycle p95 and exact head/name preservation. Seven supported Amith host workloads passed; 150-document and larger encrypted-capacity targets remain blocked by prototype limits. Five/ten-year 10k metadata-only queries also passed. [Full measurements and missing metrics](docs/implementation/workflow-validation-2026-11-13.md).

Latest host measurements (12 November): the wallet controller now uses the session index. A 100,000-record metadata-only workload spanning ten years built in 276 ms. First-page p95 was 0.067 ms; no-hit search p95 was 89.787 ms.

The 15-minute encrypted-session RAM-store soak completed 8,575 cycles, 343 unlocks and 172 verified views, preserving the saved head and document names. Query/filter/sort cycles, including the correctness oracle, had p95 3.019 ms. Sampled memory stayed near 210 MiB after setup; this is the developer Dart process, not release-app size or a phone battery/thermal measurement. The soak compiled before the later lifecycle/name-edit changes. Those changes separately pass the full 321-test Flutter suite, 716 crypto tests and 60 browser crypto tests; opt-in tests are reported separately.

The refreshed native-filesystem Amith run passed six supported workloads plus the 128-history boundary: 462 generated imports overall. P18/P19 each need 150 documents with the current 15 allowed types and remain unsupported. Larger encrypted storage, full application P01–P25, the two-hour soak, low-space/device checks and upgrade matrices remain pending. No capacity guard was raised to obtain a pass.

DocSafe must stay responsive as its collection grows. The design separates encrypted originals from protected metadata/indexes, uses paged/incremental loading and virtualized lists, and organizes results by document/type, family member, trip and time. Searching must not decrypt or parse original files. Changing a trip/person link should update metadata without re-encrypting the original document.

A session-only metadata index now passes 1,000/10,000/50,000-record host workloads over five-year timelines, with bounded pages and stable UTC/ID sorting. Rare/no-hit substring queries still scan the collection; protected persistence and mobile performance remain open. These are workloads, not promised capacity. The current small catalog prototype has 128-record/64 KiB bounds for security experiments; **that is not the intended wallet limit or final whole-wallet index design**. Protected persistent indexing, cache budgets, old-version migrations and full recovery must pass before that format is admitted. See the [performance and longevity plan](docs/implementation/performance-and-longevity.md).

See [device and metadata measurements](docs/implementation/evidence/2026-11-10-bridge-and-index.md) for the 100 MiB debug run (about 9 seconds for the complete multi-pass probe), sampled memory and host search limitations.

The latest serialized host run completed **462 generated imports across seven supported workloads** (six Amith cases plus the history boundary); P18/P19 require 150 records and remain explicitly skipped. Actual native-store import p95 ranged37.9–426.3 ms. The separate encrypted RAM-session test completed 500 query/filter/sort cycles, 20 re-unlocks and 10 verified views across 100 files / 10 people, preserving the saved head and names. Query-cycle p95 was 0.558 ms; measured-process peak RSS was 238.3 MiB. A 10,000-record / 100-person / ten-year metadata-only workload built in 51 ms; recent first-page p95 0.064 ms and no-hit p95 6.479 ms. These are warm host/component observations, **not phone UI, battery, real-media or product-capacity promises**. There is no controlled before/after speedup claim. Full 327 Flutter / 716 crypto regressions pass; opt-in skips and scope details are in the [scenario ledger](docs/implementation/evidence/2026-11-10-amith-tests.md). The app still has 128-document / 512-asset / 64 KiB catalog / 128-history prototype guards; encrypted persistent paging and preservation migration remain open.

Local key-loss repair performs full retained verification and independent isolated-restore verification, retaining the original and writing a separate destination. It can require roughly another retained wallet of free space; partial destinations also remain for reconciliation. It adds no document cipher layer. Device timing and production admission remain open. See [repair costs](docs/implementation/local-repair.md).

The current import/profile/delete/name-edit candidate re-verifies all referenced payloads before publication and retains prior encrypted catalog objects. Its I/O/storage costs grow with the wallet; the small-file measurements must not be extrapolated to hundreds of250MiB files. These prototype costs and pending retention/GC policy are separate from cipher framing overhead.

For a prepared encrypted backup of B bytes, the new handoff candidate reads B from the private archive, writes B to the selected file and independently reads B back: one extra B-byte read over a normal unverified copy, plus hashing about2B. It adds no document cipher layer. Retaining both prepared/private and external copies can add2B storage when they share a volume, beyond existing wallet/history. The initial private backup/export has additional verification passes; native external handoff/UI and phone costs remain unadmitted. See [handoff costs and limits](docs/implementation/archive-handoff.md).

## Account and recovery experience

Optional Google/Apple sign-in should persist across regular use every few days/weeks, subject to provider expiry/revocation and explicit logout. Account login is separate from vault unlocking: background/inactivity still relocks private data. Profile/family/trip metadata is now encrypted and persistent in the generated-wallet candidate. The Android Google candidate delegates returning-account restoration to the official native SDK after the User action; its live behavior is unverified and disabled without owned public configuration/admission. DocSafe has no custom token cache or fixed days/weeks session promise. Vault keys and document metadata still relock independently.

**User → Backup & recovery** will contain encrypted backup export, restore and separate recovery-key setup/check. Local recovery must also remain accessible without provider login. Backup/recovery actions require vault authentication; keep the recovery secret separate from the backup file. The account-independent screen and generated-only Key/Check/Backup/Restore workflows are connected; production and physical admission remain pending. The new [retained-history candidate](docs/implementation/evidence/2026-11-10-retained-history.md) restores the complete implemented linear schema and deleted originals, and can enroll a fresh test device port. Legacy ancestry gaps refuse complete export while retaining bytes. See [root/restore implementation evidence](docs/implementation/evidence/2026-11-10-root-and-isolated-restore.md).

Private profile/family persistence is implemented in the generated-wallet candidate, with stable member links and authenticated schema checks. Google SDK integration and managed restore/logout tests are implemented, with failed sign-out blocking new login until retry. Actual Google/Apple login, durable logout journaling and provider storage/revocation admission still need configuration/validation; see [provider setup boundary](docs/implementation/provider-login.md). Provider tests use fictional identities and do not establish real login.

## Data preservation across app versions

Preventing data loss is a highest-priority acceptance gate. Supported upgrades must preserve originals, entered fields, family/profile/trip links, timestamps, keys and history through versioned, verified migrations. Retain the last usable committed state until its replacement is durable. An older app must refuse to modify an unsupported newer vault format and leave its bytes intact; it must never reset or recreate the vault on a read/version error. Migration interruption, insufficient space, key/schema changes, restore across versions and downgrade refusal require explicit tests. Production migrations remain unfinished; ordinary/release real intake stays disabled. The debug pilot is separate.

## Security guidelines

- Use fictional documents until storage, key custody and recovery gates pass. Never commit document contents, vaults, plaintext exports, keys, recovery secrets or signing credentials.
- Treat exported/shared copies as plaintext outside the vault's control. Clipboard, capture prevention and memory cleanup have platform limits; never promise universal prevention or zeroization.
- Keep vault unlocking separate from any future account/cloud authorization. Document plaintext and vault secrets must not enter telemetry, AI services or an application backend.
- Android backup is disabled in the development manifest. Complete encrypted backup and clean-device restore are still required before trusting the product with irreplaceable data.
- Never describe the app as unhackable or infer application security from passing primitive tests. A local Git checkpoint is not an off-device backup.

## Tests

The [complete test catalog](docs/implementation/test-catalog.md) lists individual automated and completed device/probe test names and their intent. Results and limitations are recorded in the project log; listing a test does not mean it has passed on every platform.

Current executable coverage and scenario gaps are in the [Amith execution ledger](docs/implementation/evidence/2026-11-10-amith-tests.md). Native captured-FD/renderer and separate-app tests use an emulator; real providers, live phone capture and broader fresh-auth cancellation/device coverage remain pending. Earlier S24 generated-image fresh-auth View/expiry/background checks pass; the new SDK manifest surface still needs attack-surface/device validation. No unsupported workload is counted as an application pass.


| Latest workflow / attack test | Intent |
| --- | --- |
| Autosave and uncertain acknowledgement | Keep the latest name, reconcile the authenticated saved result after failure, and avoid history writes for whitespace-only edits. |
| Portrait read / trip intake race | Keep a head-bound metadata form open during background portrait reads and queue Save safely. |
| Staged family photo and member removal | Select/Capture before Save; cancellation or invalid input creates no photo document; portrait-only removal preserves other files. |
| Portrait pixel replacement / internal-type refusal | Display the new decoded image without another unlock; prevent internal records appearing as ordinary documents. |
| Optional VISA trip / cancellation | Link an existing or new trip only by choice; retain the saved original when declining or abandoning a draft. |
| Wrong keys and ciphertext mutation | Reject 129 wrong keys, wrong context/root and 108 altered-stream attempts; verify the correct-key positive control. |
| Ordinary separate Android app | Deny private-path/provider/private-component access with known-canary and own-IO controls. |
| Native camera/source/view | Check generated capture, cancel/denial, descriptor cleanup, invalid content and isolated rendering. |
| UI stress | Exercise 500 searches, 100 rapid name edits and 15 portrait updates with correctness and measured resource budgets. |
| Translation catalog validation | Reject missing, duplicate, empty or mismatched entries; preserve typed messages without enabling draft languages. |
| Localized controls and saved text | Translate action/date/search controls while preserving saved names and custom types that happen to match a UI label. |
| Offline font rendering | Load bundled fonts and inspect the nine requested scripts at body and small-caption sizes. |
| Typed counts and names | Check zero/one/many file counts and unchanged user-text parameters; generated-message checks cover English, Hindi and Malayalam drafts. |

| New UI / stress test | Intent |
| --- | --- |
| Trip wallet links and Select/Capture | Save each new payload once, link its exact trip, and retain a named trip when selection is cancelled. |
| Traveller member picker and revoked draft | Manage existing family links and prevent a locked or stale picker from saving. |
| Universal search | Match documents, family and trip names with consistent filtering and no-hit feedback. |
| Responsive action cards / trip controls | Keep six centered square cards and same-row trip actions usable at 320/390/411/1280 widths and 200% text. |
| Type chooser focus | Keep the keyboard closed for dropdown selection while retaining explicit type search/custom types. |
| Encrypted-session stress | Check repeated indexed reads, fresh unlock scopes, verified file views and preservation of saved state. |

| Test area | Intent |
| --- | --- |
| Skip login and provider separation | Allow local encrypted profile/family editing without fabricating a provider identity; reject pending/revoked flows and preserve saved data. |
| Shared search and existing-type filters | Combine family/name/type/sort, clear/reset, keyboard use and narrow/large-text reflow; list only actual folder types. |
| Creation and name edits | Verify first-run cleanup/publication and preserve document identity, file bytes, links and creation time when renaming. |
| Entry-only sessions and optional strict locking | Preserve creation drafts across app switches in the default policy; separately exercise explicit strict lifecycle revocation and component cleanup. |
| Encrypted-session stress and soak | Exercise repeated indexed queries, unlocks and verified views while checking saved-head/content integrity and sampled memory. |
| Profile portraits and initial fallback | Verify encrypted Select/Capture photos, first Unicode initial, small face/name geometry and saved-name family gating. |
| Collection search and ownership edits | Verify mixed trip/document sorting, scope filters, Folder save/reopen and atomic document name/member changes. |
| Verified Share handoff | Verify complete original/readback before publishing; preserve entry session; native chooser/recipient acceptance is separate. |
| Shared UI review and responsive layouts | Exercise fictional account/profile, document View/Download, family filter plus search, compact account cards and trip title/date alignment at narrow widths and large text. |
| Review-entry boundaries | Reject fictional adapter imports from normal/Android developer entry points and require debug builds for the sample entry/root. |
| Encryption, framing and vectors | Check interoperability, bounded streaming, authentication and rejection of altered or incomplete data. |
| Original download filename and type hints | Bind suggestions to the exact reviewed revision/file; strip paths and hidden controls, bound Unicode names and refuse stale requests or unsafe native hints. |
| Android Download composition | Verify exact wallet/store binding, pending-target ownership and consent-to-channel copy/readback/relock with a simulated destination. |
| Controlled Share lease and proxy | Verify reader/time/range ownership, sticky revocation, callback clearing and actual generated Android sealed-memory/proxy behavior. Provider/grant/application acceptance remains separate. [Names and intent](docs/implementation/original-share-lease.md). |
| Compiled Android original-target bridge | Exercise decoded-buffer clearing, refusals, generated file integrity, late cleanup, Activity replacement and retained failed close. [Case names and intent](docs/implementation/android-original-target.md); host shims are not device/provider/authentication acceptance. |
| Shared-resource lease termination | Keep the lease while a child survives parent termination; join owned cancellation/timeout cleanup using disposable private-lock processes. |
| CommonCrypto encrypted-index candidate | Verify pinned source, explicit raw-key buffers, encrypted reopen, wrong-key/tamper rejection, integrity and strict close; compile an iOS object without claiming app/device admission. |
| Android encrypted-index reference and cross-provider read | Exercise public fixtures on the owned emulator, verify cleanup/awake restoration and independently decrypt its output under CommonCrypto; reject wrong keys/tampering. |
| Portable projection records | Preserve Unicode names, stable owner links, explicit type tokens and exact timestamps; reject malformed/noncanonical data without echoing private text in errors. |
| Owned native entropy and linkage | Exclude the legacy RNG source, constrain exports and test adapter refusal/races, child cleanup and actual combined OS-source denial before/after initialization. |
| Recovery and inventory | Check synthetic key envelopes, backup object integrity, reference completeness and restore cleanup. |
| Encrypted catalog and native publication | Bind encrypted metadata/content keys to exact file bytes; reject mismatched identities, malformed fields and incomplete/stale publication. |
| Isolated encrypted restore | Verify the complete archive and installed multi-document ciphertext before publication; preserve existing/uncertain destinations. |
| Device-local root envelope | Reject modified, swapped and malformed wraps; discard stale recovered roots. |
| Fresh-process archive recovery | Recover one synthetic name and byte digest using only archive + separate kit; reject a wrong secret or incomplete archive. |
| Native capture JPEG and source rewind | Validate bounded JPEG headers/orientation, cancellation and exact sealed-FD reading from byte0; real camera remains unadmitted. |
| Separate unprivileged Android app | Check private-root read/write and non-exported capture/decoder denial under another UID; remove the owned probe afterward. |
| Retained proof reuse and cleanup | Bind key/context/length/digest, reduce repeated reads, reject stale/corrupt sources and preserve cleanup ownership/plaintext clearing on errors. |
| Local key-loss repair | Prove kit/root/enrollment/retained history over a read-only source and restore separately after old-root removal; reject corruption/cancellation and retain failed cleanup. |
| Authenticated history capacity | Refuse overflow before input consumption or staging; preserve state through stale/corrupt/revoked ancestry and the exact128-snapshot boundary. |
| Amith backend/history workloads | Measure feasible encrypted native-store workloads and separate metadata-only history/index cases; record capacity and unimplemented-workflow gaps. |
| Private view buffers and isolated decoder | Check a 16 MiB anonymous sealed buffer, exact RGBA bounds, PNG/JPEG/PDF rejection paths, cancellation and joined decoder death; no plaintext disk fallback. |
| Encrypted profile/family and V1/V2 compatibility | Preserve documents through profile changes, imports and deletes; reject orphaned member links, unsupported schemas, stale/cancelled writes and uncertain publication. |
| Signed-in profile UI (fictional adapter tests) | Save local full-name/family data encrypted; preserve legacy hidden fields and unsaved Back confirmation. Provider identity remains separate from entry unlock. Real providers are unconfigured. |
| Read-only private-view IPC buffers | Read immutable framework pixel replies without mutating them; clear only owned frame copies and reject late replies after revocation. |
| Retained history and device recovery | Recover current/deleted originals, earlier profile/trip data and exact ancestry; reject missing history, wrong kits, cancellation and partial publication. |
| Protected session archive export | Keep keys inside the wallet, freeze reviewed context, join late destination creation, retain failed cleanup ownership and preserve uncertain publication after a late lock. |
| Recovery kit candidate/setup | Reproduce encoded bytes independently, reject malformed kits without secret-bearing errors, verify exact saved-copy/envelope pairing and dispose setup secrets on lock/edit. Encrypted V5 registration and generated recovery setup are implemented; full user backup/native recovery admission remains open. |
| Recovery file transport/lifecycle | Choose without secrets, bind fresh native authentication after return, copy read-only replies, join late cancellation and retain failed cleanup. |
| Compiled Android recovery handler | Exercise24 host cases using actual handler/Java owner with simulated provider/authentication and real generated files; no phone admission. |
| Encrypted external handoff | Verify trusted private archive/count/digest and actual destination readback; join cancellation/failed cleanup while retaining source/older backups. |
| Native handoff file/source owners | Test real generated host-file no-overwrite/readback, late IO, unknown close and private source lease/identity retention. |
| Saved-key proof and owned Check | Verify actual registered wrapper/current head without writes, reject wrong secret/vault/stale state and join picker/read cleanup before success. |
| Standalone restore wrapper retention | Preserve authenticated outer recovery material before publication; reject corrupt/failed/cancelled cache writes without modifying the source. |
| Reviewed document view revision | Reject stale or changed wallet heads before plaintext activation and discard output after lock. |
| Sessions and cancellation | Reject stale results after lock, join closing owners before replacement, retain failed reader cleanup for retry and reconcile uncertain publication. |
| Private storage and process restart | Check synthetic file I/O, selected interrupted-write scenarios and host writer conflicts. |
| S24 Ultra security and 100 MiB | Exercise synthetic authenticated Keystore operations, large-file crypto and encrypted temporary storage on a phone. |
| S24 Ultra and Pixel 6a coordination/restarts | Check separate-process exclusion and complete old/new states across eight controlled publication force-stops. |
| Preview and accessibility | Check navigation, custom document naming and large-text layouts using fictional data. |
| Build, provenance and planning | Check debug/release boundaries, pinned crypto sources, compilation and documentation consistency. |
| Fragmented-source intake | Normalize small provider chunks; preserve bytes, enforce bounds/backpressure and verify a 250 MiB stream without excessive framing. |
| Bounded Android channel and generated save/reopen | Check serialized ciphertext messages, key/session invalidation, safe cleanup/retry and unknown commit outcomes; S24 normal/background/100 MiB tests pass; S24 joined root-custody and cancellation now pass; retained enrollment/document restart also passes on S24; production admission remains open. |
| Retained enrollment and local document services | Check one-use key enrollment, exact store binding, selected-file view leases, list/search/delete, process restart and no recreation of missing state. |
| Selected-file adapter and 250 MiB | Check native admission rejection, bounded reads, exact root/store context, cancellation, size boundary and retryable cleanup. |
| Synthetic copy/encryption/decryption cost probe | Compare output sizes and host elapsed time against buffered plain-file copying; separate these results from phone/battery/product performance. |

## Development sequence and documentation

1. Continue legacy-history byte preservation and capacity migration, plus context-aware repeated-payload verification and persistent encrypted paging. Generated recovery UI is connected; physical/production admission remains open.
2. Finish real document source metadata, custom types, re-upload and controlled share/download integration; keep live picker/camera admission gated until validation.
3. Activate owned Google configuration and validate SDK session/logout behavior; implement the separately configured Apple/iOS/browser adapters. Encrypted profile/family/trip persistence is already implemented in the candidate.
4. Deliver scalable encrypted persistent/paged indexing and the production preservation/migration matrix. Current128-document/512-asset catalog limits remain prototype bounds.
5. Run physical Android validation after the offline implementation/checks, as requested; passing components do not replace device evidence.
6. Add reviewed local OCR/manual fallback and translations, then iOS/full-browser delivery and deferred cloud/government integrations. Cloud stays disabled.

These are ordered milestones, not calendar promises. The remaining security review, device behavior and iOS tooling must be assessed before reliable dates can be given.

Track the current work in the [implementation checklist](docs/implementation/checklist.md). Read [documentation map](docs/README.md), [resume guide](docs/RESUME.md), [decisions](docs/decisions/decision-log.md) and [project log](docs/project-log.md). Historical research and inventories keep their original dates/paths; [migration inventory](docs/reviews/2026-11-09-documentation-move.json) maps old locations to the new layout. Root `AGENTS.md` remains for agent discovery; third-party and platform asset documentation remains beside its source.

Local development continuity and checkpoint rules are documented in [development continuity](docs/operations/codex-continuity.md); usage tracking remains disabled at the user's request. Historical UI studies/research remain under `docs/`, rather than appearing as current product status here.


New work: [Preferences and reminders](docs/implementation/reminders-2026-11-15.md) are connected in source with focused checks. [Nine-language localization](docs/implementation/preferences-localization-2026-11-15.md) remains incomplete; English is the only enabled catalog. Phone notification delivery still needs native runtime validation. These changes are not in the current APK.
