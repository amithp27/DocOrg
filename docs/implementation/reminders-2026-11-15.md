# Preferences and private reminders —15 November2026

Implementation owner: root, existing checkout. Authority: current user requirements; no account setup, paid service, release submission or new phone window. Follow [contract](../decisions/private-preferences-and-reminders.md).

| Workflow | Implemented behavior |
| --- | --- |
| Preferences | Collapsible section; encrypted default sort, wallet-backup interval, last full verified backup receipt, active encrypted-file sizes; searchable language popup (English enabled until complete catalogs); own-app settings guidance. |
| Document expiry/renewal | Shared optional Add/Edit/details controls for passport, driving licence, visa, insurance, work/education ID and vehicle RC. Insurance/RC use renewal wording. Notice0/1/7/30/90days; once/daily/weekly; enable/disable/remove. Document and reminder publish atomically; no reading/OCR or legal-validity inference. |
| First document reminder | Explicit Save requests Android notification permission if needed; opening editor/Cancel/app startup do not. Grant enables phone delivery; denial keeps the encrypted/in-app reminder and reports blocked delivery. |
| Home bell | Backup and document reminders from the authenticated listing; overdue one-time reminders remain visible. Opens documents through the existing reviewed route. |
| Replacement/deletion | Re-upload preserves the date but suspends delivery pending confirmation against the new source assets. Delete removes its reminder in the same encrypted catalog publication. |
| Backup history | Only full archive external readback plus cleanup creates a timestamp/digest receipt. Recording it is a separate encrypted publication; failure preserves the good backup and reports history failure. Key Check/private prepared files never mark a backup verified. |
| Android scheduling | Optional inexact alarms; one generic private notification, no personal labels; calendar recurrence/delivery history, reboot/time-zone/clock/package-update rescheduling. No exact-alarm permission, background service or daily polling after completed one-shot reminders. Preferences shows intent separately from actual OS permission. |

The notification adapter keeps minimal opaque references, calendar dates, recurrence and delivery acknowledgements in app-private settings so it can operate while the vault is locked. These scheduling hints are **not encrypted vault metadata**; names, document types, content, paths and keys never enter them. Notification text is generic and hidden on the lock screen. Android may delay delivery or block it after permission revocation, force-stop, hibernation or archiving. Opening phone settings does not claim an exemption. iOS/browser native delivery is not implemented. Current Android source is still the developer target; the installed/public APK predates this work.

## Focused evidence

Serial resource-guarded runs, one test worker. This is developer verification, not independent QA or complete acceptance.

| Test name | Intent |
| --- | --- |
| Calendar/expiry values | Reject invalid dates/bounds; preserve leap/calendar and recurrence anchors. |
| Household/catalog preferences | Read old wire formats unchanged; authenticate v8; refuse older-writer downgrades; retain encrypted values. |
| Delete/reminder publication | Remove only the deleted document's reminder; preserve remaining files/settings after reopen. |
| Backup receipt | Create history only after checked external copy and cleanup; refuse receipt on cancellation/reconciliation. |
| First-reminder permission | Prompt on first Save, preserve date after grant/denial, show denial feedback. |
| Expiry editor | Distinguish Cancel/Remove/Save; bind replacement-source confirmation; fit narrow/large-text/RTL layouts. |
| Reminder centre/reopen | Preserve encrypted dates after relock/reopen and show the same reminder under the bell. |
| Notification projection | Default off; send only opaque IDs/date/repeat; skip disabled/replaced sources. |
| Adapter malformed replies | Never infer permission or settings success from missing/nonboolean replies. |
| Native calendar | Monthly/leap/year boundaries, weekly catch-up, completed one-shot cancellation and clock rollback. |

Initial model/backup run:18core and23crypto PASS (`.local/verification/preferences-reminders-20261115/045054`). Latest focused app run:28PASS, clean analyzer (`050307`). Final native compilation,20 native calendar checks and web build/staging PASS (`050559`); localhost serves the updated reminder workflows. The earlier grant/denial run reached its assertions but failed test-framework platform cleanup; corrected cleanup rerun passed. Earlier direct Gradle invocation lacked Flutter's installed-NDK metadata and failed configuration before Kotlin compilation; corrected invocation compiled successfully without changing the app's native build contract. Full regression/stress/native notification delivery remains pending. No new APK packaged or installed.

Further CRUD delivery: [ten distinct end-user journeys](ten-user-reminder-journeys-2026-11-15.md) now pass, plus atomic import/edit/source-failure tests. Reminder drafts are independent portable calendar values; actual identities are allocated and bound inside the import transaction. Full core run162PASS; full crypto run739PASS/10opt-inSKIP with one stale native wrapper count (expected9, helper reports11). Wrapper expectation corrected to the actual unchanged11-case helper; affected two-test file passed. App regressions/latest CRUD preview rebuild are in progress. No new physical-delivery claim.

## Final host checkpoint

`.local/verification/preferences-reminders-20261115/053900`: clean analyzer,**424appPASS** with both opt-ins enabled,30layout PNGs, web build/stagingPASS andlocalhostHTTP200/no-store verified. Inspected390px document detail and411px Edit captures: centered3×2 actions, renewal card/owners/Save aligned, muted footer retained. Latest core162PASS. Crypto740unique passing cases are reconstructed from739full-run passes plus the corrected native wrapper retest (2cases);10opt-ins not run. The failed full run remains recorded, not relabeled successful. No production crypto source changed after that full run.

The full app run initially found menu reopening after scroll, scaled reminder-card intrinsic overflow and older backup-head assertions. Fixed actual menu caret-scroll padding and shared naturally wrapping reminder tile; backup/restore tests now check archived head separately from the later encrypted receipt head. Final424run includes all those cases. Ten-user grant/denial harness replies are explicit; no delay or removed assertion used.

Measured host UI stress:500queries, p50=6.821ms/p95=10.415ms/max=39.167ms;40docs preserved,100name edits coalesced,15portrait replacements retained one current portrait,0unexpected auth prompts. Peak test-processRSS574.6MiB versus768MiB declared budget. Full-process workload differs from older standalone measurements; no device/FPS/battery or100,000-real-file capacity claim. User's fullP01–P25 application/device matrix remains open beyond supported prototype limits.

No phone tests or public APK replacement performed. Remaining work: integrated preference edge cases, complete nine-language catalogs/UI/native text, native notification runtime/permission/reboot checks, remaining production capacity/platform/release gates. The next localization inventory tool run was held by the shared memory guard; do not bypass it.
