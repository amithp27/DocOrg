# Focused final core consistency review

Readback completed 2026-10-16, approximately02:58UTC, against the staged tree at `/private/tmp/docwallet-scope3/project_docwallet/docs`. Read all12 nominated files: planning/{requirements,product-scope,data-model}.md and design/{hld,lld,privacy-actions,profile-sharing,security,runtime-boundaries,storage-sync,backup-format,identity-api}.md. This is a focused cross-document review of the named concepts, not a whole-repository audit, dependency/security assessment or runtime acceptance. No core document was edited; no external action occurred. Parent edits after these reads require targeted recheck.

## Material findings and minimal fixes

### F01 — Confirmed scope is still called unanswered in its product authority

`planning/product-scope.md:23` still calls account-free local creation an optional clarification and reference-card launch depth pending/provisional. This directly contradicts its own confirmed reference-only paragraph atline9, `planning/requirements.md:26,30`, `design/security.md` and the user's latest confirmations. An implementer following the product authority could reopen login gating or full-card launch scope unnecessarily.

**Minimal fix:** replace the stale paragraph with confirmed no-login local creation and confirmed bank/nickname/last4/expiry references. Google/Apple authenticate optional account features; full payment PAN/images require a future explicit product decision and separate admission. Preserve any historical pending wording only in dated history, not the current authority.

**Affected check:** scope/handoff and R19/R20; no new user decision is required.

### F02 — Reference-card prohibition needs the same strict domain/codec rule as the UI

`design/privacy-actions.md:34` explicitly excludes card photographs from reference-card UI. `planning/data-model.md:9,28` represents card_reference inside a general WalletItem with ordered assets, while `design/lld.md:7` says Trip/card-reference records “can have no source assets.” That makes an empty list permitted rather than required and leaves the source-bearing/custom-field validation route underspecified. The source/field rules need to enforce the confirmed reference-only boundary independently of presentation.

**Minimal fix:** make card_reference's asset list **always empty** and its structured-field allowlist explicit: bank/issuer, nickname, exactly four reference digits and optional month/year expiry; no full-PAN/security field, OCR, source attachment or image action. Create/update/import/replication schema validation must reject excluded card-reference shapes. Reject conversion of a source-bearing item into a card reference; offer a new manual reference instead, without claiming deletion of the old source/history. This is a data-class restriction, not a guarantee of detecting secret text someone types into a nickname or mislabels in generic import.

**Affected check:** T03/T10 and optional later T15; include non-UI record/command paths and malformed card-reference fixtures.

### F03 — The email batch's item/attachment cap does not yet explicitly join the rendered-page budget

`design/profile-sharing.md:17` and `design/lld.md:68` impose10items/10attachments/6MiB and explicitly mention only the general25MiB output ceiling. `planning/requirements.md:44` and `design/runtime-boundaries.md:53` also impose10 selected export pages and12MP/page. Ten front/back IDs can become10image-only PDFs with20rendered pages while satisfying the email counters. It is unclear whether the whole batch or each sub-job owns the page cap.

**Minimal fix:** state that email preparation also inherits the general **aggregate rendered-page and per-page pixel limits across the entire batch**, with no silent omission. If a larger aggregate page count is desired, give it a separate measured admission decision rather than reset the cap per item. Distinguish bounded original-file passthrough from page-rendering jobs, preserving the existing original-PDF alternative only within the source/email byte and format limits. User can split/deselect/review a smaller batch.

**Affected check:** T07/T16/runtime budgets; include10two-sided IDs and multipage originals/derivatives. The6MiB cap itself is consistent across the core files and correctly disclaims universal provider acceptance.

### F04 — Redacted-export authentication is inconsistent between workflow and action authority

`design/hld.md:47` says both redacted/original sharing complete authentication before output. `design/privacy-actions.md:22` explicitly requires local action proof for originals, while the redacted row atline21 contains source/plan/output review but no action-proof gate. `design/profile-sharing.md` then reuses those actions. A redacted copy may intentionally retain personal information, so “redacted” is not a substitute for deciding authorization freshness.

**Minimal fix:** add the same scoped recent local action-proof condition to the redacted Share/Save row, or explicitly document a deliberate lower gate and reconcile HLD/batch flow. Existing recommendations favor one scoped preparation/handoff authorization for the reviewed batch, not a new biometric prompt per attachment. Preserve the documented special handoff lease while vault keys/UI relock.

**Affected check:** T07/T10/T16; cover direct redacted export and bulk redacted export, late auth/lock/capture callbacks and the accepted batch scope.

### F05 — Network-evidence sentence incorrectly prohibits intended network flows

`design/profile-sharing.md:31` says T10 verifies no source/profile/recipient data in “logs,network or account backend.” The same authority permits OS email handoff, and `design/storage-sync.md:69` permits explicitly chosen encrypted profile replication. Cloud source retrieval and ciphertext upload necessarily use the network. The blanket sentence cannot be a truthful test expectation.

**Minimal fix:** require no plaintext source/profile/recipient values in logs,telemetry,account API or unapproved network paths. Permit only the specifically authorized encrypted client–Drive traffic and explicit prepared-file native handoff, with the latter's mail-provider/draft/cloud-link disclosure. Recipient drafts never enter DocWallet networking/backend/history. Test the actual allowed destinations/data classes rather than assert zero document-related network bytes.

