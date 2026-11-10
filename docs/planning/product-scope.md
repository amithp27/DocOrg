# Identity and travel wallet: current product scope

**9 November 2026 sequencing/compatibility update:** first milestone is local-only; accounts/Drive/commercial requirements remain in the longer-term roadmap. No macOS upgrade is allowed. Support intent is 2015-era phones on updated OS versions, subject to measured framework/plugin/device floors. Code must be as platform agnostic as possible across Android/iOS/web, with shared domain/format/workflows and narrow adapters; early browser compatibility is mandatory. See [readiness review](../implementation/readiness-2026-11-09.md). Original full-roadmap acceptance/estimates below do not define the smaller local milestone schedule.

Revised 16 October 2026 following the user's clarification. This is the authority for product intent and feature boundary; [requirements](requirements.md) owns IDs/acceptance, [platform scope](platform-scope.md) owns sequencing. Prior general-file concepts/reports remain historical where incompatible. No application has been built.

## Confirmed direction

The principal job is **keep identity documents close, copy the right detail, and assemble the documents for a trip**. Examples: driving licence, passport, Aadhaar and PAN; trip tickets, visas and accommodation/other bookings. Store image/PDF source copies, reveal/copy useful fields, download/share deliberate copies, and distinguish local/cloud storage with small per-document indicators. Sensitive details are concealed by default. Google and Apple are the only account-login providers. User subsequently requested a private user profile and bulk ID sharing through email. Android/iOS launch first; shared code/format must remain browser-compatible, full browser vault later. Attractive/fluid UI, strong encryption, OSS implementation and existing-Mac development remain required.

User confirmed debit/credit cards launch as references only: bank/nickname,last4 and expiry. Full payment PAN/image handling is outside launch scope; any later extension needs a new product decision and separately scoped payment-data review. This does not refer to the Indian tax PAN identifier, which is a core identity field. No CVV/CVC/CID, PIN, OTP, magnetic-track or authentication-secret feature. See [privacy actions](../design/privacy-actions.md). Do not silently claim encrypted personal-vault software is outside PCI scope.

## Proposed first release

- A Wallet tab for IDs and document items; Trips for named one-level trip folders; Settings for account/storage/recovery. Favorites are a Wallet filter/short shelf, not another equal navigation destination.
- A private encrypted profile for name/optional contact,address and birth-date information,separate from the minimal Google/Apple account record. Profile edits never silently overwrite document fields.
- Identity templates for the four stated ID types plus Other. One item can contain front/back or related source pages without duplicating a person record. These are saved copies, not issuer credentials or verified identity.
- A custom document requires no preset template: the user supplies a name and can select a file or capture an image. Presets remain optional shortcuts; custom names are encrypted vault metadata. Preview inputs are not saved.
- Trip folders with useful title/optional dates/destination and linked tickets,visa/bookings/passport/other items. An item may appear in several trips; removing a link does not delete the document. No nested filesystem or shared-family permissions.
- Manual structured fields and user-reviewed local extraction candidates. Manual entry/edit/reveal/copy must work without OCR. No automatic classification, issuer lookup, email ingestion, server OCR or cloud AI. Optional OCR must pass the separate OSS/source/accuracy/device gate.
- Safe preview first: generic concealed image until reviewed redaction exists; redacted derivatives burn out sensitive regions, including codes/MRZ. Reveal original/field and copy/share are separate explicit actions. A blur effect is not secure redaction.
- On-device items plus explicit optional Drive replication,with status describing known current-device policy rather than proving no other cloud copy exists. Google/Apple identity does not implicitly connect a cloud. Apple login can use the same optional Drive connector; iCloud is not assumed available on Android or automatically added.
- Share all ID documents selects canonical identity items once,previews the chosen originals/redacted copies and uses the user's native mail composer/share target. No server email/SMTP or automatic Send;recipient review happens in the selected mail app. Profile,recovery kit and card references are not silently included.
- Current whole-vault encrypted backup/recovery and existing-file access after plan lapse remain mandatory. A backup deliberately chosen by the user can contain device-only items; automatic replication cannot.

Account-free local creation is confirmed. Google/Apple sign-in enables optional account/cloud features;existing local documents remain usable offline after local unlock. Reference-only payment cards are confirmed for launch;full payment PAN/images need a future explicit scope decision and separate admission.

## Scope boundaries

No government verification, legal-ID equivalence, DigiLocker integration, Aadhaar OTP/eKYC/offline verification, passport/chip/NFC reading, payment execution/autofill, issuer wallet passes, emergency inheritance, public links, shared vaults, content-based recommendations, AI training, cloud inference or server document access. A saved ticket/visa image is not a guarantee it is valid for travel; a masked barcode cannot be used for boarding. Optional expiry dates are user-entered/reviewed facts; no visa/entry eligibility advice or notification-service dependency.

Basic selected-file import is mandatory; photo capture and a small camera adapter are evaluated in the new scope, with permission at use. Accepted persisted sources remain bounded PDF/JPEG/PNG. iPhone HEIC intake/conversion is an explicit admission gate; do not promise it without a licensed/local decode path. No automatic photo-library export. Password-protected PDF support is not silently added by the Aadhaar example: baseline explains the limitation, recommends an available non-protected/masked export and retains the source outside app control. Optional protected-PDF import needs a separate no-password-retention/local-parser gate.

## Design/research evidence

[Scope research](../research/2026-10-16/README.md) revisits close identity/travel products and technical/privacy constraints. Folio and TripIt already overlap the clarified use case; no novelty claim follows. [UI](../design/ui.md), [sample screen plan](prototype-plan.md) and [data model](data-model.md) give the concrete proposed behavior. Templates, regions, masks, extraction and clipboard behavior are not verified implementations. Sample screens use intentionally invalid fictional identifiers and perform no real encryption/storage/account operations.
