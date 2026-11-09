# Runtime, lifecycle and plaintext boundaries

Scope: [Android/iOS first with browser-compatible core](../planning/platform-scope.md). Full browser vault behavior below is deferred T13; portable core/codec browser proof and support/account website remain current.
Revised 16 October 2026 for identity/travel/fields/profile/email. Authority for import/preview/export lifecycle, resource scheduling and local-durability boundaries. Values are provisional admission targets, not observed performance.

## Plaintext inventory

| Location | Policy and required evidence |
| --- | --- |
| Original file in source app/provider | Outside our erasure control; never silently delete/modify it |
| Native picker/cache/provider download | Prefer scoped direct URI/file-descriptor access. If library copies plaintext, inventory/protect/journal/sweep it before admitting the flow |
| Web picker File/ArrayBuffer | Disable base64 output; stream bounded binary reads when suite permits; do not persist plaintext |
| Crypto input/output and decoded metadata index | Only while unlocked; worker/native opaque handles, generation checks; JS zeroization remains best effort |
| Verified PDF quarantine | Private no-backup protected temp file; complete authentication before trusted open; Android seekable descriptor and isolated renderer process |
| Raster/thumbnail/page cache | Bounded memory while unlocked; encrypted persistent thumbnails; no system gallery writes by default |
| Raw OCR/candidates/structured values | Transient local processing;accepted fields encrypted at rest. Reject/cancel/lock discards unconfirmed values/transcripts;no telemetry/history by default |
| Clipboard/reveal/source masks | Scoped action proof/generation/source binding;only currently revealed accepted value in UI/a11y;clipboard sensitive/local flags/expiry are platform-limited |
| Prepared share/export | Dedicated private export subtree, controlled URI grants, lifecycle lease and library-created aliases inventory |
| User-selected download/destination/recipient | Deliberate plaintext handoff; no erasure/recall guarantee after control leaves app |
| Recovery kit file/print/clipboard | Contains powerful secret; explicit save/display only, no silent cloud upload; clipboard optional with truthful limitations |

Expo DocumentPicker's native cache copy and web base64 defaults must be overridden or incorporated into the quarantine policy. Source metadata size is optional, so enforce byte counts while reading. Expo binary file APIs are useful but synchronous methods/Promise wrappers do not prove nonblocking scheduling or fsync. [Picker](https://docs.expo.dev/versions/latest/sdk/document-picker/), [FileSystem](https://docs.expo.dev/versions/latest/sdk/filesystem/), accessed 2026-10-15.

## Lifecycle transitions

Always redact sensitive UI immediately on explicit Lock, OS lock/background or web hidden event; invalidate the current unlock generation and stop new crypto/render work. No optimistic callback may publish a result from the old generation. System-mediated operations need precise transitions:

| Operation causing inactivity | On transition | On return |
| --- | --- | --- |
| File picker | Selection is untrusted, no new plaintext preview; preserve existing encrypted state | Reauthenticate if locked, then reacquire/validate permission and source before encryption; cancel cleanly if URI expired |
| Biometric/OS authentication | Keep UI obscured; distinguish authentication prompt from completed background exit using supported lifecycle APIs | Only a successful auth-bound key read starts a new unlock generation |
| OAuth/system browser | No vault key or document crosses auth path; lock local UI | Validate one-use account handoff; vault stays locked until separately unlocked |
| Recovery-kit save/import | Do not treat a hidden-tab callback as continued unlock; preserve only admissible encrypted pending setup | Reauth/retry verification as needed; don't recreate an inaccessible original random key |
| Reveal/copy/detail navigation | Revoke on expiry,dismissal/navigation,background/lock or detected capture;check capture already active before action | Discard late values/pixels/clipboard writes by generation/action token;reauthenticate explicitly |
| Prepared mail composer | Fully prepare reviewed attachments before handoff;lock vault keys/UI and grant only scoped read access to prepared files | Queued/handedOff/dismissed/unknown outcome,never delivery;inventory native/plugin cache aliases and test slow/deferred reads |
| Prepared OS share sheet | Finish verification/preparation before handoff; redact and restrict read grant | Platform result is dismissal/handoff/unknown, not recipient-delivery proof; perform eligible cleanup when safe |
| Sleep/process death/low-memory termination | No background continuation promise | Startup journal reconciliation; recover only committed ciphertext; sweep eligible plaintext and aliases |

