# UI and interaction design

Revised 16 October 2026. This owns the proposed experience for [identity/travel scope](../planning/product-scope.md);[privacy actions](privacy-actions.md) owns security-sensitive behavior and[profile/email](profile-sharing.md) owns bulk handoff. Android/iOS first,portable core now,browser vault later. These are design requirements and fictional browser studies,not native acceptance or final branding.

## Character and navigation

Current direction, 17 November 2026: keep every screen neat, uncluttered and consistent. Show primary controls together, reveal secondary settings progressively, and avoid repeated labels or decorative status text. Reuse shared typography, spacing, action cards and icon captions. Keep pointer targets usable even when the visible symbol is small; adapt rows and text to screen width and text scale.

Canonical palette: charcoal `#151820`, panel `#252A37`, brighter champagne `#FFD589`, highlight `#FFE9B4`, depth `#C59138`, muted text `#BDB9B1`; disabled controls use neutral `#858A94` / `#2D3038`. The encryption-lock mark remains white. Tokens come from `assets/brand/brand.json`. Earlier purple, teal and gold variants remain historical, not current styling.

The active local-only wallet has profile and reminders at the top and a floating Add menu for Documents and Trips. Custom Folders are reached through document creation. Trips and folders are named collections; primary search spans names, members, types and collections. Profile Preferences and Traveller IDs use disclosure controls; tasks use a focused, draggable sheet. Search/filter/scroll state should survive a return from details. [Current review and evidence](../implementation/ui-ux-review-2026-11-17.md) separates source, rendered, interaction and native-device coverage; no full accessibility or usability certification is implied.

The signature task is unlock -> recognize the right ID -> copy one detail or choose a deliberate share. Success means useful work completed quickly and confidently. No streaks,urgency,engagement loops,completeness score or pressure to upload more personal data.

## Current sample screens

Open the[offline eight-screen gallery](samples/galleryboard.html),[click-through](samples/index.html) or[rendered board](samples/renders/screen-collection.png). The[preview guide](samples/README.md) lists routes/limitations. These original HTML/CSS/vector studies use no competitor assets,external fonts,real IDs or network/account/storage/email operations. All interactions are simulated and ephemeral. A mask drawing is not a redaction engine;inspectable fictional strings in JavaScript are not secure storage.

| Screen | Primary design | Important alternate state / acceptance |
| --- | --- | --- |
| Wallet | Four recognisable ID types,search,type/favorite filters,small storage icon+label,Share IDs | Empty,large collection,offline source,pending/failed cloud,conflict,locked. Never show unrevealed full numbers |
| Identity | Passport/Aadhaar/tax PAN/licence;front/back/page,concealed source,independent reveal/copy rows | Generic conceal until reviewed safe derivative;source replacement invalidates masks/fields;QR/MRZ separate;no issuer badge |
| Trips | Named trip covers and count/readiness | Duplicate/long names,empty trip,date unknown. Travel dates are facts,not eligibility advice |
| Trip detail | Ticket/visa/booking plus reused passport,per-item residency,3/4 originals offline | Local-only passport link stays in device overlay;missing source/conflict/new member invalidates readiness |
| Add/review | Template,optional manual fields or editable local suggestions,source acknowledgement | Manual fallback,no OCR confidence auto-save;leading zeros preserved;rejected draft discarded;HEIC/protected PDF unsupported until admitted |
| Share IDs | Unique identities,redacted/original choice,review then prepare then Mail/Share/Save | Source/version/plan bound;no silent omission/original fallback;oversize split;no composer fallback dropping files;mail app final Send |
| Settings | Local without login,Google/Apple only,Drive separate,recovery and storage explanation | Consent denial/revocation,wrong account,replacement kit/cloud-ready versus archive-ready;existing access after lapse |
| Profile | Optional private display/contact facts;generic avatar | Separate from account email and ID fields;no automatic overwrite;mask/reveal private details;not included in bulk IDs |

