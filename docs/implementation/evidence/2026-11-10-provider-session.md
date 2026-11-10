# Managed provider session candidate — 10 November 2026

Implemented portable `ExperimentalManagedAccountAdapter` and SDK-owned restore/logout events without credentials in the domain model. Matching restore may grant account/profile access; vault unlock is still separate. SDK null/error/closed/different-subject reports revoke rather than adopt a new identity. Late restored identities cannot cross a cleared/disposed epoch. Final observer callbacks cannot turn a superseded flow into reported success. Observer cleanup joins before another account flow.

Android Google candidate uses pinned official `google_sign_in_android`7.2.18 and platform interface3.1.0 directly. No custom token parser/OAuth protocol/cloud scope exists. Public configuration and explicit review admission are both missing/default off. `User` can trigger SDK restoration only when a configured adapter exists; normal app builds never manufacture an account. SDK returning-account flow may show UI; native vault relocking still applies. Apple configuration/service/native adapters remain pending.

The umbrella package7.2.0 was initially resolved, then rejected because its web plugin constructs a GIS loader at registration before app initialization/configuration. No browser with it was built/run; the final lockfile removes that package, web/iOS/GIS/http dependencies. The direct Android plugin has no web registration. Its native engine attachment registers a delegate holding client factories; credential requests remain behind the configured user action. Plugin/manifest inclusion is not proof of zero network behavior in every underlying platform library; live admission still needs review.

## Tests and results

| Test name | Intent |
| --- | --- |
| Managed SDK restoration | Accept only matching provider identities; absent sessions do not grant access. |
| SDK invalidation/change/error/closure | Revoke access without silently accepting a new account. |
| Late restore and observer revocation | Refuse stale results, including final pending-state notifications. |
| Joined logout | Clear profile access immediately, block new restoration while sign-out is pending. |
| Disposed account | Never start SDK restoration after disposal. |
| Google default-off config | Reject absent/malformed public IDs and avoid SDK initialization. |
| Google SDK adapter/init errors | Map subject only; initialize once; no fallback after failure. |
| Failed SDK logout retry | Keep local access locked and block login until explicit retry succeeds. |
| Encrypted data preservation | Restore a fictional account, fail/retry logout, reopen original encrypted profile/family/documents unchanged. |

Eight domain and six app tests were added. Full domain71 VM/71 Chrome and app95/analyzers PASS. Native generated Android build PASS; review APK `.local/verification/docsafe-google-adapter.apk` SHA256 `4d4b67753a9216fd6d281b98cda973d4e4364b0c41b6417ad915cea48217cbbd`. No phone installation/authentication in this packet. Final normal Android/web output restoration and plugin-exclusion checks are recorded in the project log.

Reproduce from `packages/vault_core`: `../../tools/dartw test --reporter expanded` and `-p chrome`; from `apps/docorg`: `../../tools/flutterw test --no-pub --reporter expanded`, `../../tools/flutterw analyze --no-pub`, and generated build `../../tools/flutterw build apk --debug --target-platform android-arm64 --no-pub -t lib/enrolled_wallet_main.dart`. Logs `.local/verification/google-session-*`, SDK focused tests `google-adapter-ui-joined-final.log`; resolved direct POM/AAR licenses/hashes `google-native-artifacts.json`.

Failed checks not credited: awaiting observer cleanup before attaching a pre-created failed adapter Future exposed old test failures; restored immediate handler attachment when no retired observer exists. Parent account disposal previously notified still-deactivating profile controllers; deferred it one microtask after root teardown, preserving immediate vault-key disposal. A fictional SDK stream created outside Flutter FakeAsync required explicit real-async close/join; one stalled full runner was interrupted by its exact session and rerun successfully. Lint/dead-code findings were fixed. No live credential errors were printed, no passwords/OTP were automated, and no SDK identity was fabricated in app code.

Remaining: owned public Google configuration and actual chooser/cancel/switch/expiry/offline/logout/cache/network/branding evidence; durable logout/session journal across process death; Apple capability/service/adapter and future iOS/browser integration. Failed-logout retry state is in-memory today, not a crash-safe sign-out guarantee. SDK storage and remote revocation semantics are not inferred from a wrapper interface. Keep live providers disabled until admitted. Package IDs/device keys and existing vault bytes remain unchanged.

Final consent/ownership review: leaving User during pending restore/sign-in revokes that route’s consent; late SDK identity cannot grant access. Account disposal joins an outstanding SDK call, and the native SDK bridge serializes requests across instances as required by its contract. New Back/late-identity and joined-disposal tests pass. Final logs are provider-final-{app,app-analyze,domain-vm,domain-chrome,domain-analyze,candidate-build,normal-build}. Browser output rebuilt with local renderer/CSP; no web plugin/GIS loader reference, normal/generated/release launcher checks pass. Google adds INTERNET and stock sign-in activities plus an exported revocation service guarded by the Google revocation-notification permission. Those new native surfaces need dedicated live/attack-surface admission; earlier separate-UID proofs do not cover them. No claim of zero network behavior in all underlying libraries is inferred from configuration gating.