A web password-manager or file chooser can make the page hidden; test that the chosen policy does not cause a reauth loop. Repeated interruptions may require reacquiring the source. Do not retain unlock keys indefinitely just to remove a prompt. Native lifecycle behavior and web visibility are tested independently.

## Viewer and share contracts

Whole-file authentication precedes trusted rendering. Streaming crypto reduces processing memory; it does not give authenticated random-access first-page preview of a remote PDF. Native Android PdfRenderer requires seekable content and recommends isolated processing of hostile inputs; a background thread is not a sandbox. Own/admit a minimal isolated service with read-only descriptor/bitmap IPC, no network access, cancellation/process-restart and bounded page/CPU resources. iOS platform rendering has a different in-process boundary; never call it identical containment. [PdfRenderer](https://developer.android.com/reference/android/graphics/pdf/PdfRenderer), accessed 2026-10-15.

The viewer must never execute embedded PDF scripts/XFA actions, auto-fetch external resources, or invoke arbitrary attachment/open URL actions. Stored original bytes are preserved. Pin actual PDF.js options/source rather than historical flags. Original export preserves original active content/EXIF and is not “sanitized”; visual conversion strips metadata where supported and discloses signature/text/tag loss. Text/tagged PDFs need an accessible reading/text alternative where the renderer supports it; raster previews alone are image content. Optional local OCR may propose reviewed fields but does not automatically create an accessible PDF text layer or verified identity;manual-only mode gains no scan text automatically. Wallet-shell accessibility is not a claim of accessible source documents.

Native multi-image share requires a proven multi-file adapter (e.g. audited react-native-share, narrow OS module or Flutter share_plus). Expo's one-URI shareAsync alone cannot satisfy ten-file handoff. Web uses direct File-based canShare/share with a fresh user gesture and download fallback; no plaintext URL upload. [Expo Sharing](https://docs.expo.dev/versions/latest/sdk/sharing/), [Web Share](https://www.w3.org/TR/web-share/), accessed 2026-10-15.

`ShareOutcome` is failed, dismissed, handedOff or unknown with platform evidence; never a universal sent/delivered boolean. Promise completion is not proof a recipient consumed bytes. Include library-owned temp aliases/hard links/copies in cleanup. FileProvider exposes only the export subtree with scoped read grants. Candidate stale cleanup target is 15 eligible foreground minutes, plus startup sweep; suspension/crash can delay it and flash blocks cannot be securely erased on demand. Test delayed recipients, cancellation, process death, alias creation, cleanup failure and reinstall. [Android file handoff](https://developer.android.com/training/secure-file-sharing/share-file), accessed 2026-10-15.

## Resource policy

One expensive KDF/crypto/decode/export job at a time initially; bounded network queue separately. Target file cap 25 MiB, PDF 100 pages, source image 25 MP, selected export ten pages with <=12 MP/page and <=25 MiB total encoded output. These input limits do not bound decompressed parser cost. Probe image dimensions before full decode, downsample during decode only when demonstrated, and limit thumbnail generation too. Rendering target: one page in flight, one cached neighbor at most, bounded aggregate pixels, cancellation/deadline checked between units, worker/isolated-process termination on stuck work. Exact safe decoded-pixel/deadline budgets are frozen from reference-device proof, not inferred from compressed bytes.

The earlier <=100 MiB extra-memory target is retained for the isolated crypto pipeline only. Viewer/export must have separately measured aggregate peak (proposed target <=200 MiB extra on reference devices) including bitmaps/textures/worker heaps and encodings; lower admitted dimensions or reject the job if safe execution cannot meet the selected device budget. Own arithmetic: 25 MP x4 bytes is 95.4 MiB; two 12 MP RGBA surfaces are 91.6 MiB before other allocations. AES whole-message copies and KDF heaps also count; no overlapping jobs to hide the sum.

Web lightweight budget counts **all** initial JS/WASM/renderer/fonts/glue, plus unlock-to-use and first-PDF cold journey transfers/timing. Report shell-only and lazy splits separately; excluding required eager framework assets is not allowed. No measured framework winner exists yet.

## Native and browser durable save

Native writes private ciphertext staging, completes required durability operations, same-filesystem rename, then commits metadata/journal in SQLite. Freeze effective journal/synchronous settings (provisional WAL+FULL) and prove wrapper behavior. A filesystem Promise/close is not fsync/directory persistence. If the admitted library cannot expose needed operations, budget a narrow durability adapter. Files and SQL are not one atomic transaction: startup recovers/cleans orphan staging; committed missing bytes become corruption, not deletion. Cleanup never races active writers or export pins. Test process death separately from OS/power-loss guarantees. [SQLite settings](https://www.sqlite.org/pragma.html#pragma_synchronous), accessed 2026-10-15.

Browser IDB staged data transactions and final pointer/journal transaction must all complete before local-save confirmation. Evaluate strict durability for actual browser support; no transaction stays open over network/crypto await. Failure before publication leaves prior committed content. Browser/OS may still clear/evict storage: our app never evicts the sole copy intentionally, but cannot promise the browser won't. WebKit private/normal/home-screen modes and origin migrations have separate persistence behavior. Native app backups also need generated cloud/device-transfer rules: local passphrase envelopes, install markers, sessions and plaintext are excluded; intentional ciphertext backup is explicit. [WebKit policy](https://webkit.org/blog/14403/updates-to-storage-policy/), [tracking prevention](https://webkit.org/tracking-prevention/), [Android backup](https://developer.android.com/identity/data/autobackup), accessed 2026-10-15.

## New source/mask/extraction/email admission

[Data model](../planning/data-model.md) binds source asset/page/side/orientation/crop/render transform and field/plan review version. [Privacy actions](privacy-actions.md) requires generic concealment until reviewed safe output;no original stored beneath UI blur,no hidden full field in accessibility semantics. Fresh redacted outputs are re-encoded with no source text/objects/EXIF/attachments. Unsupported/unknown page or stale mask cannot be labelled redacted. Full original export remains unchanged and explicitly sensitive.

One expensive KDF/crypto/decode/OCR/export job at a time. OCR is opt-in/local and bounded by admitted engine/model/language/pixel/deadline/peak-memory evidence;provisional additional-memory cap200MiB is a stop target,not a demonstrated fit. Lazy OCR/model/native assets count in complete installed/cold totals. If a bounded job can't meet the admitted budget,stop/offer manual fields or smaller source;don't silently send to cloud. Protected PDFs/HEIC remain explicit admission/unsupported states;no new parser or proprietary Apple Vision/MLKit route by implication.

Profile/field display and bulk export use accepted current records only. Email lane is<=10items/10attachments/6MiB raw encoded outputs provisionally,within the25MiB general export limit;MIME/provider overhead can still cause rejection. Check attachment-capable targets and never silently fall back to attachmentless mailto. The actual mail app may store drafts/upload/substitute links after user handoff. The inspected email plugin's multi-day cache behavior must be rejected/changed or explicitly re-scoped before admission;an OSS label doesn't prove cleanup. Existing15eligible-foreground-minute cleanup is a candidate target,not a guarantee that every recipient has finished reading or that all deferred-upload clients are supported. Only measured targets may be advertised.
