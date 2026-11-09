# Boundary-case decisions

Revised 2026-10-16. This is the generated readable view of [boundary-cases.json](boundary-cases.json), the single authority for case IDs/triggers/outcomes. All product verification is **unrun** unless linked actual runtime evidence says otherwise. This is a finite design baseline, not a claim that every possible failure is known. Add cases as research, implementation or user evidence exposes behavior; reconcile concept authorities together.

163 specified cases in 21 categories. [Platform scope](../planning/platform-scope.md) distinguishes current mobile/portable-core gates from later browser work. [Validation](../implementation/validation.md) owns runtime evidence; [the causal model](../tools/check_causal_model.py) checks a bounded abstract subset only.

## Setup and unlock

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| SET01 | Creation canceled before durable bootstrap | Discard unpublished staging; an existing vault is unchanged; no empty vault replaces it. | T02 / mobile/core |
| SET02 | Creation committed but app closes before kit verification | Reopen locked local vault; show recovery-incomplete state; disable cloud enablement until kit verified. | T02 / mobile/core |
| SET03 | Wrong passphrase, recovery key or corrupted wrapper | Return generic unlock failure; retain ciphertext; never reset or erase automatically. | T02 / mobile/core |
| SET04 | Malformed salt/nonce/KDF parameters or huge declared memory | Reject bounded parser input before KDF allocation; no automatic downgrade/rewrite. | T02 / mobile/core |
| SET05 | Passphrase contains Unicode, spaces or invalid encoding | Use specified exact UTF-8 without trimming; reject invalid input; cross-runtime vectors cover accepted bytes. | T02 / mobile/core |
| SET06 | Biometric enrollment changes or authentication-bound key is inaccessible | Require passphrase or verified kit; do not fall back to an unprotected key read. | T02 / mobile/core |
| SET07 | App background/hidden/explicit lock during crypto completion | Redact immediately; invalidate unlock generation; discard late plaintext results before publication. | T02 / mobile/core |
| SET08 | New install sees orphaned iOS keychain entry | Require explicit recover/re-enroll; never auto-unlock from reinstall-surviving key material. | T02 / mobile/core |

## Keys and recovery material

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| KEY01 | User loses kit but can still unlock device | Do not promise to regenerate the original random secret; follow the versioned recovery-envelope replacement flow. | T04 / mobile/core |
| KEY02 | User suspects old kit or vault key was copied | Full fresh-root vault migration required; replacement recovery wrapper alone cannot revoke copied old root/ciphertext. | T04 / mobile/core |
| KEY03 | Replacement kit interrupted before new wrapper is durable | Retain old active recovery envelope; do not declare new kit ready. | T04 / mobile/core |
| KEY04 | New kit and wrapper verified but old device is offline | Old device may still hold root/old key; preserve compatibility and warn old-kit copies may remain usable. | T04 / mobile/core |
| KEY05 | All devices lost and no usable kit/backup | No server bypass; explain permanent inaccessibility; never sell an email reset as decryption recovery. | T04 / mobile/core |
| KEY06 | RNG/native crypto initialization fails | Fail closed with retryable local error; no fixed nonce, timestamp seed or weak random fallback. | T04 / mobile/core |
| KEY07 | File/manifest context key or object kind is substituted | Authentication fails; no preview/export; keep prior known-good copy. | T04 / mobile/core |
| KEY08 | Passphrase changes after an attacker copied an older local wrapper | Describe rewrap as local credential change only; root compromise response remains full migration. | T04 / mobile/core |
| KEY09 | Replacement kit E2 is used with an old offline E1-only archive | No implicit compatibility: retain matching old kit or create/verify a new E2 complete backup; distinguish cloud-ready from archive-ready. | T04 / mobile/core |

