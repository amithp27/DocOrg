# Four-workstream completion plan

User explicitly resumed these four workstreams on 17 November 2026. Root owns integration and is the sole application writer. Work proceeds through dependent, bounded increments; completing an increment does not mean application acceptance. No real documents, destructive device resets, cloud services or publication. Shared memory guard and serialized heavy jobs remain mandatory.

| Workstream | Completion criteria | Dependencies / evidence |
| --- | --- | --- |
| 1. Scalable storage | Persistent authenticated pages and disposable persistent indexing; history-preserving migration/compaction; ordinary import/edit/search beyond the 128-record prototype guard | AP1–AP5 in the paging contract. Legacy byte fixtures precede extraction. Actual generated records, fresh reopen, edit, unchanged unaffected pages/payloads, complete retained history and old-reader refusal required. |
| 2. Recovery resilience | Complete new-format backup/restore; isolated restore publication only after full verification; crash/interruption/low-space/uncertain outcome handling preserves valid copies | Workstream1 format/closure. Inject failures at publication/copy boundaries; source bytes and existing head must remain recoverable. Test password retries/cancellation and retained-history contents. |
| 3. Native validation | Remaining document/family/trip CRUD and file linking; safe camera permission/capture; notification arrival and locale persistence; task controls fixed or conclusively triaged | Exact tested APK, generated-only isolated app/emulator and named device. Do not treat host mocks as native evidence or genuine biometrics as automated. Preserve daily-use phone data/settings. |
| 4. Full acceptance | Applicable Amith S01–S10/P01–P25 and upgrade/downgrade/accessibility scenarios executed with correct per-case disposition | Integrated workstreams1–3. Define budgets before benchmarks; record workload, file sizes, device, cold/warm samples, correctness, latency, memory and storage. Unsupported/missing prerequisites are not PASS. |

## Ordered implementation checklist

- [x] A1. Capture fixed synthetic V1–V10 plaintext fixtures; extract shared private record codec without changing legacy bytes or limits.
- [x] A2. Typed bounded record/metadata pages; authenticated complete closure and actual129-record publication/reopen/edit fixture.
- [x] A3. Portable/host-native complete history/archive/restore format and preservation migration; failed/uncertain destinations retained, no source deletion. Application/native-channel adoption remainsA4.
- [ ] A4. Adopt storage in the wallet controller/native adapter; persistent paged query projection, rebuild/recovery and measurable scale behavior.
- [ ] B. Exercise recovery/low-space/process-death/upgrade/downgrade matrix against the integrated storage and archives.
- [ ] C. Finish task-control and remaining native journeys using safe generated data; validate language/notification persistence and arrival.
- [ ] D. Execute the full agreed stress/performance/security/accessibility matrix; resolve material defects and obtain independent acceptance gates.

Current committed basis: `52a1dd4` includes the README/key-flow documentation and earlier record extraction; the user-facing APK remains source `5adcf93`. This plan does not increase any active guard. A1 is complete; A2 validation is underway. Existing architecture handoff is in [authoritative paging](authoritative-paged-storage.md); actual results and source changes go in [project log](../project-log.md).

A1 evidence: `record-extraction-20261117T163021Z` — analyzer, ten frozen byte fixtures on VM/Chrome,834cryptoPASS/10opt-inSKIP and511appPASS/2intentionalSKIP. Read-only review found no confirmed equivalence/key-ownership finding in the two production files. Active limits remain unchanged. A2 is next.

A2 progress18November: source-bound complete snapshot/ancestry verification, path-copy rename and native coordinator publication/restart proof implemented. `paged-records-20261118T004038Z`: analyzerPASS,67VM/67ChromePASS,1native coordinator restartPASS. The129actual-file test exceeds64KiB aggregate record metadata; rename creates only leaf/branch/root and retains original objects. Review found and remediation resolved cross-store proof use and snapshot-close-during-read publication. Added whole-snapshot household/trip/recovery-link and append-only recovery-history checks; expanded full regression gate currently running. Application adoption and legacy guards unchanged.

A3 source checkpoint18November: grouped codec16VM/16ChromePASS; isolated restore and expanded fault tests await execution due shared memory guard pressurelevel2. [Evidence/resume](evidence/2026-11-18-paged-storage.md). No application adoption, legacy migration or full acceptance completion.

A3 core execution18November: grouped archive/isolated restore/mixed preservation migration55VM/55ChromePASS plus native source-preserving migration at normal/head_synced/head_renamedPASS. Independent QA reran11portable+1native cases with matching source identities. Native Android channel/enrollment adoption and persistent indexing are stillA4, not implied by host migration. Broad regression next, then repository integration.

A3 integration gate `paged-integration-20261118T150151Z`:896cryptoPASS/10existing opt-inSKIP,513appPASS/2intentionalSKIP; before/after source hash manifests identical. Independent scoped migration QA12/12PASS. A4 now active; do not confuse completed portable/native-host proof with application adoption or physical/release acceptance.
