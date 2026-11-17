# Test catalog

Names and intent for the current automated test cases and completed manual/probe checks. Individual results, dates, environments and limitations are in the [project log](../project-log.md); a listed test is not a claim that it passed in every environment. Tests use fictional or synthetic data.

13 November additions below are grouped where one parameterized test exercises several cases. [Execution and control map](workflow-validation-2026-11-13.md) distinguishes shared-widget, backend, native emulator and pending physical checks.

| Test name / group | Intent |
| --- | --- |
| Authenticated paged head / root proof / cleanup faults | Bind head to exact root and live session; reject snapshot disagreement/substitution/branches, preserve legacy refusal and join both-key disposal/partial setup retries. |
| Paged manifest canonical codec / cipher candidate | Bound and canonicalize references; bind AEAD to vault/object/type, verify fixed KDF vector, reject digest-recomputed tampering and closed-session use. No publication/capacity claim. |
| Password header / Unicode compatibility | Derive the same key for canonically equivalent passwords; preserve case/spaces; reject malformed profiles, hints, passwords and tampering. |
| Unicode 17 NFC conformance | Check all five NFC relations in the official normalization corpus against the pinned dependency. |
| Password archive streaming and target readback | Handle fragmented input without reopening; compare the protected prefix and fully verify the existing archive before success. |
| Password setup / cancellation / publication | Persist verified password metadata, preserve original documents, join cancellation and refuse an uncertain registration result. |
| Restore selection / held-lock cancellation | Preserve the old wallet before credential validation, join cancellation during locking, and refuse destination creation after failed lock. |
| Trip autosave visual stability | Hold publication, keep search usable and its query intact, block conflicting planning input locally without whole-page disabled styling. |
| Password restore prompt / wrong-password retry | Keep archive ownership across retries, close only the owned dialog and wipe late credentials on cancellation. |
| Native archive-only picker / destination labels | Avoid a separate key picker, bind the exact selected archive and validate provider/location display data before writing. |
| One-calendar trip range / Cancel / clear / revoke | Select start then end in one calendar, save only a complete range, preserve old range on Cancel and other tasks on clear; conceal revoked calendar. |
| Date-driven reminder editor / timing / cancellation | No date means no reminder; show timing/repeat only after a date, remove on explicit Save, preserve old data on Cancel and fit narrow/200% layouts. |
| Shared search typography | Keep hint and entered search text at the same14px font role throughout wallet/folders/trips. |
| Trip planning canonical registry and metadata bounds | Preserve legacy formats; validate optional date ranges, unique bounded tasks, immutable values and folder exclusions. |
| Trip planning encrypted persistence / downgrade / deletion | Reopen dates/tasks, retain them through document/member link changes and refuse new semantics in older readers without data loss. |
| Planning retained backup and fresh-device restore | Preserve trip dates, task titles and reminder dates across complete verified recovery into a separate enrollment. |
| Task sheet CRUD, completion, dismissal and calendar cancellation | Exercise the60% sheet, create/edit/complete/reopen/delete, swipe close, optional dates and Cancel without writes. |
| Task sheet narrow screen / enlarged text / keyboard / revocation | Keep controls usable at320px and200% text; avoid overflow, retain Save above keyboard and conceal revoked content. |
| Namespaced document/trip/task reminder lifecycle | Keep colliding IDs independent; remove only deleted/completed items and preserve rules on unlink; verify persisted deletion after reopen. |
| Local-only profile / Recovery navigation | Open the private profile directly without a provider account; retain Recovery under Preferences and preserve family data. |
| Native trip/task schedule ID bounds | Accept opaque namespace IDs and reject malformed identifiers without storing names/content. |
| Floating Add menu geometry / Back / stale action | Keep one 64 dp Add action and labelled Document/Trip choices; preserve wallet on dismissal and refuse stale creation callbacks. |
| First-use Continue and trip/folder Save keyboard geometry | Keep persistence/navigation controls above Android IME and verify actual publication. |
| Type dropdown native Back | Close only the open menu before allowing the document draft to close. |
| Child replace / rename / delete return to trip | Reopen saved collections from authenticated current metadata without reviving stale editors. |
| Updated timestamp V7 / old wire / malformed inputs / restore | Persist monotonic edit times, retain V1–V6 reads, reject corrupt/future formats and preserve source bytes. |
| Actual Gradle isolated-test guards | Permit only the explicit distinct debug test UID and refuse release/wrong entry/malformed/duplicate defines. |
| Permissionless Share receiver | Verify real selected-recipient bytes, refused write/persist grants and unchanged readback using generated images only. |
| S24 generated workflows | Verify real native input/View/Edit/Download bytes/Share chooser/trip/family controls, scoped by the physical ledger. |
| Explicit lock action | Make the tappable entry control clear and request authentication once. |
| Latest name / Back / failed save / uncertain acknowledgement / whitespace | Coalesce rapid edits, preserve committed data, reconcile against authenticated catalog state and avoid redundant history writes. |
| Invalid profile edit Keep editing / Use saved name | Prevent accidental abandonment while providing an explicit way to cancel an invalid draft. |
| Family add/edit/relationship/remove/cancel | Preserve stable identities; refuse linked-member removal and preserve unrelated records. |
| Family Select/Capture/staged Cancel | Keep a new member's optional portrait private in RAM until Save and discard it on cancellation. |
| Cancelled/malformed/oversized photo | Keep forms usable and create no portrait record when input is rejected. |
| Portrait-only member removal | Remove the controlled current portrait without deleting another member's files. |
| Portrait replacement rendered-pixel assertion | Show the replacement's actual new color without another unlock; keep one current internal portrait record. |
| New/saved trip Select/Capture | Import the device source once, link it to the exact trip and verify reopening. |
| Wallet linking / external selection Cancel | Distinguish existing app files from the device picker; avoid payload copies and retain saved trips. |
| Tagged ID exclusion / old explicit ID preservation | Show master IDs under Traveller IDs while preserving existing historical links. |
| Optional VISA Skip/existing/new/draft cancellation | Make travel grouping optional and preserve the saved original through cancellation. |
| Slow portrait-read metadata Save | Reproduce the intake race and require a live generation/head-bound form with joined work. |
| Reserved portrait type refusal | Prevent ordinary custom documents from becoming invisible internal records. |
| Controller waitForIdle | Join outstanding work without implicitly unlocking or authorizing new work. |
| 500-query / 100-name-edit / 15-portrait UI stress | Verify correctness, prompt count, bounded current records and declared host latency/RSS budgets. |
| Ciphertext-only wrong key/context/corruption/catalog attacks | Reject unauthorized recovery and altered content; prove the fixture with correct-key replay. |
| Ordinary separate Android UID 14-check probe | Deny path/provider/private-component access, preserve known canaries and verify the attacker's own IO control. |
| Fresh emulator source/view/camera | Verify generated source/rendering/capture/cancel/denial behavior and join owned process/fixture cleanup. |

12 November additions: local Skip/provider separation; shared search keyboard/clear/reset/narrow reflow; first-run creation and retained cleanup; document-name edits preserving file identity and refreshing indexed lookup; brief-switch draft retention, exact two-minute expiry, stale-timeout rejection, late-background IO rejection and immediate private-view concealment; existing-only trip/custom-type filters and bottom unlock placement. The new lifecycle/native changes are still being validated; see current checklist/RESUME rather than historical totals.