## Import and metadata

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| IMP01 | Canceled or denied system picker | Return to original screen without a failed-save tile or leaked temporary app copy. | T03 / mobile/core |
| IMP02 | Source disappears/changes or read ends early during encryption | Abort staging; retain prior state; require reselect/retry and fresh encryption state. | T03 / mobile/core |
| IMP03 | Source exceeds 25 MiB precheck or streaming byte count | Reject at either boundary; remove incomplete staging; existing files survive. | T03 / mobile/core |
| IMP04 | Extension/MIME disagree with bounded signature sniffing | Reject unsupported/ambiguous type; do not trust extension or invoke arbitrary external viewer. | T03 / mobile/core |
| IMP05 | Image decoder encounters excessive pixels/EXIF orientation | Enforce decoded dimension/pixel budget and orientation safely; serial processing; reject beyond limit. | T03 / mobile/core |
| IMP06 | PDF is malformed, encrypted or over supported page limit | Reject unsupported import with actionable explanation; never remove original or silently strip protection. | T03 / mobile/core |
| IMP07 | Duplicate names, duplicate content or long/non-Latin labels | Allow separate document IDs; validate name/tag length and safe export filename; no implicit dedup identity merge. | T03 / mobile/core |
| IMP08 | Batch contains successes, bad files and cancellation | Commit per file; show exact outcomes; retry only failed items; cancel never undoes earlier durable saves. | T03 / mobile/core |

## Local durability and quota

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| LOC01 | Crash before file rename or staged generation commit | No visible half-document; startup cleans unreferenced staging after safe grace. | T03 / mobile/core |
| LOC02 | Crash after ciphertext rename but before SQL visibility | Recover orphan reference or safely clean unreferenced ciphertext; no false committed document. | T03 / mobile/core |
| LOC03 | IDB request succeeds then final transaction aborts | Save remains failed/pending; only transaction completion permits local-save confirmation. | T13 / later browser |
| LOC04 | Metadata commit refers to missing/corrupt local ciphertext | Mark content unavailable/corrupt; retain metadata and recover from verified cloud/backup if possible. | T03 / mobile/core |
| LOC05 | Native disk fills mid-write (browser quota at T13) | Preserve prior committed data and last good copy; report required space, not empty wallet. | T03 / mobile/core |
| LOC06 | User clears browser data, private session ends or WebKit evicts data | Explain browser-copy loss/recover from cloud/backup; persistence request is not a permanence guarantee. | T13 / later browser |
| LOC07 | User unpins sole-known-good local bytes | Block automatic eviction; require verified other copy or explicit destructive acknowledgement. | T03 / mobile/core |
| LOC08 | Concurrent local import jobs (browser tabs at T13) commit to the same vault | Use local writer coordination plus transactional uniqueness; stale generation cannot overwrite a completed operation. | T03 / mobile/core |

## Preview and document safety

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| VIE01 | One content frame corrupt/missing/reordered or final tag absent | Fail whole-file verification; never open an incomplete trusted preview. | T07 / mobile/core |
| VIE02 | Trailing frames/data appear after declared final file | Reject structural mismatch; no permissive partial success. | T07 / mobile/core |
| VIE03 | PDF contains JavaScript, external resources or embedded attachment actions | Disable active/network behavior and unapproved links; use isolated/bounded renderer path. | T07 / mobile/core |
| VIE04 | Decoded PDF page or image exceeds render budget | Stop page/render operation with explanation; retain encrypted original. | T07 / mobile/core |
| VIE05 | Thumbnail missing or corrupt while original authentic | Use a generic silhouette or an already reviewed source-bound safe derivative; never regenerate an unmasked thumbnail as the default. Retain original; any fresh derivative requires current mask/output verification. | T07 / mobile/core |
| VIE06 | Content fetch canceled/locked mid-download | Leave verified existing ciphertext intact; discard unpublished plaintext; show retry state. | T07 / mobile/core |
| VIE07 | Metadata valid but newest payload unavailable | Keep latest causal metadata and show unavailable-content state; never silently substitute stale older payload. | T07 / mobile/core |
| VIE08 | Viewer crashes or cannot support a valid admitted PDF | Keep encrypted source and report the renderer limitation. A separately explicit original export requires the same current scoped local-action proof and full-data warning; no automatic original fallback or server conversion. | T07 / mobile/core |

