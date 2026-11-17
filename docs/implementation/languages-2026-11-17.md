# Nine-language delivery — 17 November 2026

Authorized continuation: finish pending implementation, including the agreed English/Hindi/Malayalam/Tamil/Kannada/Assamese/Bengali/Gujarati/Urdu set. Root sole writer; no agents/quota tracking. This is developer verification, not independent/native-speaker or public-release certification.

## Product and experience assessment

| Perspective | Decision |
| --- | --- |
| Product | Make the first nine genuinely selectable; do not present a partially English catalog as complete or add hosted translation dependencies. |
| Engineering | Keep translation catalogs and native labels deterministic/offline, with exact key/parameter parity and an explicit admission list. Private language preferences remain encrypted; a nonsecret code hint supports pre-unlock native prompts. No document/data/schema/crypto changes. |
| UX | Search language names/autonyms/codes; selecting applies immediately after persistence, Cancel leaves settings unchanged, restart restores the preference. Names, custom types and document/photo pixels stay unchanged. |
| UI | Reuse shared typography/fonts and platform calendar translations; verify RTL, native labels and320/390px100%/200%text. Isolate numeric progress ratios asLTR; give large-text task headings their own line. |

## Implemented source

-485messages per locale in all nine ARBs, including six typed count/name templates. Added explicit bounded extraction of app-owned error/progress assignments and recovery result messages. Wrapped profile/recovery/task validation presentation without applying translation to saved values.
- Built-in types, search-scope labels/tooltips, static controls, contextual reminders, recovery and error states use the catalogs. Brand names, standard acronyms and OS-owned permission/settings text retain their proper platform behavior.
- Generated native Android authentication titles/subtitle and private reminder channel/body from the same catalogs. Helper reads only the whitelisted public language hint; it creates a configuration context without recreating the Activity or changing key/auth behavior. No external translation service or document parsing.
- Explicit9-locale admission in source after direct catalog/UI/native compilation checks. Selection/persistence/reopen developer acceptance passes; no new language-enabledAPK/public build delivered yet. Seven existing licensed Noto fonts retained; no added runtime dependencies.

## Actual checks

| Evidence | Result / limits |
| --- | --- |
| `type-alignment-20261117T085748Z` | AnalyzerPASS,67UI PASS/1date testFAIL. Picker normalized to local calendar dates while test compared instants; corrected to compare ReminderDay components. Corrected trip file7PASS. Existing source/data behavior unchanged. |
| `nine-languages-20261117T092905Z` |22PASS/16test harnessFAIL: only the home subtree used the draft locale, so pushed routes returned to English. Corrected harness to own a locale-scoped Navigator. Failed receipt retained. |
| `nine-languages-20261117T093055Z` |485-key catalog structure/generation and analyzerPASS;38UI/typed/privacy checksPASS, including18real wallet/trip/task cases across9scripts and2text scales. Inspected Urdu/Tamil/Assamese PNGs. Visual review caught RTL progress reversal and cramped large-text Tamil heading despite no overflow; fixed rather than treating a green test as full UX acceptance. |
| `nine-languages-20261117T093337Z` |38PASS after ratio/header changes; fresh renders inspected. Large-text heading then received full-width treatment to avoid an orphan final glyph; final rerun pending. |
| Native generator/validator unit checks |15PASS: catalog boundary/parameters, missing native message refusal, invalid locale refusal and literal Android escaping; no English fallback for missing native translations. |
| First native compile |FAIL: direct Gradle invocation omitted Flutter's installed-NDK properties and injected a second native-build path. No app/toolchain workaround applied. |
| `trip-planning-native-20261117T093918Z` |Actual debug Kotlin/resources compilePASS with installed-NDK properties matching Flutter;29native calendar/namespace checksPASS. NoAPK packaging/install; existing publicAPK hash unchanged. |

The094826focused run passed48cases and failed one harness reopen: the page owns/disposes its controller. The test now recreates a controller over the retained encrypted store. Its next run exposed a debug-platform teardown invariant; reset before completion. Final focused profile workflowPASS: all nine choices persist, Cancel leaves the head unchanged, fresh-controller reopen restoresUrduRTL, raw names/ciphertext remain unchanged, and no extra unwrap occurs except deliberate reopen. No production ownership change.

Full integrationPASS `.local/verification/localization-20261117T095237860084Z/`:480app tests,15Python checks, analyzer,39layout+18language PNGs, bounded hoststress, web build/stage.365source hashes unchanged. Search500samples p50=6.012ms,p95=9.419ms,max35.395ms, process peak625.016MiB<768MiB hostbudget;40ordinary files preserved,0extra auth. Inspected Tamil200%/UrduRTL and390px profile/tasks/range calendar. Localhost8765HTTP200/no-store and served index/mainJS hashes match output. Android packaging subsequently memory-deferred before build; publicAPK unchanged. Native-speaker/independent review and phone acceptance remain release gates.

English frozen translation workbench is ignored `.local/verification/language-completion-20261117/`: en-index480, eight six-language TSV chunks, strict assembler and57Hindi/Malayalam expansions. Canonical deliverables are the tracked485-entry ARBs; five later scope labels were appended directly to all catalogs. Do not rerun the old480 assembler over the expanded catalogs. `tools/generate_native_localizations.py` is the reproducible native generator; `tools/check_localization.py` now invokes it and its tests.
