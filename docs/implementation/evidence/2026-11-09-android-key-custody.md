# Android key custody: next proof

9 November 2026. This is a design and test handoff, not an implemented or verified key store.

A device-local, authentication-bound Android Keystore key may wrap a random vault key or another narrowly scoped secret. It must not replace the portable passphrase/recovery envelope, and must not change portable XChaCha20-Poly1305 document ciphertext. A system AES-GCM key used to wrap a local envelope is a platform adapter, not a second layer over each document. A correct implementation must define envelope/version/AAD, nonce generation and bounded parsing before any durable data; preserve explicit recovery after device loss or invalidated keys.

Android documentation distinguishes time-limited authorization from authentication per cryptographic operation, and allows hardware-backed key material when supported. Hardware backing and enforcement are device dependent. The modern `setUserAuthenticationParameters` API is API 30+, while this project's candidate Android minimum is API 24; earlier versions need a separately justified and tested path, not silent downgrade. Authentication-bound keys can become unusable if secure lock is removed/reset or biometric enrollment changes under applicable configurations. Do not infer that Google/Apple account sign-in unlocks or recovers the vault.

Proof plan, using only synthetic secrets:

1. Define precise authenticator policy and Android-version behavior, explicit fallback and error taxonomy. Test cancellation, lock removal/reset and biometric enrollment changes; never auto-replace an invalidated key or silently create a new vault.
2. Generate a device-scoped key and prove authentication is required for the actual key operation. Check locked/background/cancel/stale callback paths, key invalidation and no plaintext on failure. Inspect backing with platform APIs; report actual result rather than assuming StrongBox or hardware enforcement.
3. Bind the local envelope to the exact vault/key/version/purpose and verify swapped, malformed and tampered records fail before publishing keys. Preserve portable recovery and demonstrate recovery in isolation before any real files.
4. Run the same app UI and lifecycle checks on the S24 Ultra and Pixel 6a, recording OS versions and capabilities; browser/native context vectors remain shared-core tests, not keystore tests.

Android Debug Bridge on this Mac returned an empty connected-device list on 9 November 2026. No phone, emulator, Keystore key, biometric prompt, device encryption or native UI has been exercised for this proof.

Sources: [Android Keystore](https://developer.android.com/privacy-and-security/keystore), [key configuration and API levels](https://developer.android.com/reference/android/security/keystore/KeyGenParameterSpec.Builder), [biometric authentication](https://developer.android.com/identity/sign-in/biometric-auth). Final algorithm/format, threat model, artifact provenance and independent review gates remain in [security](../../design/security.md).


## Debug-only Android 11+ synthetic probe

The debug source set contains a separate `KeystoreProbeActivity`, reachable by an explicit development command and absent from the release manifest. It uses fixed public synthetic bytes and a randomly named test-only AES-256-GCM Android Keystore key requiring per-operation strong biometric or device credential authorization on API 30+. It attempts to establish denial without authentication, then requests separate system-authorized encryption and decryption operations, reports the platform-reported key security level where available, cancels on background and attempts key cleanup. API <30 reports unsupported; no silent downgrade. The activity is exported **only in the debug build** for developer launching and must never hold real vault data.

Debug APK compilation PASS; debug manifest contains the probe and biometric permission. `:app:processReleaseMainManifest` PASS and the release merged manifest contains neither the debug activity nor its permission. This is compile/manifest evidence only: no Android Keystore key was generated, no prompt displayed and no device authentication, pattern fallback, hardware security level, lifecycle or cleanup behavior was tested. Process termination can leave a synthetic test key; cleanup/error and permissions require real-device verification. Prompt lifecycle, unsupported-key errors and API 24–29 require further design and tests before any production adapter. Phone can be reconnected when user is ready; the installed preview predates the probe and requires an explicit updated debug install.

Platform references: [per-operation CryptoObject](https://developer.android.com/reference/android/hardware/biometrics/BiometricPrompt.CryptoObject), [authentication combinations and older OS limitations](https://developer.android.com/reference/androidx/biometric/BiometricPrompt.PromptInfo.Builder), [Keystore security levels](https://developer.android.com/privacy-and-security/keystore).


## S24 Ultra initial result

9 November 2026: user connected S24 Ultra, Android 16/API 36, and explicitly agreed to run the synthetic test. First run stopped before authentication as INCONCLUSIVE because the initial no-auth failure could not be classified. The debug probe was updated to recognize Android API33+ `KeyStoreException.requiresUserAuthentication()` as well as `UserNotAuthenticatedException`; unknown failures remain inconclusive. The updated debug build installed successfully, user completed the two system prompts, and both the user and the completed test screen reported: per-operation authentication and synthetic wrap/unwrap PASS; Android-reported key backing: trusted execution environment. No device identifiers or biometric data recorded. Temporary UI dump removed; no real documents or vault keys used. Probe reported no key-cleanup error on this normal completion.

This is one device and one successful synthetic flow. It is not hardware attestation, proof of StrongBox use, Android 7–10 support, user-pattern fallback, cancellation, background/lock races, biometric enrollment changes, process death, recovery, cleanup after crash or a production security assessment. The user can disconnect; reconnect only when ready for additional tests. [Android KeyStoreException API](https://developer.android.com/reference/android/security/KeyStoreException) documents the error classification.


A separate user-driven cancellation check on S24 Ultra cancelled the first system authentication prompt. The test screen reported “Authentication cancelled or unavailable (code 10)” and no cleanup-error message; no synthetic wrap/unwrap success was reported. Temporary UI dump removed. This checks only cancellation at the first prompt, not cancellation during/after the second prompt, secure erasure, crash cleanup, biometric changes or production lifecycle.


The user then reported authenticating the first prompt and cancelling the second; the test reported “Authentication cancelled or unavailable”. This is user-reported cancellation behavior; no additional device UI dump or independent inspection was performed for this second-prompt run. It does not prove memory erasure, crash cleanup, OS credential fallback or production lifecycle.
