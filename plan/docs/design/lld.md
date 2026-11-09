# Low-level contracts: identity sources,fields,trips and safe actions

Revised 16 October 2026. [Canonical model](../planning/data-model.md) owns record semantics;[privacy actions](privacy-actions.md) owns reveal/redaction/copy/export. This document owns command/port/local-state/codec entry contracts. No installed client,exact binary format or machine-readable account API is admitted. Native byte/crypto/PDF/clipboard proofs precede real documents.

## Record envelope and codec admission

One reviewed v1 suite and bounded canonical encoding must bind vaultId,recordKind,recordId,revisionId,operation,parents,format/suite/purpose and every logical asset context/digest/length. recordKind wallet_item,trip or private_profile is immutable for that identity;template changes are metadata edits with source/review invalidation where needed. Create/update WalletItem source refs,fields,mask plans and Trip body validate against their exact kind;delete contains no active body. Trip and PrivateProfile records have no source assets;card_reference assets must always be empty;ordinary ID/travel-document items require an admitted source. No field named PAN ambiguously accepts both tax PAN and payment PAN.

CipherObjectRef uses random logical ID+digest/length+purpose/origin context,never a mandatory provider fileId or path. Reusing an original across metadata edits retains its original asset/key/context. New crop/content/derivative receives new identity/key/context;mask plan and output bind exact source digest,page and transform. Source-image orientation/PDF page geometry is explicit;an export filename or a screen coordinate is not the authentication context.

Exact purpose/root-KDF registry,Argon2 units/algorithm,nonce/invocation lifetime,frame/final/trailing-data rules and key/handle disposal remain T02 admission. AES uses admitted fixed AES256/GCM96-IV/128-bit-tag and safe multi-device nonce lifetime;streaming uses admitted upstream framing with complete-file verification. No default algorithm,home-grown segmentation or hand-written crypto. Structural pre-allocation bounds supplement authentication;no attacker-controlled KDF/image/field length is allocated unchecked.

## Local commands and action results

| Command | Preconditions / effect / result |
| --- | --- |
| CreateItem / AddSource | Selected admitted type,quarantine+byte/media bounds,source orientation/role;durable encrypted staging then metadata publication;typed failed/canceled outcome |
| UpdateFields | Current item revision;only accepted manual/reviewed values;normalization explicit. Rejected/unconfirmed values never become history/backup by default |
| ReviewExtraction | Local source/revision/transform+engine version bound;candidate accept/edit/reject;commit accepted subset only or discard transient draft |
| ReplaceSource | Fresh asset/context;invalidate dependent fields/masks/derivatives and safe-copy readiness until reviewed;keep immutable original history per retention rules |
| SetMaskPlan | Exact source/page/transform and reviewed bounded regions;unknown page remains concealed;complete safe derivative verified before label/use |
| Reveal / CopyField | Current accepted field/source and recent local action proof;lease binds vault generation,item revision,action and expiry;no effect from stale completion |
| CreateTrip / UpdateTrip | Bounded encrypted trip title/date metadata and eligible refs;source-independent aggregate revision |
| AddToTrip / RemoveFromTrip | Link stable existing item;split cloud-eligible refs/device overlay. Unlink never deletes item,other links or independent pins |
| RequestCloudPromotion | Explicit per-item choice;durable pending intent precedes outbox,publication rechecks policy. No implicit folder-driven promotion |
| PinTripOffline | Freeze current trip/overlay/member/source tuple;bounded downloads+verification+local commits;partial/completed/stale/canceled result |
| PrepareExport / Share / Save | Explicit redacted/original format/pages;current source/plan/user action checks;lease+fresh output+native outcome,never fabricated delivered |
| DeleteItem / DeleteTrip | Different deliberate scopes;item tombstone affects linked views,trip tombstone only collection. Existing causal conflicts/history rules apply |
| RestoreBackup | Isolated verified full snapshot with fields/assets/trips/overlay/policy;no automatic restored-record upload;unknown history labelled |

All commands specify current base revision/operationId for local concurrency/idempotency. They act on one aggregate plus journal/overlay transaction as appropriate;there is no cross-provider atomic Trip+item update. Concurrent metadata/field/membership heads are preserved for explicit review;no arrival/wall-clock winner. Same-ID update after tombstone remains invalid;content restore creates new item identity/context. Missing item body differs from missing authenticated metadata ancestry.

## Source,field,privacy and residency projections

A source state includes imported/encrypted/authenticated/available and mask-review validity;field state includes manual/confirmed/stale/unreviewed. UI projections are named SafeItemSummary,MaskedDetail,ScopedRevealedValue,TripSummary andResidencyDetail. Safe projection never embeds the original/full fields as hidden strings/semantics. User-authored titles can contain secrets;offer generic titles without claiming perfect semantic detection.

Cloud Trip projection is an allowlist over explicitly cloud-eligible current known policy. Exclude local-only IDs,counts,titles,thumbnail choices,subject labels,hashes and search text;cloud metadata cannot contain placeholders revealing a private overlay. StopSync/Disconnect is this-device control,not distributed revocation or historical erasure. Pending/known/restored-uncertain publication evidence is monotonic when merging known newer state;an older backup cannot prove global absence.