## Sharing and export

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| EXP01 | Web Share unavailable or rejects the prepared File MIME | Offer local download; never upload plaintext for a share URL. | T13 / later browser |
| EXP02 | Preparation consumes web user activation | Present a new explicit Share prepared file gesture; do not call share from a stale async gesture. | T13 / later browser |
| EXP03 | User cancels native OS share sheet (browser sheet at T13) | Treat cancellation as normal; close or retain prepared export according to lease policy; no false sharing success. | T07 / mobile/core |
| EXP04 | Destination app reads a native shared URI later | Grant narrow read access; coordinate lease cleanup with platform behavior; test delayed consumers before promising TTL. | T07 / mobile/core |
| EXP05 | App is killed/backgrounded during plaintext handoff | Obscure UI; cleanup journal enables next safe sweep; no guarantee suspension erases temp bytes on schedule. | T07 / mobile/core |
| EXP06 | Raster selection exceeds ten pages, 12 MP/page or 25 MiB total | Apply ten rendered pages and 12 MP/page across the entire prepared operation, plus the general 25 MiB total bound and tighter 6 MiB email bound. Stop before excess; offer a smaller reviewed selection or a separately explicit original choice, never silently fall back from redacted to original. | T07 / mobile/core |
| EXP07 | PDF contains signatures/accessibility/text; user selects image conversion | Warn that conversion loses signatures/accessibility/text semantics. Preserve encrypted original; its separate export still requires explicit full-data choice and the same current scoped local-action proof. | T07 / mobile/core |
| EXP08 | User expects recipient copy to stay encrypted/revocable | Explain plaintext handoff and destination control before first share; no remote recall/expiry claim. | T07 / mobile/core |

## Cloud provider and tokens

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| CLD01 | Drive consent denied or partial scope granted | Keep local wallet usable; show disconnected/insufficient permission; no full-drive scope escalation. | T05 / mobile/core |
| CLD02 | Different Google cloud account from app-login account | Display destination identity explicitly; authorize linking and do not confuse email match with ownership. | T05 / mobile/core |
| CLD03 | App folder renamed/moved/trashed or duplicates exist | Use saved provider IDs/authenticated vault identity, not folder name; prompt selection/repair; never merge unknown roots. | T05 / mobile/core |
| CLD04 | Upload request times out after provider committed object | Retry same persisted pre-generated object ID; inspect 409/existing object and verify expected bytes before reuse. | T05 / mobile/core |
| CLD05 | Provider list returns empty page with next token or incompleteSearch | Continue/retry discovery; never infer no documents/deletions from incomplete enumeration. | T05 / mobile/core |
| CLD06 | Pagination cursor rejected or provider changes during list | Restart idempotent discovery with bounded budget; preserve trusted local catalog and pending dependencies. | T05 / mobile/core |
| CLD07 | 429/403 quota, egress budget or provider outage | Classify retryable/backoff vs explicit quota/consent error; retain durable local jobs and local functionality. | T05 / mobile/core |
| CLD08 | Refresh invalid_grant, revoked grant or seven-day testing token expires | Ask for reconnect; no infinite refresh loop or destructive catalog reset; publishing-mode test required. | T05 / mobile/core |

## Replication and deletion

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| SYN01 | Authenticated child arrives before one of its metadata ancestors | Keep pending-dependency state; do not calculate competing heads from a causally incomplete set. | T06 / mobile/core |
| SYN02 | Two concurrent updates have skewed wall clocks | Preserve both heads; display deterministic ordering only; explicit resolution references all reviewed heads. | T06 / mobile/core |
| SYN03 | Delete dominates an old revision that arrives much later | Keep deleted state after ancestry resolves; old upload cannot silently resurrect it. | T06 / mobile/core |
| SYN04 | Delete and offline edit share the same live parent | Show concurrent edit/delete conflict; Keep deleted creates merge tombstone; Keep content creates new document ID. | T06 / mobile/core |
| SYN05 | Update on same document descends from a tombstone | Reject forbidden resurrection; restore/new content uses a new document ID and fresh bound context. | T06 / mobile/core |
| SYN06 | RevisionRecord rename references original immutable payload | Use original payload-origin context; metadata revision AAD changes independently; no whole-file re-encryption required. | T06 / mobile/core |
| SYN07 | Duplicate operation ID has divergent authenticated content | Quarantine identity collision/corruption; never select by filename/time or overwrite known valid record. | T06 / mobile/core |
| SYN08 | Missing/cyclic/cross-document parents or excessive conflict fan-in | Unknown authenticated metadata parents remain pending; reject proven cycles/cross-record edges and invalid schema. Bound conflict fan-in and incremental merges without silently dropping heads; payload absence is separate from causal readiness. | T06 / mobile/core |
| SYN09 | An old scan response arrives after cursor rejection/restart with same query/cursor | Check captured generation token before applying/completing scan; reject stale callback without clearing trusted records. | T06 / mobile/core |