**Affected check:** T10/T16 network/privacy evidence and identity API exclusion; no need to weaken the account-server plaintext prohibition.

## Material joins found coherent in this readback

- Profile remains encrypted client data distinct from account metadata, works without login and cannot silently rewrite accepted ID facts. Storage-sync explicitly requires its own cloud choice; full chosen backup can include local-only profile/items while account/trip operations cannot promote them.
- Source assets, accepted fields, mask plans and safe derivatives bind immutable source/page/geometry/purpose; replacement invalidates dependent fast-copy/review state. Rejected/cancelled/unconfirmed OCR values/transcripts are transient by default and excluded from history/backup.
- Reveal revokes on navigation/background/lock/revision/capture detection, checks already-active capture and late callbacks, and does not imply iOS universal screenshot prevention or protection against compromised unlocked code. Clipboard and native-copy limits are candid.
- Bulk selection deduplicates canonical identities, excludes card references/profile/kits, freezes specific current sources/plans and rejects missing/stale/conflicted output without silent original or text-only fallback. No recipient persistence, SMTP/backend email or delivery guarantee is introduced.
- Native handoff allows only already prepared scoped plaintext while keys/UI relock. Plugin aliases/deferred reads remain an admission gate; the three-day email cache default is rejected as-is.6MiB and MIME/provider caveats are consistent.
- Local/cloud badges describe current-device policy/evidence rather than global absence. Cloud TripRecord excludes local-overlay IDs/counts/title/thumb derivatives; reconnect/restore cannot silently upload local-only records. Existing old-backup uncertainty remains explicit.
- Recovery retains exact kit/envelope/archive pairing, no lost-secret regeneration/revocation claim, root-key compromise migration and kit-authenticated bootstrap consistency. One crypto suite/purpose-KDF/nonce/format gate remains unresolved honestly; nothing here proves runtime crypto acceptance.

No additional material contradiction was identified within these reviewed joins. That is not an exhaustive correctness claim about the repository or future admitted codecs/native adapters.

## Targeted disposition after reconciliation

Rechecked2026-10-16, approximately03:04UTC. Read the changed product-scope/data-model contracts,LLD reference/email additions,privacy-action row,profile-sharing bounds/evidence and appended security algorithm proposal. This is targeted correction readback,not a fresh full-core/repository audit or runtime test.

| Finding | Disposition and observed correction |
| --- | --- |
| F01 | **Addressed in design.** Product-scope now explicitly confirms no-login local creation and reference-only cards;future full payment PAN/images need a new scope/admission decision |
| F02 | **Addressed in design.** Data-model's Reference-card invariant and LLD domain/codec guards require empty assets,manual allowlisted fields,exactly four decimal digits,month/year expiry and rejection across create/update/import/replication/source-bearing conversion paths;they retain the generic-input detection caveat |
| F03 | **Addressed in design.** Profile-sharing and LLD now apply10rendered pages/12MP per page across the entire batch,with bounded original passthrough distinct and6MiB/attachment/format/source caps retained |
| F04 | **Addressed in design.** Privacy-actions' redacted Share/Save row now requires scoped recent local proof;profile-sharing/LLD explicitly apply one reviewed-batch gate to both output modes without per-attachment prompts |
| F05 | **Addressed in design.** T10 network expectation now excludes plaintext/unapproved paths while specifically permitting encrypted client–Drive transfer and reviewed native handoff;recipient drafts stay outside DocWallet networking/backend/history |

No new material contradiction was identified in those fixes. Implementation/validation evidence remains required;“addressed” here means the documentation gap is reconciled.

### Appended algorithm proposal

The preferred **secretstream XChaCha20-Poly1305 file payloads + XChaCha20-Poly1305 AEAD bounded metadata/envelopes + Argon2id v1.3 local-passphrase wrapping** proposal is technically coherent and correctly identified as proof order/recommendation. It does not claim the wrapper,exact suite,build,format,purpose-KDF registry or device/browser behavior has passed admission. AES-GCM remains an explicit evidence-dependent alternative,with no silent suite fallback. The wording correctly separates random root/content keys from passphrase-derived wrapper keys.

Independently revisited primary libsodium sources on2026-10-16: [secretstream](https://doc.libsodium.org/secret-key_cryptography/secretstream) documents generated stream headers/nonces,authenticated ordered chunks and final/rekey tags;[XChaCha AEAD](https://doc.libsodium.org/secret-key_cryptography/aead/chacha20-poly1305/xchacha20-poly1305_construction) supports random192-bit nonces and qualifies its recommendation where outside-library interoperability is not a concern;[pwhash API](https://doc.libsodium.org/password_hashing/default_phf) official indexed text identifies explicit ARGON2ID13 as Argon2id version1.3. DocWallet's required native/browser vectors and exact constants remain the implementation gate rather than an assumption that every wrapper exposes those APIs identically.

The new section correctly rejects routine stacked AES+XChaCha as an “unhackable” guarantee,does not confuse envelope wrapping with doubled security strength,and retains complete-file acceptance despite authentic intermediate chunks. Its warning that stream rekeying cannot provide archival forward secrecy while original content keys remain recoverable is appropriate for this retained-backup/history design. Device/TLS/lifecycle/renderer/release controls are presented as separate protections,with hardware/API behavior untested. No material correction to the new proposal is required by this focused review.
