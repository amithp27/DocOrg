# DocSafe implementation checklist

## Latest checkpoint — 19 November

- [x] Portable10k original reads, full streaming closure, one-leaf import/edit/delete/metadata and paged backup/restore; focused VM/Chrome and scoped independent QA pass.
- [x] Complete source VM regressions:985crypto/152core/530app PASS, with10/2existing intentional skips; measured local traversal optimization enabled.
- [x] Opt-in paged fresh-wallet creation verified; legacy default preserved.
- [x] Native index client SDK compile and11host lifecycle cases; bridge adds7host cases, including retained cleanup/reentrant replacement. Scoped source reviews passed; real Binder/root/controller integration remains unadmitted.
- [x] Paged201-history ordinary edits and128legacy→130 mixed migration/edit/backup/restore;26VM/26Chrome. Recovery/lazyDownload gate55VM/55Chrome; independent6VM/2Chrome selected checks PASS.
- [ ] Native persistent index Binder/root+derived-key/controller integration.
- [x] Bounded native preservation inventory128rows/page and explicit larger target/copy budgets; actual10khostfile inventory/copy,44VM42Chrome33Flutter20owner and32compiledActivitypair-route checks PASS with scoped independent QA. No physical migration/adoption claim.
- [ ] Native migration/adoption, remaining operational object limits and genuine compaction. Legacy history128 limit remains; paged operational bound is separate.
- [ ] Full integrated native/crash/lowspace/upgrade/downgrade/accessibility and S/P stress/performance acceptance. No newAPK/phone/preview today.

Historical entries below retain their dated evidence; this checkpoint does not mark
older unchecked product/release scenarios complete.

Last updated: 18 November 2026. This is the active local-first delivery checklist; [project log](../project-log.md) contains actual commands and results. A checked item means only the explicitly described proof is complete, not that its parent milestone is accepted.

