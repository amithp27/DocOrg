# Language implementation — 15 November 2026

Root-authored implementation and developer verification. No independent QA or complete language delivery claim. The user ended phone availability and resumed TripMate; heavy work must yield to its shared resource lock.

| Item | State |
| --- | --- |
| Language admission | Explicit `docSafeReadyLocales` gates app startup, restored locale hints, profile picker and controller. Generated draft catalogs cannot enable themselves. English remains the only enabled language. |
| Static interface | English catalog expanded from 264 to 364 messages; explicit wrappers preserve saved text. Action captions/tooltips, record-date labels, form labels and search controls are covered. |
| Hindi | Draft covers all 370 current catalog entries, including six typed messages. Not selectable: remaining interface/native coverage and layout/language verification are incomplete. Other seven translated catalogs remain pending. |
| Dynamic interface | Six typed ICU messages cover file counts, trip/folder totals, replacement confirmation and custom-type suggestion. User names/filenames pass as unchanged parameters. Latest generation/analysis/tests are queued; generated Dart currently predates these messages. |
| Offline scripts | Seven unmodified licensed Noto fonts cover the first nine languages. Raw font assets total 3.92 MiB; this is not a measured APK delta. [Font decision and hashes](../decisions/offline-language-fonts.md). |
| Catalog guard | Exact message coverage, duplicate/empty-value rejection, locale identity and flat-placeholder checks. Formatted ICU syntax/types remain Flutter gen-l10n's responsibility. This guard does not assess translation quality or enable languages. |

## Evidence and boundaries

Evidence under ignored `.local/verification/preferences-reminders-20261115/`:

| Run | Observed result |
| --- | --- |
| `055430` | Clean analyzer and 48 focused checks for the prior static-wrapper increment. |
| `064547` | Clean analyzer and 23 focused checks; actual offline assets loaded and nine script samples rendered at body/9.5pt caption sizes. Image inspected, including Assamese ৰ/ৱ and Urdu RTL. |
| `065359` | English date/action labels and admission gate: clean analyzer, 4 generator checks and 21 focused app checks PASS. |
| `065540` | Form/search increment: clean analyzer, 39 checks PASS. One requested test path did not exist, so the command failed overall. Correct path is `test/enrolled_trip_page_test.dart`; its follow-up was deferred by TripMate's lock. Original result retained. |
| Lightweight Python validation | 11 generator/validator checks PASS; current English/Hindi catalogs each have 370 entries. Initial ICU-regex false positive retained in session output, then fixed by explicitly leaving formatted ICU parsing to Flutter. |

The six typed-message call sites, new Hindi catalog and `localized_messages_test.dart` were added after `065540`: **generation, analyzer, typed-message tests and trip regression remain NOT_RUN** while another workspace job holds the resource lock. No new public APK, phone install or web build is claimed. The previous 424-test full run remains scoped to the earlier reminder implementation.

## Next acceptance work

1. When the shared slot is free, run the prepared guarded locale job: inventory/sync, Flutter gen-l10n, targeted formatting, analysis, typed-message/privacy/font/form/trip/reminder tests. Corrected job is ignored `locale_gate_check.py` in the evidence folder above.
2. Finish app-owned type/enum/runtime/error/native strings, localized search aliases and the seven remaining translations. Do not translate saved names/custom types/content or mirror document pixels.
3. Exercise complete workflows with actual translations, long text and Urdu RTL; inspect responsive renders and verify locale persistence/cancel behavior before admitting languages.
4. Rebuild localhost after a coherent passing slice. Phone cleanup and remaining delivery checks are recorded separately in [native reminder evidence](native-reminders-2026-11-15.md).
