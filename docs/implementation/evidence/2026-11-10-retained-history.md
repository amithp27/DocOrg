# Retained-history recovery candidate

10 November 2026. Generated data only. This implements and tests the complete **current linear catalog schema**, not the full planned branch/cloud/overlay/parsed-field product or production recovery admission. [Backup authority](../../design/backup-format.md) and [data preservation checklist](../checklist.md) remain the acceptance contract.

Catalog V4 authenticates an encrypted predecessor head inside every new revision. New enrollment starts from an explicitly empty authenticated genesis. Import, profile/trip updates and logical deletion publish a verified copy-on-write catalog referencing the prior exact head; old objects remain. V1/V2/V3 remain readable and migrate without replacing their payloads. Unknown version5 is refused without reset. A legacy anchor has no authenticated ancestry, so a complete-history export refuses it while retaining every existing byte. It never silently substitutes a live-only archive.

The exporter walks the exact parent chain under the caller's exclusive immutable store lease, authenticates each catalog and decrypt-verifies every referenced original, including historical-only/deleted documents. It checks duplicate/cyclic identities, conflicting payload references, aggregate limits and the reviewed head. It reuses the supplied immutable recovery envelope only after verifying its separate kit key opens this root. Secret/root keys are never archive fields. Existing XChaCha20-Poly1305/secretstream, BLAKE2b and purpose KDFs are unchanged; no extra document cipher was introduced.

Catalog bundle V2 contains the ordered encrypted head/catalog chain. The existing authenticated inventory binds that bundle and the exact deduplicated historical payload set. Restore authenticates kit/envelope/inventory before destination creation, installs into a new isolated destination, accepts terminal record and EOF, verifies installed history plus every payload, then publishes its head. Missing/extra/reordered history, historical corruption and transport truncation fail before publication. Old bundle V1 remains available only to the narrower legacy synthetic restore API; new device-enrollment recovery requires the retained bundle.

New-device orchestration wraps the recovered root through a fresh creation port, verifies the enrollment record, and publishes enrollment only after the restored store is verified/committed. It never uses an existing-wallet port or deletes its files. Failed or ambiguous new enrollment remains for explicit repair. Root/derived keys revoke synchronously through lifecycle hooks; the app-owned root transfer is cleared even while native wrapping is pending. Native hardware, user-selected destination and UI admission are still pending; test memory ports provide no hardware protection.

Prototype limits:128 retained snapshots,1024 inventory entries including envelope/bundle,8GiB aggregate archive, current128 active documents/512 assets/64KiB catalog. The encrypted chain bundle can occupy about8MiB and is materialized in bounded memory; payloads stream in64KiB chunks. Repeated originals are currently verified in each historical context, so verification work grows with history. Hitting a limit refuses completion; nothing is pruned. These limits/performance are not a scalable production retention policy or total RAM guarantee.

| Test name | Intent |
| --- | --- |
| Retained kit/archive recovery | Recover current and deleted originals, earlier profile values, family/trip links and exact ordered heads after clearing source state. |
| Fresh device-port enrollment | Wrap the recovered root, publish after verified restore and reopen using a fresh test port; preserve document/profile/trip data. |
| Enrollment publication uncertainty | Retain verified destination and source archive if enrollment publication fails; never reset/retry blindly. |
| Stalled restore cancellation | Block publication after lifecycle revocation while input waits; finish owned cleanup without accessing freed key memory. |
| Pending root transfer cancellation | Clear the owned32-byte transfer immediately when wrapping is pending; do not create/publish a store afterward. |
| Wrong kit and stale head | Reject mismatched secrets before allocating a destination and reject changed export review state. |
| Historical-only corruption/missing bytes | Refuse complete export even when the current active catalog no longer references the damaged document. |
| Footer/trailing data | Refuse publication and clean only the exact incomplete isolated destination. |
| Legacy/history limits | Preserve legacy bytes and over-budget chains while refusing a complete-backup claim. |
| Authenticated malformed history | Reject missing/reordered ancestors even when an intentionally constructed inventory correctly authenticates the altered transport. |
| Queued browser stream cancellation | Withhold subsequent queued output at the public stream boundary after revocation. |
| Native filesystem publication exits | Use the actual Java fsync/CAS publisher; restore/reopen after normal completion, head_synced/head_renamed exits and truncated archive; preserve a separate original sentinel. |
| Nonempty legacy migrations | Upgrade actual V1/V2/V3 ciphertext catalogs while preserving original objects, document bytes, profile and trip links. |

Results: full crypto170 VM/155 Chrome PASS, followed by the new native retained-filesystem case and explicit V3 migration follow-up PASS; app83 PASS. V1/V2 enhanced migration follow-ups pass VM/Chrome. Crypto analyzer clean after removing redundant test assertions. Generated and normal Android builds pass; no APK installed/phone calls this continuation. Controlled source boundary20, sodium provenance195 and documentation checks pass separately. Existing nine expensive opt-in workloads remain separately scoped.

Failures were not counted as passes: an invalid test deliberately read a freed native SecureKey and crashed the test process. It was replaced with safe operation/publication/owned-transfer observations; no vendored sodium source was changed. An initial Chrome cancellation regression forwarded one additional queued ciphertext chunk; checking at the outer public stream boundary fixes it. Final full native/browser regressions pass after the fix. These are focused self-review/component checks, not independent security review, actual power loss, low-space recovery or physical-memory erasure evidence.

Preserved build: ignored `.local/verification/docsafe-retained-history.apk`, SHA256 `344d38c0a70bff33afb5d2f629330edcf9d347791fd01ece30e44abe081a0655`. Ignored logs `history-final-vm.log`, `history-final-chrome.log`, `history-app-tests.log`, `history-generated-build.log`, `history-normal-build.log`. Host/targeted checks are also recorded in the project log. Local Git checkpoints do not replace runtime/off-device backups.

Still pending: durable user-selected export/readback/finalization, kit setup/check UX, recovery UI, native new-enrollment crash/repair/device validation, reconciliation of legacy unclassified history, multi-part/large-scale retention, backup snapshot date UX, complete product schemas and supported upgrade/downgrade failure matrix. Physical-device validation remains last at the user's request.
