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
