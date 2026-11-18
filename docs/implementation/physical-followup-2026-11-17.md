# Independent S24 follow-up QA

Pinned installed candidate `34eaaa01d35c17f721f001a6d598d80df10f148e`, isolated APK SHA256 `f60bb99e5469e4a098be4458e64544ce766ac3cdbd8be177dd494c3a9f8ddc8e`. Identity from root controlled build/install receipt; QA independently observed physical behavior. Test-auth UID only, normal wallet untouched. Contract `26acba5c64c69ddc9926fe092181870a8fd29bd4645994557378348c5a8e3f30`.

Gate: partial physical acceptance. UX01 fixed for the exercised cancel and positive restore paths. Other unexecuted criteria remain open.

| Criterion | Result | Actual |
| --- | --- | --- |
| UX01A | PASS | Native Restore picker Back/cancel → recovery/profile/home retains QA Nov17 Edited unlocked. |
| UX01B | PASS | Exact generated backup; wrong password error; Cancel → home retains existing wallet unlocked. |
| RESTORE01/02 | PASS | Valid password opens selected native archive, restores separate enrollment across old-root release; Open restored wallet/Unlock displays QA_DL_1511. |
| TRIP01 | PASS | New QA Nov17 Round2 Trip; range Nov20–Nov22 saved/reopened. Observed candidate uses full-screen range picker. |
| TRIP02 | PASS | Trip reminder Select → One day before; read-only trip remains visible/unlocked. Not a measured flicker/notification-delivery check. |
| TASK01/edit | PASS | Created QA Nov17 Pack Blue without required date; edited to QA Nov17 Pack Gold, visible after save. |
| TASK02 | PASS | Actual left checkbox toggles completion: progress100, Completed1 collapsed; expanded row checked=true. |
| TASK/reopen_delete_reminder | NOT_RUN | Attempted automation hit merged header/row instead of checkbox/options. Preserve failures; no successful reopen/delete or task reminder lifecycle assertion. |
| TRIP03 | PASS | Trip Document → Select opens native file picker; Back cancels; Back to home remains unlocked with trip and original document. |
| TRIP/link_positive | NOT_RUN | No new native Select save/link or wallet existing-document attachment completed. |
| LANG01 | PASS | Language picker lists native names, Urdu found by search; selected Urdu → unlocked home; exact trip/doc names preserved. Screenshot shows RTL mirrored header/cards/search/plus and readable glyphs without visible overlap. |
| LANG/all_nine_persistence | NOT_RUN | No all-nine selection matrix or process restart persistence; Urdu immediate selection only. |
| family_edit_portrait | NOT_RUN | Prior pass evidence retained separately; no current-candidate mutation/retest. |
| document_reupload_delete | NOT_RUN | Not reached in bounded phone window; no fresh claim. |
| home_search_sort_existing_type_filters | NOT_RUN | Language search exercised; document universal search/sort/type filters not targeted. |
| camera_permissions_capture | NOT_RUN | Not entered; no safe fictional camera target. No private surroundings captured. |
| notification_arrival/reboot/timezone | NOT_RUN | No destructive/system clock/reboot changes; in-app trip timing only. |
| genuine_auth/accessibility_conformance | NOT_RUN | Isolated test auth; no genuine biometrics or screen-reader/a11y conformance gate. |
| performance_stress_scale | NOT_RUN | Small generated records only; no controlled benchmark/overload/capacity protocol. |
| new_font_compact_calendar | NOT_RUN | Root changes after installed candidate; current physical evidence does not cover enlarged Recovery labels or compact date-popup build. |

## Input observations

OBS02: Task checkbox semantic bounds span row. Physical center tap did not change checked state; left checkbox worked and completion persisted. Screen-reader action NOT_RUN.

OBS03: Tasks drag handle exposes enabled clickable Button “Dismiss”. Physical center tap did not dismiss (fresh capture confirmed); Back worked. Expected an action labelled Dismiss to close the sheet. Low-priority owner triage; gesture dismissal and accessibility action remain untested.

## Evidence and handoff

All scripts, chronological XML frames, cases.jsonl, current.xml and screenshots are in this folder. `trip-range.png` and `urdu-home.png` visually inspected. Failures are preserved in scripts/tool transcript and report.json; no failing product assertion removed to claim pass. ui.py/driver.py adb calls used 25s per-call timeout. Native picker/share/gallery private information was not included in report; only exact generated fixtures selected. No cloud/external service or message/camera capture/system reset/reboot/timezone change.

Harness source lives in earlier detached worktree81a26d3, only scripts/evidence owned; installed app identity is34eaaa0, not worktree source. No source tests/builds/source edits by QA. Root separately changed label font/compact calendar/paging; these are not certified by this physical run.

Released phone at isolated unlocked Urdu home, no active automation. Root owns stay-awake7→original0 and normal APK delivery. Existing known Blue/Gold/Downloaded PNG and generated Backup.dsafe from earlier report remain; no new external fixtures in this pass. A fresh restored enrollment and trip/task were added. Preserve test app and all enrollments: all prior contents were not exhaustively verified.

Exact next owner/action: root deliver final artifact and restore awake; record remaining physical criteria NOT_RUN. Investigate OBS02/03 via actual hit target/semantics tests if accepted; future phone pass should cover positive triplink, family mutation, document replacement/delete, all-language persistence and search/sort without conflating host renders with device acceptance.

## Coordinator delivery follow-up

Regular normal-auth APK source `5adcf93` (Recovery caption 11.5 and compact calendar) installed-r and exact hash verified; matching local artifact and Downloads copy: 73,529,141 bytes, SHA256 `ff1f9030ecaf80eef9bc73ba906871a28a730b4baeca970a3a5e41b8dba40c11`. No reset/uninstall/data deletion. Root normal-app checks found recovery controls; new blank trip calendar's Close/Save control bounds were inset and cancellation returned home without Save. Normal screenshot capture was black because privacy protection remained enabled; this is not a visual-pixel acceptance claim. Host captures show the layout; user can review the normal app. Genuine-auth execution itself was not observed by root.

Phone stay-awake 7 restored to saved 0 and read back. The separate test-auth app was disabled-user, retaining every enrollment/file; normal app left ready at home. No active phone automation. Next test session must explicitly re-enable only that test package. Artifacts/failed harness labels and exact receipts: `.local/verification/phone-ui-20261117T152642Z`. Two harness failures were exact-label assumptions (Preferences collapsed semantics; Trip caption), corrected without product changes.

## 18 November — task observation remediation candidate

Product/engineering/UX/UI combined assessment: make completion one full-width label/checkbox target while keeping the options menu separate. A standard CheckboxListTile supplies matching physical and semantic bounds without a new component style or extra input. Source changed and label/center/options tests prepared; execution and physical confirmation NOT_RUN while memory guard defers tests.

OBS03 source triage: pinned Flutter BottomSheet `_DragHandle` intentionally implements Semantics.onTap for Dismiss but no physical tap recognizer. Its physical gesture is drag; the exposed accessibility action invokes onClosing. Retain native behavior rather than adding a second dismissal design. Prepared a semantic-action dismissal test alongside the existing swipe test; runtime/accessibility observation is still NOT_RUN. This is a source explanation, not a claim the device observation passed.