| Test name | Intent |
| --- | --- |
| Resource lease child/termination5 | Validate exact inherited inode, refuse absent/stdio/foreign leases, retain ownership after parent SIGKILL and join owned SIGTERM/timeout cleanup on disposable processes. |
| CommonCrypto pinned-reference6 | Verify expected encrypted engine/key/config/read/reopen/integrity/wrong-key/tamper/close behaviour on public generated fixtures; separate iOS compile from runtime/platform admission. |
| Generated Android local destination/save/cancel | Observe exact public131079-byte readback, populated-file refusal, revoked synthetic scope, provider-specific own-fixture cleanup and no-file cancellation on the isolated AVD; no wallet/hardware admission. [Evidence](evidence/2026-11-11-original-destination-probe.md). |
| Optional source type and conflict preservation | Freeze hints before review, retain known/unknown-source metadata and refuse header mismatches without changing the committed document; reject malformed transport facts and preserve exact cleanup ownership. |
| Portable metadata query contract | Preserve literal percent/underscore/backslash and Unicode search, bounds, stable paging, family/type conjunction and owner/revision/epoch-bound cursor refusal without adding SQL authority. |
| Destination helper evidence/credential guards5 | Preserve per-attempt PASS/FAIL history, block uncertain/unknown state, refuse foreign devices before credential access and suppress secret command errors. |
| Original filename/type hints and reviewed-source binding | Preserve readable Unicode within portable bounds, neutralize path/control/extension tricks, fall back on unsupported/conflicting MIME hints and refuse stale/unknown files before confirmation or selection. Native validation independently rejects unsafe hints. |
| Source facts/custom-type codec and preservation | Bound/canonicalize encrypted optional facts, retain legacy schemas, reject authenticated malformed/downgraded metadata, preserve through relock/profile/re-upload/backup/restore and explicitly create/reuse/search custom types. [Authority](document-file-metadata.md). |
| Android original target18 / native token admission | Verify owner-before-selection, fresh authorization, bounded exact IO, malformed/late/held replies, consumer clearing, failed cleanup retention and bounded token retirement/concurrent admission without eviction. [Authority](android-original-target.md). |
| UI review shared flows / family filter / narrow trip layout | Exercise fictional encrypted-RAM wallet, simulated provider/profile, sample View/Download, combined family search/selection/clear, compact dates and header actions at320px/200% text. |
| Account card layout | Verify square Google/Apple cards remain adjacent at phone width and wrap safely at200% text. |
| Controller family ownership | Filter exact member IDs including duplicate display names; combine shared ownership, typed query and sort, reject unknown IDs and clear on lock. |
| Review import isolation | Trace relative/package app imports from normal/developer entries; reject fictional review adapters and check non-debug guards. |
| Original Download journey20 / UI8 | Verify decrypted-copy consent, locked selection/fresh auth, exact late target ownership, cancellation/partial output, retained cleanup across home disposal and default disabled native gate. [Evidence](original-download-workflow.md). |
| Android Download composition8 / integrated UI-channel journey | Verify frozen enrollment/store, fresh custody for the same store, stale scope refusal, owner registration, pending cancellation/failed-close retention and concrete channel copy/readback/relock with simulated destination. Native admission remains closed. [Evidence](original-download-workflow.md). |
| Share lease22 / SDK callback16 / native components5 | Bound readers/time/ranges; refuse clock/release resurrection, wipe failed output, retain cleanup and verify actual sealed-memory/read-only/independent proxies, expiry and local Parcel ownership. No cross-UID/provider/grant/app admission. [Names and intent](original-share-lease.md). |
| Compiled original-target bridge21 | Verify decoded-input clearing, exact acknowledgements, binding/provider refusals, real generated-file readback/no-overwrite, late open/read cleanup, detached replacement and intentional failed-close retention in separate host JVMs. Android/auth/provider/codec are shims. [All case names and intent](android-original-target.md). |
| Enrolled original copy12 / controller5 | Bind reviewed revision/current generation, preserve originals, reject corrupt/stale sources, join held output, retain failed cleanup and preserve external-copy uncertainty after late relock/head changes. [Evidence](original-document-copy.md). |
| Catalog reader ownership5 | Freeze deferred IDs, close uncertain/stale opens and block head/read/write/commit after failed reader close until full session reconciliation. [Evidence](android-catalog-bridge.md). |
| Original copy29 / digest4 / catalog composition4 | Match independent content readback, reject partial/late/changed data and reentrant cancellation, clear buffers/digests, retain failed cleanup and unblock interrupt retry without repeating native hash finalization. [Evidence](original-document-copy.md). |
| Plaintext destination21 | Preserve old/partial files, enforce length/identity/bounded buffers, clear plaintext copies, join late IO and retain uncertain closes; structural readback only. [Evidence](plaintext-document-target.md). |
| Catalog-bound replay14 | Bind exact catalog/asset/digest, reject stale/changed sources, retain and retry failed key cleanup, block overlap and distinguish early refusal from late partial output. [Evidence](catalog-bound-replay.md). |
| Detached native source ownership / emulator fault | Retain exact failed owners and worker queues across Activity destruction; block pre-destruction overlap/new intake, join100 callers and verify actual controlled directory fault/retry without resetting storage. [Evidence](detached-source-cleanup.md). |
| Verified replay19 | Fully authenticate before one exact-frame replay; test changes/truncation/order, protected key ownership/revocation, failed-close retry, backpressure, output clearing and bounded fingerprints. Not export permission. [Evidence](verified-stream-replay.md). |
| Reviewed replacement10 / intake18 / controller17 / widgets6 | Preserve stable identity/links/dates/other files and old ciphertext; reject stale/unknown source, cancelled/late review, failed cleanup and capacity overflow. Verify caller-array snapshots, uncertain publication and background concealment. [Evidence](document-replacement.md). |
| Virtual CameraX capture/ticket ownership | Exercise actual in-memory capture and Android result delivery; reject descriptor-bearing results, verify one-use sealed-descriptor transfer, cancellation, bounds and retryable failed-close revocation. [Evidence](emulator-capture-intake.md). |
| Shared media header12 / intake11 / guidance widget | Recognize supported headers across fragments, replay exact bytes, reject unsupported input and preserve committed data with actionable guidance. Not complete format validation. [Evidence](emulator-capture-intake.md). |
| Isolated emulator native source/private renderer | Exercise generated ContentResolver/EOF/truncation/closure and isolated sealed image/PDF/orientation/cancellation paths, separately from hardware vault acceptance. |
| Retained payload verifier/cleanup22 | Reuse only exact authenticated key/context/length/digest; bound proof memory, reject late corruption/stale sources and retain failed disposal/plaintext clearing. Full case table in [authority](retained-payload-verification.md). |
| Generated Recover UI8 / entry3 | Verify account-free local recovery, explicit separate-wallet Open, legacy guidance, background/new-root focus, cleanup retry and large text. |
| Key-only recovery binding / client36/native20 | Read a genuinely selected saved key without a dummy archive or old root; reject pair mixing, stale/late/uncertain operations and close-before-choose allocation. |
| Owned local repair input17 | Reuse restore with key-file close before preparation, early copied-key disposal, source release before EOF/publication/root close and retained cancellation/cleanup faults. |
| Local repair broker17 / Dart20 | Enforce gated opaque-ID read capability, live head checks, process ownership, cancellation/tombstones/lost replies and retained key/IO cleanup. |
| Native local repair source15 | Read only exact retained public/ciphertext state without old Keystore access; retain process leases, partial opens and failed cleanup. |
| Portable local repair27 | Authenticate matching kit/root/enrollment/current and historical bytes after original-root destruction, with separate restore and revocation/opaque cleanup faults. |
| Failed opening ownership14 / widgets2 | Retain pre/partial-session cleanup through late handoff, cancellation/dispose and retry, block replacement and preserve encrypted records/files. [Details](opening-cleanup-ownership.md). |
| Storage compatibility14 / native20 / UI transport | Refuse unsupported versions/namespaces without reset/key recreation, keep exact-opening reasons, reject stale errors/store fallback and show compatible-version guidance. [Details](storage-compatibility.md). |
| Native preservation target23 / composed host12 | Enforce fresh headless destination/owned IO, preserve same-schema1–5 bytes and metadata, reject process exits/IO/corruption and nonfresh restart without deleting originals or publishing a head. [Details](preservation-target.md). |
| Byte-preservation copy27 / native source21 | Preserve all opaque/empty objects, exact readback and namespace/head checks; reject overflow, artifacts, cancellation and uncertain creation without deleting originals. Separate memory/native component scopes. [Details](preservation-copy.md). |
| Session cleanup ownership11 | Retain failed child/root callbacks, retry only failed releases, reject overlap/late reuse and preserve persistent kit readback after uncertain writes. [Details](session-cleanup-ownership.md). |
| Aggregate resource budget15 | Count exact retained ciphertext/bundle bytes and entries, preserve originals on overflow, prevent deletion bypass and reject conflicting/occupied IDs; authenticated metadata-only large-size descriptors. [Details](aggregate-mutation-budget.md). |
| Authenticated mutation history guard14 | Enforce127→128/overflow, unchanged import/profile/delete/key setup, legacy/stale/corrupt/cyclic/bounded ancestry and revocation without keeping derived keys across IO. |
| Current Amith host workloads7 executed/2 skipped | Measure462 generated files across feasible cases/history boundary and explicitly exclude150-document unsupported workloads. |
| Incremental native object write finish/abort | Keep readers/commit/release excluded during an owned write and preserve committed data after cancellation. |
| store probe saves verifies reopens and cancels with no original content-key handle | Exercise real candidate crypto over a test storage port with new key sessions and no persisted root. |
| corrupt installed bytes never commit and still release the synthetic fixture | Prevent a damaged staged file from becoming a committed document. |
| key revocation before native create prevents any storage operation | Reject an operation invalidated before its storage lease exists. |
| channel writes bounded snapshots serially and aborts failed streams | Split ciphertext into <=64 KiB messages and clean up a failed source. |
| read cancellation closes the owned reader without draining all bytes | Release an early-terminated native read without eager whole-file consumption. |
| cancel bypasses a pending write and late success cannot finish publication | Revoke an in-flight operation and reject stale replies. |
| failed cancellation or close can be retried while local access stays revoked | Retain fail-closed access while allowing cleanup recovery. |
| foreign lifecycle events cannot revoke a new session and matching events do | Scope key/session revocation to its exact native token. |
| commit transport failure is uncertain rather than assumed uncommitted | Require authenticated reconciliation when a response cannot establish commit outcome. |
| encrypted catalog reopens names owners UTC dates and multiple assets with session-owned keys | Recover encrypted metadata/key references and bind verified output to its exact live-session catalog. |
| head and catalog reject every changed byte wrong vault key and foreign session | Reject altered encrypted bytes and identities or proof reuse across sessions. |
| missing corrupt and valid substituted payloads cannot authorize publication | Require the exact authenticated file set before catalog publication. |
| lock and failed cleanup reject verification without reviving old catalog tokens | Fail closed on session invalidation or cleanup failure. |
| document policy and duplicate source references are enforced before catalog sealing | Preserve single-person ID/shared-document rules and keep payment cards deferred. |
| authenticated malformed catalog fields reject bounds duplicates UTF8 and trailing data | Reject structurally invalid metadata even when its AEAD is valid. |
| oversized serialization fails and borrowed source key remains usable | Enforce metadata bounds without taking ownership of caller keys. |
| authenticated catalogs join native publication and preserve old or new state across process exits | Join real candidate crypto to the owned host native coordinator across commit, interruption and cancellation. |
| provider fragments preserve bytes and normalize boundaries with bounded lookahead | Coalesce intake fragments without eager whole-file reads or lost bytes. |
| normalization rejects malformed sources and stops after lock or cancellation | Preserve resource and lifecycle checks before encryption. |
| 250 MiB from small provider fragments has fixed framing and authenticated recovery | Support large fragmented streams without premature frame-count rejection or whole-file buffering. |
| Host JVM coordinator/publication scenarios | Check process/thread exclusion, eight process-exit boundaries, stale writers, snapshot pins, cancellation, sync failures, multi-object commit and metadata-only edits. |
| S24 Ultra separate-process coordinator probe | Check a second Android process is denied during ownership and admitted after release; verify synthetic publication and interrupted-state recovery. |
| S24 Ultra controlled publication process-stop probe | Stop/restart the debug app at eight boundaries and verify the complete old/new state, repeated recovery and preservation of the original synthetic object. |
| 250 MiB synthetic archive transport streams without collecting the archive | Check bounded transport streaming without whole-archive accumulation; this fixture does not authenticate a full backup. |
| archive and separate synthetic kit recover names and bytes with fragmented input | Recover one synthetic document using an independently held recovery secret and authenticated inventory/catalog/payload. |
| wrong secret, changed identities, metadata, payload and completion discard restore | Reject tampering and incomplete/trailing archives without accepting staged output. |
| transport rejects huge fields, duplicate IDs and unconsumed streams | Bound parsing and prevent invalid record framing or silently skipped objects. |
| export checks actual streamed source and never completes after failure or lock | Prevent source changes/errors/cancellation from producing a completion record. |
| fresh process recovers synthetic archive with only separate kit and rejects truncation | Exercise recovery without surviving original root/content keys or source-device state. |
| transport entry interpretation must match authenticated inventory | Bind object kind, length and digest to authenticated inventory metadata. |
| valid payload ciphertext cannot cross inventory vault or payload identity | Reject a cryptographically valid object whose context disagrees with its enclosing inventory. |
| payload context rejects vault, document and payload substitution | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| framed ciphertext requires complete authentication before release | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| synthetic streaming encryption interoperates with complete decryption | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| synthetic streaming encryption enforces chunk and 250 MiB bounds | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| stream decryption quarantines until final authentication and rejects failure cases | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| synthetic streaming roundtrip reaches 100 MiB without collecting ciphertext | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| stream failures and excess frame counts abort synthetic output | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| stream file parsing never accepts tampered or incomplete input | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| pipeline binds identities and aborts staged output on lock | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| stream pipeline applies backpressure to a slow destination | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| recovery envelope unwraps independent native C vector on both runtimes | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| recovery envelope rejects every changed byte and incorrect identities or secret | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| replacement recovery secret does not open an old envelope | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| passphrase envelope unwraps independent C vector byte-exactly | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| passphrase envelope rejects invalid profiles, tampering and wrong password | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| passphrase worker isolates native work or fails closed on web | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| upstream XChaCha vector with offset byte views and binary AAD | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| upstream purpose KDF vector and exact uint64 key IDs | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| upstream Argon2id13 binary password and exact memory-unit vector | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| native C-generated stream decrypts with identical binary context | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| export public browser stream for independent native C decode | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| roundtrip multiple chunks and empty document | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| empty/header-only/truncated/reordered/duplicate/trailing input fails | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| wrong context/key, corrupted header/chunk and short ciphertext fail | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| disposed, foreign-session and closed keys are unusable | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| closing a session while encryption is pending discards its result | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| closing a session while decryption is pending releases no result | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| oversized inputs, frames and authentication context fail before crypto | Validate authenticated encryption, streaming, key handling, recovery or cross-runtime vectors. |
| only complete, authentic and matching object sets are accepted | Verify backup inventory integrity, catalog completeness and safe restore cleanup. |
| payload hash and authentication use the same bytes before acceptance | Verify backup inventory integrity, catalog completeness and safe restore cleanup. |
| authenticated catalog references must exactly close over inventory payloads | Verify backup inventory integrity, catalog completeness and safe restore cleanup. |
| lock during object hashing invalidates the in-flight proof | Verify backup inventory integrity, catalog completeness and safe restore cleanup. |
| tampered inventory and swapped recovery identities fail closed | Verify backup inventory integrity, catalog completeness and safe restore cleanup. |
| even authenticated malformed inventory structures are rejected | Verify backup inventory integrity, catalog completeness and safe restore cleanup. |
| candidate bytes match independently specified fixed layout | Verify identity-bound authenticated context encoding. |
| rejects incorrect identifier lengths and snapshots input | Verify identity-bound authenticated context encoding. |
| each identity changes the encoded context | Verify identity-bound authenticated context encoding. |
| fixed big-endian framing vector and independent decoded copies | Validate bounded ciphertext framing and parsing. |
| rejects malformed, truncated, oversized and noncanonical structures | Validate bounded ciphertext framing and parsing. |
| accepts offset views and handles maximum declared plaintext bound | Validate bounded ciphertext framing and parsing. |
| synthetic 100 MiB is encrypted to disk then authenticated from bounded chunks | Exercise bounded ciphertext-only temporary storage and failure cleanup. |
| source failure and session lock remove temporary ciphertext | Exercise bounded ciphertext-only temporary storage and failure cleanup. |
| failed disposal remains observable to every caller | Ensure a temporary-file cleanup error is not silently reported as success on a later call. |
| lock while a source is paused aborts and cleans the partial spool | Reject a write after session invalidation and remove synthetic partial ciphertext once the source resumes. |
| disposing during a read prevents subsequent chunks | Stop delivering ciphertext chunks after spool disposal. |
| process exit leaves a synthetic spool orphan for explicit cleanup | Confirm an interrupted native spool can leave partial test data requiring recovery. |
| fixed vector and arbitrary input chunk boundaries | Verify streaming framing and reject malformed inputs. |
| rejects every truncated prefix and trailing, version and length faults | Verify streaming framing and reject malformed inputs. |
| synthetic clean-session migration requires kit, authenticated inventory and complete ciphertext | Exercise synthetic recovery and migration in a clean session. |
| late decrypt result cannot publish after lock, even after reopening | Prevent stale or foreign operations from publishing after lock. |
| another workflow cannot borrow a valid ticket | Prevent stale or foreign operations from publishing after lock. |
| invalidation revokes all concurrent operations, not just the last | Prevent stale or foreign operations from publishing after lock. |
| only verified and published imports can commit | Reject out-of-order synthetic import transitions. |
| lock at each precommit stage rejects stale operations after reopening | Ensure an old synthetic import session cannot advance after lock. |
| abandoned imports cannot be revived | Ensure an abandoned synthetic import cannot become committed. |
| profile access requires a successful matching provider result | Check a fictional account session gates profile access on a matching provider response. |
| late provider result cannot restore profile access after session clear | Reject a stale fictional sign-in completion after logout. |
| late provider errors after session clear are superseded | Prevent an obsolete fictional provider error from affecting the current session. |
| provider errors and invalid subjects do not grant profile access | Keep fictional profile access closed on failure and invalid identities. |
| synthetic operation record has a bounded fixed-width roundtrip | Check deterministic bounded encoding and isolation from mutable input. |
| synthetic operation record rejects malformed headers and lengths | Reject truncated, invalid or out-of-bounds synthetic records. |
| synthetic operation envelope authenticates all bytes and trusted identities | Reject altered encrypted records, incorrect keys and mismatched expected identities. |
| synthetic operation envelope rejects lock before or after crypto | Reject operation records if the session closes around encryption or decryption. |
| synthetic staged payload requires current authenticated operation and session | Check an encrypted synthetic spool, authenticated operation record and stale-session rejection together. |
| authenticated synthetic staged payload fails safely after partial process exit | Check a host process exit leaves incomplete ciphertext rejected and a complete synthetic payload verifiable. |
| operation payload rejects a different valid ciphertext and discards plaintext | Check authenticated proof, same-stream digest/decryption, substitution, wrong vault/payload and session interruption. |
| synthetic journal key is purpose separated and rejects a stale derivation | Check candidate key separation and discard a result when the session closes during derivation. |
| trusted current digest rejects an older valid synthetic record | Reject an old record when a separately trusted current digest is available, while documenting whole-state rollback limits. |
| sample wallet opens details and add flow | Check preview navigation, custom naming or accessibility-sized layout. |
| wallet reflows on a small phone at 200% text | Check preview navigation, custom naming or accessibility-sized layout. |
| custom document accepts a name without selecting a template | Check preview navigation, custom naming or accessibility-sized layout. |
| person filter restricts fictional wallet search results | Check a selected person limits sample search and can be cleared. |
| search matches a fictional family member name as you type | Check typing a person or document name updates the sample wallet results. |
| document choices include requested types and defer card uploads | Check available sample categories and disabled card placeholders. |
| document drafts allow separate family and multiple vehicle entries | Check synthetic documents can be linked to different people and multiple vehicles. |
| payment card images stay deferred and invalid document names fail | Keep full card images deferred and reject invalid synthetic names. |
| family search intersects selected person and document name | Check a person filter narrows name search even when people share display names. |
| family removal cannot silently delete linked documents | Refuse to remove a person while documents remain linked and test reassignment. |
| shared document appears for each linked person without duplicate results | Verify a shared synthetic document appears for each linked person and only once overall. |
| personal IDs allow one person while travel and property can be shared | Enforce single-person personal IDs and permit shared travel, insurance and property records. |
| identity selects one person while travel can select several | Check the preview offers a single choice for IDs and multiple choices for shared documents. |
| each document template uses the intended person selection | Check all sample templates follow the expected personal-ID or shared-document policy. |
| travel itinerary opens a folder of sample documents | Check a fictional itinerary opens a collection and its sample document detail. |
| searchable document type supports a new custom type | Check the sample picker filters types and accepts an unsaved custom type. |
| home opens named trip preview | Check temporary trip creation, sample creation date, navigation and an empty folder. |
| trip supports sample travelers and filters cards by type | Check sample traveler/ID expansion and itinerary type filtering. |
| picker and trip preview reflow at large text sizes | Check the new preview layouts at 200% text size. |
| general sample documents do not show fabricated ID details | Keep identity-specific sample fields off non-ID document previews. |
| language preview marks untranslated choices unavailable | Ensure untranslated languages cannot appear as working choices. |
| planned language choices are unique and only English is enabled | Verify the requested locale list and Urdu direction metadata. |
| passport MRZ specimen yields reviewable fields with raw dates | Check the standard synthetic passport MRZ fixture, CRLF and optional-field handling. |
| passport MRZ rejects damaged checksums, formats and unsupported numbers | Reject malformed, tampered or unsupported synthetic passport MRZ text. |
| PAN text candidates retain review offsets without guessing identity | Return distinct format-shaped candidates with offsets for explicit review. |
| PAN text candidate extraction rejects excessive input without OCR correction | Reject oversized input and avoid guessing characters altered by OCR. |
| extracted PAN-shaped text stays unaccepted until explicitly reviewed | Check a candidate never becomes a reviewed field without an explicit action. |
| candidate fields require explicit approval and permit correction | Check accept, edit, reject and manual-entry behavior. |
| lock or close prevents access to candidate review results | Check the synthetic session refuses later access after lock or close. |
| review rejects duplicate IDs and invalid manual values | Reject ambiguous synthetic candidates and invalid field input. |
| Aadhaar-shaped candidates mask the first eight digits and retain review offsets | Check masked presentation and source offsets for fictional number-shaped text. |
| Aadhaar-shaped extraction avoids longer numbers and never repairs OCR text | Avoid guessing OCR substitutions or extracting from longer numbers. |
| tagged travelers expose only their existing requested IDs | Check synthetic traveler IDs are selected by stable person reference, not names. |
| removed traveler does not silently relink to a same-name person | Check a stale traveler reference cannot silently select a different person. |
| wallet and trip preview sort sample entries oldest or newest | Check sample wallet and trip order can be reversed using sort controls. |
| entry sorting supports both orders with deterministic ties | Check the portable timestamp-ordering rule without changing its input. |
| entry sorting rejects invalid identity and non-UTC timestamps | Reject invalid synthetic sort keys and non-UTC timestamp values. |
| entry sorting rejects duplicate IDs instead of producing ambiguous results | Reject inconsistent entry identifiers before sorting. |
| trip links multiple wallet items without copying or deleting them | Check a sample item can be linked to multiple trips and unlinked without deleting the wallet item. |
| trip rejects invalid input and enforces a bounded membership count | Check invalid trip data and oversized sample memberships are rejected. |
| wallet rejects missing references and preserves items when a trip is deleted | Check trip links reference known wallet items and deleting a trip preserves them. |
| deleting a wallet item removes its links from all trips | Check deliberate item deletion clears all sample trip memberships. |
| shared trip document remains discoverable for each linked person | Check a shared sample booking appears for both people and is retained when a trip is removed. |
| user opens disabled provider sign-in without exposing profile fields | Verify User goes to sign-in and profile fields are inaccessible without authentication. |
| profile design uses requested fields and keeps cloud disabled | Verify the prepared profile design has the requested fields and disabled cloud action. |
| intake choices reflow at 200% text on a small phone | Check preview navigation, custom naming or accessibility-sized layout. |
| S24 Ultra preview review | Check the fictional wallet UI on a physical Android phone. |
| Android synthetic Keystore wrap / unwrap | Check device authentication and platform-reported key backing with test keys. |
| Android authentication cancellation — first and second prompt | Check cancellation fails safely at each synthetic authentication step. |
| Android 4 MiB and 100 MiB private file I/O | Check generated-file write, sync, read and cleanup on S24 Ultra. |
| Android synthetic process restart and interrupted write | Check manually staged markers and partial generated data after a forced process stop. |
| Android 100 MiB crypto stream | Check generated-data encryption and authenticated decryption on S24 Ultra. |
| Android 100 MiB encrypted temporary file | Check generated-data encryption, private staging, authenticated read and cleanup on S24 Ultra. |
| Host process-exit and stale-writer storage probe | Check a synthetic file/index update across selected process exits and competing writers. |
| Host active-writer recovery lock probe | Check a cooperating writer prevents cleanup until it exits, then remove an orphan while preserving referenced data. |
| native advisory lock is process-scoped and another close releases it | Verify host Dart lock semantics and avoid treating a file lock as an in-process mutex. |
| cancellation keeps shared admission held until cleanup completes | Check synthetic same-isolate admission cannot be reused during cancellation cleanup. |
| concurrent release calls share cleanup while admission stays closed | Check only one cleanup runs and admission remains closed until it finishes. |
| failed cleanup keeps admission held until a successful retry | Check a reported cleanup failure cannot silently release the synthetic admission slot. |
| cancelled spool holds same-isolate admission until cleanup | Check synthetic spool cancellation and same-isolate admission work together. |
| replacing a lock-file path allows another process to lock a different file | Demonstrate why a lock-file path alone cannot establish exclusive ownership. |
| Host synthetic import-journal crash probe | Exercise eight process-exit points, repeated recovery, missing/corrupt evidence preservation and live-writer exclusion. |
| Native C recovery and passphrase vectors | Independently reproduce and decrypt synthetic envelope vectors. |
| Crypto source provenance check | Compare pinned sodium source files and browser artifact hashes. |
| Android release manifest check | Confirm debug-only test activities are absent and automatic backup is disabled. |
| Android debug build and browser compilation | Check current preview and relevant targets compile. |
| Planning metadata validation | Check documentation links and tracked planning metadata consistency. |
| Synthetic 1,000-item host search benchmark | Measure an initial in-memory family/document search baseline; not device or encrypted-wallet performance. |

