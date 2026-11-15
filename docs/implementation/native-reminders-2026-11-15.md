# S24 reminder workflow checks

15 November 2026. Renewed user-authorized phone window; use generated files only, keep the screen awake, permit app-only test authentication while the user is away. Root performed developer verification; this is not independent release QA.

Candidate: isolated `dev.docorg.docorg.workflowtest`, 71,859,371 bytes, SHA256 `1edb36452869c3c3074fa42c4420ec6848f4f2a684c1957bc670c23737f1a310`. Base commit `85ea7bf` plus the tested literal-localization changes. Build flags DEBUG/source pilot/entry-only/isolated auth were checked. The ordinary `dev.docorg.docorg` app, its genuine entry authentication, data and public APK were unchanged. The separate UID contains only a new fictional profile and the owned generated PNG. No system credential/biometric bypass or genuine app-auth acceptance is claimed.

| Case | Observed result |
| --- | --- |
| N01 · Fresh setup | PASS: create/unlock isolated wallet and save fictional local name; home opens. |
| N02 · Native Select and type | PASS: select the exact generated PNG through Android Downloads; choose Driving licence through type search; expiry control appears in Add. |
| N03 · Permission timing | PASS: calendar Save stages a date without a permission prompt; outer document Save opens the real Android notification prompt. |
| N04 · Denial and storage | PASS: Don't allow leaves POST_NOTIFICATIONS denied, preserves the encrypted upload and returns to wallet without a workflow lock. |
| N05 · Home bell | PASS: saved document appears with its expiry reminder after permission denial. |
| N06 · Preferences/grant | PASS: Preferences shows denied OS state; its notification switch opens the actual Android prompt; Allow updates the displayed permission state. |
| Timed delivery | NOT_VERIFIED: one opaque/date/repeat rule was persisted; no document name/owner/content in that schedule. Package-filtered notification inspection had no matching record before the user ended the window. Inexact delivery may be delayed; no arrival/boot/time-zone/one-shot acceptance inferred. |

Phone detail hierarchy also showed the six square action buttons in two rows, centered document name and muted Created footer. Additional View/export/re-upload/CRUD and genuine-entry checks were not completed in this window; earlier phone evidence retains its own source scope. Native selector setup needed correction: use visible Document/Select controls rather than a noninteractive tooltip node; the selected Custom type starts near the dropdown end, so Driving licence was chosen via search. These harness failures were not treated as product passes.

## Cleanup required on next connection

The first stay-awake interval restored original `0` and read it back. The user then unlocked the Android system screen and explicitly resumed testing; a renewed interval used USB stay-awake `2`. The user disconnected before cleanup commands reached the device. **Original `0` is not yet restored; the temporary test app, generated Downloads PNG and temporary UI hierarchy remain.** While unplugged the USB-only setting does not keep the screen awake. The wakekeeper process has ended; no continued phone automation.

Next connection, restore/read back `stay_on_while_plugged_in=0` first. Remove only the hash-matched generated fixture listed in ignored `fixture.json`, plus `/data/local/tmp/docsafe-isolated-reminders.xml`. Remove the temporary test app only if it still contains solely the known generated test data; preserve it and clarify if the user added anything after disconnection. Do not clear or uninstall the regular wallet. Use the regular DocSafe app for personal documents; the temporary test build uses test-only authentication.

Evidence: `.local/verification/phone-reminders-20261115/` contains build report/APK, cases, owned fixture identity, filtered native schedule, post-test source hashes and `session.json` with `PHONE_DISCONNECTED_CLEANUP_REQUIRED`. App source was unchanged between build and the post-test hash capture; font files were downloaded but not registered in this candidate. No new public APK or normal-app update was delivered. Initial build attempts were deferred by memory pressure/shared work, and Android keyguard required the user's genuine device unlock before testing could proceed.