## Backup and restore

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| BAK01 | Full backup begins while edits/replication continue | Freeze causally closed metadata snapshot, pin referenced ciphertext and fetch missing remote-only dependencies. | T04 / mobile/core |
| BAK02 | Remote-only historical dependency cannot be fetched | Do not label archive complete; preserve staging/retry or fail with missing-dependency report. | T04 / mobile/core |
| BAK03 | User requests encrypted archive of selected documents | Not in v1; original vault root must never be put into a selected-document archive; future design requires independent keys. | T04 / mobile/core |
| BAK04 | Archive part missing, hash wrong or inventory incomplete | Reject isolated import as incomplete; no replacing good local vault; report exact safe missing-part identifiers. | T04 / mobile/core |
| BAK05 | Archive includes paths, duplicate object IDs or oversized/decompression payload | Use path-free IDs/bounded parser; reject traversal/collisions/bombs before extraction/visibility. | T04 / mobile/core |
| BAK06 | Restore crashes midway or disk fills | Resume verified staging or retry; preserve old valid vault and prior completed backup. | T04 / mobile/core |
| BAK07 | Old authentic backup is restored over newer seen state | Explicit isolated restore/new destination and rollback warning; no silently replacing newer trusted generation. | T04 / mobile/core |
| BAK08 | Untrusted recovery envelope has a larger version/timestamp | No largest-version authority rule; verify against provided kit and vault identity; preserve rollback limits. | T04 / mobile/core |
| BAK09 | Public bootstrap format/suite/vault facts disagree with kit-authenticated envelope | Reject mismatch before restored state publication; untrusted bootstrap never overrides trusted kit context. | T04 / mobile/core |

## Identity and sessions

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| IDN01 | OAuth callback has wrong state/nonce/issuer/audience/signature | Reject before session/grant linkage; consume/invalidate attempt per bounded transaction rules. | T05 / mobile/core |
| IDN02 | Callback replay or native handoff code reused | Atomic single-use redemption tied to original challenge; one success at most; no raw session in URL. | T05 / mobile/core |
| IDN03 | Attacker supplies return URI/client/provider endpoint | Exact google/apple provider and return/discovery allowlists; reject other providers, arbitrary redirects, email/password routes or client-selected endpoints. No SSRF/mix-up target or silent identity/cloud authorization coupling. | T05 / mobile/core |
| IDN04 | Apple form-post callback lacks normal SameSite cookie | Validate server-held OAuth transaction binding and provider data; no broad CSRF bypass on product mutations. | T05 / mobile/core |
| IDN05 | Two provider identities share email or Apple relay email changes | No automatic account merge; use issuer+subject and explicit reauthenticated linking. | T05 / mobile/core |
| IDN06 | App account logs out while local vault is unlocked | Lock local UI by default and revoke this app session; ciphertext stays; provider disconnect/erase are explicit separate actions. | T05 / mobile/core |
| IDN07 | Last usable login identity is unlinked or provider becomes unavailable | Prevent accidental orphaning; require another verified identity or explicit account deletion; local vault recovery remains independent. | T05 / mobile/core |
| IDN08 | Malicious request uses another account grant/session/deletion receipt | Enforce ownership at every lookup; no token issuance or cross-account status disclosure. | T05 / mobile/core |
| IDN09 | A provider script is proposed on a locked /auth route of vault origin | Reject same-origin execution at every lifecycle state; redirect baseline or distinct auth origin with narrow verified handoff. | T05 / mobile/core |

## Payment and account lifecycle

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| PAY01 | Purchase stays PENDING or user cancels payment | No premium entitlement from pending/client flag; local documents remain usable. | T09 / mobile/core |
| PAY02 | Valid PURCHASED event occurs while app offline/closed | Backend verifies and durably retries acknowledgement/entitlement reconciliation within platform deadline. | T09 / mobile/core |
| PAY03 | Same purchase proof attached to two app users | Unique store identity and explicit owner mapping; no email-only transfer or duplicate grant. | T09 / mobile/core |
| PAY04 | Webhook duplicated/out of order or missed during outage | Persist authenticated event then reconcile authoritative current store state; replay cannot revive refunded entitlement. | T09 / mobile/core |
| PAY05 | Subscription expires/refunds while document is cloud-only | Existing-file retrieval/decryption/export/recovery stays available; new paid convenience actions may stop. | T09 / mobile/core |
| PAY06 | Client clock changes or cached entitlement signature invalid | No premium grant from untrusted time/invalid signature; preserve local existing-file access. | T09 / mobile/core |
| PAY07 | Account deletion while subscription active or cloud consent already revoked | Do not require cancel/key for account deletion; explain billing/manage path and incomplete user-cloud erase separately. | T09 / mobile/core |
| PAY08 | Deletion job crashes or stale DB backup is restored | Durable deletion status and recovery holds prevent silent account/session/grant resurrection; lawful minimal ledger policy reviewed. | T09 / mobile/core |

