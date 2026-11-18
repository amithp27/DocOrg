# Amith's application acceptance tests

Recorded: 10 November 2026. This is the acceptance specification; [execution ledger](evidence/2026-11-10-amith-tests.md) records per-case backend/component results and unmet prerequisites. Full application acceptance remains pending; unsupported workflows are not counted as passed.

Run these tests when the relevant application workflows are ready, before accepting the application for real documents. Use fictional identities and generated files in an isolated test vault. “Upload” means local document import today; repeat applicable tests for cloud transfer only if implemented. Mark unavailable features as not applicable with a reason, never as passed.

## Security and integrity

Start with an ordinary unprivileged third-party app and an unauthenticated remote attacker. Record permissions, platform and vault lock state. Assess rooted/jailbroken devices and compromised unlocked app code separately: their capabilities differ, so absolute access-prevention guarantees do not apply.

| ID | Test | Expected result |
| --- | --- | --- |
| S01 | Attempt to access encrypted vault files from a third-party app through paths, permissions, providers and exposed interfaces. | Private vault ciphertext is inaccessible without an explicit authorized grant. |
| S02 | Give a tester ciphertext and public format information, without keys or recovery secrets; attempt offline decryption and key discovery. | No plaintext or usable keys recovered within the documented assessment scope. Record resources and duration; this is not proof that encryption is unbreakable. |
| S03 | Attempt to access imported originals, decrypted previews, thumbnails, caches and temporary files from another app, including while locked/backgrounded. | No unintended plaintext access or persistent leakage. Explicitly authorized exports follow their documented grant and cleanup policy. |
| S04 | Attempt unauthorized deletion, corruption, movement, replacement and copying of imported vault files from another app. | Ordinary third-party apps cannot modify or copy private vault files. Separately injected damage is detected and handled safely; privileged attackers may still copy or destroy ciphertext. |
| S05 | Attempt file access from an internet application, website or remote client, including exposed endpoints and applicable browser-origin boundaries. | No unauthorized document, metadata or key access; local-only workflows expose no unintended remote access path. |
| S06 | Perform controlled man-in-the-middle tests during network upload/download and retrieval of existing documents, if supported. Include interception, substitution, replay and invalid certificates. | Invalid transport authentication is rejected; authenticated encryption rejects altered/substituted data. Local import has no network transfer to intercept. |
| S07 | Inspect import, staging, vault and export directory access controls, shared storage, provider grants, path traversal and symlink/path substitution. | Locations enforce their intended access policy; untrusted paths cannot expose private data or escape approved destinations. |
| S08 | Impersonate the user; attempt unlock bypass, expired-session reuse, authorization replay and access after lock/logout/background transitions. | Correct current authorization is required. Account login alone does not unlock the vault; stale sessions/callbacks cannot disclose data. |
| S09 | Assess alternate entry points: malformed files/metadata, IPC, deep links, backups, logs, key envelopes, recovery and dependency behavior. | No unauthorized disclosure, usable key exposure or accepted unauthenticated state. Record tested coverage and limits rather than claiming every possible attack was tried. |
| S10 | Deliberately corrupt/truncate files, metadata, headers and backups; remove/reorder/substitute chunks; interrupt writes and exhaust storage. | Detect alteration/incomplete state before accepting or displaying a document. Preserve valid committed state where possible, communicate failure and exercise recovery without silent data loss. |

## Performance and scale

For every workload, exercise importing, listing, pagination/scrolling, sorting, searching, family/trip filters and opening randomly selected documents, including old files. Also measure unlock, encryption/decryption, re-upload, metadata edits, deletion and backup/restore where supported.

Record cold/warm latency (median, p95 and maximum), time to first usable screen, throughput, UI stalls, CPU, peak memory, disk growth, temporary space and thermal/battery behavior. Specify device/OS/build, file sizes/types, total bytes, concurrency, cache state and duration. Include realistic mixed files and near-limit files. Set acceptance budgets before execution; these workloads are test targets, not capacity promises.