The table groups intent where tests share a suite. For exact executable cases, see the linked [crypto tests](../../packages/vault_crypto/test/), [core tests](../../packages/vault_core/test/) and [widget tests](../../apps/docorg/test/).

## Bridge and index continuation — 10 November 2026

| Test name | Intent |
| --- | --- |
| S24 100 MiB encrypted catalog bridge | Save, verify, commit, reopen and verify generated large bytes with acknowledged cancellation. |
| S24 Home/resume and native stale commit | Revoke keys, explicitly reject old native token and preserve committed head. |
| Ciphertext message packing | Preserve framing bytes across full bounded messages, including large metadata. |
| Portable background and non-aligned tail | Require observed key revocation, reject stale commit and enforce size bounds. |
| Metadata cursor paging/order | Sort UTC/ID in both directions without duplicates or unbounded per-page scans. |
| Metadata owner/type mutation | Preserve shared ownership and stable links through rename/reassignment/removal. |
| Metadata session/cursor invalidation | Reject foreign, changed-filter, mutated or locked-session continuation. |
| Metadata host scale workloads | Measure 1k/10k/50k synthetic records; distinguish fast pages from full substring scans. |

## Local root and isolated restore continuation — 10 November 2026

| Test name | Intent |
| --- | --- |
| Local root envelope host proof | Reject all byte mutations, invalid context/length/key and cipher mismatch; exercise provider-generated nonce. |
| Protected-root save/reopen orchestration | Read installed envelope, dispose old root and verify catalog with a recovered root; wipe temporary transfers. |
| Wrong/stale recovered root | Reject wrong keys and discard late unlock bytes after revocation. |
| Android root channel mocks | Enforce bounds/hardware result policy, one operation, cancellation and explicit cleanup retry. |
| Isolated multi-document restore | Preserve names, UTC dates, stable shared owners and multiple payloads after exact verification. |
| Restore completion and closure | Reject truncation/trailing data and missing/extra/corrupt payloads before publication. |
| Restore destination/uncertain publication | Preserve nonempty destinations and retain uncertain commits/release failures for repair. |
| Native isolated restore process exits | Reconcile before/after head switch, authenticate restored files and leave original directory untouched. |
| S24 protected-root save/reopen | Require actual authenticated wrap/unwrap, dispose original root and reopen catalog/assets with cleanup. |
| S24 pending root Home cancellation | Cancel a pending authentication request without publishing a successful unlock. |
| Synthetic orphan-key repair/idempotence | Delete only bounded exact developer aliases; verify no leftovers after cancellation. |
| Read-only platform root reply | Copy into owned mutable memory so wiping does not interrupt native key cleanup. |


