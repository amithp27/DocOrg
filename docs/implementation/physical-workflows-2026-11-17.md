# S24 physical workflows — 17 November 2026

Independent QA exercised source`81a26d3` on S24 Ultra, Android16/API36. **Partial acceptance.** The separate `workflowtest` UID used explicit debug test authentication; these checks do not certify genuine biometrics. Existing normal-app data was preserved. Evidence: `.local/verification/phone-final-20261117T130610Z/independent-qa-report.md` links the independent criterion report and actual UI/file artifacts.

| Test | Intent / observed outcome |
| --- | --- |
| Local profile and family | Create fictional sibling; first-name tile and full fields preserved after restore. PASS. |
| Family portrait | Native Select of generated blue PNG, save and enlarged portrait. PASS. |
| Password setup | Save protected configuration; Backup becomes available. PASS. |
| Native local backup | Choose new local file, enter password/hint, complete independent readback. PASS. |
| Backup location | Show actual filename/identifier and explain Android does not always expose a filesystem path. PASS. |
| Wrong-password/cancel | Reject wrong password; retain original document/family. PASS for preservation; UX01 below remains open. |
| Fresh restore | Restore separate enrollment; reopen original document and family fields. PASS. No post-restore switch-back/hash comparison claimed. |
| Document import/edit/View | Select generated PNG, assign member, edit name, reopen and private View. PASS. |
| Download | Native local plaintext export; SHA256 matches generated source. PASS. |
| Share | Real Android chooser; Back without choosing recipient or sending. PASS. |
| Trip/tasks/reminders/folders, filters/search/sort | NOT_RUN in this physical window. |
| Native languages/RTL, re-upload/delete, app-switch return, camera | NOT_RUN in this physical window. |
| Process death/low storage/corruption, timed notification/reboot/timezone, stress/scale | NOT_RUN; do not infer these from tiny-file success. |

**UX01 open:** Restore→wrong password→Cancel→Back leaves the original wallet locked. User requires nonintrusive cancellation. An unshipped deferred-lock attempt passed31host checks but was reverted: native enrolled-custody invalidation currently also revokes the selected portable restore-file lease. Fix the ownership boundary and independently validate native lifetime before deferring the lock; do not hide the lock or automatically bypass authentication.

No camera imagery, real documents, private contact screenshots, external messages or cloud accounts used. Post-export PSS511,837KiB/RSS637,404KiB is one debug-process snapshot, not peak or a benchmark. Recorded7.169s includes UI harness waits, not KDF performance.

## Regular build delivery

Root built normal-auth source pilot after QA released the phone. `build/DocSafe-android-debug.apk`:73,510,109bytes, SHA256`76579779cabe03038e3557d658ccda903443e1f9d12814b349af4c21755a32dc`. Native test-authfalse asserted. adb install-r succeeded, installed-file hash matched, and exact `/sdcard/Download/DocSafe-android-debug.apk` was replaced with matching bytes. App data retained. USB awake7 was restored/read back0. No new genuine unlock was completed after this update.

The isolated app was preserved because all prior enrollments were not exhaustively verified as generated. Known new fixtures remain named `DocSafe-QA-Nov17-Blue.png`, `Gold.png`, `Downloaded.png`, `Backup.dsafe` in Downloads; exact provenance/hashes in the independent report. Do not uninstall/reset/delete unknown prior data during later cleanup.