### Family workloads

| ID | Family members | Files per member | Total files |
| --- | ---: | ---: | ---: |
| P01 | 1 | 10 | 10 |
| P02 | 1 | 100 | 100 |
| P03 | 1 | 1,000 | 1,000 |
| P04 | 1 | 10,000 | 10,000 |
| P05 | 10 | 1 | 10 |
| P06 | 10 | 10 | 100 |
| P07 | 10 | 100 | 1,000 |
| P08 | 10 | 1,000 | 10,000 |
| P09 | 100 | 1 | 100 |
| P10 | 100 | 10 | 1,000 |
| P11 | 100 | 100 | 10,000 |
| P12 | 100 | 1,000 | 100,000 |

### Trip workloads

| ID | Family members per trip | Trip files per member | File references per trip |
| --- | ---: | ---: | ---: |
| P13 | 10 | 10 | 100 |
| P14 | 10 | 100 | 1,000 |
| P15 | 100 | 10 | 1,000 |
| P16 | 100 | 100 | 10,000 |

Test distinct files and existing documents linked into trips. Links should not duplicate original payloads. Record trip count and test navigation between trips.

### Document-type coverage

For every supported document type, create the following distribution. With T supported types, total files are T × members × files per type per member. Use only permitted fields/assets for each type; reference-only payment cards stay reference-only.

| ID | Family members | Files per document type per member |
| --- | ---: | ---: |
| P17 | 1 | 1 |
| P18 | 10 | 1 |
| P19 | 1 | 10 |
| P20 | 10 | 10 |
| P21 | 100 | 1 |
| P22 | 100 | 10 |

### Load and historical access

- **P23 — Broad load testing:** sustained, burst and repeated mixed operations; safe concurrency, cancellation, background/resume, low memory, low storage and interrupted operations. Check data correctness, bounded resource use and recovery as well as speed.
- **P24 — Five-year history:** generate 10,000 documents with creation timestamps spanning five years. Retrieve old/random documents; verify date filters, chronological ordering, pagination, search correctness and cold/warm access times.
- **P25 — Ten-year history:** repeat P24 with 10,000 documents spanning ten years. Include equal timestamps, date/timezone boundaries and clock changes. Synthetic timestamps do not replace migration tests for supported old vault formats.

For P24/P25, use actual generated encrypted files and an independent manifest of original hashes. Retrieve the oldest, newest, equal-timestamp boundary and deterministically sampled random files; compare fully decrypted bytes after reopen, edits, supported format migration and complete backup/restore. Record cold/warm p50/p95, peak memory, first-page latency and encrypted-index size. Check the entire paginated result sequence against a reference oracle for omissions, duplicates and order. Metadata-only measurements remain separate. Both full-wallet historical scenarios remain NOT_RUN until persistent paging is admitted.

## Backup, recovery and user communication

1. **Backup and recovery:** establish the supported encrypted backup method, destination, frequency, version retention and separate recovery-secret custody. Verify complete backup contents and restore on a clean device without the original device. Test accidental deletion, corrupt/missing files, incomplete/corrupt backups, interrupted backup/restore, insufficient space and missing/wrong recovery secrets. Document the last recoverable point and unrecoverable cases. A failed restore must not overwrite the only valid copy; verify recovered content before reporting success.
2. **User messages:** review progress, success, cancellation, permission denial, lock/session expiry, authentication failures, low storage, corruption, missing files, uncertain save outcomes, backup age and restore failures. Communicate accurate outcomes and next actions without exposing sensitive details in lock-screen notifications or logs. Choose in-app messages, persistent status or optional notifications according to impact; routine events need not all trigger notifications. Test accessibility, localization and denied notification permission.

## Execution record

For each test ID, record build/device, fixture/workload, prerequisites, steps, expected/actual results, measurements, pass/fail/not-applicable, evidence location, defects and retest results. Keep evidence synthetic and free of keys/recovery secrets. Adding this file does not imply execution or acceptance.