## Retained enrollment, day-one services and 250 MiB — 10 November 2026

| Test name | Intent |
| --- | --- |
| authenticated enrollment binds root wrapper and exact local store | Authenticate the enrollment root wrapper, identities, store and version bounds; preserve rejected bytes. |
| every changed byte rejects; wrong root and all swapped contexts reject | Authenticate the enrollment root wrapper, identities, store and version bounds; preserve rejected bytes. |
| length and future header versions reject without changing source bytes | Authenticate the enrollment root wrapper, identities, store and version bounds; preserve rejected bytes. |
| even authenticated future schema, invalid reader and store mismatch reject | Authenticate the enrollment root wrapper, identities, store and version bounds; preserve rejected bytes. |
| missing committed store fails without recreating it or changing enrollment | Preserve retained enrollment/state on failed reopen, publication or revocation; never regenerate a missing key/store. |
| prepare releases transfers and independent reopen authenticates the persisted record | Preserve retained enrollment/state on failed reopen, publication or revocation; never regenerate a missing key/store. |
| missing/corrupt enrollment and wrong root never regenerate a key | Preserve retained enrollment/state on failed reopen, publication or revocation; never regenerate a missing key/store. |
| late root after background is discarded and cannot revive enrollment | Preserve retained enrollment/state on failed reopen, publication or revocation; never regenerate a missing key/store. |
| failed publication does not retry, delete retained evidence or report success | Preserve retained enrollment/state on failed reopen, publication or revocation; never regenerate a missing key/store. |
| imports streamed bytes with friendly name, UTC time and authenticated owners | Require validated metadata and complete installed-byte authentication before publishing an imported document. |
| invalid owner/type and missing wallet reject before source consumption | Require validated metadata and complete installed-byte authentication before publishing an imported document. |
| source failure/empty/oversized chunks retain old committed state | Require validated metadata and complete installed-byte authentication before publishing an imported document. |
| corrupt installed ciphertext never publishes | Require validated metadata and complete installed-byte authentication before publishing an imported document. |
| native revocation disposes operation and preserves the prior listener | Require validated metadata and complete installed-byte authentication before publishing an imported document. |
| ambiguous publication retains a recoverable new document without retry | Require validated metadata and complete installed-byte authentication before publishing an imported document. |
| list/search/sort authenticate metadata without reading original files | Authenticate metadata and exact reviewed revision for listing/search/deletion while retaining prior bytes. |
| logical deletion updates only the catalog and retains all previous bytes | Authenticate metadata and exact reviewed revision for listing/search/deletion while retaining prior bytes. |
| stale delete confirmation refuses all writes | Authenticate metadata and exact reviewed revision for listing/search/deletion while retaining prior bytes. |
| ambiguous delete is retained and can be reconciled from the new head | Authenticate metadata and exact reviewed revision for listing/search/deletion while retaining prior bytes. |
| missing or unsupported catalog never becomes an empty wallet | Authenticate metadata and exact reviewed revision for listing/search/deletion while retaining prior bytes. |
| verified private view is revoked and discarded on lock | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| logical mutation revokes existing view before changing a document | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| late sealing after lock cannot activate a viewer lease | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| session owns keys through list/import/delete and closes all native owners | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| lock revokes in-flight source and never revives session after late completion | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| external revocation clears ownership immediately | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| observer failure cannot prevent native release | Keep keys/private views scoped to a live session, reject late results and release owned native handles. |
| selected asset proof binds exact catalog, source and private quarantine | Bind selected-byte verification to exact catalog, payload, private sink and live session; discard failures. |
| selected asset corruption and lock discard quarantine exactly once | Bind selected-byte verification to exact catalog, payload, private sink and live session; discard failures. |
| native admission rejection propagates without a fallback | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| selection cancellation produces no reader or fallback | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| malformed metadata releases exact native source handle | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| single-use stream freezes store binding and closes at EOF | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| closing pending read suppresses late plaintext without waiting for read | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| empty oversized and aggregate-over-limit chunks reject before delivery | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| consumer cancellation closes source and failed cleanup is retryable | Enforce source admission, exact handle/store binding, bounded reads and cancellation/cleanup ownership. |
| configured 250 MiB ceiling accepts the boundary and rejects one extra byte | Accept the exact configured byte boundary and reject additional bytes before delivery. |
| 250 MiB import streams into native storage and reopens without plaintext files | Stream into the actual host native publisher, reopen/authenticate content and check no plaintext store files. |
| S24 retained enrollment after forced process restart | Recover the existing device-wrapped root and authenticate the exact retained catalog/store without generating a replacement. |
| S24 retained document save/restart/verify/logical delete | Exercise the key-owning application session and exact-revision deletion with generated pattern bytes across process death. |
| S24 250 MiB encrypted catalog bridge | Stream generated bytes through encryption/native publication/reopen/authentication with bounded chunks. |
| S24 real source admission rejection | Ensure the disabled source adapter rejects selection before opening a picker. |