Welcome,passphrase/biometric unlock,recovery verification,conflicts,storage failures,account deletion and detailed mask editing still require P1/P2 storyboards. Eight attractive screens do not close all prototype acceptance. Older[15 October visual directions](concepts/ui-directions.png) remain historical generic-wallet comparisons;their Favorites navigation is superseded.

## Flows and privacy cues

First use: create local vault -> strong passphrase -> accessible recovery-kit save/reimport check -> Add. Local continuation with recovery incomplete is explicit;cloud enablement requires kit verification. No account wall. Google/Apple account login,Drive consent and local key unlock have separate purposes. A provider account reset cannot recover a lost vault key.

Import: selected file/photo -> bounded source check -> useful title/type -> optional manual/reviewed fields -> encrypted local commit -> local confirmation -> separately enabled cloud progress. Front/back belong to one item. No ID image beneath a cosmetic blur;safe tiles use generic artwork. Photo capture/HEIC/protected PDFs remain measured adapter gates. Parse/copy is not authenticity verification. Source-app/photo-library copies are outside our control.

Daily use: unlock -> Wallet -> safe detail -> reveal or copy only the requested field after scoped local presence. Proposed30-second foreground reveal;navigation,dismissal,background,lock,revision change or detected active capture conceals immediately. A late callback cannot repaint a secret. Check already-active supported capture before disclosure. iOS screenshots cannot be universally prevented. Optional clipboard expiry45s is best effort and cannot erase recipient/keyboard history.

Trip: link existing items rather than duplicate originals. Cloud trip metadata excludes local-overlay membership and derived counts/titles/thumbs;folder membership never enables upload. On this device describes current-device policy/evidence,not global absence of older copies. Cloud original may still have encrypted details/thumbnail locally. Offline count means exact verified current assets,not merely queued downloads. Explain these with a small icon plus accessible text and expandable detail.

Share: freeze selection -> recent local action proof for reviewed batch -> prepare bounded source-bound copies -> inspect exact filenames/pages/count/size -> deliberate native handoff. Redacted output is fresh flattened content,not an original PDF with a black rectangle. Source/plan changes invalidate preparation. Originals include every code/hidden detail;masked travel codes may become unusable. Email lane<=10IDs/10attachments/6MiB raw,with aggregate rendered-page/pixel caps;providers may accept less. User reviews recipient and presses Send in the mail app. Display handed off/queued/unknown only as observable,never delivered. Profile,recovery kits and payment references are excluded from Share IDs.

Private profile works without account login;all fields optional beyond a useful display label. No forced DOB,address or contacts permission. No profile completeness score. An explicit suggestion can be reviewed into an item;editing profile cannot change an existing ID. Reference payment cards have no image/full-number route: bank,nickname,last4 and expiry only.

## Motion and responsiveness

Press feedback begins on the next available frame. Candidate feedback120–160ms and route/sheet160–220ms;these are animation durations,not artificial input delays. Modest continuity helps track a row into detail;do not copy plaintext into lingering transition snapshots. Lock/redaction never waits for animation. Reduced Motion uses direct updates/brief fades;gestures have visible alternatives. Haptics are optional and respect system preferences.

Durable local save confirms before cloud completion. Per-item batch progress and cancellation preserve previous good files. No indefinite spinner,recurring setup prompt,lost filename or forced full-screen wait. Pending ancestry,repair-required,authentic metadata with missing body,corrupt source,quota and consent failure stay distinct from empty success. Names can be duplicated,long or non-Latin;wrap safely and expose full accessible names in detail. No secret content in URLs,window titles,notifications,status toasts or analytics. User-written titles can contain secrets;generic defaults help but cannot guarantee detection.

## Accessibility and evidence

