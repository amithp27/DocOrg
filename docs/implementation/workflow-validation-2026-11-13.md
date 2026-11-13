# Workflow corrections and validation — 13 November 2026

Owner: root, authorized by the user's UI fixes and comprehensive functional, stress/performance and adversarial testing request. Root remains the sole implementation writer; no managed team, quota monitoring or recurring review schedule. User data/signing identities are preserved. Tests use isolated generated documents/identities; destructive corruption is confined to disposable fixtures. Heavy jobs are serialized by the shared resource guard.

## Acceptance checklist

| ID | Workflow / controls and expected result | Status |
| --- | --- | --- |
| F01 | Explicit lock/“Tap to unlock”, first-use name gating and authentication refusal | PASS shared widgets/adapters; genuine phone prompts NOT_RUN this slice |
| F02 | Autosave, latest edit, Back, invalid draft, uncertain commit/reopen, whitespace/no-op | PASS; encrypted controller + fault-injected store |
| F03 | Profile/family/preferences separation, saved-name gating, recovery/options | PASS widgets and inspected 390/411/1280 renders |
| F04 | Immediate portrait update/replacement; hidden records; Select/Capture/cancel/malformed/oversized | PASS shared workflows and rendered pixel assertion; physical photo provider NOT_RUN |
| F05 | Family CRUD, optional staged photo, Cancel, linked-member refusal | PASS shared workflows; consistent Save control |
| F06 | Universal search, scopes/reset, stable mixed sorting, no-match, narrow/large text | PASS existing full app/core regressions |
| F07 | Select/Capture intake, metadata/owners/custom types, Save/Cancel, cleanup | PASS shared journeys; native source/camera components PASS; physical combined journey NOT_RUN |
| F08 | View/Edit owners/name/Share/Download/Delete/Re-upload and error/cancel paths | PASS existing app/controller/bridge suites; recipient read-through NOT_RUN |
| F09 | Optional VISA skip/existing/new trip; saved original retained | PASS shared journeys; no forced trip |
| F10 | Trip/folder CRUD and Wallet vs external Select/Capture; link/reopen/cancel | PASS shared journeys and existing collection suites |
| F11 | 36dp faces, ID expansion/member selection, master ID exclusion, legacy link preservation | PASS widgets and inspected trip renders |
| F12 | Collection edit/save/delete/cancel, no payload duplication, stale/revoked drafts | PASS app/core/crypto suites |
| F13 | Key/Check/Backup/Restore/Recover and failed/cancelled cleanup/publication | PASS shared crypto/UI/adapter regressions; complete new-phone/provider matrix NOT_RUN |
| F14 | Skip/configuration-gated providers, logout, disabled cloud/language | PASS local/configuration/refusal tests; live OAuth BLOCKED on owned registrations |
| P01 | Supported Amith host workloads, session stress, 5/10-year metadata | PASS scoped workloads; full P01–P25 app/device acceptance remains open |
| P02 | 500 searches, 100 rapid name edits, 15 portrait replacements | PASS current host stress within declared budgets |
| A01 | Ciphertext-only wrong-key/context/tamper/substitution attempts + positive control | PASS four new attack tests |
| A02 | Ordinary Android UID private paths, ungranted provider/IPC, canary integrity | PASS 14 checks on disposable API35 emulator; scoped authorized grants NOT_RUN |
| A03 | Metadata/backup/replay/session faults and isolated native malformed content | PASS scoped existing suites/new attacks; remote endpoints/rooted-device attacks NOT_RUN |
| R01 | Final regression, current source binding, renders and artifact reconciliation | PASS author checks below; independent release QA and physical acceptance remain open |

## Execution rules and limits

Map checks to concrete tests/commands and candidate source hashes. Record PASS/FAIL/BLOCKED/NOT_RUN, failures and retests; a mock picker does not prove native picker behavior, nor does app-owned/run-as access represent a third-party UID. No attack targets outside DocSafe's disposable fixtures. No recipient messages or cloud uploads. Hardware biometric prompts still require the user. Current production guards (128 documents, 512 assets and catalog/history limits) are not silently raised; larger Amith targets require scalable storage work. Root-authored regression checks are not independent QA.

## Evidence

All raw evidence is ignored under `.local/verification/workflow-validation-20261113/`; source begins at `4edb60c`. This is **author validation**, not independent QA or proof of every possible input/device/attack.

