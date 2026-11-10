# Canonical identity/travel data model

Revised 16 October 2026. This owns logical item/field/asset/trip policy. [LLD](../design/lld.md) owns interface/codec admission; [replication](../design/storage-sync.md) owns causal publication; [privacy actions](../design/privacy-actions.md) owns reveal/redaction/export. All records below are provisional design contracts, not implemented tables or an interoperable byte format.

## Aggregates and identities

| Aggregate/type | Required meaning and invariant |
| --- | --- |
| WalletItem | Random itemId; kind identity/travel_document/general_document/card_reference; template, encrypted title/tags/person reference, field set and ordered assets. Single vault owner; a person reference does not create account membership/permissions |
| Custom document | A general_document with user-entered encrypted title and no required predefined template; intake and storage rules match other documents |
| IdentityTemplate | driving_licence, passport, aadhaar, tax_pan, voter ID, work/education ID and other. Template is user-selected; no citizenship/issuer authenticity inferred from an image or checksum |
| Person | Opaque personId and encrypted display details for the owner or a family member under the profile. Distinct IDs may have the same name; deletion must not silently delete linked documents. This is not a shared user account. |
| TravelTemplate | ticket,boarding_pass,visa,booking,other. Confirmation numbers, passenger details and machine-readable codes are sensitive too |
| AssetRef | Random immutable assetId,role(front/back/page/attachment),logical ciphertext digest/length,key handle/context,source media facts. A metadata edit can reuse its exact origin context; a crop/replacement creates a new asset/context |
| StructuredField | Stable fieldId/type,label,value,normalization/provenance/review state and sensitivity; all encrypted. Separate tax_pan_number from payment_card_pan; no overloaded PAN key |
| ExtractionCandidate | Candidate value,source assetId/digest/page/transform,engine/parser version and confidence if meaningful; user must accept/edit. Not an authenticated issuer fact |
| RedactionPlan | Exact source asset/digest/page,coordinate convention/transform revision,reviewed mask regions and covered surfaces(number,name,photo,QR/barcode/MRZ). A replacement/crop invalidates it |
| SafeDerivative | Fresh flattened raster/image-only PDF, bound to source+plan+renderer/version and absence-of-hidden-content verification. Thumbnail and share output have distinct purpose/context; encrypted at rest |
| Trip | Random tripId,encrypted title/optional local dates/timezone/destination,cloud-eligible member item IDs and revision parents. One level; no implicit document copy or policy inheritance |
| TripLocalOverlay | Device-only encrypted supplemental item IDs and local ordering/pin intent. Never serialized into a cloud TripRecord,including derived counts/titles/thumbs |
| PrivateProfile | One vault-owned encrypted record for preferred name, official name, birth date and address, accessible in the profile flow after successful provider sign-in; generic avatar initially. Separate from account provider identity; no issuer status or implicit document updates. Cloud save remains disabled for now. |
| EmailBatch | Transient frozen unique item/revision/asset/format/plan/output selection;no recipient address persisted or uploaded. Profile,kits and card references excluded from Share all IDs |
| SyncPolicy / Residency | User intent to replicate is separate from evidence of published bytes/local verified assets. Device-only badge describes this device's current policy/evidence,not a global proof. Pending promotion,known publication and restored uncertainty are distinct; other copies/history can exist |
| RevealLease / ExportLease | Scoped vault/generation/item revision/asset/field/action,expiry/background invalidation and app-owned plaintext/alias inventory. Never an account-session token |

A WalletItem is the canonical saved record. Trip membership links its itemId. There is no duplicated passport per trip or inheritance of cloud authorization from a folder. Provider file IDs/absolute paths/format-specific renderer coordinates never define logical identity. Deleting a trip removes its collection metadata/links only; deleting an item is a separate deliberate action affecting every linked trip.

## Field types and review

Template examples: document_number,display_name,birth_date,expiry_date,issuer,country; ticket_reference,carrier,departure_date/local_time/timezone; visa_reference,valid_from,valid_until,permitted_stay_duration,entry_count,optional_admitted_until; booking_reference,address/date. Full payment card image/number support is requested for a later milestone and remains absent from the baseline schema pending dedicated review; no standalone PIN/OTP feature is planned. Visa validity end,permitted stay,entry count and admitted-until are distinct;unknown/partial values remain unknown and never determine entry eligibility.

Field value is a string or explicit structured date/date-range with precision, not a floating-point number. Preserve leading zeros,letters,spaces and exact user text; store optional normalized comparison/copy form separately with visible confirmation. Tax PAN and government formats must not be guessed from a generic number parser. Raw OCR text is transient by default and is not a local/cloud search index. Source image remains immutable; changing a field doesn't alter its pixels.

Review states: manual_user_entered,user_confirmed_candidate,unreviewed_candidate. Only the first two enter normal reveal/copy/search projections; the third is isolated in Review fields. Replacing its source marks source-dependent confirmed fields stale and disables fast copy until reconfirmed (manual fields can be retained only by explicit user choice). Format/checksum plausibility is a separate optional hint, never verified ID/eKYC. Accepted user edits are saved in the new encrypted metadata revision. Rejected/cancelled/unconfirmed candidate VALUES and raw OCR transcripts never enter durable revisions/history/backup by default;candidate drafts are transient and discarded on lock/cancel. Only bounded decision/provenance codes without rejected values are retained when needed; concurrent field edits preserve full heads for review, not fieldwise silent merge.

