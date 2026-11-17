# Trip planning and reminder expansion — 15 November 2026

User-authorized scope; root sole writer. The user subsequently required product lead, product engineering, senior UX and senior UI assessment before material changes, generally as well as for trip dates. The table below is one implementer's assessment through those perspectives, not independent review or participant research.

**Latest date interaction supersession:** user subsequently requested a single start/end range calendar with highlighted intervening dates. New source follows that request; see [shared UI refinement](ui-consistency-2026-11-15.md). Original separate-calendar rationale below is historical.

## Decision before implementation

| Perspective | Assessment | Decision |
| --- | --- | --- |
| Product lead | Dates and preparation tasks support the existing purpose of keeping travel documents ready. They should not turn every document folder into a booking or project-management form. | Keep optional dates and a small trip checklist; retain fast name-only creation. No booking services, automatic document parsing or required task templates. |
| Product engineer | Dates/tasks affect encrypted trip metadata, every trip-copy/unlink path, backup/restore, downgrade refusal, notification projection, completion/deletion and reminder capacity. | Use immutable portable values and existing atomic publication. Preserve old trip records without startup rewriting; new planning/recurrence data must be refused safely by older writers. Names/task content remain encrypted; phone schedules contain namespaced opaque references/date/repeat only. |
| Senior UX | A mandatory range or prefilled checklist adds friction. Separate calendar controls make year selection easier, allow a start date without a known return date, and avoid duplicating tasks for each document. | Optional start/end calendars; end cannot precede start. Opt-in start reminder. Collapsible Tasks with a title, completion, edit/delete and optional due reminder. No reminder unless explicitly chosen. Completing/deleting a task cancels its projected phone reminder. |
| Senior UI | Trip header/actions and document search already compete for vertical space. Large task cards or another top-level destination would crowd the screen. | Compact date controls and a task summary inside the trip. The user refined Tasks to a bottom sheet: start at60%, keep the background visible, swipe down to dismiss, allow expansion to90% and scroll within the sheet. Completed items stay collapsed. Keep the current traveler-ID and document sections, small captions, consistent dialogs and narrow-screen wrapping. Folders retain their simpler workflow. |

**Proceed with these adjustments.** Dates and tasks are useful; mandatory dates, a universal task manager and automatic reminder creation are omitted to preserve the requested low-input experience. Trip/task phone reminders use DocSafe's existing private Android notifications, not OS calendar event insertion. OS delivery is inexact; no departure-alarm guarantee is added.

Research: Flutter's [date dialog](https://api.flutter.dev/flutter/material/showDatePicker.html) supports calendar-first selection and year mode; Cancel returns no selection. Its [range picker](https://api.flutter.dev/flutter/material/showDateRangePicker.html) is a full-screen modal requiring both endpoints. Separate dialogs better fit an optional return date here; this is a product inference, not a usability-study result. Android [notification permission](https://developer.android.com/develop/ui/views/notifications/notification-permission) supports asking in the feature's context. Sources checked 15 November 2026.

## Requirements and acceptance