## Persisted wallet UI and ownership — 10 November 2026

| Test name | Intent |
| --- | --- |
| controller drives persisted list search import and reviewed deletion without exposing keys | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| replacement unlock waits for native close and never shares lifecycle ownership | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| background during unlock rejects its late result before a replacement can open | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| failed cleanup blocks new unlock until explicit release retry succeeds | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| lock interrupts owned source and joins stale import without publishing it | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| stale delete confirmation locks for reconciliation and preserves both saved documents | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| failed source cancellation stays owned through explicit cleanup retry | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| uncertain publication reports reconciliation even when session revokes before the UI catch | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| observer failure cannot prevent synchronous metadata clearing and native release | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| dispose cancels pending unlock and prevents a late session or future reuse | Keep one live UI/native owner, clear metadata on lock, preserve publication and block replacement until cleanup succeeds. |
| persisted wallet supports optional naming search detail and confirmed deletion | Exercise generated persisted-wallet interactions, metadata concealment, relock/reopen and accessible layout. |
| manual lock and unlock reloads the saved document summary | Exercise generated persisted-wallet interactions, metadata concealment, relock/reopen and accessible layout. |
| background clears metadata in an open persisted detail screen | Exercise generated persisted-wallet interactions, metadata concealment, relock/reopen and accessible layout. |
| lock clears an unfinished friendly name and cannot save a late form | Exercise generated persisted-wallet interactions, metadata concealment, relock/reopen and accessible layout. |
| large text fits the generated wallet and naming sheet on a small phone | Exercise generated persisted-wallet interactions, metadata concealment, relock/reopen and accessible layout. |
| missing wallet is preserved and never silently created | Preserve exact wallet selection, prevent silent creation/authentication and reject late discovery after disposal. |
| existing wallet opens locked without automatically requesting authentication | Preserve exact wallet selection, prevent silent creation/authentication and reject late discovery after disposal. |
| missing explicit locator refuses fallback to another existing wallet | Preserve exact wallet selection, prevent silent creation/authentication and reject late discovery after disposal. |
| multiple wallets require exact selection before unlock | Preserve exact wallet selection, prevent silent creation/authentication and reject late discovery after disposal. |
| late discovery cannot touch the next route or request more channels | Preserve exact wallet selection, prevent silent creation/authentication and reject late discovery after disposal. |
| root close joins an in-flight cancellation and concurrent closes share release | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| failed root release is retryable while all further key operations stay closed | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| fresh enrollment publishes only under its reserved locator | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| loaded enrollment is read-only and missing key never triggers generation | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| read-only platform reply is copied; owned bytes and cleanup remain usable | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| authenticated root is withheld until foreground and cancellation still revokes it | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| bounded wrapping and recovery transfer only expected bytes | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| reject invalid lengths and unaccepted backing without silent fallback | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| pending unlock rejects concurrent work and cannot survive cancellation | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |
| failed cleanup stays closed and permits explicit cleanup retry | Join cancellation/cleanup ownership, reject stale/invalid key access and retain explicit cleanup retry. |


## S24 physical generated UI and branding — 10 November 2026

| Test name | Intent |
| --- | --- |
| S24 generated wallet manual unlock and two named saves | Authenticate existing retained state and publish generated pattern files through the UI/native bridge. |
| S24 live no-hit/hit name search and old/new ordering | Verify actual persisted summaries and timestamps drive search/sort. |
| S24 detail and delete confirmation Cancel | Show stored metadata and keep the document after cancelling deletion. |
| S24 background detail and unfinished form | Hide document/draft names and Save after lifecycle lock. |
| S24 Back during unlock | Return to the locked wallet without exposed summaries; initial too-early Back was inconclusive and retried. |
| S24 process restart and authentication | Reopen both retained generated documents after process death. |
| S24 confirmed logical deletion and final lock | Remove only reviewed test records from the active catalog, preserve prior ciphertext and finish locked. |
| USB wake restoration/readback | Restore captured device preference exactly after testing. |
| Generated/native/normal/release launcher manifests | Select one appropriate launcher per build and keep debug aliases/probes out of release. |
| Shared native/web/iOS brand artifacts | Check source colors, PNG dimensions/CRC, opaque iOS assets and white native lock. |


## Controlled native source follow-up

| Test name | Intent |
| --- | --- |
| old action cannot save or delete after lock/reunlock even if the head is unchanged | Bind UI consent to exact owner/unlock generation and retain safe operation/cleanup ownership. |
| a captured action remains valid inside its one in-flight import | Bind UI consent to exact owner/unlock generation and retain safe operation/cleanup ownership. |
| generated factory accepts only bounded counts and binds its returned size | Bound native test source creation and reject late source access without an external-file fallback. |
| close before native open returns prevents any subsequent read | Bound native test source creation and reject late source access without an external-file fallback. |
| old detail scope cannot redisplay metadata after a new unlock | Prevent old forms/detail metadata/actions from reviving after lock/reunlock. |
| old naming form stays cancelled across lock and a new unlock | Prevent old forms/detail metadata/actions from reviving after lock/reunlock. |
| Host generated source owner | Check exact seeded bytes/size, cancellation, private modes, retained-fixture cap, symlink/replacement refusal and nonrecursive cleanup retry. |
| Host source input owner | Check late input closure, close failure ownership/retry and100 controlled delayed-open cancellations. |
| Host source length accounting | Check250MiB boundary/one-extra-byte, known/unknown EOF, actual truncation and invalid chunks. |
| Android API35 generated ContentResolver probe | Verify real platform descriptor bytes/closure, late input closure, actual truncated file rejection and exact fixture cleanup; no wallet keys or user files. |


## Private-view foundation

| Test name | Intent |
| --- | --- |
| Native anonymous stage boundaries | Check incomplete seal, exact16MiB/overflow, immutable write/truncate refusal, revocation and bounded FD ownership. |
| Native isolated PNG/JPEG/PDF probe | Decode generated media under a different UID with no INTERNET/CAMERA permission; reject invalid bytes/page and join decoder death on cancellation. |
| Reviewed-head view binding | Refuse stale heads before creating a quarantine and discard when head changes during sealing. |
| Late private-view stage/frame | Close late native creation and reject frame replies after revocation. |
| Private staging single flight | Reject concurrent append/seal, preserve exact bytes and prevent failed observers from blocking cleanup. |
| Private frame limits and cleanup retry | Reject excessive dimensions/truncated pixels, dispose owned frame bytes and retain failed native cleanup for retry. |

Device-native renderer proof is API35 emulator/generated-only. Hardware auth channel/complete wallet viewer and real external sources are unverified. No screenshots, exports or real media were committed.


