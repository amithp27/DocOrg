# Experimental crypto proof adapter

Pinned libsodium/XChaCha20-Poly1305 secretstream adapter with strict, bounded whole-file acceptance. `VaultCrypto` exposes in-process key handles, creates random 256-bit keys and invalidates operations on session disposal. It does not implement authentication, Android Keystore, iOS Keychain, recovery, a canonical wire format or a durable encrypted repository. Browser memory cleanup is best effort.

The adapter buffers a bounded document (<=25 MiB); it is **not production filesystem streaming**. Plaintext is staged privately and returned only after an authenticated final frame and complete input consumption. Headerless/header-only/truncated/reordered/duplicate/trailing input, invalid context, wrong keys and disposed/foreign handles are rejected. Callers must still bind exact vault/object/version/purpose through the future reviewed context codec. The arbitrary binary test context is not that codec.

The same tests run on native macOS and Chrome, including public upstream AEAD/KDF/Argon2id vectors, offset byte views, uint64 key IDs and native-C/browser stream interchange. `test/vendor/sodium.js` is a fixed, hash-verified upstream browser distribution used only by the custom test HTML, not a production worker/bootstrap recipe. Public fixture keys/data are intentionally nonsecret test material. Native source and browser hashes are in [provenance.json](../../packages/vault_crypto/provenance.json); the controlled source override is documented under [third_party](../../third_party/sodium/DOCORG_PATCH.md).

From `packages/vault_crypto`:

```sh
../../tools/dartw test --reporter expanded
../../tools/dartw test --platform chrome --reporter expanded
../../tools/dartw run bin/native_kdf_probe.dart
../../tools/dartw run bin/native_file_probe.dart
```

The host-only probes use fictional fixed inputs. The KDF probe invokes Argon2id13 with 64 MiB/opslimit3 on another isolate and reports a main-isolate heartbeat. These are single host observations, not Android performance or hardware-key evidence. Production browser KDF must run in an admitted worker; the browser tests call primitives synchronously and do not establish that boundary.

From the repository root, `python3 tools/check_crypto_provenance.py` checks pinned bytes. The test `tools/crypto_interop_vectors.py --verify-browser-log <saved-browser-test-output>` uses the locally built native C API to decode the public fixture emitted by Chrome. Its fixture generator is optional; existing committed public fixtures reproduce tests without regeneration. No cryptographic primitive is handwritten.

Android compile-only smoke target: from apps/docorg, run `../../tools/flutterw build apk --debug --no-pub --target-platform android-arm64 -t lib/crypto_probe_main.dart`. It is a developer probe, not the wallet UI. No phone/emulator execution has occurred. Real-device/user-presence/capture/low-memory/key/backup tests, final codec, source-signature/advisory review and independent security assessment remain open.
