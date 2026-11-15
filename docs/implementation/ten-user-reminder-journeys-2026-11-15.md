# Ten simulated end-user journeys

15 November2026. All ten passed on the Flutter test host using generated files and fictional profiles (`apps/docorg/test/reminder_end_user_journeys_test.dart`). These are automated journeys representing different user choices, not ten human participants or physical phone acceptance. Android notification replies are explicitly simulated; real delivery remains a native runtime gate.

| Scenario | Intent |
| --- | --- |
| U01 · Licence owner | Add a driving licence and expiry reminder together; bind the saved reminder to its actual file. |
| U02 · Insurance owner | Use renewal wording consistently in Add/details; save the renewal date. |
| U03 · Passport owner | Skip an optional expiry reminder without preventing document creation. |
| U04 · PAN owner | Show no expiry prompt for a non-expiring document type. |
| U05 · Visa owner | Cancel the date draft while retaining the rest of the new-document draft. |
| U06 · Vehicle owner | Save a renewal date while disabling reminder delivery. |
| U07 · Family-policy owner | Edit the policy name and tagged family members while preserving reminder settings. |
| U08 · Reminder removal | Remove a reminder through Edit while keeping the document. |
| U09 · App switching | Refer to another app during a licence draft, then save without intrusive locking or lost date. |
| U10 · Permission denial | Ask for phone permission on the outer document Save; denial preserves file and in-app reminder. |

Evidence: `.local/verification/preferences-reminders-20261115/052449` has clean analyzer and18PASS across these ten journeys plus existing reminder/editor checks. Earlier three failures were traced to an unmocked engine permission reply not finishing in the test's fake clock; the isolated diagnostic completed the real engine callback and confirmed the save. Final tests use explicit permission replies, not a delay or weakened assertion.

Additional crypto CRUD checks pass: document/reminder atomic creation and reopen; name/owners/date update and reminder removal in one publication; PAN rejection before source reads; failed file input leaves the old head and no orphan reminder; re-upload suspends scheduling until Edit confirms the new source. Existing replacement/deletion/permission/layout checks remain. The final424-test app run (including stress and30renders) also includes all ten cases. The full core/crypto/app regression result is tracked in [implementation report](reminders-2026-11-15.md); production capacity, complete localization and native permission/delivery remain separate open gates.

Caption change: shared icon captions reduced0.5pt; icon dimensions and touch targets unchanged. The unrelated Today/Start/Complete/Help and icon-caption-removal request was explicitly withdrawn before any implementation; no such changes apply to DocSafe.
