# Language implementation — 15 November 2026

Root-authored implementation and developer verification. No independent QA or complete language delivery claim. The user ended phone availability and resumed TripMate; heavy work must yield to its shared resource lock.

| Item | State |
| --- | --- |
| Language admission | Explicit `docSafeReadyLocales` gates app startup, restored locale hints, profile picker and controller. Generated draft catalogs cannot enable themselves. English remains the only enabled language. |
| Static interface | English catalog expanded from 264 to 395 messages; explicit wrappers preserve saved text. Action captions/tooltips, record-date labels, form labels and search controls are covered. |
| Hindi and Malayalam | Each draft covers all 395 current catalog entries, including six typed messages and 17 built-in document types. Neither is selectable: remaining interface/native coverage and layout/language verification are incomplete. The other six translated catalogs remain pending. |
| Dynamic interface | Six typed ICU messages cover file counts, trip/folder totals, replacement confirmation and custom-type suggestion. User names/filenames pass as unchanged parameters. Flutter generation/analysis and typed-message tests pass. Saved names and filenames remain unchanged, including braces and mixed scripts. |
| Document types and validation | Built-in types localize in document/trip views; custom types remain saved text. Trip/picker queries accept localized and English types. A locale change refreshes a selected type while preserving an unfinished search and friendly name. Eight document-validation/viewer messages are wired; remaining runtime/native/home-search work is pending. |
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
| Lightweight Python validation | 11 generator/validator checks PASS; English/Hindi catalogs each had 370 entries at that checkpoint; current English/Hindi/Malayalam each have 395. Initial ICU-regex false positive retained in session output, then fixed by explicitly leaving formatted ICU parsing to Flutter. |

Later guarded runs:

| Run | Observed result |
| --- | --- |
| `090644` | Generation, clean analyzer and 51 focused app checks PASS, including the corrected trip suite and typed messages. A progress message initially said55; actual receipt is51. |
| `091056` | Two analyzer findings: unused import and missing braces in a new test. Fixed; failed receipt retained. |
| `091130` | Generation, catalog checks, clean analyzer and57 focused app checks PASS for built-in types and locale-switch preservation. |
| `091759` | Eight additional validation/viewer messages: generation, clean analyzer,11 Python checks and57 focused app checks PASS, including an actual Malayalam validation error. |

Full integration run `.local/verification/localization-20261115T091946465406Z`:

- Flutter generation, catalog validation,11 Python checks and analyzer PASS.
- **443 app tests PASS**, including opt-in stress and30 responsive captures.
- Host stress:500 measured searches; p50=5.816ms, p95=9.303ms, maximum15.905ms. Full test-process peak583.3MiB against768MiB budget.40 ordinary documents preserved through100 coalesced name edits and15 portrait replacements; one final portrait and0 unexpected auth prompts.
- Web debug build and pinned review-runtime staging PASS; existing localhost returned HTTP200/no-store. No new server launched. Latest staged source includes these localization changes; English remains the only enabled language.
- Inspected390px document,411px trip and offline-nine-script renders: centered3×2 actions, inline trip header controls, traveler info, filters/Document action and date footer remain readable/aligned. This is representative visual inspection, not all-locale/device acceptance.
- Commands, exits, durations and before/after source SHA256 receipts are in the run folder. Host measurements are not device FPS/battery or fullP01–P25 capacity; do not infer a speed improvement from earlier runs with different environments.

No new regular APK or phone install. These are developer checks; no independent QA or complete locale delivery claim.

## Next acceptance work

1. Reproducible focused gate: `python3 tools/resource_job.py -- python3 tools/check_localization.py`; add `--full --web` for one-worker full regression, stress/render captures and a staged localhost build. The runner requires the shared lease and records commands/exits/source hashes under ignored `.local/verification/localization-*`. Do not bypass the guard.
2. Finish app-owned type/enum/runtime/error/native strings, localized search aliases and the six remaining translations. Do not translate saved names/custom types/content or mirror document pixels.
3. Exercise complete workflows with actual translations, long text and Urdu RTL; inspect responsive renders and verify locale persistence/cancel behavior before admitting languages.
4. Current localhost was rebuilt and verified after this passing slice. Phone cleanup and remaining delivery checks are recorded separately in [native reminder evidence](native-reminders-2026-11-15.md).
