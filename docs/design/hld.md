# High-level design: identity and travel wallet

Revised 16 October 2026. [Product scope](../planning/product-scope.md) owns intent;[data model](../planning/data-model.md) owns records. Android/iOS first;browser-compatible domain/codec now,full browser client later. No application/deployment exists. Earlier generic-document/no-folder HLD is superseded where incompatible.

```mermaid
flowchart LR
  UI[Wallet Trips Settings] --> APP[Local commands and scoped UI state]
  APP --> DOMAIN[Typed items fields trip links and policy]
  APP --> PRESENCE[Local user presence and action leases]
  APP --> CRYPTO[Admitted crypto native job module]
  CRYPTO --> REPO[Private ciphertext repository journal encrypted metadata]
  APP --> MEDIA[Bounded source renderer safe derivative and export]
  APP --> EXTRACT[Optional admitted local OCR and review]
  APP --> COPY[Clipboard and native share adapters]
  DOMAIN --> TRIPS[Cloud-eligible trip projection and device overlay]
  REPO --> REPL[Foreground causal replication allowlisted outbox]
  TRIPS --> REPL
  REPL --> DRIVE[User Drive encrypted immutable objects]
  REPL --> API[Account grant entitlement API]
  API --> IDP[Google or Apple identity only]
  API --> DB[Minimal account grant purchase job SQL]
  DOMAIN --> BACKUP[Complete chosen encrypted backup]
```

Arrows are dependencies,not plaintext transmission. Document bytes,field values,IDs,OCR output,trip metadata and keys never go to the account API,analytics or an AI service. Ciphertext transfers client<->Drive with short-lived grants;provider sees transport/account metadata. The API does not index documents or proxy readable files. Local mode needs no account/backend;Google/Apple login,Drive permission and vault unlock remain separate.

## Modules and boundaries

Presentation draws safe projections with Wallet/Trips/Settings. Application commands coordinate imports,review,source/field reveal,copy,trip links,pins,export and recovery. Pure domain owns typed records,field provenance,cloud policy/visibility,trip membership and bounds without Flutter/native/provider imports. Vault engine owns canonical bytes/context,key handles,KDF and authentication;repository owns ciphertext,encrypted metadata,device overlays,journal,writer coordination and durable commit. Media adapter parses hostile inputs in the admitted containment boundary and produces source-bound sanitized derivatives. Optional extraction returns transient local candidates;it is never an issuer-verification service. User presence/clipboard/share are native adapters with explicit lifetime/outcome limits.

Flutter/Dart+sodium+OS PDF remains the first proof candidate,Expo an actual challenger. New OCR/redaction/plugin provenance findings widen the admission work,not justify silent proprietary SDKs. [Technology](technology.md) owns alternatives/stop rules;[runtime](runtime-boundaries.md) owns threads,pixels,plaintext and lifecycle. Full browser production worker/storage/UI remains T13;browser core byte/logic proof is current.

## Trust and scope planes

Identity plane: Google/Apple app account only;no email/password/OTP app login. Local passphrase/biometrics/recovery protect vault keys independently. Document plane: encrypted WalletItem revisions with immutable multi-asset source refs and encrypted fields/masks/derivatives. Trip plane: independent encrypted Trip revisions reference cloud-enabled item IDs;device-only overlays remain private to that device. Folder membership never promotes storage policy or duplicates a passport.

Residency derives from known intended replication,publication/readback evidence and committed verified local asset versions. The small icon summarizes that state and opens details;it cannot prove no other cloud/history copy exists. A restored old snapshot is not a global never-published witness. Cloud-only original can still have encrypted local catalog/field metadata. Trip offline count is a versioned aggregate over actual assets,not a cloud-folder icon.

## Critical workflows

Import: select file/photo and type -> bounded validation/quarantine -> encrypted source staging -> optional manual fields/transient extraction review -> safe-preview plan or whole-image concealment -> atomic local metadata/journal publication -> local status -> separately selected cloud outbox. Reject/cancel never silently retains OCR candidate values/history. Existing source app copies remain outside control.

Daily ID: unlock -> safe Wallet row -> select item -> masked/generic source+reviewed fields -> scoped local presence for a field/source reveal or copy -> immediate conceal on expiry/navigation/background/capture detection. Original image isn't loaded beneath a cosmetic blur. Manual fields work without OCR;copy is not an issuer fact.

Trip: create named folder -> link ticket/visa/booking/existing passport -> split cloud-eligible members from device overlay -> show per-item source residency -> optional Make available offline -> fetch/verify/commit exact current sources -> version-bound count. Adding/replacing a member invalidates older completion;unlink isn't delete.

Share: choose reviewed redacted derivative or original explicitly -> complete authentication -> bounded fresh output -> preview consequence -> OS share/Save to Files. Redacted pixels are burnt out;PDF text layers/attachments/metadata are excluded from new redacted outputs. Original contains all source details/codes. External copies/grants cannot be recalled by locking the app.

Recovery: exact kit/envelope + complete backup or chosen cloud -> authenticate records/ancestry/assets -> restore policies/overlays locally -> fresh device wrapper -> safe projections. Reconnect doesn't auto-upload restored local items. Existing immutable-envelope/E1/E2/archive-pairing rules remain;account reset is not vault recovery.

## Persistence and delivery

Native private files hold ciphertext;SQLite holds encrypted metadata/pointers and durable jobs with reviewed settings. Decrypted indexes/candidates/reveal state are ephemeral and cleared/inactivated on lock;no plaintext field search in SQL. One record's asset dependencies precede its encrypted RevisionRecord publication. Independent Trip/item revisions are not a provider-wide atomic transaction;missing/deleted/pending linked items have explicit UI states.

Introduce one modular OSS account API+SQL only at account/Drive/commercial milestone,with separately admitted integration/deployment environment. The Mac is the only personal workstation;no second computer or home production server is assumed. Production Linux/TLS/jobs/backups have their own access/cost gate. No OCR/AI/identity-document backend,microservice queue,Redis or mandatory BaaS.

Identity/card/travel data changes privacy/store/support obligations. [Operations](../operations/release.md),[new research](../research/2026-10-16/README.md) and[validation](../implementation/validation.md) own those gates. Reference-only payment cards are confirmed;full payment PAN/images,issuer integrations,eKYC and public links are not launch scope. No source diagram or sample proves runtime security/capacity.

## Private profile and reviewed bulk email

User subsequently added[PrivateProfile and bulk ID email](profile-sharing.md). Profile is a separate encrypted client aggregate,not account SQL or a source of automatic ID edits. Share all IDs selects unique canonical identities,freezes revisions/sources/format and prepares bounded outputs before an explicit native mail handoff. Recipient review occurs in the user's mail app. No SMTP/email server,attachment upload to our service,contacts permission,automatic Send or delivery guarantee is added. This uses existing private-repository/media/export/presence modules,not another service.