## Operations and trust

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| OPS01 | API/DB unavailable or token-service sunset | Cached local wallet opens; cloud reconnect unavailable is honest; verified portable backup/local export path remains. | T10 / mobile/core |
| OPS02 | Token encryption key rotated/lost or DB restored without key | Fail closed on provider grants and reconnect; no fabricated refresh success; separate key recovery is tested. | T10 / mobile/core |
| OPS03 | Compromised provider grant, vault root or native code delivery; future vault origin at T13 | Distinct incident paths; token revoke does not revoke copied document keys; malicious app/origin code can steal at next unlock. | T10 / mobile/core |
| OPS04 | Client/app update introduces unsupported vault version | Open read-only if explicitly compatible, otherwise retain bytes and explain upgrade; no in-place destructive migration. | T10 / mobile/core |
| OPS05 | Database/app rollback crosses incompatible schema migration | Use rehearsed backward-compatible rollback window or forward repair; no untested downgrade with real accounts. | T10 / mobile/core |
| OPS06 | Telemetry/crash/log/support request contains filenames/keys/tokens | Redact at source; no automatic document upload/session replay; support never asks for kit/passphrase. | T10 / mobile/core |
| OPS07 | Critical dependency advisory or native binary provenance missing | Block affected release, replace/pin/review artifact and rerun relevant gates; source licence alone does not admit binary. | T10 / mobile/core |
| OPS08 | Source bundle verified but Mac lost before off-device transfer | Report local-only protection; source, runtime DB, signing and user-vault recovery remain separate. | T10 / mobile/core |

## UI and accessibility

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| UXR01 | Large text/translation/RTL/long duplicate labels | Reflow with complete accessible names and visible actions; no clipped destructive action or color-only status. | T08 / mobile/core |
| UXR02 | Keyboard/screen reader enters sheet and returns | Visible focus/trap-free accessible navigation; restore sensible focus on cancel/close/lock. | T08 / mobile/core |
| UXR03 | Reduced motion or low-powered device | Respect reduced motion; defer heavy work off UI thread; no lock animation delays redaction. | T08 / mobile/core |
| UXR04 | User saves local file while upload still pending | Say Saved on this device; only verified remote commit shows cloud-confirmed; no generic safe/backed-up shield. | T08 / mobile/core |
| UXR05 | Recovery warning dismissed or comprehension task fails | Local continuation allowed with clear risk; cloud enable gate requires verified kit; repair flow in study. | T08 / mobile/core |
| UXR06 | Novice cannot find/share within acceptance task | Treat UI gate as failed and repair before feature expansion; report sample/task denominators. | T08 / mobile/core |
| UXR07 | No phone exists during Mac-only development | Proceed with compile/simulator lane; real-device biometric/share/performance acceptance remains open before release. | T08 / mobile/core |
| UXR08 | Native platform lacks requested optional capability (browser at T13) | Show tested fallback/clear unavailable action; platform-specific parity limits documented rather than fake success. | T08 / mobile/core |

