# Shared typography and reminder alignment — 15 November 2026

User requested Clear dates alongside dates, one-row reminder toggle/timing, smaller search placeholders and consistent type across every page. Product/UX judgment: retain a binary switch for on/off, rather than a radio control intended for choosing among alternatives. Keep timing visible and disabled while off. Use hierarchy, not a different size/weight for each section. This is one implementer's heuristic assessment, not independent review or participant research.

| Role | Scalable logical size / treatment |
| --- | --- |
| Document/trip content title; Tasks sheet title |24, semibold |
| App bar/dialog heading |20, semibold |
| Section headings (Family/Preferences/Trip dates/Tasks/Traveller IDs) |16, semibold |
| Body, form and search input/hint |14; regular body, medium control labels |
| Secondary metadata |12 |
| Small icon/portrait captions and brand mark | Retain their existing purpose-specific sizes/touch targets |

Single current app font/fallback stack retained; no font/asset/dependency change. Native calendar headline roles keep their familiar platform hierarchy. Text scaling remains enabled; no scale-down workaround. Shared theme changes affect all real app pages; common search explicitly uses the body role for entered text and placeholder.

Clear dates uses an outlined calendar-clear icon beside the date controls. The newest date-range interaction replaces separate endpoint clearing; Clear dates removes the chosen range together. On narrow/enlarged-text screens the date chips may wrap inside the date band while Clear stays alongside; nothing is moved into the section heading. Same responsive reminder timing row serves trips, document expiry/renewal and task reminders. Disabling documents/tasks also disables recurrence while retaining saved draft choices. Existing encrypted data, algorithms and reminder publication semantics are unchanged.

## Developer verification

First guarded run `.local/verification/type-alignment-20261115T132437Z`: formatter/analyzerPASS;63UI PASS/5FAIL. Four failures were a new test casting the tooltip widget to IconButton; fixed via a specific icon key. One old member-control click was clipped by the pinned Save area; corrected to scroll until hit-testable, preserving all saved-data assertions.36responsive renders completed;390px trip inspected: dates/clear and reminder/timing each align on one row; smaller search text and consistent sections. This failed run is retained, not called a full pass.

New checks cover320/390width and100%/200%text, inactive timing refusing menus, toggle enable/disable,90-day option, aligned switch/selector, document recurrence disabling/re-enabling without losing date and shared14px search text/hint. Corrected run is queued under the memory guard. Existing449PASS belongs to the prior source checkpointc515342, not this later theme.

Android compilation remains deferred at the user's request; noAPK/phone changes. Localhost still shows c515342 until a web refresh is performed. Final focused/full UI evidence and preview state will be appended after execution.


## Latest user refinement — one calendar range

User explicitly requires the familiar booking interaction: first select start, then end, highlight the intervening dates. This supersedes the earlier separate-calendar decision. Both displayed date chips now open `showDateRangePicker` in calendar-only mode. Save requires both endpoints; Cancel preserves the entire prior schedule, and clearing removes dates/reminder together while preserving tasks. A trip can still have no dates. Older start-only records remain readable/unmodified until an explicit confirmation; their picker initially shows a same-day range. No schema/cipher change.

Use the platform range picker rather than custom calendar hit-testing/highlight logic. The existing modal contract already exempts calendars from a blanket60% sheet. New actual-click tests exercise start→end, Save initially disabled, Cancel/reopen/clear,320/390width,100%/200%text and revocation. Responsive captures now include the range calendar (39planned renders). These final range changes areNOT_RUN: focused reruns were memory-deferred; bounded waiter53561 ended75 after6checks, and no runner remains. First63PASS belongs only to the earlier non-range source and does not certify this WIP. Heavy Android compilation remains queued per user; no APK/phone/localhost change in this slice yet.
