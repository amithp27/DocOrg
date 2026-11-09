# DocOrg documentation map

**Current status — 9 November 2026:** Android development shell and experimental native/browser crypto proofs exist; encrypted document storage and the dark/purple three-screen clickable UI remain pending. Start with the [project README](../README.md), [project log](project-log.md) and [development guide](development.md). Documentation moved from `plan/docs/` into `docs/`; historical evidence below retains its date and original scope. The larger roadmap is for later local/cloud milestones, not completed functionality.

**Readiness baseline:** [readiness review](implementation/readiness-2026-11-09.md). Local-only first, no macOS upgrade, shared Android/iOS/web core, purple/dark visual direction. The following design overview predates implementation; use the current status above for delivery claims.

A proposed private **identity and travel wallet for Android and iOS**. Keep passport,driving licence,Aadhaar,tax PAN and trip documents close;copy a reviewed detail or deliberately share a copy. A private profile and reviewed bulk ID email are included in the plan. Native apps come first;browser-compatible code/format is required now and the full browser vault comes later.

**This repository is the researched design/delivery baseline and fictional UI preview. The encrypted application has not been built.** Local use without login and reference-only payment cards are confirmed. Google/Apple account sign-in and optional encrypted user Drive replication have separate purposes from local vault unlock. OSS implementation;only the user's explicit platform/login/cloud exceptions apply. Development runs on the existing Mac.

Start with the[eight-screen gallery](design/samples/galleryboard.html),[click-through](design/samples/index.html) or[screen collection PNG](design/samples/renders/screen-collection.png). Screens use intentionally invalid fictional data and simulate all actions;no real encryption,storage,login,OCR,clipboard,mail or sharing occurs.

| Need | Authority |
| --- | --- |
| Resume or pause/travel handoff | [RESUME](RESUME.md),[status](implementation/status.md),[tracking](implementation/tracking.md) |
| Product and acceptance | [Scope](planning/product-scope.md),[requirements](planning/requirements.md),[platforms](planning/platform-scope.md) |
| Experience and sample coverage | [UI](design/ui.md),[sample plan](planning/prototype-plan.md) |
| Architecture and records | [HLD](design/hld.md),[LLD](design/lld.md),[data model](planning/data-model.md) |
| Encryption and disclosure | [Security](design/security.md),[privacy actions](design/privacy-actions.md),[profile/email](design/profile-sharing.md) |
| Durability and integration | [Replication](design/storage-sync.md),[backup](design/backup-format.md),[runtime](design/runtime-boundaries.md),[account API](design/identity-api.md) |
| Implement on the Mac | [Implementation entry](implementation/README.md),[setup checklist](implementation/prototype-setup.md),[software guide](implementation/mac-software.md),[work packages](implementation/work-packages.md) |
| Research and corrections | [16 October revision](research/2026-10-16/README.md),[source register](research/sources.md),[decision history](decisions/decision-log.md),[review ledger](reviews/review-ledger.md) |
| Delivery and production | [Roadmap](implementation/roadmap.md),[validation](implementation/validation.md),[risks](planning/risks.md),[release](operations/release.md) |

Preferred proof candidate: Flutter/Dart with libsodium XChaCha20-Poly1305 file streaming and Argon2id passphrase wrapping. Exact native/browser bindings,format and suite remain unadmitted pending T00/T02 proofs;Expo/AES remains a challenger/fallback. No unhackable or AI-proof claim. The service is designed to hold no vault decryption keys or document plaintext;real implementation and independent review must substantiate this.

The machine backlog has22 requirements and17 parent packages:15 planned current mobile/portable-core packages,full browser T13 and full payment-card T15 deferred/unestimated. Current planning range720–1248 focused human-equivalent hours;one35% reserve972–1685. These are uncalibrated estimates,not agent runtime,a deadline or known personal capacity. Source/dependency admission,real phones,usability,security review,legal/store/hosting budget and off-device source protection remain open gates.

Documentation checks use Python standard library only:

```sh
python3 docs/tools/validate_plan.py --self-test
python3 docs/tools/check_causal_model.py
python3 docs/tools/check_wallet_model.py
```

Optional[preview check](tools/check_preview.py) uses an existing Firefox with a fresh temporary profile;read its help before running. The bounded models assume authentication/renderer/durability facts and do not test production crypto,native APIs or the complete future product. All product boundary-case verification remains unrun. No external account,upload,mail,installation,app build or deployment was performed. Git/source bundles are local-only until a separately chosen off-device transfer is verified.
