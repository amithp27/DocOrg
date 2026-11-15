# Localized home search — 15 November 2026

Continues the language slice after tested checkpoint `554c957`. Root is the sole writer. No phone, file intake, cipher/key/wire-format change or external service. Portable/controller checks nowPASS; home UI checks alsoPASS inside the later full app run. Overall planning integration remains open for separate layout-test updates.

The home index receives optional public document-type labels alongside the existing English type label. It keeps the user's query unchanged, so a member/document named the same as a translated type can still match. A custom type remains saved text. Aliases are added when building the existing session index, rather than rescanning the wallet or replacing query text on every keystroke.

| Boundary | Intended behavior / prepared check |
| --- | --- |
| Portable record | Up to8 aliases, each nonempty, at most128 runes/256 UTF-16 units, without control characters; copied into an immutable list. Existing record construction remains valid. |
| Query | Localized and English labels participate in the existing substring search; family/type intersections, timestamp ordering and bounded cursor behavior remain unchanged. |
| Update | Controller copies validated label configuration, rebuilds only the in-memory index and preserves the query, wallet head and active wallet action. Equal configuration is a no-op. |
| Custom type | A stored custom type receives no inferred translation, even if its text matches a built-in type. |
| Locale binding | Wallet binds the current interface labels after the frame; default English adds no redundant aliases. Idempotence avoids an update loop. |
| Lock | Existing index/visible-record revocation remains in place. Public interface-label configuration can be reused after unlock; no plaintext search index is written to disk. |
| No storage/auth side effects | Controller/UI checks compare encrypted objects and head, assert no extra unwrap, and preserve raw mixed-script names. |

Prepared developer tests:

- `experimental_metadata_index_test.dart`: Unicode aliases, ordering/person/type intersections, replacement/cursor invalidation, immutable inputs and bounds.
- `experimental_wallet_controller_test.dart`: unchanged head/ciphertext/action, no extra unwrap, no-op configuration, invalid update preservation, relock/reopen and custom-type isolation.
- `enrolled_wallet_page_test.dart`: actual Hindi/Malayalam home searches, English fallback search and unchanged entered query/data across a locale change.

Exact next command: `python3 tools/resource_job.py -- python3 tools/check_localization.py --search`. The tracked runner formats the owned paths, runs core index/controller checks, analyzes the app and runs wallet/trip/form/localization UI regressions with one worker. Add `--full --web` after focused checks pass for the integration gate and preview refresh. It must remain under the shared guard. Do not count prepared tests as PASS or apply the earlier443-test result to this later source until execution succeeds.


Execution state: the first two guarded attempts were memory-deferred. A bounded foreground wait then made six availability checks; all were deferred, no test command started, and the waiter exited75. Final observed macOS pressure level2 (normal required1); free percentage50% alone did not override the pressure guard. The waiter has ended. Current web preview still corresponds to the earlier tested language slice; no native/app data changed.


### Execution update

`.local/verification/localization-20261115T115201712888Z`: core-index/controller/analyzerPASS. Later full planning run124018:168core and749crypto/10SKIP pass, including these aliases. Both actual translated home-UI cases passed in app434PASS/15FAIL; failures were separate trip viewport/first-name expectations. No alias persistence/auth side effects observed in these checks. Earlier resource deferrals above remain historical. Preview has not yet been refreshed for this later source because the full app gate refused staging.