| Execution | Actual result and scope |
| --- | --- |
| Final UI regression | `regression-20261113T123747Z`: analyzer clean; **372 app PASS / 2 opt-in SKIP**, including 30 targeted workflow journeys. `delivery-20261113T123151Z`: captures/stress PASS; web/APK builds exit 0 on identical production source. |
| Core/crypto | `run-20261113T111848Z`: 140 core PASS; 721 crypto PASS / 10 opt-in SKIP. All 83 shared-library source hashes still match the final candidate. |
| UI stress | Final delivery: 40 documents, 500 searches after 10 warmups, 100 coalesced name edits, 15 photo updates; one current portrait, all originals retained, zero extra authentication. Search p50/p95/max 6.707/12.674/19.487 ms; first screen 394 ms; peak host process RSS 386.7 MiB. Budgets: p95 ≤250 ms, RSS ≤768 MiB. |
| Encrypted session stress | 100 generated 4KiB files/10 people; 500 cycles, 20 unlocks, 10 verified views over 52.8 seconds. Query p95 3.415 ms; import p95 245.915 ms; parent peak RSS 243.4 MiB; exact head/names preserved. Query budget ≤100 ms. |
| Amith host workloads | 7 PASS / 2 unsupported SKIP: P01/P02/P05/P06/P09/P17 + history-128 refusal boundary, 462 generated imports. P18/P19 require 150 current-type documents, above the 128-record guard. Larger encrypted workloads remain unsupported, not passed. |
| Historical metadata | 10k metadata records/100 people, five and ten synthetic years: build 48/50 ms, first-page p95 0.059/0.063 ms. Metadata-only, not 10k encrypted document capacity. 100 samples after 10 warmups per query. |
| Offline attacks | Four tests: 129 wrong keys, exact correct-key replay control, wrong context, 108 framing/content mutations, encrypted metadata canaries/wrong-root refusal. No plaintext recovered in these bounded attempts. |
| Android ordinary UID | `emulator-20261113T120952Z`: 14 denial/control checks; distinct ordinary UID, no requested permissions. Known controlled private/cache canaries existed before tests and retained exact hashes. Probe app and canaries removed. |
| Android native components | Same emulator: actual ContentResolver/truncation/closure; isolated PNG/JPEG/PDF/invalid-page/content/cancellation; CameraX capture/cancel/permission denial. Generated inputs; no hardware-wallet admission. |
| Responsive inspection | Actual PNGs at 390/411/1280: profile separators, smaller gold-captioned travellers, wallet, trip/search and document/edit. Small-screen/200% text assertions also remain in normal suites. |

Session/component timing uses macOS 14.8.9 ARM64/Dart 3.13.7; UI uses the Flutter test host and RAM custody/store/picker doubles. CPU percentage, battery, thermal behavior, phone frame timing and true cold OS cache are unmeasured. The guarded API35 emulator used 1GiB/one CPU/GPU off and a fresh disposable AVD; its process was joined, AVD removed, existing AVDs/phone data untouched. No compiler/build overlapped it.

## Button and workflow coverage map

Every visible control family is mapped below. Tests cover specified normal/refusal/cancel/stale states; finite automation is not an exhaustive guarantee. Disabled future features are tested as disabled, never counted as implemented.