Target WCAG2.2AA for applicable web surfaces and native accessibility conventions. At least44pt iOS/48dp Android hit areas,clear focus,logical screen-reader order,labeled icons,no color-only statuses,large-text reflow and keyboard alternatives. PDF/tagged-source accessibility is separate from shell accessibility;image-only redacted PDFs lose text/signature/tag information and must disclose it. Do not promise OCR makes scans accessible automatically.

P1 uses5–8 novice participants with fictional documents;counterbalance design/task order and report results per task/platform including failures/cancellations. Target>=90% core task completion,median unlocked find-to-preview<=5s,>=80% correctly explaining local/cloud,recovery and plaintext sharing,and zero unrecovered data loss. Check a delayed repeat session without coaching. A small formative study finds defects,not statistical market fit or a flawless-app claim. Include correct-document selection,copy one field,front/back review,trip link/offline readiness,source replacement,masked/original bulk email and local use without login.

Native release builds must measure p50/p95 journey latency,UI/raster frame distributions,missed16.7ms budgets and>33.3ms tails on named reference devices. Test VoiceOver/TalkBack,200% text,Reduced Motion and all critical difficult states independently. No wrong-document disclosure,critical recovery/storage misunderstanding or inaccessible primary task is waived for appearance. Browser prototype rendering is narrow evidence only;native motion/security/performance and user studies remain unrun.

Primary references accessed2026-10-15/16: [WCAG2.2](https://www.w3.org/TR/WCAG22/),[Apple onboarding](https://developer.apple.com/design/human-interface-guidelines/onboarding),[Apple gestures](https://developer.apple.com/design/human-interface-guidelines/gestures),[Android accessible defaults](https://developer.android.com/develop/ui/compose/accessibility/api-defaults). Reduced Motion is our deliberate target beyond AA where the relevant animation criterion is AAA. [Current competitor research](../research/2026-10-16/README.md) informs hypotheses,not copied branding or verified security superiority.


10 November implementation continuation: shared Flutter mark and tiny-label action widget now serve both the normal fictional preview and a separate generated persisted-wallet target. Accepted colors/white lock are unchanged. The new route tests lock/unlock, optional naming, name search/sort/detail/delete and metadata concealment in an open form/detail on lifecycle loss; 200% text at 320px passes. It is a controlled developer screen, not real source/private-view/provider-login admission or physical UI acceptance. A development-only generated-data label prevents confusion. Current access and limits are in root README.


Latest 10 November refinement: user requested more vivid light/dark champagne contrast and native minimized-app branding. `assets/brand/brand.json` now owns colors and existing Material glyph composition. Swift development-only export creates SVG/native adaptive/legacy/round/iOS/web icons and generated Dart colors with the same document/shield/white-lock shape; no bitmap generator or new runtime library. Native launcher icon padding respects a conservative central safe radius; no themed monochrome icon recolors the white lock. Existing source color references remain untouched. Branded APK/browser build ready; phone color/icon visual confirmation remains pending after disconnection. S24 pre-brand functional UI checks pass; no universal capture/privacy or release acceptance implied.


## 15 November shared type and inline controls

The active Flutter theme uses one body/form/search role14, secondary12, section16semibold, dialog/appbar20semibold and content/sheet title24semibold, preserving existing icon captions/brand and platform calendar hierarchy. All text remains scalable. Shared reminder controls show label, binary switch and timing selector on one horizontal row; Off disables timing (and recurrence in document/task forms). Date clear is an outlined calendar-clear action alongside date chips, never in the heading. Narrow/large-text wrapping must preserve controls/touch targets. [Implementation and actual verification](../implementation/ui-consistency-2026-11-15.md). This supersedes ad-hoc section sizes; no blanket modal-height or font-family change.


Latest15November user refinement: Trip dates use one calendar range (start tap, end tap, intervening-day highlight), replacing the earlier separate dialogs. Date selection is optional as a whole; explicit Save confirms the range, Cancel preserves it. Use the platform calendar range interaction; do not force it into the Tasks60% sheet.
