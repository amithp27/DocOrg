# DocWallet

**Current continuation — 9 November 2026:** start with [PROJECT_LOG](../PROJECT_LOG.md) and the [readiness review](docs/implementation/readiness-2026-11-09.md). Local-only first, no macOS upgrade, shared Android/iOS/web core, purple/dark visual direction. The larger roadmap below is retained for later; application construction has not started.

A proposed private **identity and travel wallet for Android and iOS**. Keep passport,driving licence,Aadhaar,tax PAN and trip documents close;copy a reviewed detail or deliberately share a copy. A private profile and reviewed bulk ID email are included in the plan. Native apps come first;browser-compatible code/format is required now and the full browser vault comes later.

**This repository is the researched design/delivery baseline and fictional UI preview. The encrypted application has not been built.** Local use without login and reference-only payment cards are confirmed. Google/Apple account sign-in and optional encrypted user Drive replication have separate purposes from local vault unlock. OSS implementation;only the user's explicit platform/login/cloud exceptions apply. Development runs on the existing Mac.

Start with the[eight-screen gallery](docs/design/samples/galleryboard.html),[click-through](docs/design/samples/index.html) or[screen collection PNG](docs/design/samples/renders/screen-collection.png). Screens use intentionally invalid fictional data and simulate all actions;no real encryption,storage,login,OCR,clipboard,mail or sharing occurs.

| Need | Authority |
| --- | --- |
| Resume or pause/travel handoff | [RESUME](docs/RESUME.md),[status](docs/implementation/status.md),[tracking](docs/implementation/tracking.md) |
| Product and acceptance | [Scope](docs/planning/product-scope.md),[requirements](docs/planning/requirements.md),[platforms](docs/planning/platform-scope.md) |
| Experience and sample coverage | [UI](docs/design/ui.md),[sample plan](docs/planning/prototype-plan.md) |
| Architecture and records | [HLD](docs/design/hld.md),[LLD](docs/design/lld.md),[data model](docs/planning/data-model.md) |
| Encryption and disclosure | [Security](docs/design/security.md),[privacy actions](docs/design/privacy-actions.md),[profile/email](docs/design/profile-sharing.md) |
| Durability and integration | [Replication](docs/design/storage-sync.md),[backup](docs/design/backup-format.md),[runtime](docs/design/runtime-boundaries.md),[account API](docs/design/identity-api.md) |
| Implement on the Mac | [Implementation entry](docs/implementation/README.md),[setup checklist](docs/implementation/prototype-setup.md),[software guide](docs/implementation/mac-software.md),[work packages](docs/implementation/work-packages.md) |
| Research and corrections | [16 October revision](docs/research/2026-10-16/README.md),[source register](docs/research/sources.md),[decision history](docs/decisions/decision-log.md),[review ledger](docs/reviews/review-ledger.md) |
| Delivery and production | [Roadmap](docs/implementation/roadmap.md),[validation](docs/implementation/validation.md),[risks](docs/planning/risks.md),[release](docs/operations/release.md) |

Preferred proof candidate: Flutter/Dart with libsodium XChaCha20-Poly1305 file streaming and Argon2id passphrase wrapping. Exact native/browser bindings,format and suite remain unadmitted pending T00/T02 proofs;Expo/AES remains a challenger/fallback. No unhackable or AI-proof claim. The service is designed to hold no vault decryption keys or document plaintext;real implementation and independent review must substantiate this.

The machine backlog has22 requirements and17 parent packages:15 planned current mobile/portable-core packages,full browser T13 and full payment-card T15 deferred/unestimated. Current planning range720–1248 focused human-equivalent hours;one35% reserve972–1685. These are uncalibrated estimates,not agent runtime,a deadline or known personal capacity. Source/dependency admission,real phones,usability,security review,legal/store/hosting budget and off-device source protection remain open gates.

Documentation checks use Python standard library only:

```sh
python3 docs/tools/validate_plan.py --self-test
python3 docs/tools/check_causal_model.py
python3 docs/tools/check_wallet_model.py
```

Optional[preview check](docs/tools/check_preview.py) uses an existing Firefox with a fresh temporary profile;read its help before running. The bounded models assume authentication/renderer/durability facts and do not test production crypto,native APIs or the complete future product. All product boundary-case verification remains unrun. No external account,upload,mail,installation,app build or deployment was performed. Git/source bundles are local-only until a separately chosen off-device transfer is verified.