## Identity wallet records

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| WAL01 | One passport is linked from Wallet and two trips or shares a title with another record | Keep one canonical random item ID with several references; duplicate labels/pixels do not imply identity equality or copied records. | T03 / mobile/core |
| WAL02 | User selects passport/Aadhaar/tax-PAN template or imports a QR image | Treat as user-provided copy and declared template, never Verified/eKYC/issued/accepted-for-travel. Issuer verification requires separate admitted integration. | T03 / mobile/core |
| WAL03 | Source roles/front/back/pages are reordered or a crop/replacement is saved | Preserve immutable originals and explicit role/geometry. New content/crop receives a fresh asset/context; a display order is not cryptographic identity. | T03 / mobile/core |
| WAL04 | A caller submits an ambiguous PAN key or casts an identifier to a number | Separate tax_pan_number from gated payment_card_pan. Preserve text, leading zeros, letters and exact user formatting; do not guess a tax/payment meaning. | T03 / mobile/core |
| WAL05 | Visa validity, permitted stay, entry count or admitted-until is missing or partial | Store distinct optional facts with precision; never derive entry eligibility or silently equate validity end with permitted stay. | T03 / mobile/core |
| WAL06 | An identity item has no source, too many assets or oversized aggregate sources | Reject kind/schema/bounds before visibility; identity source is required, card references/profile have their own source-free contracts. Enforce <=8 assets, <=25 MiB each and <=100 MiB aggregate. | T03 / mobile/core |

## Structured fields and review

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| FLD01 | OCR produces a candidate while the user has not accepted it | Keep candidate/raw transcript transient and isolated in Review fields; exclude values from normal copy/search/revisions/history/backup. | T03 / mobile/core |
| FLD02 | User rejects/cancels a candidate or locks during review | Discard candidate values and drafts; retain only bounded value-free decision/provenance codes where needed. Previously accepted fields are not overwritten by rejected text. | T03 / mobile/core |
| FLD03 | Source/rotation/crop/transform is replaced after accepting extracted fields | Mark dependent confirmed values stale and disable fast copy until reconfirmed. Retain manual values only by explicit user choice; never rewrite original pixels. | T03 / mobile/core |
| FLD04 | User normalizes spaces/case or enters a partial date | Preserve exact string/explicit precision; normalized comparison/copy form is separate and visibly confirmed. Format plausibility is not issuer authentication. | T03 / mobile/core |
| FLD05 | Field review exceeds 32 fields, 2048 UTF-8 bytes/value or 64 KiB metadata | Reject bounded command/codec input; aggregate bound wins over independent per-field maxima. No truncation or oversized preallocation. | T03 / mobile/core |
| FLD06 | Concurrent reviewed field edits arrive from two devices | Preserve revision heads for explicit review; no last-arrival or silent per-field merge loses the reviewed provenance/source binding. | T03 / mobile/core |

## Trips and offline ownership

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| TRP01 | Local-only passport is added to an already synced trip | Store membership in encrypted device overlay only. Cloud record excludes the local ID/count/title/thumbnail/hash/subject/search derivatives; another device gets no private-membership placeholder. | T06 / mobile/core |
| TRP02 | User enables trip sync, moves a collection or chooses Make offline | Never promote any item replication policy through grouping or a download action; item promotion is a separate explicit durable choice. | T06 / mobile/core |
| TRP03 | User unlinks a document or deletes one trip | Remove only that membership/trip metadata and its owned pin reason; retain canonical item, other trip links and independent pins. | T06 / mobile/core |
| TRP04 | Referenced item was deleted elsewhere or has a duplicate label | Show missing/deleted reference with explicit remove/replace action; never silently bind a same-named replacement or resurrect same-ID content. | T06 / mobile/core |
| TRP05 | Trip membership, overlay generation, item revision or required source changes during download | Invalidate old completion tuple. Late success cannot mark new current membership complete; newly added/large assets require new bounded download action. | T06 / mobile/core |
| TRP06 | Member has pending ancestry, conflicting heads, missing body or unverified bytes | Partial/unavailable state, never complete. Readiness binds current trip/overlay/member/source IDs/digests/contexts and committed verified local evidence. | T06 / mobile/core |
| TRP07 | One trip unpins bytes also held by another trip/manual pin/reader/export/backup | Retain until every applicable ownership reason is released; source deletion and disposable downloaded-cache eviction remain separate. | T06 / mobile/core |
| TRP08 | Trip exceeds one level, 500 links or admitted serialized-byte cap | Reject without truncating membership; larger/nested collections require a separately measured revised contract. | T06 / mobile/core |

