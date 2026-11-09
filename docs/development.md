# DocOrg development

Current step: step2a crypto primitive proofs pass; native key custody/codec/device work remains. The first screen is a development shell; document import, encryption, persistence and recovery are not implemented. Use fictional data only. Follow [PROJECT_LOG](project-log.md) for actual results, current blockers and next action; read [plan guidance](AGENTS.md) before changes.

The verified Flutter/Dart SDK, JDK21 and Android SDK are installed under ignored `.toolchains/`. Exact sources/checksums are in [toolchain.json](../toolchain.json). Dependencies are resolved in the root [pubspec.lock](../pubspec.lock). Wrappers select project-local caches/JDK/SDK without changing global Java/Xcode settings. A fresh checkout must reinstall verified tools; SDK directories are not source artifacts.

- `packages/vault_core`: pure Dart, shared across Android/iOS/web. No UI, filesystem, FFI, provider or platform imports. OperationEpoch revokes stale asynchronous results; it does not authenticate a user or erase keys.
- `apps/docorg`: minimal Flutter presentation and generated platform targets. Android is the current build lane; iOS integration is later. The temporary application ID is `dev.docorg.docorg`, not a frozen production identity.
- `docs`: requirements/design/research history and development handoffs. Full programme estimates are not a schedule for the current local slice.

From the repository root:

```sh
./tools/flutterw pub get
./tools/flutterw analyze --no-pub
python3 tools/check_core_boundaries.py
```

From `packages/vault_core`:

```sh
../../tools/dartw test
../../tools/dartw test --platform chrome
```

From `apps/docorg`:

```sh
../../tools/flutterw test --no-pub
../../tools/flutterw build apk --debug --no-pub
../../tools/flutterw build web --no-pub --no-web-resources-cdn --csp
```

Browser/widget tests use loopback servers and fresh test/browser processes. Sandbox environments may require permission for those and for compiler user-cache files. Do not use your personal browser profile or real documents. Web compilation is an early portability proof, not browser-vault storage/worker/security acceptance. Android debug artifacts are development-only; no release-signing credentials or store accounts are configured. Physical-device testing is still required.

Local-only work sequence: (1) toolchain + shared core + Android shell; (2) real libsodium primitive/context/native-browser proofs + key lifecycle; (3) encrypted import/save/retrieve with crash recovery; (4) complete encrypted backup/clean restore and progressively refined UI; (5) iOS adapters using the same core. Keep every slice reviewable and record failures as well as passes. No macOS upgrade, backend or cloud account is needed for the current step.

Crypto proofs live in [vault_crypto](implementation/crypto-adapter.md). Exact source/patch inventory: third_party/sodium/DOCORG_UPSTREAM.json; run `python3 tools/check_crypto_provenance.py`. Developer-only crypto APK target differs from the wallet shell. See [step2 evidence](implementation/evidence/2026-11-09-crypto.md) for passes and open gates. Next visible milestone is a fictional-data Wallet/Document/Add preview; no real document storage yet.