## Encrypted household and profile flow

| Test name | Intent |
| --- | --- |
| Portable private household | Round-trip canonical Unicode fields; reject invalid calendar/text/schema/size/count and duplicate stable IDs; refuse linked-member removal. |
| V1/V2 encrypted household compatibility | Add a profile while preserving existing document payloads; reject authenticated unknown versions and silent downgrade parsing. |
| Household import/delete preservation | Preserve private fields/stable members through later document import/delete; reject forged known-person lists before source consumption. |
| Household publication faults | Preserve valid head on missing payload, stale head and revocation; report post-publication uncertainty and reopen exact committed metadata. |
| Encrypted family search and lock | Search authenticated member names, preserve links on rename, clear metadata on lock and reject previous-session update consent. |
| Account-gated encrypted profile UI | Require fictional authenticated fixture + vault unlock, save optional fields/family, refuse linked-member removal, clear stale drafts and confirm unsaved navigation. |

The new profile tests do not exercise actual Google/Apple authentication, a hardware-backed root or long-lived provider session restoration.


## Generated capture/private-view integration and Amith execution

| Test name | Intent |
| --- | --- |
| Camera admission and generated image source | Propagate unadmitted camera results without fallback; accept only bounded opaque native generated-image handles and close invalid output. |
| Captured JPEG header protocol | Bound headers/output, preserve scan bytes, inject explicit orientation, drop pre-scan APP1 and propagate cancellation without mutating caller input. |
| Native captured-FD rewind | Read exact generated JPEG bytes from byte0 after forcing inherited EOF position; verify descriptor closure using the actual helper. |
| Native EXIF and PDF pages | Verify all8 orientation corner/dimension expectations, two valid PDF pages/out-of-range refusal, immutable staging/FD bounds and joined decoder death. |
| Fresh-auth View UI | Renew vault unlock, bind exact reviewed revision, display owned raw pixels/page changes, hide on lock and refuse late frames. |
| Account revocation observers/UI | Notify private UI even if another observer fails; hide fields/lock the private scope immediately and reopen preserved encrypted data. |
| Separate Android application UID | Refuse private-root enumeration/write and non-exported capture/renderer entry points; verify target exists and remove the temporary no-permission probe. |
| Amith native filesystem workloads | Execute P01/P02/P05/P06/P09/P17/P18/P19 with real shared crypto and native publication; verify reopening/search/sort/asset bytes/profile/delete and measure bounded host latency. |
| Catalog128 boundary | Reject129th import before consuming its source and preserve committed head. |
| Synthetic history/index supplements | Measure10k metadata records across five/ten years and100k metadata index, checking UTC/id pagination/person/random-old searches; no encrypted-app capacity claim. |

[Per-ID scenario results, reproduction and unresolved gaps](evidence/2026-11-10-amith-tests.md). Actual provider/hardware/camera/full-app scale and retained recovery admission remain open.

## S24 generated private-view follow-up

| Test name | Intent |
| --- | --- |
| Immutable private-view platform replies | Reproduce read-only engine envelopes and verify successful pixel copying and cancellation without mutating borrowed IPC memory. |
| S24 generated image View/expiry/background | Save/reopen fictional JPEG, require separate View authentication, conceal after30 seconds and relock on Home/reopen. |
| S24 native source and isolated renderer | Verify generated source bytes/truncation/cleanup plus17 anonymous-buffer, EXIF/PDF and joined-decoder cases on Android16/API36. |
| Focused owned test-driver preflight | Refuse hierarchy/action requests unless the generated DocSafe activity is resumed with window focus; never automate Android authentication. |

## Encrypted trips

| Test name | Intent |
| --- | --- |
| Canonical private trip registry | Bound names/UTC dates/people/document references; reject malformed, duplicate and noncanonical metadata; own caller collections. |
| Trip catalog migration and publication | Read V1/V2, write encrypted V3 without replacing original objects, preserve profile/payloads, reject missing/stale/revoked data and retain ambiguous results. |
| Trip reference lifecycle | Preserve links on import/profile changes, prevent orphaned travelers, atomically unlink deleted docs and retain docs when deleting a trip. |
| Encrypted trip UI | Create/reopen after lock, reveal canonical traveler IDs without copies, conceal drafts, confirm Back and fit large text/narrow screens. |

## Retained recovery

| Test name | Intent |
| --- | --- |
| Retained-chain kit recovery | Restore current/deleted originals and all implemented profile/family/trip history after removing source state. |
| Fresh recovery enrollment and publication faults | Wrap a recovered root into a new test device port, reopen exact data and preserve incomplete/ambiguous ownership without resetting the source. |
| Recovery lifecycle and pending transfer | Block publication after cancellation and clear owned root transfers without reading freed native keys. |
| Historical closure and transport limits | Refuse missing/corrupt/legacy/reordered/extra/oversized history, wrong kits, truncated EOF and stale heads. |
| Browser queued cancellation | Recheck the public output boundary so queued inner events cannot escape after revocation. |
| Native retained-publication restart | Reopen actual fsync/CAS-restored histories across selected process exits; keep a separate original sentinel intact. |

[Detailed protocol, results and remaining admission](evidence/2026-11-10-retained-history.md).

## Reviewed document intake

| Test name | Intent |
| --- | --- |
| Stale reviewed import | Reject a changed catalog before reading the selected source or installing ciphertext. |
| Typed intake metadata UI | Persist searched type/name/owners, enforce single-owner IDs and conceal stale drafts. |
| Owned source orchestration | Lock before selection; fresh unlock before review/read; join late selection, cancellation and retryable exact-source cleanup. |
| Frozen selected metadata | Prevent a changing source getter from replacing the filename reviewed by the user. |
| Interrupted input reconciliation | Avoid blind retries when cancellation may overlap publication. |
| Connected Select/Capture UI | Persist reviewed typed input, keep capture cancellation locked, close source and remove drafts on background. |

[Scope, reproduction and remaining gates](evidence/2026-11-10-reviewed-intake.md).

## Archive finalization

| Test name | Intent |
| --- | --- |
| Retained archive readback and restore | Match exact sealed ciphertext before publishing; restore generated document from its matching kit. |
| Transport corruption and failed EOF | Refuse changed, truncated, extended or failed producer output; preserve prior backup. |
| Archive cancellation and cleanup | Join stalled/late I/O, retain pins and exact owners on failed interrupt/close, coalesce repeated cancellation. |
| Uncertain archive publication | Reconcile lost replies and late publication without deletion or automatic retry. |
| Host archive finalization | Exercise actual file/directory flush, atomic no-overwrite and four publication-process exits in isolated generated storage. |

[Detailed scope and reproduction](evidence/2026-11-10-archive-finalization.md).

## Managed provider session

| Test name | Intent |
| --- | --- |
| SDK restore/invalidation | Accept matching restoration only; revoke on changed/missing/failed/closed provider reports. |
| Stale/disposed account flow | Prevent late restoration or observer callbacks reviving cancelled profile access. |
| Joined and retryable SDK logout | Clear profile access before awaiting logout; block new login until failed sign-out is retried. |
| Gated Google adapter | Reject absent/malformed config, initialize SDK once and avoid fabricated fallback. |
| Logout data preservation | Reopen encrypted profile/family/documents unchanged after SDK failure and retry. |

[Actual SDK scope, results and open gates](evidence/2026-11-10-provider-session.md).

## Native owned archive

| Test name | Intent |
| --- | --- |
| Actual archive owner boundaries | Require private bounded stage/seal/full readback before publication; preserve foreign/existing names. |
| Native archive identity and truncation | Refuse changed lock/stage identities, symlinks and same-inode truncation without deleting replacements. |
| Archive interruption and flush retry | Join pending write ownership and retain lease until abort-directory flush succeeds. |
| Owned archive publication exits | Verify prior-good and exact partial/full stage/output bytes at nine forced process exits. |

[Actual-helper evidence and remaining integration](evidence/2026-11-11-native-owned-archive.md).

| Test name | Intent |
| --- | --- |
| Archive channel reservation/late creation | Register ownership before native allocation; join cancelled/malformed late replies and retain failed cleanup for retry. |
| Native archive unavailable | Fail without a file fallback or invented native allocation when no handler exists. |
| Archive readback/native revocation | Bound/own bytes, join failed reader close and reject revoked/invalid events. |
| Queued archive state boundaries | Block append after seal and retain a verified candidate when queued publication is revoked. |
| Archive publication acknowledgement | Never abort or auto-retry uncertain publication; release exact owner only. |

[Candidate port/ABI checks and remaining integration](archive-destination-channel.md).

| Test name | Intent |
| --- | --- |
| Compiled native archive handler | Exercise actual handler bytecode with explicit host Android/auth shims and real file/lock operations. |
| Native blocked creation/held replies | Join late ownership independently of individual create/write responses. |
| Native failed directory close | Retain process reconciliation instead of claiming successful cleanup. |
| Root archive revocation | Notify exact owner, reject stale data and preserve original sentinel bytes. |

[Runtime scope and remaining physical admission](evidence/2026-11-11-native-archive-channel.md).

## Protected session export

| Test name | Intent |
| --- | --- |
| Session export/isolated recovery | Restore retained generated bytes after the original source and in-memory root are removed. |
| Export reviewed context | Refuse stale heads before allocation; freeze caller buffers and own a secure kit-secret copy. |
| Export acquisition ownership | Join early/late owners and failed replies; refuse unregistered/duplicate owners without guessing cleanup. |
| Export cancellation and failed close | Coalesce reentrant interruption; retain source lease until exact destination cleanup succeeds. |
| Export publication/receipt boundary | Preserve uncertain publication after lock at native publish, receipt delivery or post-export UI refresh; never auto-abort/republish. |
| Export controller action/busy state | Reject old unlock actions and edits while exporting; successful release refreshes the same wallet. |