| Controls / data entry | Test sources in `apps/docorg/test/` unless stated otherwise | Boundary |
| --- | --- | --- |
| Entry lock, Unlock/Retry, first-name/Continue/keyboard Done | `workflow_validation`, `requested_workflows`, `enrolled_wallet_startup`, `enrolled_wallet_page` | RAM custody; genuine biometrics separate |
| Profile name typing/autosave/Back/error/reopen; portrait chooser/Select/Capture | `workflow_validation`, `enrolled_account_page`, `requested_workflows` | Latest rendered pixel color checked, not merely widget presence |
| Member Add/Edit/Name/Relationship/Save/photo/Cancel/Remove/confirmation | `workflow_validation`, `enrolled_account_page` | Unknown/linked removal preserves committed data |
| Search text/clear/reset, Trips/Documents/Members/type/sort | `requested_workflows`, `document_search_toolbar`, `ui_review_host`; core `experimental_metadata_index/query`, `experimental_entry_order` | Family and trip identity matches; stable timestamps |
| Document menu Select/Capture/Folder, type search/custom type, friendly name/owners/Save/Cancel | `workflow_validation`, `document_metadata_sheet`, `enrolled_wallet_intake` | Slow avatar and reserved internal-type regressions included |
| Document View/page/Back, Edit name/owners, Re-upload/confirm/cancel, Delete/confirm/cancel | `private_document_page`, `enrolled_wallet_page/intake`, `requested_workflows`; crypto replacement/documents tests | Native renderer separate; no personal files used |
| Share/Download warning/confirm/cancel/chooser/failed cleanup/Retry | `requested_workflows`, `enrolled_wallet_download`, `android_original_target/download_services` | Real recipient read-through is still pending |
| Trip/Folder Name/Save/Back/discard, Edit/Delete/unlink, Member/ID/info/dropdowns | `workflow_validation`, `enrolled_trip_page`; core `experimental_trip_*` | Existing payloads/legacy links preserved |
| Trip Document/Wallet/Select/Capture/picker/search/type/sort/Save/Cancel | `workflow_validation`, `enrolled_wallet_intake`, `enrolled_trip_page` | Picker routing and no-copy linking asserted |
| VISA Skip/existing/new/Back | `workflow_validation` | Original saved before optional linking |
| Key/Check/Backup/Restore/Recover/Open/Retry and provider cancellation | `recovery_page`, `restore_entry`, `local_repair_page`, `android_*recovery/restore/archive*`; crypto backup/restore/repair suites | Physical new-phone, real provider matrix still open |
| Google/Apple options, Skip/sign-out/Retry, cloud/language | `enrolled_account_page`, `google_account_adapter`; core account session/managed account/language tests | Live registrations absent; cloud/translations disabled |

## Reproduced defects and test-harness history

- **Slow portrait read closed intake:** requiring phase `ready` revoked the metadata form during legitimate read work. RED test reproduced it; generation/head binding plus joined Save passes.
- **Invisible custom document:** manually entering the internal portrait type could hide an ordinary document. RED test reproduced it; reserved internal/legacy names now reject.
- Portrait replacement now reuses the logical document ID, retires cache bytes and updates decoded pixels; portrait-only member removal no longer conflicts with linked-document protection.
- Autosave reconciles uncertain commit acknowledgements against an authenticated reopened catalog; trim-only edits do not consume a history snapshot. Invalid edits can be retained or explicitly abandoned to the saved name.
- First UI stress harness stalled on async report output under Flutter fake time. The owned runner was interrupted; its exit 0 was **not** accepted. Raw report retained and labelled incomplete. Synchronous bounded report output and a required framework completion marker fixed the harness; fresh final stress passed.
- Initial AVD attempts were deferred for memory or failed the target-fixture prerequisite. They are not access-denial passes. The fresh final emulator proved fixture existence first. Additional test compile/selector failures remain in their original logs and are distinguished from product defects.

## Attack scope and final artifact

The separate app could not list/create/read/write/delete/copy controlled private data, read/write/query/delete an ungranted provider URI, use ungranted traversal, start private capture or bind private rendering. Its own-cache IO positive control succeeded. These are ordinary UID checks, consistent with [Android sandbox isolation](https://source.android.com/docs/security/app-sandbox) and [FileProvider grant behavior](https://developer.android.com/reference/androidx/core/content/FileProvider). [Secure file sharing](https://developer.android.com/training/secure-file-sharing/share-file) intentionally allows an authorized recipient to read the exported plaintext.

No claim of hardware-key extraction resistance, rooted/OS-compromised-device isolation, brute-forcing 256-bit keys, remote penetration, grant-bearing traversal or legitimate recipient acceptance is made. Debug `run-as` created/verified generated fixtures only; the adversary itself did not have that privilege. No real keys, documents or recovery secrets were inspected. Explicit Share/Download plaintext is outside vault encryption.

Final local APK: `build/DocSafe-android-debug.apk`, **150,412,771 bytes**, SHA256 **4f15d57a98db905f2077d1011ad60a8f30c03e9473a365c23429a368f0df03d4**. The emulator tested earlier APK `944cb6b8…`; all **22 native manifest/Dex/library/provider-resource entries** and native sources match this final APK. This reuses native evidence only; final Dart workflows have their own final regression/stress evidence. No phone was connected, so no new physical install/Downloads copy or authentication check was performed. Prior installed `2dad3142…` remains unchanged. Localhost UI review was rebuilt/staged and returned HTTP 200/no-store on 13 November.