Offline completion key = current Trip revision set + overlay generation + resolved current item revision set + required asset IDs/digests/purpose contexts + committed verified local object evidence. Late callback for an old key does not publish completion. Other pins,export/preview readers and backup snapshots prevent cleanup/unpin from removing shared bytes.

## Directional ports (language-neutral)

```text
VaultPort: unlock,lock,encryptObject,verifyDecrypt,authenticateRecord
RepositoryPort: stageCipher,commitAggregateAndJournal,readCipher,readEncryptedRecords,recoverInterruptedWrites
SourcePort: pickOrCapture,inspectBounds,renderVerifiedPage,cancelOrTerminate
ExtractionPort: proposeLocalFields(sourceRef,transform,budget),cancel,discardDraft
SafePreviewPort: renderReviewedDerivative(sourceRef,planRef,budget),verifyFreshOutput
LocalPresencePort: authorize(actionScope),captureState,revoke
ClipboardPort: writeSensitiveAcceptedValue,clearIfStillOwned,capabilities
TripPort: resolveProjection,commitOverlay,freezeOfflineTuple,publishProgressIfCurrent
ProviderPort: reservePersistedLocator,listGeneration,putImmutable,readVerify,disconnect
ExportPort: prepare,preview,sharePrepared,savePrepared,cleanupEligible
```

Opaque handles are vault/generation/purpose scoped,not raw keys in UI state. BoundedByteInput supports capped one-message or admitted streaming;don't advertise a missing native API. Native jobs and later browser workers require actual scheduling/backpressure/cancel proofs,not a Promise. User-presence scope is not an account session. ShareOutcome=handedOff/dismissed/unknown/failed;SaveOutcome and clipboard success use observed platform outcomes. A design preview must identify its simulated effects honestly.

## Local persistence and APIs

Private ciphertext files+encrypted metadata/overlay+journal follow[durability contract](runtime-boundaries.md). Full values/number hashes/OCR transcripts/mask geometry cannot leak into plaintext SQL indexes,appProperties,URLs,logs,crash attachments or analytics. Transient candidates are not persisted by default;keep only source selection/encrypted confirmed draft intent where admitted. Remote source download is complete authenticated ciphertext before content use;partial body never becomes a safe-preview/export success.

[Identity/API](identity-api.md) remains the account route/session/grant authority;only google/apple provider values pass its allowlist. Cloud authorization is separate even for Google identity. No endpoint accepts document bytes,ID/card fields,trip records,OCR,masks or vault secrets. Public support/deletion website is distinct from the later decrypting web app. Machine-readable API/schema and per-route caps are frozen before T05 handlers;this prose is not a passed conformance suite.

Typed errors extend prior set with source-review-stale,mask-review-required,unconfirmed-field,unsupported-protected-pdf,unsupported-card-data,local-policy-excluded,offline-snapshot-stale,capture-blocked,clipboard-unavailable anduser-canceled. No error maps to empty-vault/success. [Boundary registry](boundary-cases.md),[contract fixtures](contracts/README.md) and[validation](../implementation/validation.md) record finite design/test owners;documentation models assume authentication and are not runtime implementations.

## Private profile and email commands

UpdatePrivateProfile commits only its encrypted aggregate;UseProfileSuggestion requires item-level confirmation and never mutates original ID data. PrepareIdentityBatch freezes unique active identity item/revision/asset/plan/format selection,excluding profile,card references,recovery material and trip-only records. Admission is<=10items/10attachments/6MiB raw email outputs;post-MIME/provider rejection remains possible. Missing/conflicted/stale source/plan stops or explicitly deselects,never silent omission/original fallback.

Native EmailPort must expose supportsAttachments and explicit prepared-file handoff/result. Attachmentless mailto fallback isn't equivalent. Recipient addresses stay in the real composer,not API URLs/logs/server storage. Known plugin aliases and deferred reads require cleanup/source admission;three-day default cache retention isn't accepted without changed reviewed design. See[profile/email authority](profile-sharing.md);all commands/results and samples remain unimplemented product behavior.

Reference-card domain and codec guards: assets must be empty;manual field allowlist is issuer(display label bank/issuer),nickname,last4(exactly four decimal digits),optional month/year expiry. No source attachment,OCR,custom security/full-PAN field or source-bearing conversion. Enforce create/update/import/replication validation independently of UI;offer a new manual reference rather than convert an existing source-bearing item. Generic titles can still be misused;this is not perfect secret detection.

Email derivatives inherit the aggregate10-rendered-page and12MP/page job bounds across the whole batch,not per item. Source-bounded original passthrough does not rasterize pages but still obeys actual attachment/source/6MiB byte and supported-format caps. Split/review smaller batches without silent omission. Both redacted and original preparation use one scoped recent local action-proof gate for the frozen reviewed batch.