## Masking and sensitive actions

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| MAS01 | Tile/detail would show a blurred original or hidden unmasked semantic text | Default to generic silhouette or reviewed safe derivative. Decorative blur/overlay/DOM-hidden strings never authorize readable original pixels or accessibility values. | T07 / mobile/core |
| MAS02 | Some PDF pages/identity surfaces have no reviewed mask coverage | Conceal unknown pages; inspect number/name/photo/DOB/address/expiry and QR/barcode/MRZ surfaces explicitly. No all-sensitive-data detection guarantee. | T07 / mobile/core |
| MAS03 | Orientation/page box/renderer geometry changes after mask review | Invalidate source-bound plan/derivative until reviewed for exact source/digest/page/transform/version. Screen coordinates or filename cannot substitute for binding. | T07 / mobile/core |
| MAS04 | A redacted copy is produced from annotated/source PDF or retains hidden objects | Require fresh flattened raster/image-only PDF and verification excluding text layers, attachments, thumbnails, EXIF/location and source objects. Never edit source in place. | T07 / mobile/core |
| MAS05 | Safe rendering, verification or output inspection fails | Block redacted preparation and offer review/retry/deselect. No silent skip, successful redacted label or fallback to original. | T07 / mobile/core |
| MAS06 | Reveal/copy/redacted export/original export starts with only account session | Require explicit current scoped recent local-action proof; local guest/offline access works without server reauth. Batch uses one reviewed scoped proof, not per-attachment nagging. | T07 / mobile/core |
| MAS07 | Async reveal/copy/export finishes after lock/navigation/background/revision/expiry or supported active capture | Recheck generation/revision/action/capture before pixels, clipboard or new grants; conceal/revoke stale results. Detection is best-effort and cannot recall earlier external copies or prevent every iOS screenshot. | T07 / mobile/core |
| MAS08 | User copies one field or clipboard changes before proposed cleanup | Copy only requested accepted/current value with explicit formatting choice; report success only after actual write. Use supported sensitive/local-only/expiry controls; proposed45-second cleanup only if still app-owned, never overwrite newer content. | T07 / mobile/core |

## Payment reference cards

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| CRD01 | Manual or non-UI caller creates/updates a card reference | Enforce exact issuer(bank/issuer label), nickname, last4 and optional month/year expiry allowlist with assets=[]; last4 is exactly four ASCII digits. No full-PAN or generic secret route. | T03 / mobile/core |
| CRD02 | Caller submits payment_card_pan,CVV/CVC/CID,PIN,OTP,track or unknown fields | Reject unsupported reference-card data regardless of UI or encrypted storage. Do not solicit/parse/copy those secrets; no semantic detection promise for arbitrary mislabeled imports. | T03 / mobile/core |
| CRD03 | A full payment card image/PAN extension is requested | Not admitted in baseline; optional full-card extension requires separate qualified scope/technical review and fresh estimated admission before activation. | T15 / later sensitive cards |
| CRD04 | Reference card appears in Share all IDs or identity-field copy projection | Exclude from bulk identity selection; use only its separately reviewed reference presentation. A reference is not a payment instrument or payment authentication. | T03 / mobile/core |
| CRD05 | Source-bearing identity/general item is converted through a non-UI command to card_reference | Reject while any source asset or non-allowlisted field remains; kind change cannot retain a hidden card image or full card data behind a reference tile. | T03 / mobile/core |

## Replication policy and residency

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| RES01 | UI would label a pending promotion/restored snapshot as globally never uploaded | Show cloud-pending or current-device/history-unknown evidence. On this device is current device policy/evidence, never a universal absence guarantee. | T06 / mobile/core |
| RES02 | Publication outbox serializes a trip from stale UI membership | Recheck current known per-item explicit eligibility and exclude all local-only derivatives; durable intent precedes publication. Causal dependency readiness remains a separate gate. | T06 / mobile/core |
| RES03 | User disconnects/Stop syncing after publishing an item | Control this device future activity only; retain cloud-copies-may-remain warning. No baseline make-local-only-again operation, instant offline-peer revocation or historical erasure claim. | T06 / mobile/core |
| RES04 | Older pre-promotion backup merges with newer known publication evidence | Do not downgrade known policy/publication; retain restored uncertainty and source-device overlay semantics. Isolated restore cannot prove post-backup global history and never silently enqueues all records. | T06 / mobile/core |
| RES05 | Item says original is in cloud while catalog/details/safe thumbnail exist locally | Explain original residency separately from metadata/thumbnail residency; icon must not claim zero local data. Eviction/re-download requires actual verified-byte evidence. | T06 / mobile/core |
| RES06 | Owner deliberately creates whole-vault encrypted backup including device-only records | Explain explicit export can include local-only fields/assets/overlays/policies/history. Restore overlays into a new device namespace and preserve policy; replication exclusion is not a never-leaves-device promise. | T06 / mobile/core |