| ID | Authorized requirement / observable acceptance |
| --- | --- |
| PLAN01 | Flights, Stays, Cabs/Rentals, travel tickets, Property and Custom offer optional reminders in Add/Edit/details. Property uses tax wording; custom has generic wording. PAN/Aadhar retain no assumed expiry. Existing date/reminder data is preserved. |
| PLAN02 | Profile family tiles show first name only; Edit retains the full stored name. No saved identity/name changes. |
| PLAN03 | Recovery is inside Preferences. Cloud sign-in has provider options, no Recovery or Skip login; Back returns to the local profile. First-use local profile remains available. |
| PLAN04 | Review Back on home/profile/cloud/recovery/trip/create/edit/calendar/task/document/alert flows; cancellation preserves prior saved state and discards only the selected draft. |
| PLAN05 | Trip member management supports both adding and removing members. This changes trip links, never deletes family members or their documents. |
| PLAN06 | Optional trip start/end from calendar dialogs; same-day valid, end-before-start rejected, cancel/clear/edit/reopen supported. Dates remain calendar dates across time zones. Folders do not acquire mandatory planning fields. |
| PLAN07 | Trip-level reminder is opt-in and follows the start date. Changed dates reschedule it; clearing dates/reminder or deleting trip removes it. Phone permission on explicit reminder Save; denial preserves in-app data. |
| PLAN08 | Trip tasks support create/read/edit/complete/reopen/delete and optional date/reminder. No required due date. Completion/deletion suppresses phone delivery; reopening restores the applicable rule. Failed or uncertain writes preserve the saved trip and report failure. |
| PLAN09 | Localhost has fictional backup/document/trip/task reminders, using dates relative to review startup. Preview never creates real phone notifications or mixes samples into a real wallet. |
| PLAN11 | Deleting a document, task or trip removes its own reminders/rules. Unlinking a member/document from a trip preserves the original item and its independent reminders. Tests include colliding IDs across domains, completion/reopen/delete and reopen after deletion. |
| PLAN10 | Encrypted persistence, document unlink, trip member edits, search/sort, backup/restore and version compatibility preserve planning fields. New-format downgrade refuses without reset. Phone validation stays last; guard all heavy jobs with TripMate. |

Existing 443-test evidence belongs to checkpoint554c957. Current source implements planning; scoped execution results and remaining gates are recorded below. This is developer verification, not independent acceptance.


## Implementation progress (not final acceptance)

- Portable trip registryV3 adds optional calendar schedule and immutable task list; oldV1/V2 encoding remains unchanged without planning. Existing32KiB registry/64KiB catalog prototype limits remain; no production-capacity expansion. CatalogV9 protects new planning/contextual-reminder semantics with older-reader refusal; no cipher/key change or startup rewrite.
- Copied planning fields through document attachment/VISA attachment/unlink paths. Atomic trip publication can include phone-notification consent. Task completion/deletion and trip deletion disappear from projected rules; native schedule accepts namespaced trip/task IDs and a bounded2241-rule maximum.
- Dedicated60% draggable sheet replaced the initial inline checklist after user refinement. Shared rounded sheet theme, gentle/reduced-motion transition, whitespace, completed-collapse and small Add/Edit controls. Dates use separate calendar-only dialogs with optional return date.
- Profile shows first-name family captions without editing stored names. Recovery moves inside Preferences, including a locked-profile fallback. Cloud chooser removes Recovery/Skip and Back returns to local profile; in-flight sign-in Back revokes consent while awaiting SDK completion.
- Localhost fixture now contains relative-date backup/document/trip/task reminders; phone delivery is off in the fictional fixture.
- Focused core and encrypted-persistence checks have passed. Initial UI checks caught large-text reminder-row overflow, a dynamic enum projection, and immutable head/action fields that prevented leaving Save. Corrected sources and integration retests are in progress; retain failed receipts rather than calling the whole first run passed.
- The new property/travel/custom reminder uses the existing manual date and once/daily/weekly choices. Annual property-tax recurrence and exact departure-time alarms are not claimed by this slice.


## Consistent modal behavior

The user asked whether the60% sheet should apply to every popup. Recommendation: keep a shared visual/motion language, not a fixed height for every purpose. Lists and substantial editable content can use expandable sheets; short action choices remain content-sized; confirmations/short forms remain dialogs; dates remain calendar dialogs. No blanket60% conversion is authorized or needed. Tasks use initial60%/max90%, swipe dismissal,28px top corners and280/200ms transitions; reduced-motion disables both transition and snap animation. This is an interaction-design judgment, not a measured user-study result.

## Current execution checkpoint