User-requested acceptance scenarios: [Amith's tests](amiths_tests.md). Covers adversarial access, corruption/recovery, family/trip scale, multi-year history and user messages; per-case executed, partial, unsupported and pending outcomes are recorded in the [execution ledger](evidence/2026-11-10-amith-tests.md).

## Current delivery ledger — 19 November

This ledger supersedes historical unchecked status below; dated evidence remains historical.

- [x] Key-free streamed metadata listing now routes the paged enrolled API; each page's content keys close before projection sink IO. Identity/reference/head checks and4,097-file metadata reopen pass31VM/31Chrome (`wallet-projection-20261119T005156Z`). This does not validate4,097 original-file reads or mutations.
- [x] Controller returns50 results first, one bounded continuation per request; home scroll loads additional pages. Query/sort/index/lock invalidate late pages. App/core analyzer,32VM,3Chrome and15widget checks PASS (`wallet-paging-20261119T010014Z`); independent QA reran3controller +1home-scroll checks with368inputs unchanged. This is finite UI paging over the session index; native encrypted persistent indexing and active capacity admission remain pending.

- [x] A2 generated129-file snapshot/publication/reopen/edit proof, >64KiB record metadata and native coordinator restart. Runner `paged-records-20261118T004310Z`:68VM/68Chrome,1native and859cryptoPASS/10opt-inSKIP. Not active-app capacity acceptance.
- [x] Grouped archivev2 codec boundaries/corruption/replay/EOF/cancellation on VM/Chrome: `paged-archive-20261118T004857Z`. Transport proof only.
- [x] A3 mixed legacy migration and complete paged restore component integration/fault tests passed portable and native-host gates; independent QA12PASS. Receipts `paged-archive-20261118T145809Z`, `paged-integration-20261118T150151Z`. App native enrollment adoption and device acceptance remain pending.
- [x] A4 portable paged document CRUD/import/private view/original-copy routes pass76VM/76Chrome focused checks;128-document app guard remains. Native migration pair integrated at5e9f1ec after scoped independent review;43Flutter/20preservation-owner/18pair-owner/30 compiled-Activity-host checks passed in the isolated candidate. Physical Keystore/lifecycle validation is not claimed.
- [x] A4 portable user backup/restore routing for paged format: analyzer and164VM/164Chrome checks passed (`paged-read-20261118T155755Z`). Scoped independent review resolved the enrollment-wrapper cleanup defect; persistent key/store cleanup retry tests retain the original owner and refuse second enrollment creation. Native enrollment adoption and device backup/restore admission remain pending.
- [x] Single-page authenticated read-directory candidate: nine VM/nine Chrome checks passed, including stale head, callback failure, close during read and failed key-disposal retry; independent QA reran3failure/retry cases PASS. It can read129 records with a128-key session budget by closing each page; no original payloads read. This is not persistent indexing, global closure verification or increased app capacity. Receipts `paged-directory-20261118T160441Z` (VM) and `paged-directory-20261118T160645Z` (Chrome).
- [x] Persistent encrypted metadata engine host candidate:1k/10k records with1k updates each, exact relational/literal/indexed/keyset query checks, wrong-key/tamper, interrupted cache reopen, simulated low storage and retained close. Scoped review/independent QA passed. It is **not wired into Android**. [Evidence and honest metric scope](native-index-engine-2026-11-19.md).
- [x] Lazy selected private View and generated MemoryPort five-/ten-year10k-original sample-hash/reopen cases pass VM/Chrome (`lazy-originals-20261119T012511Z`). This is partial P24/P25 evidence, not native filesystem/backup/migration/full acceptance. Download and scalable mutations still use eager snapshot operations.
- [ ] P23 mixed stress and P24/P25 five-/ten-year10k **actual encrypted-file** acceptance. Existing metadata-only timing is not full-wallet acceptance. Persistent indexed substring search, finite controller paging and lazy page-key leases remain implementation work.
- [x] Trip dates/Tasks/contextual reminders persisted and integrated;168core/749crypto/449app checks passed15November. Native29calendar/namespace checks and actual debug Kotlin/resources nowPASS17November.
- [x] Normal-auth source `5adcf93` APK installed and copied to S24 Downloads on 17 November; SHA256 `ff1f9030…40c11`, 73,529,141 bytes. Includes compact calendar and larger recovery labels; newer calendar Done/hidden-parent-Save source fix is not in this APK. USB stay-awake restored to 0; test-auth app disabled with all data retained.
- [x] Nine catalogs now contain 506 interface messages; generated Dart/native labels and Kotlin resources compile. Native-speaker review remains open.
- [x] Bounded physical test-auth checks: password setup/backup/location/hint/wrong-password/cancel/fresh restore, family portrait and document Select/Edit/View/Download hash/Share chooser. [Physical report](physical-workflows-2026-11-17.md) names omissions.
- [x] Focused UI refinement checks: date-driven document reminders, trip timing dropdown, locally blocked autosave, quieter recovery cancellation and neutral disabled colors. 102 focused app checks plus 34 restore checks passed; final full-app 510 PASS/2 intentional SKIP, 54 layout/18 language captures and final analyzer PASS. [UI review](ui-ux-review-2026-11-17.md).
- [ ] Production persistent encrypted indexing/paging, history preservation/migrations/compaction and full upgrade/downgrade/low-space matrix. [Implementation contract](authoritative-paged-storage.md); bounded root/branch codec plus isolated authenticated-manifest candidate has 34 VM/34 Chrome checks, independent fixed derivation vectors and read-only source reviews, now including authenticated head/root binding and cleanup-fault retries. It is not integrated encrypted paging or increased capacity.
- [ ] Complete durable backup/recovery physical admission and cross-store crash cancellation. Password single-file workflow is implemented and partially physically exercised; UX01 picker/wrong-password cancellation and positive native archive survival passed on S24; cross-store crash/low-space acceptance remains open.
- [ ] Local-only/password backup full-app acceptance. Provider code removed; password setup/export/archive-first restore and destination display implemented. Unicode conformance, focused crypto/app checks and synthetic complete journey passed; localhost rebuilt and exact HTTP hashes verified.
- [ ] Applicable fullS01–S10/P01–P25 end-to-end capacity/soak matrix and device acceptance; retain unsupported results.
- [ ] Physical notification timing/reboot/time-zone and remaining workflow/native language/picker/camera/export checks. Test app is disabled with data retained. Task checkbox/drag-handle input observations OBS02/03 need triage; see [native follow-up](physical-followup-2026-11-17.md).
- [ ] Independent release gates andCOMP01–COMP17 closures; iOS and persistent web vault remain separate platform work.


## 1. Portable security foundation — in progress

- [x] Select the experimental primitives: XChaCha20-Poly1305 secretstream, XChaCha20-Poly1305 AEAD, Argon2id and libsodium purpose KDF.
- [x] Exercise primitive vectors and native/browser interoperability; test complete-file authentication and candidate context substitution.
- [x] Test experimental 25 MiB in-memory ciphertext framing and context interpretation, including truncation, alteration and resource limits. Candidate bytes are not a frozen production format.
- [x] Prove synthetic 100 MiB chunked encryption/decryption on host Dart and Chrome, with final-tag verification and test-quarantine failure handling.
- [x] Run a synthetic streaming 100 MiB encryption/decryption roundtrip on S24 Ultra; user reported PASS. It did not write encrypted files or measure memory.
- [x] Run a separate synthetic 100 MiB encrypted temporary-file write, authenticated read/decrypt and cleanup on S24 Ultra; user reported PASS. No real data, crash recovery or memory measurement.
- [x] Prove an experimental identity-bound streaming framing/parser and 100 MiB pipeline on host Dart and Chrome, with malformed, truncated, tampered, lock and backpressure tests.
- [x] Normalize small provider fragments into bounded 64 KiB plaintext blocks; verify 100 MiB fragmented input and byte-based backpressure on native Dart/Chrome.
- [x] Exercise synthetic 100 MiB ciphertext-only temporary-file write/read and cleanup on host; test source failure and session interruption.
- [x] Force a host subprocess exit during an actual synthetic spool write and verify that a partial orphan remains for explicit test cleanup.
- [ ] Admit a reviewed durable streaming format and private crash-safe staging for the user-requested 250 MiB per file; measure memory and lifecycle on both phones. The host spool and experimental framing are not production designs.
- [x] Exercise synthetic recovery-key and fixed-profile Argon2id passphrase envelopes with tamper/identity/wrong-secret tests and native-C fixtures on Dart and Chrome.
- [ ] Define authenticated metadata/envelopes, key purpose registry, exact KDF profile and recovery semantics; obtain independent review before admitting a format.
- [x] Prove synthetic native-isolate KDF scheduling, single-flight shared across worker instances on one Dart isolate and stale-result rejection; browser worker is explicitly fail-closed.
- [ ] Implement bounded KDF/envelope parsing and lifecycle with measured device memory/scheduling, a cross-isolate/process job limit and a real browser worker; retain portable byte compatibility.

## 2. Android security and device proof

- [ ] Define Android biometric/device PIN/password/pattern authentication policy, version-specific behavior, auth-bound key use and safe recovery from invalidated keys.
- [ ] Define iOS Face ID/Touch ID/device-passcode key access; do not assume Android patterns exist on iOS or that biometric settings transfer between phones.
- [x] Compile an isolated debug-only Android 11+ synthetic Keystore/biometric-per-operation test and verify it is absent from the release manifest.
- [x] Run an initial synthetic per-operation authentication and wrap/unwrap on S24 Ultra (Android 16); Android reports trusted execution environment key backing.
- [x] Verify cancellation of the first synthetic S24 Ultra authentication prompt, and user-reported cancellation of the second prompt after completing the first.
- [ ] Test backgrounding, device-credential/pattern fallback, lock/enrollment changes, recovery, tampering and crash cleanup on S24 Ultra and Pixel 6a. Support/API policy for Android 7–10 remains open.
- [x] Build a debug hardware-gated, per-operation authenticated root-envelope/catalog integration; pass host envelope and portable/mocked stale-root checks. S24 joined wrap/reopen, pending-auth Home cancellation and explicit synthetic orphan repair pass; retained enrollment/document restart now passes on S24; production custody remains open.
- [ ] Build and review the production Android Keystore adapter and recovery behavior; the debug test is not connected to the wallet.
- [x] Install and visually review the fictional-data debug preview on the S24 Ultra (Android 16); user confirmed it looks good.
- [ ] Complete Android accessibility, performance, lifecycle and security checks on S24 Ultra and Pixel 6a; run and review the preview on Pixel 6a.
- [x] Install the brighter-gold normal preview and pass generated-data process coordination plus all eight publication restart checks on Pixel 6a (observed Android 17). Authentication/large-file/memory acceptance remains open.

## 3. First local wallet

- [x] Offer a custom-document name and optional template choices in the fictional add-document preview. No file selection or saving is implemented.
- [ ] Save a user-named custom document without a predefined template through the same encrypted file/photo intake and recovery flow.
- [x] Show requested document categories and disabled credit/debit card placeholders in the fictional preview.
- [x] Test synthetic family-person references, multiple documents and person-filtered search on Dart and Chrome; no encrypted storage is connected.
- [x] Test fictional single-person identity selection and multi-person shared-document selection, including travel; no actual family or document persistence.
- [x] Measure an initial synthetic 1,000-item in-memory host search baseline; device and end-to-end performance remain unmeasured.
- [ ] Add family members under the signed-in profile, link documents to stable person IDs, and dynamically search by document or person name with an optional restrictive person filter. Keep the flow intuitive, prevent accidental loss on reassignment/removal, and measure realistic-device latency.
- [ ] After other milestones, separately design and review full credit/debit card images and numbers; keep placeholders disabled until approved and implemented.
- [ ] Add both document import routes: select an existing file and capture a fresh photo. Bring both into the same bounded validation/encryption workflow; support cancellation and explicit permissions.
- [ ] For camera captures, test orientation, focus/glare, image size, metadata and source/temporary copies; never silently save plaintext to a public gallery. Images use a shared image-processing path; PDFs may require separate extraction.
- [x] Probe a synthetic host file/index update across eight forced process-exit points, detect a missing committed file and reject stale writers in five host two-process races.
- [x] Probe a host-only cooperating writer/recovery lock: active writer blocks cleanup; after process exit, remove a synthetic orphan and preserve a referenced fixture.
- [x] Probe eight host-only synthetic journal exit points, repeated recovery and preservation of partial evidence when committed data is missing or corrupt.
- [x] Build a debug-only Android private-storage probe using 4 MiB of generated data; verify the probe is absent from the release manifest. No phone was connected for this build.
- [x] Run synthetic 4 MiB and 100 MiB private-file write, sync, read and cleanup on S24 Ultra; user reported PASS for both.
- [x] On S24 Ultra, force-stop the debug process after writing a complete synthetic marker and during a paused synthetic write; user reported both markers were detected and removed after restart.
- [ ] Run the synthetic private-storage probe on Pixel 6a and test interrupted writes, recovery, free-space handling and device lifecycle. The basic S24 I/O probe does not test these.
- [ ] Add encrypted local save/retrieve with atomic publication, interrupted-write recovery and lifecycle locking; test on Android including process death and device/storage failure.
- [ ] Review and implement the candidate [private staging and recovery design](private-staging-design.md), including a bounded operation journal and coordinated writers/cleanup.
- [x] Verify on the macOS host that Dart advisory locks are process-scoped and can be released by closing another descriptor; Android/iOS semantics remain unverified.
- [x] Test a synthetic same-isolate admission model that keeps its slot held during cancellation until cleanup is declared; it is not a native or cross-isolate lock.
- [x] Implement a debug-only Android/JVM coordinator candidate with shared process admission, an owned OS lock, expected-head comparison, snapshot pins and a cancellation barrier; compile Android and pass host process-exit/error tests. See [checkpoint](storage-foundation-checkpoint.md).
- [x] Run the corrected synthetic separate-process coordinator/publication/recovery probe on S24 Ultra; the initial hard-link attempt failed with AccessDenied and was replaced with exclusive object creation before catalog publication.
- [x] Force-stop/restart the S24 Ultra debug app at eight candidate publication boundaries; verify complete old/new state, repeated recovery and original-object preservation using generated bytes. This is not power-loss or authenticated production-catalog evidence.
- [x] Test an experimental encrypted document catalog/head with names, stable owner references, UTC dates, multiple content-key/file references and live-session verification; reject malformed, tampered, missing/substituted and stale data on native Dart/Chrome. Bounded prototype, not a full wallet schema.
- [x] Join authenticated Dart catalogs/payloads to the owned native publisher in a controlled host process; verify old/new authentic state across head-sync/head-rename exits, success and cancellation. No production Android bridge or hardware custody implied.
- [x] Connect debug bounded streaming writes/reads and catalog commit through a native Android channel; S24 generated save/reopen and background stale-commit rejection pass. Production custody remains open.
- [x] Build a debug-only bounded Android channel and portable generated save/verify/commit/reopen/cancel orchestration; pass 17 host coordinator scenarios, portable orchestration tests and six mocked channel tests. See [bridge scope](android-catalog-bridge.md).
- [x] Run S24 generated save/reopen, background/revoked native commit, fresh retry and 100 MiB bridge tests; record sparse whole-process memory and elapsed time in [evidence](evidence/2026-11-10-bridge-and-index.md).
- [ ] Extend bridge/device coverage to Pixel, 100 MiB lifecycle interruption, release memory/latency and protected-root process-death recovery; current debug evidence is not production acceptance.
- [x] Test a portable in-memory synthetic import state model for transition order, lock and abandonment on Dart and Chrome; this is not a durable journal or transaction.
- [x] Test a bounded synthetic operation-record parser on Dart and Chrome; it is unauthenticated and cannot authorize publication or cleanup.
- [x] Test a synthetic authenticated operation envelope with expected vault/operation/payload identities, byte tampering and lock checks on Dart and Chrome; no freshness or durability guarantee.
- [x] Exercise a synthetic host integration of encrypted spool, authenticated operation record and stale/new sessions; no real restart or crash-safe publication.
- [x] Bind a synthetic operation record to a ciphertext digest and verify the same stream during decryption; reject valid-ciphertext substitution and discard failed quarantine on Dart and Chrome.
- [x] Require an authenticated current-operation proof for synthetic payload verification, including vault and session checks; trusted state and production lifecycle remain open.
- [x] Exercise a host-only process exit with an authenticated synthetic operation record and partial/complete staged ciphertext; no atomic publication or mobile recovery is implemented.
- [x] Exercise a single-document synthetic recovery chain after disposing original in-process keys: recovery secret, authenticated inventory completeness and same-stream payload verification on Dart and Chrome; reject substituted catalog and incomplete payload.
- [x] Exercise experimental authenticated multi-object inventory checks, including same-stream payload digest and AEAD verification, missing/duplicate/corrupt data and lock/reopen on Dart and Chrome.
- [x] Exercise a narrow authenticated synthetic catalog-reference closure against the inventory, including missing/extra references and session invalidation on Dart and Chrome.
- [x] Exercise a synthetic restore batch that attempts to discard all staged plaintext on verification failure or session invalidation, and reports cleanup failures. This does not provide private or crash-safe storage.
- [x] Implement bounded experimental single-part archive transport and test 100 MiB streaming on native Dart and Chrome; placeholder bootstrap in the large transport test is not complete authenticated backup evidence.
- [x] Recover one synthetic document's encrypted name/content in a fresh host process using only an archive and separate kit; reject corruption, changed context, wrong secret, truncation, missing completion and trailing data. This is not clean-device/full-vault restore.
- [ ] Verify real recovery envelope/catalog authentication and full document dependency closure, immutable staged plaintext/ciphertext and atomic publication across cancellation/crash before treating an archive as complete.
- [x] Implement/test isolated restore of the bounded encrypted document catalog and exact asset closure on VM/Chrome; native host success/truncation/head-sync/head-rename exits reconcile safely without changing the original directory. Full retained-wallet schema/device restore remain open.
- [ ] Implement complete portable encrypted backup plus a separate recovery secret and clean-device restore to a newly installed app, including same-platform and cross-platform formats. Explicitly verify restoration on the new phone before old data is erased.
- [ ] Cover lost/broken old phone, forgotten recovery secret, phone/OS upgrade, app reinstall/uninstall, biometric enrollment or lock changes, corrupted/incomplete backup and offline restore. Document that no backup plus no working old phone means no recovery.
- [ ] Keep vault ciphertext in app-private storage, avoid plaintext document copies, protect destructive actions with confirmation/recovery and clearly explain OS uninstall/reset and backup limitations. Device sandboxing does not protect against a compromised unlocked device.
- [ ] Connect preview to real local data with accessible empty, error, lock and recovery states.

## 4. Document workflows and product polish

- [x] Add a fictional searchable document-type picker with the requested names and a custom-type path; real type persistence and intake remain open.
- [x] Add a fictional named-trip flow, traveler selection, expandable sample IDs, type search and square document cards; no data is persisted.
- [x] Research initial Indian-ID formats and candidate extraction approaches using primary sources; representative sample coverage and on-device OCR validation remain open. See [research](india-id-extraction-research.md).
- [x] Test a narrow synthetic TD3 passport MRZ text parser and checksum validation on Dart and Chrome; it is not OCR, authenticity verification or real document intake.
- [x] Test bounded synthetic PAN-shaped text candidates and review offsets on Dart and Chrome; this does not verify a number or identity.
- [x] Test bounded synthetic Aadhaar-shaped candidates, review offsets and masked display on Dart and Chrome; this does not validate or authenticate Aadhaar.
- [x] Test an in-memory synthetic candidate-review model requiring explicit acceptance or manual entry, including lock and rejection behavior; no UI or persistence is connected.
- [ ] Implement encrypted trip/family data, traveler-linked IDs, dynamic filtering and real document uploads. Never silently promote local records to cloud.
- [ ] Deliver English by default and reviewed Hindi, Malayalam, Tamil, Kannada, Assamese, Bengali, Gujarati and Urdu UI localization, including RTL, accessibility and device tests.
- [x] List the requested languages as unavailable in a fictional preference preview and document the [localization plan](localization-plan.md); no language switching is implemented.
- [ ] Keep voice assistance, Aadhaar government OTP authentication, DigiLocker/DigiYatra integration and a clear local-versus-online switch as future research/design items only.
- [x] Show a fictional travel itinerary as a folder containing multiple sample documents; adding files is disabled.
- [x] Offer newest/oldest sorting in fictional wallet/search and trip-folder previews using sample order; no actual upload timestamps exist yet.
- [x] Add an intuitive home action distinct from the document plus to create a temporary named trip in the fictional preview.
- [ ] Capture and display real trip creation timestamps once durable storage exists.
- [ ] Capture UTC document creation timestamps on successful durable save and use them for newest/oldest sorting across wallet/search and every multi-file folder; define edit/re-upload semantics and test ties.
- [x] Test a portable synthetic UTC ordering rule, both directions and deterministic ties on Dart and Chrome; no real timestamps are captured yet.
- [x] Test a portable in-memory trip-membership model, including shared items, unlink and bounds, on Dart and Chrome; it is not connected to storage.
- [x] Test a synthetic wallet/trip reference model that rejects missing items and distinguishes deleting a trip from deleting an item; no durable transaction is implemented.
- [ ] Implement named trip folders with multiple uploaded files or linked wallet documents, including visa, tickets, coupons, stay/cab details and IDs; unlink must not delete the underlying item.
- [x] Show disabled Google/Apple sign-in options from User and prepare a profile design with preferred name, official name, birth date, address and disabled cloud save; profile is not reachable before sign-in.
- [x] Test a portable fictional-provider account-session model for success, cancellation, errors, provider mismatch and stale results on Dart and Chrome. This does not authenticate users.
- [ ] Implement Google/Apple provider authentication and gate profile access on successful sign-in; implement encrypted local profile persistence separately from vault unlock. Keep cloud save disabled for now.
- [ ] Add local parsing with explicit user review/correction and manual fallback; protect field copy and clipboard lifecycle.
- [ ] Add document view, controlled share/download, delete and re-upload with reviewed source handling and platform-specific security boundaries.
- [ ] Test usability, accessibility, performance and security on real phones; refine interface and motion.
- [x] Record the long-lived collection/indexing requirement and measure actual framed sizes plus synthetic host copy/encrypt/decrypt elapsed time; document costs/limits in README and [evidence](evidence/2026-11-10-crypto-costs.md).
- [x] Build/test a session-only bounded metadata index on Dart/Chrome and measure 1k/10k/50k host workloads; protected persistence, UI integration and aggregate substring scan cost remain open.
- [ ] Admit protected persistent/paged indexing and benchmark 1,000/10,000/50,000 metadata records across multi-year timelines; measure devices, memory, incremental updates/migrations and recovery. Prototype bounds are not wallet-capacity promises.

## 5. Later platform and optional services

- [ ] Add and test iOS adapters on real devices, retaining the portable core; resolve release tooling separately.
- [ ] Evaluate full browser vault and worker boundaries; retain portable tests in the meantime.
- [ ] Design optional Google/Apple sign-in and user-selected cloud sync separately from local vault unlock/recovery.

Current next action: continue controlled intake admission and retained recovery/index work; generated-JPEG/fresh-auth View, expiry/background and native component checks now pass on S24. Next manual auth checks are fresh-View cancellation/device-credential fallback and Pixel coverage; never enable real intake or guess/reset a wallet. Continue independent work from the open gates: registered/trusted provider adapters/session restoration, live camera/picker permission/cancellation/cache evidence, persisted encrypted index/paging beyond128 documents, retained-vault recovery and version migration. Generated named-save/search/delete/background UI already passed earlier S24 checks; new viewer/capture/profile code has narrower component evidence. Usage tracking stays off; preserve the browser server, user color images and existing phone data.


## Account continuity and private family data — latest requirements

- [ ] Keep optional Google/Apple account sign-in persistent across normal use every few days/weeks, subject to provider expiry/revocation and explicit logout. Exact inactivity/refresh policy remains to be defined; never extend a token beyond provider authorization.
- [ ] Keep account identity/session separate from vault unlock. Background/inactivity must still revoke vault access; persistent login never means keeping vault keys unlocked.
- [ ] Encrypt family members, private profile, links and search metadata at rest; exclude them from logs, analytics and plaintext preferences. Keep tokens in a separately protected platform credential store.
- [ ] Store ciphertext in app-private internal storage, keep providers/components private, disable uncontrolled OS backup, and expose only deliberate short-lived share/export grants. Verify ordinary-app isolation. Rooted/compromised OS and plaintext already exported are explicit limits; never promise universal exclusion of all external software.

- [ ] Add **User → Backup & recovery** with encrypted export, restore and separate recovery-key setup/check. Local recovery must remain reachable without provider login. Require vault authentication, keep recovery secret separate from backup and distinguish encrypted backup from ordinary document sharing/download.

## Data preservation across versions — highest priority

- [ ] Preserve all documents, user-entered fields, family/profile/trip links, timestamps, keys and retained history across supported app upgrades. Never treat a schema/version/read error as an empty/new vault.
- [ ] Use versioned authenticated schemas, preflight space/dependency checks, copy-on-write or transactional migrations, durable checkpoints and a verified recovery/rollback path. Do not overwrite/delete the last usable committed state until its replacement is verified and durable.
- [ ] Older apps must detect newer unsupported formats and refuse modification, retaining bytes and offering a compatible-version/recovery path. Downgrade compatibility is not automatic backward migration or a reason to reset data.
- [ ] Test upgrade from every supported schema, interrupted migration/process death, full storage, failed verification, key/envelope version changes, duplicate/stale migration runs, restore across versions and attempted downgrade. Reopen and verify original documents and all user metadata after every supported transition.

## Active delivery lane — day-one functionality after enrollment

- [x] Test a durable enrollment reservation/one-use generation marker and authenticated root-to-store record on host/VM/Chrome; compile retained Android enrollment prepare/load/publish/reopen. S24 process-death authentication passes; broader device/key-change evidence remains open. See [enrollment](device-enrollment.md).
- [x] Bind experimental verified enrollment to a stable app-private document store; S24 forced restart reopens existing state and portable tests reject missing/corrupt/unsupported state without recreation. Production admission remains open.
- [ ] Deliver unlock → select/capture → encrypted save, then persisted list/search/view/delete as the first functional slice, subject to real-intake security gates.
- [ ] Add private family/profile persistence and real Google/Apple authentication separately from vault unlock; identify necessary provider configuration when concrete.

- [x] Bind retained enrollment to generation-authorized stable-store access; verify an empty catalog before enrollment publication and refuse missing-store recreation. S24 physical restart and generated document save/reopen/verify/delete pass.
- [x] Implement/test shared generated document import with friendly name, owners, UTC dates and atomic publication; 250 MiB native-host import/reopen passes.
- [x] Implement/test authenticated metadata-only list/search/sort and exact-revision logical delete retaining old bytes; normal app/source UI not connected yet.

- [x] Bind selected-asset verification to exact catalog/document/payload/private sink and own view leases through lock/mutation/late-seal rejection (VM/Chrome).
- [x] Raise the experimental per-file policy to 250 MiB across encryption/import/verification/backup inventory/native store/source adapters; reject one extra byte with fixed 64 KiB reads. VM/Chrome and S24 generated large-file checks pass.
- [x] Build the disabled native selected-file adapter and pass seven mocked channel cases for admission, cancellation, metadata, bounds and cleanup retry. Actual provider/picker/capture admission remains open.
- [x] Run S24 generated retained enrollment plus document save → forced process restart → authentication/list/verify/logical delete. No normal UI real-file behavior is implied.
- [ ] Admit actual file-picker/provider cancellation and private renderer behavior; keep real intake disabled until required custody/source/security gates pass.
- [x] Add/test the portable UI session controller: own one enrollment lifecycle, clear document metadata on lock, join failed/complete close before replacement unlock, reject stale async results and map preservation/recovery errors without reset.

- [x] Connect a separate generated-data persisted wallet screen to unlock/import/list/name search/UTC sort/detail/logical delete and relock/reopen, with metadata concealment on lifecycle loss. Automated UI/startup tests and Android build pass; no physical acceptance yet.
- [x] Coalesce Android root cancel/close ownership and retain retryable failed release; scoped adapter tests pass.
- [x] Run S24 generated-wallet unlock, save, search/sort/detail, cancel/confirmed logical delete, relock/process reopen and detail/draft concealment; Back during unlock stays locked. Native branded icon/capture/Pixel coverage remains open; original wake0 restored.


## Current authorized offline delivery — 10 November, latest steering

User explicitly requested continuing without waiting for phone/input, finishing the following three lanes, then reviewing combined logic/boundaries/corner cases and executing `amiths_tests.md` plus related tests. Keep device/provider-only cases explicitly unverified when prerequisites are absent; do not replace end-to-end acceptance with component benchmarks. Full real-data/security admission remains separate.

- [x] Complete S24 generated persisted-wallet physical flow: manual unlock, optional name/save, live search, old/new sorting, details, delete cancellation/confirmation, relock/reopen, open-detail/draft concealment, process restart and Back during unlock. Original USB awake0 restored/read back; phone may disconnect.
- [x] Generate richer primary gold F1CB7F, highlight FFE3A3 and deeper B9822D with matching native document/shield/white-lock glyphs; Android adaptive/legacy/round, iOS opaque and web icons. App55/analyzer/build/icon/launcher manifest checks pass; branded generated target installed on S24 for viewing checks; formal visual/platform acceptance remains.
- [x] Implement controlled generated-native source intake and cancellation/size/EOF owners; app59/controller12 VM+Chrome and Android emulator descriptor/truncation/cleanup proof pass. Protected-root integration and real-provider/picker admission remain unverified. Keep external real-picker admission disabled until required native/security gates; no arbitrary URI/path fallback.
- [x] Implement private-view component foundation: bounded anonymous sealed buffers, isolated permissionless PNG/JPEG/PDF decoder, joined death/cleanup, reviewed-head core lease and authenticated native/Dart staging ports. Generated API35 probe and component tests pass; generated S24 image View/expiry/background integration now passes; real-intake and broader device admission remain open.
- [x] Connect generated JPEG Save and View with fresh authentication, exact head/action binding, owned raw image disposal and PDF page controls. App/widget/native component tests pass; S24 generated-image fresh-auth View, expiry and background concealment now pass after fixing read-only IPC handling.
- [x] Implement non-exported CameraX in-memory capture and source adapters, JPEG orientation/header bounds, reserved launch/cancellation joins and exact captured-FD reading. Compile/helper proofs pass; real capture/select ADMITTED=false.
- [x] Reproduce read-only platform-pixel failure, add immutable-reply/late-cancellation regressions and pass app79/analyzer; verify generated fresh-auth View, expiry/background concealment, native17 renderer and source/truncation cleanup on S24.
- [ ] Validate live camera/picker permissions, background/cancel/cache behavior and broader fresh-auth cancellation/credential-fallback/device coverage before admitting real intake.
- [x] Implement encrypted profile/family candidate, stable link invariants, revision-bound updates, registry-backed family search and account-gated UI; V1/V2 candidate compatibility and cancellation/failure tests pass.
- [ ] Configure trusted Google/Apple adapters and provider-supported session restoration; real login remains disabled. See provider-login.md. Keep cloud disabled.
- [ ] Bring the complete approved home UI, including Trip, into the encrypted wallet. Encrypted Trip creation/editing, travelers, document links, linked IDs/search/sort are now connected; complete document-intake/profile UI unification remains. Persist real trip/member/document links before presenting trip creation as a working encrypted feature.
- [x] Run combined review, final regressions and available Amith security/backend/history/message/recovery checks; record every S01–S10/P01–P25 disposition in [scenario ledger](evidence/2026-11-10-amith-tests.md). Real-device/full-app/unimplemented/capacity-limited cases explicitly remain open.

## Active continuation — phone validation last

- [x] Persist encrypted trip names, UTC creation/modification timestamps, traveler IDs and canonical document links in catalog V3; preserve V1/V2 data and old payloads during migration.
- [x] Check trip links on family changes, atomically unlink logically deleted documents from trips and keep documents when a trip is deleted; reject stale/cancelled/uncertain publication.
- [x] Connect Trip home action, create/edit/delete, traveler-linked IDs, document search/type filter/newest-oldest sorting and square document cards. Clear drafts on lock and confirm unsaved Back; large-text tests pass.
- [x] Add V4 authenticated predecessor links/empty genesis, retained-chain transport and exact-history isolated restore for the implemented linear schema; verify current/deleted documents and profile/family/trip data plus native publication-exit cases.
- [x] Orchestrate fresh device-port root wrapping/enrollment only after verified restore; reject wrong kits/cancelled transfers and retain uncertain publication. Test ports only.
- [x] Implement portable archive seal/independent readback/digest/publication state machine, joined cancellation and exact-owner cleanup retry; host fsync/no-overwrite/four process-exit proofs pass. Native destination/UI admission remains separate.
- [x] Implement the reusable Android debug owned-archive file owner: process lease, private stage, sealed independent readback, no-overwrite link publication and joined/retryable cleanup. Same-helper host boundary/nine exit proofs pass; this is an intermediate local destination, not user backup admission.
- [ ] Complete physical external export/restore/durability admission; lifecycle/store-bound native archive channel and generated kit/recovery UI are connected.
- [x] Implement/test the Flutter archive port reservation, late-create cancellation/cleanup retention, strict identity/queued-state checks and uncertain-publication behavior (initial14 mock-channel cases). Native handler added below; user flow remains unwired; see [ABI](archive-destination-channel.md).
- [x] Implement/register the debug native archive handler with real root generation/initial presence and joined lifecycle cleanup;16 Dart cases, eight actual compiled-handler host groups and Android builds pass. User flows and physical integration remain unadmitted; see [evidence](evidence/2026-11-11-native-archive-channel.md).
- [x] Orchestrate retained export inside the key-owning session/controller: freeze review/kit context, own asynchronous destination acquisition, block edits, join cancellation and retain failed cleanup before source release. Late receipt/refresh lock preserves publication reconciliation; see [evidence](evidence/2026-11-11-session-export.md). No user backup action is enabled.
- [x] Implement the fixed-size kit candidate with SDK canonical base64url/checksum, secret-safe parsing/ownership, independently reproduced Python/native-C vector and protected ephemeral setup. Exact saved-copy/envelope checks, independent replacements and lock/edit invalidation pass VM/Chrome; this is not durable registration/readiness. See [candidate authority](recovery-kit-candidate.md).
- [x] Persist root-encrypted immutable envelope/digest/time registration in V5, preserving it through document/household/trip changes and V1–V4 migration. Verify installed catalog/CAS/head readback and ambiguous outcomes; retain originals and legacy-history refusal. See [evidence](recovery-registration.md).
- [ ] Complete local enrollment repair and physical admission; native kit saving/readback/reimport, public-envelope materialization and generated User recovery UI are connected. Component checks do not establish production backup readiness.
- [x] Materialize/read back immutable public wrapped-root envelopes before registration and V5 restore; retain uncertain creates without overwrite and reject changed/dropped registrations across history.
- [x] Implement/test account-independent User → Recovery UI and portable choose-while-locked/fresh-unlock/save/reimport/register/cleanup workflow. Generated-only native key-file saving is connected; Key/Check/Backup are connected for generated data; Restore is connected below; physical/production admission remains gated. No secret text is rendered. See [workflow evidence](recovery-workflow.md).
- [x] Implement actual Java kit-file owner with empty/non-truncating destination, independent same-file readback, synchronous owned-buffer wiping and joined/retained failed-close ownership;9 host groups pass. Android adapter is connected below; physical provider/authentication admission remains pending.
- [x] Connect debug Android kit-file MethodChannel/Dart adapter with chooser-before-secret, fresh root/store binding, independent readback, late callback/cancellation joins and failed-close retention. Generated-only User → Recovery → Key is wired;17 transport cases,16 actual compiled-handler host cases and app135 pass. No phone validation/production admission.
- [x] Retain authenticated selected outer wrappers during standalone restore even without V5 registration; independently verify before publication and do not invent timestamps/registration. Failure/revocation/source-preservation cases pass VM/Chrome.
- [x] Implement private-session saved-key verification against authenticated current registry, exact stored wrapper and recovered-root head proof, with no writes/document plaintext/root getter; wrong secret/vault/stale head/wrapper corruption/lock cases pass VM/Chrome.
- [x] Connect generated-only read-only key source and owned User → Recovery → Check: choose locked/fresh unlock, one bounded mutable read, synchronous clearing, joined cleanup and retry retention.22 portable cases,22 Flutter client cases,10 recovery widgets and24 actual compiled-handler host groups pass; physical admission remains open.
- [x] Implement separate external ciphertext handoff/readback state machine without weakening private immutable-publication contract; retain source/failed cleanup and preserve uncertain verified-file state.16 VM/Chrome cases pass.
- [x] Implement native new-empty external-file and private published-source owners, bounded IO/no deletion and retained leases/unknown closes;14 real-host-file groups and Android compile pass. Native channels and generated Backup UI are connected below; physical validation remains open. See [handoff](archive-handoff.md).
- [x] Extract shared trusted local-document capability; register gated native external-target/private-source channel with root/pause/destroy joins, one-use publication continuation and uncertain acquisition retention.25 Flutter client cases,17 composed native handoff/24 recovery/10 private-publication host groups and app168 pass. Backup UI/orchestration is connected below; physical admission remains open. See [ABI](archive-handoff-channel.md).
- [x] Connect owned choose-while-locked/fresh-unlock/prove-key/private-export/external-readback workflow and generated-only Backup UI.30 focused VM/Chrome and14 recovery-widget cases pass; failed cleanup retains exact owners and never rewrites. See [workflow](user-backup-workflow.md).
- [x] Implement single-pass restore prefix/shared header parser and read-only native input helper;17 portable input/key-lifetime and16 actual Java host groups pass. Header hints never authorize publication.
- [x] Implement owned account-independent choose/key/archive/new-enrollment restore coordinator;23 focused VM cases pass, including original-root removal and corrupt/uncertain/cancelled destinations. Native selection/generated UI are connected below. See [restore foundation](restore-workflow.md).
- [x] Implement/register gated native read-only key/archive pair and foreground epoch broker;16 actual compiled host groups pass. Start every invalidation group before joining/store release; native join9 groups/100 races pass. See [ABI](restore-input-channel.md). Dart pair client now passes32 transport cases/full app204; Generated UI is connected below; physical/production admission remains open.
- [x] Connect generated-only owned Restore/new-device UI, actual fresh-port authentication focus, exact enrollment discovery and explicit Open of a verified separate wallet. App214, recovery21/parent8/entry2, crypto379VM/360Chrome pass; physical/production admission remains open. See [evidence](evidence/2026-11-11-restore-ui.md).
- [x] Implement native key-independent read-only local enrollment/ciphertext source15 host groups and portable authenticated key-loss repair24 VM/Chrome cases. Full crypto417VM/398Chrome/app214 and Android compile pass; no native channel/UI/physical admission implied. See [authority](local-repair.md).
- [x] Register gated native local-repair broker and implement Dart read-only source client:17 compiled host groups/20 transport cases/full app234 PASS; admission remains false. See [ABI](local-repair-channel.md).
- [x] Add owned local-repair archive input and synchronous prepare/key-consumed hooks to reuse the existing restore coordinator; join source release before EOF/publication/final root cancellation.14 new input cases/27 repair/full crypto434VM/415Chrome/app234 PASS. See [evidence](local-repair-owned-input.md).
- [x] Connect generated account-independent Recover UI/native debug gate with genuine key-only selection, exact local source, actual new-root OS auth focus, preserved originals and explicit separate-wallet Open. Recover8/recovery21/entry3, key client36/native20/source17, full crypto437VM/418Chrome/app247 PASS. Legacy history requests storage update; physical/production admission remains open. See [evidence](evidence/2026-11-11-local-recover-ui.md).
- [x] Preflight authenticated retained-history budgets before new import/metadata/recovery-registration commits; refuse at128 snapshots before input/staging, with originals unchanged.14 guard cases, full crypto393VM/374Chrome/app214 pass. See [evidence](evidence/2026-11-11-history-budget.md).
- [x] Implement bounded all-object byte-preservation copier27 VM/Chrome and native pinned inventory/reader21 host groups. Unknown/empty canonical objects retained; unsupported artifacts refuse intact. No publication/complete-backup/migration admission. [Authority](preservation-copy.md).
- [x] Add fresh headless native preservation target23 and composed actual-host copy/readback12 across unchanged schemas1–5 plus IO/process-exit/corruption; no head/enrollment publication. Full524VM PASS; prior493Chrome/app247 unchanged. [Authority](preservation-target.md).
- [x] Trace and type unsupported-format refusal through native discovery/headers, root adapter, parser, controller and UI; preserve bytes/no key recreation/no empty/stale-wallet fallback.14 new core/race cases/native20/full538VM/507Chrome/app253 PASS. [Authority](storage-compatibility.md).
- [x] Retain cleanup-only failed-opening owners, late controller handoff and explicit retry; adapt the direct developer probe too.14 faults/two widgets/full552VM/521Chrome/app255 PASS. [Authority](opening-cleanup-ownership.md).
- [ ] Finish explicit migration/adoption and supported upgrade/downgrade/crash/space/restart matrix.
- [ ] Add bounded preservation migration/compaction without erasing old history. Current128-snapshot export bound is separate from128-document capacity.
- [x] Add bounded per-walk retained payload proof reuse with exact key/context/length/digest equivalence and no plaintext/publication authority;22 new cases/full459VM/440Chrome/app247 PASS. [Authority](retained-payload-verification.md).
- [x] Guard retained payload/catalog aggregate and entry capacity before import publication; wrapper/framing have separate transport bounds. Fifteen boundary cases/full crypto474VM/455Chrome/app247 PASS; preserve originals/staging. [Authority](aggregate-mutation-budget.md).
- [x] Retain/retry failed outer-session child/root cleanup, reject overlap/late reuse and preserve uncertain-envelope kit reconciliation. Eleven fault cases/full485VM/466Chrome/app247 PASS. [Authority](session-cleanup-ownership.md).
- [ ] Continue scalable indexing and long-duration retained export/device benchmarks beyond component read-count gains.
- [ ] Admit durable export destination/readback, kit/recovery UI, native enrollment repair and legacy-history reconciliation before enabling user backup. Active-snapshot or partial archives must never be labelled complete.
- [x] Connect typed intake metadata, searchable supported types, optional name and owner rules to encrypted generated imports; refuse stale reviewed heads before reading input.
- [x] Implement/test owned Select/Capture coordination, fresh unlock on return, delayed source ownership and joined/retryable cleanup; connect the Android candidate behind both UI/native admission gates.
- [x] Add portable bounded PDF/JPEG/PNG header preflight shared by Select/Capture, exact byte replay and unsupported-input guidance. Twelve core and11 intake cases pass VM/Chrome; widget rejection preserves the committed head. Header recognition is not full format validation or real-source admission. [Evidence](emulator-capture-intake.md).
- [x] Implement exact reviewed-file Re-upload through backend/session/controller/intake and gated UI, preserving document identity, links, entry date, other files and retained originals. Ten backend,18 intake,17 controller and six intake-widget cases; full573VM/542Chrome/app258 PASS. Actual source/device admission remains open. [Evidence](document-replacement.md).
- [x] Implement a bounded two-pass replay primitive with full first authentication, exact-frame fingerprints, protected owned key/revocation and cleanup-only failure retention. Nineteen cases/full crypto592VM/561Chrome/app258 PASS; no catalog/destination/UI export authorization. [Evidence](verified-stream-replay.md).
- [x] Bind one-use replay to exact authenticated catalog/document/asset/digest and current-action check; retain failed key cleanup before asynchronous handoff and reject overlap. Fourteen new cases/focused25VM/Chrome pass. Destination/UI authorization remains open. [Evidence](catalog-bound-replay.md).
- [x] Retain failed detached source owners/process-wide pre-allocation intake slot, joined worker/capture cleanup and exact retry. Host ownership/concurrent100 and actual same-process emulator filesystem fault/blocked/retry PASS; real provider/opened-descriptor/allocator/physical admission still open. [Evidence](detached-source-cleanup.md).
- [x] Build a purpose-specific plaintext new-empty destination helper with exact verified length, independent structural readback, buffer clearing and retained uncertain closes.21 real-host-file cases pass; native channel/content-digest/UI remain pending. [Evidence](plaintext-document-target.md).
- [x] Implement owned original-file copy/content-readback, catalog-source composition, plaintext/digest clearing, exact failed-close/hash ownership and blocked-interrupt retry.62 focusedVM/Chrome cases and clean analysis pass. [Evidence](original-document-copy.md).
- [x] Retain reader cleanup before native open acknowledgement, freeze deferred selections and block replacement IO after failed close. Five new/14 total channel tests and clean app analysis pass. Independent native reader cancellation remains open. [Evidence](android-catalog-bridge.md).
- [x] Bind original-copy preparation/current-head/action to enrolled session/controller, retain key/store/target cleanup, block overlap and preserve late output uncertainty.17 new cases/43 focusedVM/Chrome and21 related widgets pass. [Evidence](original-document-copy.md).
- [x] Implement owned original Download journey and gated UI: plaintext consent, locked picker/foreground transition, fresh unlock, current revision, relock, exact late target cleanup and retained home/route ownership.20VM/Chrome and eight new widgets pass. [Evidence](original-download-workflow.md).
- [x] Implement default-off Android original-target protocol/native candidate: registered owner before picker, fresh presence, bounded exact IO/readback, retained cancellation/close/detached ownership.18 protocol +24 related checks,296 full app regressions and bounded native helper proof pass; runtime/provider admission stays open. [Authority](android-original-target.md).
- [x] Compose Android original Download services with exact enrollment/store rechecks, retained target ownership/cancellation and default-off launcher wiring. Eight composition cases plus a full UI-to-concrete-channel simulated copy pass (35 focused regressions). [Authority](original-download-workflow.md).
- [x] Clear decoded native append input on every dispatch outcome and exercise the actual compiled original bridge/capability with generated host files:20 ordinary cases plus one intentionally retained failed-close owner in a separate JVM. Both Android targets compile; genuine provider/authentication admission stays open. [Case table](android-original-target.md).
- [ ] Admit native original-file chooser/channel, MIME/filename behavior and actual hardware/provider/lifecycle checks. Launchers still disable Download; Share needs its own limited grant.
- [x] Implement bounded Share lease/read-only proxy candidate:21 policy/16 SDK callback host groups, four actual Android buffer/proxy groups/185 assertions and13 runner guards pass. Clock/metadata reentrancy and independent-position test gaps fixed. [Authority/evidence](original-share-lease.md).
- [ ] Connect a dedicated nonexported Share provider/process with private control IPC, strict URI/mode/read-grant checks, generic metadata, slow recipients and retained cleanup/death.
- [x] Add private same-UID Binder transport and nonblocking lease revocation.22 policy/16 callback host groups and five actual Android component groups/285 assertions pass; the fifth group validates local Parcel codec/working-array ownership, not foreign-UID/provider/backend authorization. [Evidence](original-share-lease.md).
- [ ] Wire portable Share consent/fresh-auth/preparation/verification/vault-lock/handoff UI; validate providers/recipients and phone behavior before enabling it.
- [x] Implement optional encrypted source facts/custom document type codec and import/session/controller/list/intake propagation, preserve on metadata edits/re-upload/host restore, and expose explicit custom-type creation/reuse/search. Catalog6 retains base1–5; production migration and actual MIME-source/export admission remain open. [Authority](document-file-metadata.md).
- [ ] Admit actual picker/camera/security behavior after physical validation; physical/source MIME validation and safe export naming remain open. Re-upload is implemented behind the intake gate; no real intake is enabled by component checks.
- [ ] Complete configured real-provider adapters and session restoration; owned public configuration requested, secrets must not enter this repo.
- [x] Implement portable managed-session restore/invalidation/joined logout and an official Android Google SDK candidate, default off without config/admission; preserve encrypted profile/family/docs on failed/retried logout. Domain/app tests pass.
- [ ] Supply owned public OAuth config and admit real SDK chooser/revocation/storage/network/branding, durable logout marker and Apple/native/browser adapters. User registrations are not set up; no live login is enabled.
- [ ] Deliver scalable encrypted persistent/paged indexing, migration matrix and remaining preservation cases.
- [ ] Run physical-device validation only after the offline implementation/checks, as requested. No phone calls or setting changes during this continuation.


## Android emulator E2E — authorized 11 November

- [x] Reuse installed SDK/image read-only; create isolated DocSafe Android35/Pixel6a AVD under .local, port5580, verify AVD name/QEMU/API and install generated candidate. Tripmate emulator/phone untouched.
- [x] Launch and inspect generated fresh-device entry on exact emulator-5580; no existing data reset.
- [x] Actual emulator fresh-entry/unsupported-namespace refusal/original-marker preservation/known-fixture cleanup and restored-entry E2E PASS. Exact emulator-5580 only; no auth/upload/device admission.
- [x] Observe isolated emulator protected-root enrollment refusal: hardwareAuth=false, KEY_SETUP_FAILED_GeneralSecurityException, FAIL_ENROLLMENT. Hardware policy remains strict; this does not pass enrollment or authenticate a wallet. Generated emulator credential remains private; no reset or cleanup of uncertain enrollment state.
- [x] Fix actual virtual-camera FD-bearing Activity-result crash with joined one-use ticket/descriptor broker, fail-close retention/revocation and camera-readiness UI. Actual capture/cancel/denied-permission return, native source reader and isolated PNG/JPEG/PDF rendering pass; original camera permission restored. Component checks only; no hardware wallet/real-intake admission. [Evidence](emulator-capture-intake.md).
- [ ] Exercise generated uploads, virtual camera, private View, sharing/download, trips/profile/search/sort and background/restart/permission/cancellation on isolated emulator. Keep unavailable/unimplemented cases open; no fake production/hardware/provider pass.
- [ ] Use the user’s phone only when physical upload/camera/share/download/auth validation is ready; notify them to connect then.


## Shared UI review and layout — 11 November

- [x] Add explicit debug-only, fictional RAM review entry using shared enrolled screens; persistent notice, sample Select/Capture/accounts/View/Download; refresh resets all review data.
- [x] Move trip Edit/Delete beside title; bound long names with full-name tooltip/accessibility, compact local dates with exact-time tooltips.
- [x] Replace full-width account actions with adjacent square cards, bounded page width and accessible wrapping.
- [x] Restore explicit family filter beside search, visible selection/clear, exact stable-member ownership and combined dynamic search/sort; handle empty results with trips present.
- [x] Keep normal and Android developer entries isolated from sample adapters; preflight sample image dimensions before decode.
- [ ] Continue all-screen interaction/accessibility review and native original-target implementation. A fictional web flow is not native or production acceptance.
- [ ] Run Amith S01–S10/P01–P25 end-to-end when their workflows/capacity prerequisites are available; retain unsupported outcomes and resource budgets. Include mixed-size/restart/disk-full/cancellation and sustained memory/latency measurements.


## Native generated destination runtime — 12 November

- [x] Independently review pending-picker/result and terminal queue ownership; correct two P2s before runtime.
- [x] Verify actual local system-provider new file/readback131079 bytes, nonempty refusal, synthetic scope refusal and generated cleanup; cancellation leaves no file. Initial wrong delete API failure retained/corrected; bounded independent live/evidence observation PASS.
- [x] Preserve unique per-attempt evidence, block uncertain reruns, retain private generated credential and restore owned emulator settings; five host helper regressions PASS. Emulator stopped/no heavy overlap.
- [ ] Admit actual original bridge fresh hardware presence, opened-provider/blocked-IO/recreation/engine-process/large-file combinations and user naming/MIME; no real export enabled.
- [x] Research and record generated-only persistent index candidate/portable contract direction; no dependency or authoritative migration admitted. [Decision](persistent-index-projection.md).

## Reviewed original-file suggestions — 12 November

- [x] Derive immutable safe filename/type suggestions synchronously from exact action/head/document/payload before confirmation/locking; bound Unicode, strip paths/controls and neutralize conflicting/unsupported suffixes. Independently reviewed with no confirmed P1/P2; domain108, journey21VM/Chrome, hints25Chrome, focused32/full297Flutter, native token8/hint4 groups and ARM64 build pass. [Authority](android-original-target.md).
- [ ] Validate hint-bearing native bridge/provider/fresh-auth/lifecycle on actual destinations before enabling user Download. Current intake MIME remains conservative; real intake, Share and hardware admission remain open.

## Source type and portable query integration — 12 November

- [x] Freeze optional PDF/JPEG/PNG source hints before review, persist matching hints encrypted, reject header conflicts before publication/re-upload and retain unknown-source compatibility. Native metadata uses the existing cancellable query; two independent review findings corrected/re-reviewed. [Authority](document-file-metadata.md).
- [x] Extract immutable portable query contract with literal normalized substrings and existing bounded reference-index pagination/cursor semantics.111 domain tests pass VM/Chrome; no persistent database or capacity admission. [Candidate decision](persistent-index-projection.md).
- [x] Integrate source-type/query changes: crypto702VM (9 opt-in skipped), focused26VM/Chrome, focused24/full298Flutter, all three analyzers and generated/normal ARM64 builds pass. Independent reviewer observed logs/hashes/copied launcher manifests, not test replay/device acceptance.
- [ ] Complete native source MIME-projection/provider cancellation compatibility and original bridge fresh-auth/runtime admission before enabling real intake or Download; Share remains separate.

## Encrypted-index source feasibility and broader review — 12 November

- [x] Pin/check Community SQLCipher source and prove an isolated CommonCrypto host raw-key/encrypted reopen/wrong-key/tamper/integrity/strict-close path; independent six-group host replay passes. Compile iOS arm64 object with Xcode15.4; no iOS link/runtime/app claim. [Scope](evidence/2026-11-12-source-media-index-review.md).
- [x] Fix the new runner's resource-lease lifetime before compilation; exact lease inheritance and joined termination/timeout pass five independently executed disposable-process tests.
- [x] Complete broader cross-layer delta self-review20:01UTC with921-path frozen inventory,73 delta paths and four user references preserved; not exhaustive independent audit. Next review23:01UTC during active work.
- [ ] Audit pinned Android artifact/transitive licenses/ABI/alignment and resolve raw-key JNI-copy ownership before generated-only encrypted projection; authoritative paging/history/adoption and full application scale remain open.
- [x] Inspect pinned Android AAR/POM/module/four-ABI ELF alignment and run the standalone public-fixture native reference on an owned API35 ARM64 emulator: six groups pass, exact namespace removed/synced, awake restored and emulator joined. Independent CommonCrypto reader verifies Android output/wrong-key/tamper in three groups. This does not admit app/JNI/16KiB-device/temp-spill or real keys. [Evidence](evidence/2026-11-12-android-sqlcipher-reference.md).
- [x] Add bounded canonical projection-v1 person/document logical records, explicit type tokens and exact native/browser timestamp limits.137 domain VM/Chrome and26 focused metadata/intake VM/Chrome checks pass; core/crypto/app analyzers clean. Preserve supported Unicode custom types/family names and suppress plaintext decoder snippets; authenticated catalog bytes unchanged. No database/source-head/capacity admission.
- [ ] Build/review owned native entropy/key/connection boundary: exclude LTC clock-based entropy fallback, use verified fail-closed libsodium, test fault paths and retained cleanup. Then implement generated-only private worker lifecycle and source-bound paged projection.
- [x] Prove the C-only generated source route with fallback source excluded, pinned libsodium entropy, hidden SQLite/LTC exports and no vendor Java/C++ wrapper. Nine stub contracts,17 mock guards (independent replay), six actual emulator SQL groups and two actual combined OS-source-denial phases pass. Cleanup/awake restoration and emulator join complete. This does not close JNI/worker, all entropy classes, SQL-publication-under-fault, notices/reproduction or production gates. [Evidence](evidence/2026-11-12-owned-index-source.md).

- [x] Implement/test a separate generated same-UID Binder worker simulation: three actual API35 groups/56 assertions, bounded queues, owner-before-death registration, explicit revocation, joined/idempotent close, late output refusal, pending replacement refusal and client/worker death. Eleven mock guards independently replayed. Exact package/process cleanup, awake restoration and emulator join pass. Not keyed JNI/SQLite, production UI lifecycle or forced-recreation acceptance. [Evidence](evidence/2026-11-12-index-worker-binder.md).
- [x] Extract the actual shared metadata helper and add source-owned cursor/query cleanup. Ten host policy groups and four actual API35 provider groups/138 assertions pass, including projection rejection, honored/ignored cancellation, late cursor cleanup and replacement refusal. Independent saved-evidence QA/twelve mock guards pass. Both Android debug targets compile and18 focused source/intake widgets pass; full bridge epoch/Activity, cursor-close faults and real-provider/physical intake remain separate. [Contract/evidence](source-metadata-query.md).


## Current priority — user direction, 12 November

- [x] Add explicit Skip login with local encrypted profile/family access, separate from provider identity and vault unlock. Live OAuth still requires owned configuration.
- [x] Unify wallet/trip search, visible family/type/sort menus, clear/reset, narrow-screen reflow and explicit keyboard focus. Avoid repeated trip result sorting during one build.
- [x] Integrate portable session index into actual wallet controller; refresh on authenticated listing changes and clear synchronously on lock. Search includes standard/custom type labels.
- [x] Verify new encrypted-wallet creation UI success, exact cleanup retry and authentication/background lifecycle; core 12 cases and VM/browser portability pass.
- [x] Complete full regression (321 Flutter / 716 crypto / 60 focused browser crypto), 100k metadata measurement, 500-cycle and 15-minute encrypted-session stress, plus supported Amith host workloads. P18/P19 remain unsupported; no full app/device acceptance inferred.
- [x] Rebuild the shared localhost UI and inspect rendered phone/desktop layouts; HTTP 200/no-store verified. Browser-control host unavailable; inspection used actual shared-widget renders, not a live browser walkthrough.
- [ ] Finish persistent encrypted paging/history adoption and preservation/migrations before increasing catalog guards or claiming high-capacity app acceptance.
- [ ] Configure/test real Google/Apple using owned registrations (not set up), finish real provider/phone intake/exports, then full app stress/soak/device acceptance. No recurring security-review schedule.


## Additional UX corrections — 12 November

- [x] Show only existing saved document/custom types in folder filters (scope includes family selection); keep the new-document type chooser able to add new types.
- [x] Implement two-minute idle metadata/form grace and pass Flutter lifecycle/native deadline checks plus Android compilation; physical validation remains pending. Preserve drafts on brief app switches, deny background IO, revoke private View, active work, screen-off, manual lock/logout and expiry. Preserve exact failed cleanup.
- [x] Bottom fingerprint unlock action; native OS retains real biometric prompt/sensor control.
- [x] Trip Edit/Delete right aligned; document name/action groups centered, including narrow/large-text layouts.
- [x] Add plain Mermaid upload/encryption/storage/decryption/download workflow to README; explicitly distinguish encrypted vault copies from decrypted exports/source originals.
- [x] Rebuild preview; pass new full lifecycle/UX regressions and native 14-case deadline proof after the 15-minute core soak. Earlier strict-policy evidence was not reused as new-policy acceptance.
- [x] Add real encrypted document-name Edit; preserve file IDs/bytes, ownership, type, dates and trip links, reject stale heads, and refresh indexed lookup.
- [x] Finish labelled pilot/normal APK artifacts; copied launchers, BuildConfig and actual compiled intake gates match expectations, with normal output restored.
- [ ] Perform S24/Pixel validation of grace, device lock, View, real picker/camera and export/recovery when available.


## Current responsive UI follow-up — 12 November

- [x] Centered 3×2 square document action cards; compact family controls on the same row/right; centered wallet/trip filters; trip Document in the same filter row, Edit/Delete at top right.
- [x] Universal document/family/trip search; trip wallet-link and Select/Capture flows; nested Traveller IDs/member management.
- [x] Quiet bottom timestamps, keyboard-free type dropdown with explicit search, distinct ID icons, native wallet NoTitleBar theme. Documents show their actual Created date; a new Updated field still needs a versioned schema extension.
- [x] Recheck brief app-switch grace against View/device-lock/active-IO boundaries in relevant regressions; short new/saved-trip switches pass on S24. Complete physical matrix remains open.
- [x] Full 327 Flutter / 716 crypto checks, responsive rendered inspection, 500-session-cycle stress, 10k metadata benchmark and seven supported Amith host workloads. P18/P19 are explicitly skipped; full product/device acceptance remains open.
- [x] Refresh localhost and replace the delivered APK with the tested build. Final tested APK including the 200%-text correction installed on S24; matching APK copied to Downloads. Installed/local/Downloads SHA256 all verified.
- [x] Foreground plain-language safety diagram and add source-traced technical key/chunk/storage/upload/decryption/recovery diagrams in README.
- [ ] Validate final text fix and the complete lifecycle/provider/export matrix on physical devices when available; keep current capacity guards until persistent paging/migrations are admitted.

### Latest requested slice — 12 November (source and subsequently authorized phone testing)

- [x] Entry biometric retained; workflow locks, repeated authentication and timeout locks disabled consistently in Dart/native paths; Lock control removed.
- [x] Native Download and Android Share chooser wired to verified original-copy flow, scoped URI access and bounded cleanup.
- [x] Document name and member tags edited in one encrypted catalog publication with identity ownership constraints.
- [x] Mixed trip/document date ordering; universal search and Trips/Documents/Members scope controls.
- [x] Local profile defaults to full name; family shown after save; clear member guidance; removed birth/address inputs.
- [x] Select/Capture encrypted portraits and consistent small-face/name selectors; first Unicode initial in app colors when photo is absent/unreadable (source implemented; baseline and targeted portrait tests passed).
- [x] Custom Folders with name/member tags/document links, without Traveller IDs.
- [x] Quiet empty traveller IDs and contextual ID explanation including driving licence.
- [x] Baseline logic/widget/native compile checks and README diagrams; initial slice APK installed and generated-file exports tested. Final follow-up build pending.

Latest follow-ups complete: first-use profile until a saved name, Members scope distinct from User, single family caption/initial fallback, no Everyone on home, icon-only Sort/Trips/Documents/Members one row, no member means all documents, aligned trip heading/Edit/Delete, borderless traveller expansion, adjacent info, gold names and + Document. Final342appPASS/1SKIP, analyzer clean, responsive captures inspected390/411/1280, web/APK builds pass. Shared core140/crypto716PASS on unchanged code. Earlier fixture failures retained in logs.

- [x] Final combined regression, responsive inspection and web refresh.
- [x] Replace local/public APK, install on S24 and copy to Downloads; installed/local/Downloads SHA2562dad3142faa1aa2108647d61fc80044195625ff7bea952617c4568b572e4e20c match. No app data clear; wake setting restored0.
- [x] Generated PNG Select/save/reopen, native Download/source hash equality, Share app chooser observed and cancelled without sending.
- [ ] User review of final installed layout; first-run setup on physical device, recipient read-through, real camera and remaining provider/recovery matrix. Independent production QA remains open.

## Workflow corrections and comprehensive validation — 13 November

Acceptance and finite control inventory: [workflow validation](workflow-validation-2026-11-13.md). Root-authored checks; no independent QA claim.

- [x] Smaller 36dp trip portraits; gold captions and compact ID selection. New trip attachment choices omit known member master IDs; older explicit links remain preserved.
- [x] Family creation stages optional Select/Capture photo before Save; cancel/invalid/oversized inputs create no hidden record. Portrait-only member removal preserves other documents.
- [x] Separate profile/family/preferences; debounced full-name autosave, first-use Continue after persistence, Back flush, failed/uncertain-save reconciliation and whitespace/no-op preservation.
- [x] Immediate encrypted portrait display without extra unlock; same logical portrait replaced and previous cached bytes retired; internal/legacy portrait records hidden from document lists/types/pickers.
- [x] Reproduce/fix slow portrait-read trip intake race and custom internal-type visibility defect; RED/GREEN tests retained.
- [x] Wallet means existing DocSafe documents; Select/Capture means native intake. New/saved trip import/link/reopen/cancel tested; optional VISA skip/existing/new/abandoned draft preserves original.
- [x] Explicit tappable lock icon and caption; consistent Save icon. Initial entry authentication retained, requested relaxed workflow policy unchanged.
- [x] Full app regression, 140 core/721 crypto checks, responsive captures and web/APK builds. Extra workflow/negative tests and current-source hashes recorded in validation report.
- [x] Current UI stress, 500-cycle encrypted session stress, seven supported Amith host cases, 10k five/ten-year metadata measurement with correctness oracles and declared budgets.
- [x] Four ciphertext-only attack tests and 14 ordinary separate-app checks; generated native source/view and camera capture/cancel/denial. Disposable emulator/probe/canaries cleaned up and process joined.
- [x] Final local APK 4f15d57a… replaces prior public artifact; current localhost rebuilt/staged/HTTP 200. Native evidence matched against 22 unchanged final APK entries.
- [ ] Install this APK and copy to phone Downloads — explicitly deferred by the user until later. Preserve existing wallet; genuine entry prompt requires user.
- [ ] Physical photo-provider/camera/trip/export matrix, authorized recipient read-through and grant-bearing traversal; current native evidence is component/emulator only.
- [ ] Full high-capacity P01–P25 app/device acceptance and production persistence/migrations; prototype 128-record/history guard remains. OAuth registrations/iOS/browser vault/translations and independent release gates remain open.


## 13 November — latest mobile UX and physical validation

- [x] Bold gold bottom-right Add menu with Document/Trip symbols/captions; home scope order Trips/Documents/Members/Sort; quieter profile and clear filled lock action.
- [x] First-use keyboard and metadata-dropdown Back fixes, responsive menu geometry/dismissal/stale-action regressions.
- [x] Optional persisted document Updated timestamp/catalogV7; old-wire reads, refusal-only downgrade preservation, backup/restore/native-copy tests and architecture advice.
- [x] Distinct generated-only debug test UID; six actual Gradle positive/refusal checks; normal authentication remains enabled.
- [x] Real normal S24 generated Select/Save/View/Edit/Download hash equality/Share chooser, trip Wallet/device Select, delete cancel/confirm/link cleanup and family photo-before-Save.
- [x] Phone-found trip Save keyboard overlap and child-edit return-path defects reproduced/fixed;383 appPASS/2SKIP, analyzer/builds pass. Unchanged core140/crypto732/10SKIP evidence retained.
- [ ] Corrected-APK physical keyboard/return-path retests, recipient read-through, remaining provider/Capture/VISA/folder/recovery/phone performance matrix. See physical-workflows-2026-11-13.md; earlier deferred-device state above is historical.
- [ ] Full capacity/persistence/platform/OAuth/release gates above remain open; no exhaustive flawless/security acceptance.


## Active UX follow-up and next compliance milestone

- [x] Source: direct camera permission at camera entry; trash Remove; compact portrait/name row; private portrait enlargement; smaller+glyph/64dp target; brand refresh/reset without reauth.33targeted workflow/accountPASS.
- [x] Latest UX:388appPASS/2opt-inSKIP, clean analyzer,30renders; final normal APK camera4PASS on owned API35 AVD; matching signature, private manifest/auth flags and ARM64 alignment checked. Public APK atomically replaced with20104212… (~70MB). [UX evidence](ux-followup-2026-11-13.md).
- [ ] Install latest20104212 APK on phone when available; preceding installed eb5 remains historical. No new phone acceptance claimed.
- [x] Source-backed Android/GooglePlay/AppleAppStore/OWASP/mobile privacy/accessibility/export review saved: [17 prioritized gaps](../research/2026-11-13/store-compliance-gap-review.md). No certification/production approval inferred.
- [ ] Review decisions/close applicable COMP01–COMP17 release gates; independent final release assessment remains open.
- [ ] One-off user trip-Save lock: user retried successfully and deferred; no reproduction/cause/fix accepted.

## 15 November — phone handoff and new Preferences slice

- [x] Install verified20104212 normal APK without clearing data; matching Downloads copy; user genuine unlock;26 distinct generated-only phone checks passed. Screen setting restored and external fixtures removed before disconnect.
- [ ] P27 final post-delete Add action visibility: home/file-removal observed but FAB missing in saved hierarchy. Reproduce route/focus/inset conditions on host before claiming a cause/fix; phone disconnected.
- [x] Localization foundation: SDK flutter_localizations/intl resolved offline;264 English ARB entries; app-scoped locale host;87 static interface Text wrappers; action caption/tooltips isolated from saved content. Analyzer clean;4 focused privacy/SDK/fallback tests PASS and8 existing profile checks PASS. One missing-test-path run failed setup, corrected. This does not mean complete translation.
- [ ] Complete nine catalogs, dynamic/native/enum/error/date strings; searchable persisted language popup; UrduRTL, font/large-text/render/focus coverage; no translating user data.
- [x] Source: collapsible Preferences with app settings, backup status/frequency, storage/file sizes/default sort; focused tests pass. Integrated persistence/layout and native runtime acceptance remain open.
- [x] Source: local bell/reminder centre, first-reminder contextual Android permission, private phone-notification switch/OS status under Preferences; generic next-due scheduler compiles,20native calendar checks pass. Actual notification delivery/permission/reboot runtime acceptance still pending.
- [x] Source: eligible-only manual expiry editor/advance/repeat/disable/remove; replacement source confirmation and atomic deletion cleanup. Focused persistence/UI checks pass. Local OCR later opt-in/confirm; no remote parsing or calendar/Reminders entries.
- [ ] New portable preferences/reminder metadata compatibility and migration/no-loss tests; final full regression and resource-guarded native build/emulator checks. Current installed APK predates all this new scope.

### Current reminder CRUD validation

- [x] Shared optional Add/Edit/details reminder controls; insurance/vehicleRC renewal wording; real document/payload IDs bound in atomic import/edit publication.
- [x] Ten distinct simulated users exercise creation, optional/unsupported dates, Cancel, Edit owners/name, removal, background draft and notification denial; final full424appPASS includes stress and30renders.
- [x] Core162PASS; crypto740unique passing cases including corrected native-wrapper retest,10opt-ins deferred; report retains initialfailed fullrun.
- [x] Fix type-menu caret scrolling and large-text card overflow; verified backup receipt/restore head assertions;0.5pt icon-caption reduction without touch/icon-size changes.
- [x] Latest localhostCRUD/styles rebuild staged andHTTP200 confirmed; current phone/publicAPK unchanged.
- [ ] Complete nine-language catalogs/full UI coverage, native notification delivery/reboot/denial runtime and integrated Preferences edge cases. Production-scaleP01–P25/phone/platform gates remain open.


### Phone-independent continuation and language drafts

- [x] Six isolated S24 reminder cases: fresh setup, generated Select/type, first-Save permission timing, denial preserving save, reminder bell and Preferences grant/status. [Native evidence](native-reminders-2026-11-15.md).
- [ ] Next phone connection: restore original USB stay-awake0 and remove only verified owned test fixtures/test app after checking no subsequent user data. Regular app unchanged; phone unavailable.
- [x] Offline fonts/licenses for all nine scripts; inspected body/caption rendering, including Assamese and Urdu. Font assets3.92MiB; actual APK delta unmeasured.
- [x] Explicit locale admission gate; translated action/date/form/search labels preserve saved labels/custom types. English remains the only enabled language.
- [x] Hindi/Malayalam drafts395/395 entries each;11 generator/validator checks pass. Catalog structure does not prove complete interface/language quality.
- [x] Generate/analyze/test six typed messages and corrected trip suite:51PASS. Later built-in type/search/locale-switch/validation checks:57PASS; original bad-path/analyzer failures retained.
- [ ] Complete six other translated catalogs and remaining dynamic/native/type/error/search coverage, then full locale/layout/persistence acceptance before enabling. [Language evidence](localization-2026-11-15.md).

- [x] Built-in type captions localize without translating custom names; trip/picker searches accept localized/English labels. Selected type updates on locale change; unfinished user input remains. Eight validation/viewer messages and real Malayalam validation checked.
- [x] Full current443appPASS, clean analyzer,11Python checks,30renders and web/staging/localhostHTTP200PASS. Host500-searchp95=9.303ms, peak583.3MiB; representative document/trip/script renders inspected. No device/full-capacity or complete language acceptance inferred.


### Indexed-home language search — implementation pending checks

- [x] Source: bounded immutable public type aliases in portable records; session-only controller label configuration; after-frame locale binding; custom saved type text unchanged.
- [x] Run portable index/controller checks and analyzer: `python3 tools/resource_job.py -- python3 tools/check_localization.py --search`. Portable index/controller and analyzerPASS in115201; broader UI batch69PASS/2 stale profile expectations updated. Full integrated gate still pending. Earlier443PASS/web preview remains scoped to554c957.
- [x] Aliases pass full core/crypto/home UI integration;449 app tests/stress/36renders and web/staging/localhostHTTP200PASS in124951. No other project stopped or guard weakened. [Details](localized-home-search-2026-11-15.md).


### Trip dates, Tasks and contextual reminders — active slice

- [x] Product/engineering/UX/UI assessment and PLAN01–PLAN11 acceptance/impact map: [planning report](trip-planning-2026-11-15.md). No independent-review claim.
- [x] Source: optional calendar dates/start reminder, trip task CRUD/completion/reminders,60% expandable sheet, member removal, first-name profile captions, Recovery under Preferences and Back from cloud to profile.
- [x] Source: contextual reminders for travel/Property/Custom; atomic namespaced reminder projection and deletion/completion coverage. Old formats remain unchanged without new data; new semantics use catalogV9/registryV3.
- [x] Full168core/749cryptoPASS (10opt-inSKIP); corrected102UI PASS/1stress opt-inSKIP followed by449appPASS with stress/36renders. Earlier failed receipts retained; link/data assertions preserved.
- [x] Planning backup/fresh-enrollment restore, reduced-motion/source, narrow/large-text/keyboard/revocation checks and full one-worker core/crypto/app stress/web gate pass. Native compilation/namespace fixture is still pending. Guarded command: `python3 tools/resource_job.py -- python3 tools/check_localization.py --planning --full --web`.
- [x] Generated423-message catalogs synchronized; inspected390/1280px task sheet and390px editor/trip renders. Latest localhost fictional reminders staged;HTTP200/no-store verified. Hindi/Malayalam remain disabled drafts.
- [ ] Final native notification delivery/permission/reboot/time-zone/phone workflow checks, only when phone is available. Cleanup from prior window first. No new APK requested.


### Shared UI consistency and range calendar — WIP afterc515342

- [x] Source: date clear beside dates; shared one-row reminder switch/timing across trip/document/task forms, Off disables timing and recurrence. Shared14body/search,12metadata,16sections,20dialog/appbar,24content-title hierarchy; preserve tiny captions/brand/scaling.
- [x] Source: latest user refinement replaces endpoint calendars with one start→end/highlighted-range calendar; optional whole range/Cancel/clear preserve other trip data.
- [ ] Corrected focused checks, range-calendar click/cancel/revoke/large-text tests and39responsive captures; full UI regression for shared theme, then preview refresh. First run63PASS/5selectorFAIL predates latest range source; corrections/new range areNOT_RUN due memory guard.
- [ ] Android compile remains queued by user; no APK/phone changes. Current localhost is stillc515342. [Source changes and evidence](ui-consistency-2026-11-15.md).

- [x]19Nov component: complete streaming original/history proof and distinct append/restore publication;51VM/51Chrome root gate,10k originals within128 record keys. Independent gates in progress; no app capacity admission.
- [ ]Wire lazy single-leaf mutation/import/metadata and persistent native app search; native enrollment adoption and safe history compaction remain open.


### 19 November — bounded persistent-index integration

- [x] Portable strict wire/cookie codec and derived index-key lifecycle: VM and Chrome gates pass; no R0 transfer to index.
- [x] Optional background controller: complete-build/cookie admission,50-row paging, stale source/query rejection and source-first RAM fallback; VM/Chrome pass.
- [x] Android Dart channel adapter:45 Flutter tests pass; reviewed lost-callback timeout/retry retains exact ownership and preserves native failure statuses.
- [ ] Real Binder/native10k runtime gate: APK builds; startup harness diagnostic corrected, runtime pending. Do not claim Android admission from host mocks.
- [ ] Wire guarded app/native bridge after runtime gate, native selection/adoption, incremental append, physical compaction, recovery fault matrix and full app acceptance. Existing app128-record guard unchanged.