## Bounds before codec freeze

Provisional caps: source<=25 MiB;PDF<=100 pages;image<=25MP;<=8 source assets and<=100 MiB aggregate per item;<=32 structured fields;<=2048 UTF-8 bytes/value and64 KiB aggregate encrypted metadata plaintext limit; title<=120 codepoints/480 UTF-8 bytes;<=20 tags with<=40codepoints/160bytes each. Entire-record bound wins over per-field sums. A trip<=500 links per revision with an explicit serialized-byte cap; larger collection requires revised measured design, not truncation. Batch import<=10 files, processed serially. Mask sets are bounded per page/asset and total metadata; exact region/page cap is frozen in codec proof before exposing the feature. OCR/raster jobs have separate runtime pixel/time/memory budgets.

Local SQL stores opaque IDs,kind-neutral job state and encrypted metadata/locators as required, never titles/numbers/parsed text/raw OCR/masks in plaintext indexes. Unlocked search is an ephemeral name/tag/template/type index; sensitive full-number/content search is not a default feature. No identifier-hash analytics/dedup shortcut. Local provider-job and trip-overlay indexes must be encrypted or contain only reviewed opaque values.

## Trip and cloud projection rules

A cloud TripRecord may contain only item IDs explicitly cloud-enabled in the current known policy and must exclude local-only membership derivatives: IDs,counts,labels,thumbnails,hashes,search text and inferred subject labels. Trip title/destination are explicit user-synced facts,not automatically generated from hidden members. Add local passport to synced trip -> local overlay only with a device-only explanation. Enable item cloud replication -> explicit confirmation and durable promotion; cloud publication rechecks policy,not just UI state. A trip action never changes an item's policy.

The label On this device means sync is off here,not a global never-uploaded promise. A pre-promotion backup or another device may have published the same stable ID later; restored uncertainty is explicit and merging an older backup cannot downgrade newer known publication/policy. Once publication is requested/pending,show a pending cloud state. No per-item 'make local-only again' operation is promised in baseline. Disconnect/Stop syncing controls this device's future activity; it neither revokes copied keys nor instantly stops offline replicas. Previously published items retain honest 'cloud copies may remain' state; cloud removal is a separate best-effort provider/history operation. A fresh restored installation preserves source policy/overlays and cannot silently enqueue every record for upload.

Removing a member doesn't delete an item,its other links or a manual offline pin. If an item is deleted elsewhere,trip resolves to a missing/deleted reference with an explicit remove/replace action; never silently link a same-named item. Deleting/restoring whole trip follows its own revision history; restore deleted content uses new item IDs/contexts as the causal authority specifies.

## Offline completeness and backup

Trip offline checkpoint binds trip revision(s),overlay generation,exact resolved member IDs/item revisions and every required asset ID/digest/context plus committed verified local bytes. No conflict,pending ancestry,missing body or stale download callback can set complete. Membership/source change invalidates the checkpoint. Newly added items need a new bounded download; default does not silently download future/large files. Removing a link can release its trip pin only when no other pin/reader/export/backup needs it.

Original-in-cloud means source assets are not committed locally; encrypted details/thumbnail/catalog may still be on the device. Icons describe original residency,not zero local metadata. Whole-vault backup explicitly includes item fields/masks/assets,trips and source-device local overlays/policies,with all retained history/dependencies and exact recovery envelope. It can contain device-only items because the owner deliberately exports it. Another device restores overlays into a new local overlay namespace; it must not upload them by reconnecting.

## Private profile and bulk sharing

Profile fields are optional and encrypted with the vault. App-account email/provider subject can exist in the minimal account service;private profile contact/address/ID-related data cannot. Google/Apple details never silently populate an encrypted profile without the owner's confirmation. No family/recipient ACLs or multiple-person profile model is implied. User can copy one accepted profile field through the same local action gate. Saving a profile doesn't change an ID or travel record;using it as a field suggestion requires explicit item-level review. Profile deletion does not delete source documents;retained encrypted history/backup rules are explained.

Share all IDs freezes active canonical identity item IDs once across all trip links;it excludes card_reference,travel-only records,PrivateProfile and recovery material. Resolve a selected specific current revision and every chosen source/plan. Any stale source/plan,unresolved conflict,missing body or failed preparation blocks that item's batch;no silent omission or fallback to full originals. User can deselect/review/retry. Export constraints and native handoff are owned by[profile/sharing](../design/profile-sharing.md). Profile metadata obeys the same64KiB/value bounds and safe projection rules;new profile record has no source assets by default.

Reference-card invariant: assets=[];only manual issuer(display label bank/issuer),nickname,last4(exactly four decimal digits),optional expiry month/year fields. Reject additional structured fields,source attachments/OCR and conversion of a source-bearing item through every command/import/replication schema path. Create a new reference explicitly. This does not detect every secret typed into a nickname or mislabeled generic document.