[Results and limits](evidence/2026-11-11-session-export.md).

## Recovery kit candidate

| Test name | Intent |
| --- | --- |
| Kit independent vector | Match fixed candidate bytes with Python SDK and native libsodium C. |
| Kit canonical parser and safe errors | Reject corrupt/oversized/version/alias inputs without including kit bytes in errors. |
| Kit one-owner transfer | Copy mutable inputs, transfer the secret once and reject access after disposal. |
| Kit envelope pairing | A correct checksum cannot authenticate another secret; replacement leaves the old valid pair usable. |
| Kit-to-session export | Use reimported generated kit material after original setup handles are disposed. |
| Recovery setup checks | Require exact public envelope readback and saved-kit IDs/secret before transient registration prerequisites pass. |
| Recovery setup lifecycle | Bound active setups, reject stale head/action and dispose before mutation input or synchronously on lock. |

[Candidate bytes, results and remaining registration/UI gates](recovery-kit-candidate.md).

## Encrypted recovery registration

| Test name | Intent |
| --- | --- |
| V5 registration/reopen | Preserve immutable public envelope, digest and UTC timestamp without storing a plaintext kit. |
| V5 mutation retention | Keep registry through document, profile/family and trip changes. |
| V1–V4 registration migration | Preserve actual source bytes/metadata and original objects, retaining legacy-history refusal. |
| Registration rejection/codec | Reject invalid setup ownership, malformed/duplicate/foreign/unsorted records and excessive bounds. |
| Registration publication failures | Reconcile corrupt install, cancellation, denied commit, lost reply and readback mismatch without retry/erase. |
| Registered V5 recovery | Restore registry and documents from kit/archive after removing the original source and root material. |
| V5 native publication exits | Preserve seven authenticated revisions and registration with real Java publisher/restart boundaries. |

[Current results and remaining native/UI gates](recovery-registration.md).

## Recovery setup/file ownership

| Test name | Intent |
| --- | --- |
| Actual kit setup coordinator | Choose while locked; freshly unlock, save/reimport/register and wipe transient copies. |
| Setup cancellation/cleanup | Join late results/held writes, reject corrupt key files and preserve ambiguous registration/failed close for retry. |
| Synchronous lock secret clearing | Clear in-flight owned kit buffers immediately; retain failed revokers and block replacement unlock. |
| Immutable wrapped-root cache | Reconcile attempted creation by readback, never overwrite corrupt/uncertain cache and verify restored bytes. |
| Recovery UI signed-out access | Keep provider choices first, open recovery without login and render no secret text. |
| Recovery UI large-text/background | Reach controls at200% text, cancel on background and join explicit cleanup retry. |
| Actual Java kit-file owner | Test real host write/readback/no-overwrite, identity/size changes, held IO and retained unknown descriptor close. |

[Results, self-review and native admission limits](recovery-workflow.md).

## Android recovery-file integration

| Test name | Intent |
| --- | --- |
| Kit file selection/binding | Reserve one opaque owner before selection; send no key/enrollment to chooser; freshly bind exact enrolled store only at save. |
| Kit file transport ownership | Copy caller input and read-only codec replies; return actual independent readback without changing framework buffers. |
| Kit file cancellation | Join lost/late selection, save/read replies and reject stale native revocation or changed store. |
| Kit file cleanup retention | Block replacement after failed interrupt/close, retry exact cleanup without another write and refuse storage fallback. |
| Compiled native recovery lifecycle | Exercise actual Kotlin handler/Java owner with real host files and simulated Android/auth/provider: gate, local system authority, fresh presence, root generation/revoke, pause/destroy, malformed/repeated save, late open and unknown close. |
| Standalone restore wrapper | Cache authenticated outer wrapper without fabricated registration; reject corrupt/failed/revoked writes before head publication and retain source. |

Seventeen Flutter cases and16 compiled-handler host cases PASS; full app135 and crypto269VM/250Chrome pass. Host shims are tools-only and never enter APK. These checks do not admit actual Android provider, device authentication, export or repair. See [workflow](recovery-workflow.md).

## Saved recovery-key checking

| Test name | Intent |
| --- | --- |
| Private saved-key proof | Authenticate registry, actual immutable wrapper and current head with the recovered root; no writes, original document plaintext or root getter. |
| Saved-key rejection | Refuse checksum-valid wrong secret, foreign vault/unregistered identity, missing/corrupt wrapper, stale/changed head and lifecycle lock. |
| Owned Check workflow | Lock before picker, freshly authenticate after foreground, read/wipe one owned copy and join cleanup before verified success. |
| Check cancellation/cleanup | Join late picker/held read, retain failed interrupt/close, cancel foreground wait and refuse observer-triggered stale success. |
| Android read-only input | Open only read mode, enforce exact159-byte EOF, wipe active buffer before cancellation join and retain unknown descriptor close. |
| Check UI lifecycle/retry | Never render secret text, keep owned picker while locked, cancel background reads and retain Retry cleanup instead of allowing another action. |

22 new portable proof/coordinator cases PASS VM/Chrome; full291VM/272Chrome/app143, analyzers and Android builds PASS. File-client22, recovery UI10 and compiled-handler24 host groups PASS. Initial missing browser HTML bootstrap and illegal fixture lifecycle transitions were corrected; no device admission is implied.

## Encrypted external archive handoff

| Test name | Intent |
| --- | --- |
| External ciphertext receipt/readback | Verify exact trusted private export and independent selected-file readback before success. |
| Handoff corruption/bounds | Refuse modified/truncated/trailing/empty/oversized input without erasing original/previous backups. |
| Handoff cancellation/cleanup retry | Join stalled source/write, retain failed owners and refuse late success without rewriting. |
| Native external-file owner | Test real host no-overwrite, independent readback, identity/size change, held IO and unknown close retention. |
| Native published archive source | Test private publisher/reader/coordinator lease, retained original and missing/symlink/size/scope refusal. |

16 new VM/Chrome cases and14 actual Java host groups PASS; full crypto307/288 PASS. Native channels/UI/physical admission still pending. See [authority](archive-handoff.md).

## Native ciphertext handoff channels

| Test name | Intent |
| --- | --- |
| Handoff client ownership | Reserve one source/target before native IO, freeze IDs, enforce bounds/EOF and retain exact failed owners. |
| Handoff client cancellation | Join held chooser/create/read/write acknowledgments, refuse late data and preserve retry-only cleanup. |
| Handoff codec ownership | Return mutable ciphertext copies while preserving read-only framework buffers, including late cancellation. |
| Composed native handoff | Exercise actual compiled private publisher/shared capability/source/target with generated host files, no-overwrite, long-action continuation, root revocation and unknown acquisition/close retention. |
| Published read continuation | Consume one native generation-bound grant, reject replay/root revocation and require fresh presence otherwise. |

25 client cases, full app168, native handoff17/recovery24/private publisher10 host groups and clean analysis PASS. Native/UI backup admission remains off; see [ABI](archive-handoff-channel.md).

## Owned user backup

| Test name | Intent |
| --- | --- |
| Published-source acquisition | Reserve the exact owner before asynchronous IO, interrupt before joining late opens, and retain duplicate/unregistered/failed-cleanup ownership. |
| User backup end to end | Select both files while locked, freshly authenticate, prove the kit, export retained history and verify selected ciphertext before success. |
| New-device recovery from user backup | Remove the original generated wallet/root and restore all retained objects using only the saved archive and key. |
| Backup failure and cancellation | Preserve originals through wrong keys, stale auth, corrupt readback, uncertain publication, held IO and cleanup retry without rewriting. |
| Backup UI and lifecycle | Render no secret text, preserve locked picker ownership, cancel background key reads, and distinguish verified-file cleanup from success. |

30 focused VM/Chrome and14 recovery-widget cases pass; full regression/build results are recorded in the latest project log. See [workflow](user-backup-workflow.md).

## Owned restore and read-only input

| Test name | Intent |
| --- | --- |
| Single-pass archive routing | Read a bounded public header, retain exact bytes and continue the same stream; reject malformed frames without claiming authentication. |
| Restore input cancellation | Join held prefix/body reads, retain failed cleanup and refuse late frames after revocation. |
| Recovery key lifetime | Complete actual restore after disposing its recovery key; refuse callback failure/revocation before destination work. |
| New enrollment restore | Recover with only saved key/archive after original-root removal, preserving all original sources. |
| Restore corruption and publication | Reject correct-checksum wrong key, altered hints/payload/footer and existing destinations; retain partial/uncertain enrollment state. |
| Restore ownership | Join late picker/authentication/cancel results, wipe pending root transfer and retry exact cleanup without a second restore. |
| Native selected archive | Exercise actual read-only Java owner with generated host files,64KiB bounds/exact EOF/identity, held IO and uncertain raw-close retention. |

17 input/key-lifetime +23 workflow cases, native16 host groups; final browser/full results and limitations are in the log/[authority](restore-workflow.md).

## Native standalone restore broker and joined invalidation

| Test name | Intent |
| --- | --- |
| Standalone read-only pair | Require both selected exact roles before native IO without depending on old vault auth; open only read-only system-local files. |
| Restore input faults | Reject wrong size/provider/stale epoch, join held opens/reads, clear owned key buffers and retain unknown-close failure. |
| Lost encoded reply | Join native cleanup despite a held transport reply; preserve the Dart obligation to reject/copy/wipe a stale frame. |
| All-reader invalidation | Start every group before joining, retain errors and complete once after synchronous throws, duplicate and concurrent callbacks. |

16 compiled broker host groups and9 join-helper groups/100 race rounds pass. Android/provider/codec shims are explicit; full Activity/device execution remains pending. See [ABI](restore-input-channel.md).

