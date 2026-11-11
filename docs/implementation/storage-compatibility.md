# Unsupported-format refusal and discovery safety

11 November 2026. Existing unreadable/newer wallets must remain intact and must never become implicit new/empty wallets. This packet adds a typed refusal through public bootstrap/native discovery, the authenticated catalog parser, controller and generated UI. It implements refusal, not support for future formats, a format migration or downgrade conversion.

Current extension: [optional authenticated file facts/custom types](document-file-metadata.md) support experimental catalog6 while retaining1–5 readers/encoding when the extension is absent. Future refusal fixtures now use7. No existing wallet is rewritten by discovery; production migration/old-app/device admission stays open.

`ExperimentalUnsupportedStorageFormat` remains a `FormatException` and contains only a component enum and constant message, never input bytes. Known public magic plus a higher version/protection field triggers refusal. Public enrollment/head headers are untrusted; that classification proves neither authenticity nor future recoverability. Otherwise all existing bounds, context, ownership and AEAD checks still run. Future catalog classification occurs only after an owned authenticated head's exact length/digest match; modified ciphertext without that agreement remains corruption, not a compatibility success.

Native registry refusal distinguishes future reservation/generation/enrollment/protection headers before the root bridge attempts key lookup. Read-only discovery preserves the stable `docsafe-enrollment-` namespace family: unknown/malformed/zero-ID reserved names refuse instead of being ignored as empty. Recognized entries must be actual canonical directories, with 16-wallet/512-entry bounds. Discovery neither creates directories/locks nor accesses keys. Native load/discovery return `storage_format_unsupported`; the Dart adapter rejects stale responses and clears any prior store binding before replacement load, preventing fallback to a different wallet.

The controller conceals metadata and shows compatible-version guidance while remaining locked. Review caught a reason-loss race: initial session cleanup can advance the lock generation before its opening error arrives. Classification now preserves only that exact opening attempt's reason; independent cancellation/stale errors cannot update a new generation. Cleanup failures remain higher-priority blocked states. The UI offers separate Restore without resetting or selecting another existing wallet.

| Test name | Intent |
| --- | --- |
| Future public heads | Refuse versions2/255 without changing input bytes. |
| Malformed magic/zero version | Keep malformed input distinct from recognized compatibility refusal. |
| Authenticated future catalog | Require exact owned-head/digest agreement before typed refusal; no speculative decrypt/fallback. |
| Closed/foreign catalog owner | Preserve session ownership rules even on compatibility paths. |
| Import/profile mutation refusal | Consume no source and stage/publish nothing on unsupported current metadata. |
| Future ancestor | Reject mutation capacity traversal without dropping old chain bytes. |
| Future enrollment/protection | Refuse before root recovery or store creation, preserving head/files/record. |
| Controller concealment | Keep an unsupported wallet locked rather than show an empty list as a usable wallet. |
| Stale opening error | Ignore compatibility classification after independent cancellation. |
| Native read-only discovery | Accept sorted known IDs, refuse unknown reserved names/links/files/zero IDs and enforce exact bounds without creating state. |
| Native header preservation | Reject future reservation/generation/record/protection headers and preserve their bytes; malformed/missing evidence never regenerates state. |
| Root transport binding | Type native failures, clear stale replacement bindings and reject late replies without key creation. |
| Entry/wallet UI | Display compatible-version guidance, preserve separate Restore and never show unsupported state as no wallet. |

Thirteen new portable compatibility cases plus one controller race pass, with 26 initial focused app cases and the additional replacement-binding regression covered in the full run. Native compatibility20 groups use generated public records with placeholder AEAD; they do not prove Keystore access, genuine future-format validity or Android execution. The generated future-catalog fixture authenticates a current head pointing at unknown-version opaque bytes with a fresh nonce; it is not a supported future catalog encoder.

Full crypto538VM/507Chrome/app253, clean core/app analysis, native compatibility20/enrollment8/repairsource15 and generated/normal ARM64 builds pass. App analysis uses `--no-pub` after the restricted advisory lookup failed; no dependency change. Candidate `.local/verification/docsafe-storage-compatibility.apk`, SHA256 `791842839cb8ebd78585e883ec1914bce50b98db2c72a4b2aaaf61ff439417c1`, is preserved locally. Brace-only analyzer corrections are applied; normal build output is restored. No cipher/format/application-ID/account change.

Latest user authorization adds isolated Android emulator E2E now. This candidate is installed only on identity-checked `docsafe-api35`, `emulator-5580`, QEMU1/API35, using existing read-only SDK/image files and DocSafe-owned AVD state. Actual emulator E2E now passes fresh entry, unsupported-namespace guidance, unchanged generated marker, exact known-fixture cleanup and restored entry. First startup-focus attempt refused before creating a fixture; bounded own-window readiness fixed that harness race. This is not uploads/auth/physical/OEM or production hardware/security evidence. Phone validation remains last.

Next critical ownership fix: failed cleanup during `Session.unlock` can unregister a partially created session before the controller receives its normal session reference. Retain a cleanup-only opening capability and join/retry late opening owners; never expose keys or early normal operations. Then explicit preservation migration/adoption, encrypted paging and actual document-source/share/download admission. Broad self-review still due on the recorded cadence; continue through checkpoints.