## Private profile

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| PRF01 | Guest creates private profile without account login | Store one optional encrypted vault profile, separate from minimal account subject/email/session. No profile fields enter account API/backend/telemetry. | T16 / mobile/core |
| PRF02 | Google/Apple login returns name/email or profile edits occur | Never silently populate profile from provider; require user confirmation. Saving contact/address never modifies accepted ID/travel fields or original pixels. | T16 / mobile/core |
| PRF03 | User selects Use profile detail on a document field | Propose editable value with provenance and require item-level review; do not infer legal identity match or silently overwrite a source-reviewed field. | T16 / mobile/core |
| PRF04 | Profile tile requests an ID-derived face or full contact value | Use generic initials/avatar initially and masked safe projection. Per-field reveal/copy follows current local-action lease; no extracted-ID-photo default. | T16 / mobile/core |
| PRF05 | User leaves profile data incomplete or email app asks for recipient | No completeness score/required extra personal fields, contacts permission or automatic recipient from profile/account email. Review recipient in actual composer. | T16 / mobile/core |
| PRF06 | User deletes profile or restores an old profile revision | Do not delete/overwrite identity/travel items. Explain retained encrypted history/backup limits and preserve separate current item provenance. | T16 / mobile/core |

## Bulk identity email handoff

| ID | Trigger | Required outcome | Gate / scope |
| --- | --- | --- | --- |
| EML01 | Share all IDs traverses multiple trip links or other wallet kinds | Freeze unique active canonical identity IDs only; exclude profile, card references, travel-only items, recovery kits and other secrets. Reject ineligible explicit selection rather than silently omit. | T16 / mobile/core |
| EML02 | Item/source/plan/selection changes, conflict remains or a cloud source is unavailable | Invalidate batch and give per-item retry/review/deselect. No stale output, silent selected-item omission or incomplete attachment success. | T16 / mobile/core |
| EML03 | Email batch exceeds ten IDs,ten actual attachments or6MiB raw output bytes | Reject app admission or offer smaller explicit reviewed batch/derivative. Count front/back outputs separately; Base64/MIME overhead grows size and provider limits can be smaller. No universal email acceptance promise. | T16 / mobile/core |
| EML04 | Rendered derivatives span many selected items or several outputs | Apply <=10 rendered pages and<=12MP/page to the entire batch, not separately per item/attachment; preserve the6MiB email aggregate bound. Original passthrough obeys source bounds and never resets accumulated rendering work. | T16 / mobile/core |
| EML05 | Redacted or original bulk export lacks current recent local-action proof | Require one explicit batch-scoped proof over frozen IDs/revisions/assets/mode/selection; both modes use same proof lifetime/invalidation. Original full-data warning is separate from redacted preference. | T16 / mobile/core |
| EML06 | No attachment-capable composer/target,or adapter falls back to mailto | Check actual attachment capability before preparation/handoff; no attachmentless mailto, IDs in URL, server upload or fabricated success. Offer explicit compatible share/Save to Files/configure-mail route. | T16 / mobile/core |
| EML07 | Recipient draft is entered or app/account/profile contains an email address | Recipient review occurs in actual mail composer; no automatic choice, app-owned draft persistence/log/upload/contact autocomplete or mailbox-verification claim. | T16 / mobile/core |
| EML08 | Composer dismisses,cancels,rejects some attachments or reports queue state | Preserve actual prepared/handedOff/queuedByMailApp/dismissed/unknown/failed outcome; never Sent or delivered. User reviews recipient, exact count/size/files and Send in mail app. | T16 / mobile/core |
| EML09 | OS composer reads files slowly across vault background/lock | Narrow ExportLease may retain prepared read-only grants while vault UI/keys relock; no continuing unrelated decrypt jobs or cleanup when Promise returns. Inventory aliases/caches and sweep when eligible; no recall/secure-erasure promise. | T16 / mobile/core |
| EML10 | Prepared filename contains an ID number or user expects encrypted email | Default generic filenames and explain attachments are unencrypted external copies; redacted content can remain sensitive, originals retain source data/codes. No recovery/authentication secrets in batch. | T16 / mobile/core |