## Standalone restore Dart client

| Test name | Intent |
| --- | --- |
| Restore pair reservation | Admit one exact key/archive pair per channel/messenger before IO and block replacements through failed cleanup. |
| Strict restore input transport | Bind both selected roles once, clone159-byte key, validate integer length/64KiB frames/exact EOF and refuse fallback/retry. |
| Held and lost restore replies | Join chooser/binding/key/archive cancellation before individual replies, reject late results and retain failed interruption. |
| Read-only key codec frames | Copy framework-owned immutable replies, clear owned keys on close/revoke, and reject late frames without mutating borrowed storage. |
| Missing plugin scope | Treat only the initial chooser MissingPlugin as unallocated; missing cleanup keeps the exact owner retained. |

32 Flutter transport cases pass; final app214 and generated-only native Restore/UI wiring now pass. Physical/production admission remains open.

## Generated Restore UI

| Test name | Intent |
| --- | --- |
| Verified separate Restore/Open | Restore actual generated ciphertext, preserve the original wallet, and open the new enrollment only on explicit choice after cleanup. |
| Account-free new-device Restore | Recover without old controller, device key or provider account; reject malformed native discovery fallback. |
| Restore UI faults | Keep source/destination state on invalid key or failed close; retry cleanup without another enrollment or false success/Open. |
| New-port authentication focus | Allow actual pending authentication to own inactive focus while old wallet is locked; hidden/paused cancels and wipes transfer. |
| Unknown native reservation | Treat failed wrap before a returned locator as possible new enrollment, preserving reconciliation. |
| Restore accessibility | Keep tiny-caption actions usable on small screens at200% text. |

Final recovery21/parent8/entry2 widgets, coordinator24 and full app214/crypto379VM/360Chrome pass; physical admission remains last. See [evidence](evidence/2026-11-11-restore-ui.md).

## Portable encrypted-index projection records

| Test name | Intent |
| --- | --- |
| Unicode logical record round trip | Preserve literal family/document names, non-BMP custom type labels, owner IDs and UTC timestamps across native/browser encoding. |
| Explicit document-kind tokens | Keep projection schema independent from enum/catalog ordinals and refuse deferred card assets. |
| Canonical schema and owner validation | Refuse unknown versions/fields, duplicate owners, malformed/noncanonical bytes and missing references. |
| Exact timestamp limits | Preserve deterministic ordering within the JavaScript exact-integer range; refuse values outside it. |
| Private decoder failures | Avoid echoing input metadata in parse errors; leave caller-owned read-only input untouched. |
| Android reference / independent provider read | Verify generated native encryption, key/tamper rejection, joined cleanup and CommonCrypto reading Android-produced ciphertext. |

Actual current evidence: full domain137 VM/Chrome; focused metadata/intake26 VM/Chrome; analyzers clean. Android standalone six groups and independent host cross-provider three groups. These are not persistent-app/physical-device/scale acceptance.

## Owned native encrypted-index candidate

| Test name | Intent |
| --- | --- |
| Entropy adapter preconditions | Refuse missing/failed setup, unexpected implementation and invalid requests without touching output. |
| Concurrent initialization refusal | Prevent a completing initializer from undoing a process refusal. |
| Entropy contract termination and child cleanup | Use public stubs to check nonreturning misuse and exact bounded child ownership; not OS/Binder evidence. |
| Source closure and exported API | Exclude the legacy entropy source, inspect actual archive symbols and hide SQLite/LTC exports at final link. |
| Pinned emulator artifact/marker guards | Refuse foreign/modified/extra inputs and false entropy results before claiming generated runtime success. |
| Actual combined OS-source denial | Check exact architecture/syscall denials in fresh Android processes before/after initialization; require ordered markers and reserved handler exit. |
| Independent cross-provider read | Read actual owned Android output with CommonCrypto, reject wrong keys/altered bytes and preserve input hashes. |

Evidence: nine host stub groups;17 mock/preflight/marker tests (independent replay); six actual owned native SQL groups and two OS-denial phases; independent host three-group read. These are not app/JNI/worker/physical/SQL-publication-under-entropy-fault/scale acceptance. [Scope](evidence/2026-11-12-owned-index-source.md).

## Generated Binder worker simulation

| Test name | Intent |
| --- | --- |
| Normal/idempotent joined close | Admit only after explicit setup, join simulated IO and preserve a terminal reconciliation route. |
| Delayed and unexpected callbacks | Reject unknown request/stage data, retain revision-bound queued results and drop actual delivery after revocation. |
| Blocked IO revocation | Keep control available, reject queued work/replacement and retain cleanup until exact worker death. |
| Client death | Observe a separate client Binder dying and the worker terminating without reauthorizing reconnection. |
| Probe provenance and result gates | Refuse changed APK/source, stale/duplicate nonce, failed listings, pending owners and expired or mis-scoped results. |

Three actual API35 groups/56 assertions and11 mock guards pass; independent QA replays mocks and observes saved runtime/teardown evidence. No JNI/SQLite/key/production-UI/forced-recreation acceptance. [Evidence](evidence/2026-11-12-index-worker-binder.md).

## Selected-source metadata and cursor ownership

| Test name | Intent |
| --- | --- |
| Metadata defaults and bounds | Preserve supported Unicode names and hints; fall back for missing/invalid names or MIME and reject out-of-range size hints. |
| Single projection rejection | Refuse an unsupported projection without retry or uncancellable getType. |
| Retained cursor cleanup | Keep an exact failed-close row, refuse replacement and release only after acknowledged retry; retain late acquisition after revocation. |
| Cancellation-aware provider IPC | Verify a real signal reaches the separate provider and honored cancellation returns no metadata. |
| Ignored cancellation and late cursor | Retain query ownership, refuse replacement, release the blocked fixture and close/discard late data before retirement. |

Ten host fake-row groups and four API35 provider groups/138 assertions pass. Provider openFile/getType counters remain zero; source/helper and different-process controls are checked. Independent QA observes saved evidence and replays twelve mock guards. Full bridge/provider-close faults/real intake remain open. [Authority](source-metadata-query.md).


## Latest UX and native publication checks —13 November2026

| Test | Intent |
| --- | --- |
| Profile portrait expand/close/revocation | Enlarge self/family photo privately; dispose on close/revocation without extra authentication. |
| Profile identity row and enlarged text | Keep portrait/name/actions usable at320/390/1280 widths and200% text. |
| Brand refresh | Refresh authenticated listing/reset home filters without writes, data loss or reauthentication. |
| Add-menu/action semantics | Smaller+glyph retains64dp touch target and correct accessible action bounds. |
| Native automatic camera permission | Ask on camera entry only when missing; allow/capture, denial, cancel and existing grant. |
| Android no-replace archive publication | Refuse collisions, preserve inode/bytes and uncertainty; exactly one concurrent publisher wins. |
| Archive/handoff/restore-file adapters | Validate compiled channel paths with explicit host shims, separately from native Android evidence. |

Current outcomes and unverified boundaries: [UX follow-up](ux-followup-2026-11-13.md), [S24 report](physical-workflows-2026-11-13.md).


## Preferences, reminders and language —15 November2026

| Test | Intent |
| --- | --- |
| preferences_workflow_test | Persist default sorting/backup intervals; cancel without writes; show encrypted sizes without unlocking; distinguish OS notification consent/denial. |
| reminder_end_user_journeys_test | Ten simulated users exercise eligible/optional dates, insurance renewal, Cancel, shared owner edits, removal and denied permission. |
| localization_foundation_test | Gate incomplete languages; translate app controls/date/search labels without translating colliding saved names/custom types. |
| offline_fonts_test | Load actual bundled assets/licenses and render nine scripts at body/small-caption sizes. |
| localized_messages_test | Check ICU zero/one/many counts and unchanged names/filenames through translated templates; English/Hindi/Malayalam generated messages preserve parameters. |
| test_localization_catalog | Preserve stable keys/other languages and typed messages; exclude unmarked data; escape flat Dart literals. |
| test_localization_validation | Reject missing/extra/duplicate/empty messages, wrong locales and flat placeholder mismatch; leave formatted ICU parsing to Flutter. |
| Native reminderN01–N06 | Exercise generated Select/type/date, actual first-Save Android permission denial, saved in-app reminder and later Preferences grant. |

[Results and boundaries](localization-2026-11-15.md), [native results/cleanup](native-reminders-2026-11-15.md). Listing a test is not a claim it ran; current source has443appPASS with opt-in stress/renders; language admission/native/full-capacity boundaries remain open.

| Additional language test | Intent |
| --- | --- |
| document_kind_localization_test | Require catalog entries for every built-in kind; search localized/English labels while leaving colliding custom names unchanged. |
| Metadata locale change and invalid type | Refresh selected type captions, retain draft name/search, and show an actual Malayalam validation message without saving a document. |


## Nine-language developer gate — 17 November

| Test name | Intent |
| --- | --- |
| Nine-language real Preferences selection/cancel/reopen | Persist each choice, restoreUrduRTL on reopen, preserve encrypted file bytes/raw names and avoid extra authentication. |
| Nine-script wallet/trip/task100%/200% layouts | Exercise translated type search, routed UI, RTL ratios and narrow large-text layout with offline fonts. |
| Shared range calendar and reminder rows | Keep dates/clear and enable/timing controls usable; preserve drafts on Cancel and disable dependent controls when off. |
| Generated Android labels and catalog parity | Refuse missing/unsafe locale input and verify exact keys/parameters/literal escaping without translating saved content. |

Full receipt `localization-20261117T095237860084Z`:480appPASS,15PythonPASS, analyzerPASS,39layout+18language renders, bounded hoststress and web/stagePASS. Native compile/29calendar cases are separate093918evidence; no current phone or native-speaker certification.
