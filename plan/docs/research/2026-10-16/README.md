# Identity/travel/profile research revision — SCOPE-03

Primary-source desk research and design reconciliation,16 October2026. User narrowed the job to IDs/trips,then added private profile and bulk email. Explicit replies confirm local use without login and reference payment cards only. Android/iOS first,browser-compatible core now,OSS implementation and Mac-only development persist. No installed competitor trials,accounts,uploads,purchases,real documents or emails. Vendor claims below are not independent audits or verified implementation.

| Report | Focus and practical conclusion |
| --- | --- |
| [Market identity/travel](market-identity-travel.md) | Folio,TripIt,Ente/Docutain,password managers,DigiLocker/walletpasses and travel tools overlap. Differentiate by a tested easy/private task flow,not novelty claims |
| [Identity details](identity-details-market.md) | Editable typed facts plus source/attachment is established;exact schemas/re-prompt/capture processing often unconfirmed. Folio recoverycode is documented but storage wording conflicts |
| [Payment-card market](payment-card-market.md) | 1Password/Bitwarden/Proton support sensitive fields under differing access/recovery models;that doesn't admit our full PAN/CVV feature. Pricing/offline docs can conflict |
| [Security/identity/cards](security-identity-cards.md) | Concealment vs actual redaction,QR/MRZ,PCI/UIDAI/phased privacy law,source/provenance and endpoint risk;no legal/issuer equivalence |
| [Platform/OCR/UI](platform-ocr-ui.md) | OSS wrapper isn't proof of OSS OCR engine/source binaries;manual first,admit bounded local OCR. Clipboard/capture/source-render proof remains open |
| [Local-only trip challenge](local-only-trip-policy-review.md) | Cloud allowlist/device overlay excludes derived leaks;explicit promotion,old-backup uncertainty,versioned offline readiness and independent pin ownership |
| [Profile/bulk email](profile-bulk-email-review.md) | Native composer capability/results/cache/MIME limits. Original report proposed15MiB hard cap;integration chose6MiB instead. Mailto cannot silently substitute attachments |

Reports preserve dated observations/proposals. Current authorities are[scope](../../planning/product-scope.md),[model](../../planning/data-model.md),[privacy actions](../../design/privacy-actions.md),[profile/email](../../design/profile-sharing.md) and[security](../../design/security.md),not every preliminary report recommendation. The full payment extension remains deferred;no CVV/PIN/OTP feature. Local Tesseract/Leptonica is a candidate,not an installed/admitted engine. Flutter is first proof candidate,Expo challenger;exact suite/format/native/WASM stable artifacts remain gated.

## Focused review sequence

The following15 topical passes describe actual distinct questions examined across the source reports and integrated plan. Several belong to the same authoring stream;they are not15 independent audits or whole-repository rechecks. Additional focused core/sample/model readbacks found specific defects and are recorded separately in[the review ledger](../../reviews/review-ledger.md).

| Pass | Question / evidence | Disposition and remaining test owner |
| --- | --- | --- |
| S03-01 | Clarified job vs generic file list;market report | Typed IDs/trips,one-level collections;R14/R16,T01/T03 |
| S03-02 | Direct ID/travel competitor overlap;Folio/TripIt | No novelty/market-fit claim;task comparison/user study T01 |
| S03-03 | Identity forms and source relationship;six-family details report | Separate immutable source and reviewed fields;no invented exhaustive vendor schemas;T03 |
| S03-04 | App unlock vs individual reveal/copy;vendor help | Explicit scoped local action policy;not encryption from a re-prompt;T07/T10 |
| S03-05 | Payment card competitors and scope | Reference-only confirmed,strict noassets/allowlist;T03/T10;T15 later |
| S03-06 | Aadhaar/QR/MRZ/issuer and legal distinctions | Conceal complete unknown pages,review independent codes;no eKYC/issuer claim;T07/T10/release |
| S03-07 | Secure redaction vs visual blur/hidden PDF content | Fresh flattened derivative,source/geometry binding;T07/T10 output inspection |
| S03-08 | OSS OCR wrappers/native assets/processing location | Proprietary default/archived binary shortcuts rejected;T14 bounded local proof/manual fallback |
| S03-09 | Source edits/OCR errors/Unicode/visa dates | Leading zeros,review/stale invalidation,visa facts separate;T03/T14 |
| S03-10 | Local items inside synced trips;adversarial policy review | Allowlist plus device overlay,no implicit promotion/derived leaks;T06 |
| S03-11 | Offline counts,shared pins and restore history | Exact version/assets/localcommit tuple;oldbackup uncertainty/monotonic knownpublication;T03/T06/T08 |
| S03-12 | Private profile vs provider/ID metadata | Encrypted optional aggregate,no implicit overwrite/API leak;T16/T05 |
| S03-13 | Bulk ID selection/format/source review | Unique active canonical IDs,exact frozen coverage,no silent omissions/fallbacks;T07/T16 |
| S03-14 | Native mail capability/cache/MIME/results | 6MiB+aggregate budgets,attachment-capability gate,alias lifecycle;final Send external,no delivery claim;T00/T16 |
| S03-15 | Concrete crypto algorithm and multiple layers;root upstream docs recheck | Preferred XChaCha20-Poly1305+Argon2id,reviewed envelope hierarchy;no custom stackedcipher/unhackable claim;T00/T02/T10 |

Primary access dates/links and vendor wording conflicts are in each report. Root freshly reopened libsodium secretstream/XChaChaAEAD/password-KDF,AppleKeychain and AndroidKeystore references on16October;source capabilities don't validate our bindings. Metadata/model/Firefox checks are different evidence classes and cannot close product acceptance. See[actual evidence](../../implementation/evidence/2026-10-16-scope.md) and[scope impact inventory](../../reviews/2026-10-16-scope-impact.json).