- Home-index checks at `.local/verification/localization-20261115T115201712888Z`: portable index/controllerPASS and analyzerPASS. The broader69PASS/2FAIL UI batch had outdated Recovery/Skip expectations; those tests were updated for the new user requirement.
- Planning runs `121606Z`/`122002Z`/`122250Z` have passing focused core/crypto checks. UI failures exposed and led to fixes for large-text overflow, dynamic enum lookup, mutable saved-head/action rebinding and deferred Back after Save. Preserve these failed receipts.
- Latest `.local/verification/trip-planning-20261115T123144Z`: analyzerPASS,33UI PASS/1FAIL. The failing old trip-attachment test asserts an offscreen lazily built card after the new planning rows. Saved links/counts passed first. Added explicit scrolling to the card and back to member controls; this correction is awaiting execution, not yet PASS.
- Added encrypted retained-backup/fresh-enrollment restore assertions for trip dates/tasks, native opaque trip/task ID fixtures, task-sheet/editor renders at390/411/1280px, and reduced-motion snap handling. These last additions are NOT_RUN under elevated Mac memory pressure.11 lightweight catalog-tool unit checks and English/Hindi/Malayalam423-message structural checksPASS; generated Dart still needs synchronization.
- Tracked runner now supports `python3 tools/resource_job.py -- python3 tools/check_localization.py --planning --full --web`: one-worker full portable core/crypto and app stress/render gate, catalog generation, analyzer and preview staging. Do not run it without the guard or apply earlier full-pass counts to this source.
- Native Kotlin compilation/calendar fixture, physical delivery/reboot/time-zone checks and current preview refresh remain pending. Regular APK/phone unchanged; no agent, quota tracking, or background continuation introduced.


### Full integration run124018 (retained failure evidence)

Catalog generation/structure11Python checks,168core,749crypto/10opt-inSKIP, and analyzerPASS. Added fresh-enrollment backup/restore planning assertions pass. App434PASS/15FAIL: new rows moved old test click/assert targets below the viewport, and one test expected the superseded full-name family caption. Updated visible/hit-testable scrolling and first-name assertion, preserving saved-link/data checks; correction awaits rerun.36responsive PNGs rendered; inspected390px trip, Tasks sheet and editor. Host bounded stress passed500queries (p95=10.570ms),40ordinarydocs preserved,100coalescednameedits,15portraitupdates,0extraauth; process peak730.25MiB<768MiB budget. This is host/process evidence, not device or full capacity. Web stage was correctly NOT_RUN after app failures. Source/command hashes and failed receipts: `.local/verification/localization-20261115T124018373117Z`. No portable/crypto source changed after their passing full run.


### Focused correction gate124843

AnalyzerPASS;102UI testsPASS/1stress opt-inSKIP across task planning/profile/trip/reminder/review/intake/workflow/requested-workflow files. All15 earlier viewport/caption failures are covered and pass after explicit visible/hit-testable scrolling and first-name expectations. No storage/link assertions were removed. Private focused runner and original full failure are retained in ignored evidence. The final full app/stress/web gate is running separately; no web refresh claimed yet.


### Final host integration124951 — PASS

`.local/verification/localization-20261115T124951939495Z`: generation/catalog structure,11Python tests, analyzer,449app tests (including bounded stress/36responsive renders), web build and stagingPASS. Reuses unchanged168core/749crypto/10SKIP from124018; no portable/crypto source changes after that full pass. Final host stress500queries: p50=6.489ms,p95=10.301ms,max21.613ms; process peak551.72MiB<768MiB,40ordinarydocs preserved,100coalescednameedits,15portraitupdates/oneportraitrecord,0extraauth. No comparative speedup/device/capacity/independent-QA claim. Inspected390px trip/sheet/editor and1280px sheet. Existing localhost returnedHTTP200 withCache-Control:no-store after staging at12:52UTC; user notified to refresh and open Sample Kerala trip → Tasks/bell. No duplicate server or phone/publicAPK update.

Native compile/29-case calendar+namespace fixture is queued under the memory guard; first attempt deferred. Physical timed delivery/reboot/time-zone tests remainNOT_RUN. New native mirrors are asynchronous projections of encrypted saved state; this host gate does not prove crash-atomic cancellation across the encrypted store and Android schedule cache.


Native closure: bounded foreground waiter made6checks30s apart, all memory-deferred; exited75 with no compile started. New Android source/29fixture cases remainNOT_RUN. No active waiter/build/phone automation or publicAPK change. Next exact guarded compile command is saved in RESUME. Host/preview milestone is complete; native acceptance remains explicit.
