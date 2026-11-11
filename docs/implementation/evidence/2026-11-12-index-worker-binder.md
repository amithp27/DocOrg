# Generated Android worker lifecycle probe

12 November 2026 IST. This separate disposable APK simulates Binder ownership and queued work. It contains no SQLite/JNI libraries, wallet keys or user documents and does not change the normal DocSafe app. Session/source tokens and the32-byte `0xa7` pattern are public test values, not vault authentication.

## Implementation and review

Sources live under `tools/index-worker-proof/`; builder `tools/build_index_worker_probe.py` uses installed JDK21 / Android SDK36 build-tools36.0.0, javac/d8/aapt2 and ephemeral local test signing. No Gradle, network dependency, main-app data or production signing identity. Probe floor API24, target35; actual older-platform behaviour remains NOT_RUN. The manifest has no permissions, backup disabled, nonexported same-UID `:indexworker` and `:client` services. Only the generated director Activity is exported. Components are Direct Boot aware and results explicitly use private device-protected storage; no CE unlock is requested.

The director publishes its exact worker owner before death registration, then registers before BOOT/transfer. The worker similarly publishes its exact client owner before linking death, and does not admit transfer before registration completes. Every request binds generation/session/source/client Binder and same UID; input sizes, IO queue, request IDs and callbacks are bounded. These are lifecycle bindings inside a trusted generated test package, not authorization against compromised same-UID code.

Local revocation immediately prevents publication; server revocation clears the owned public buffer and rejects queued work. Simulated uninterruptible IO ignores interruption on its own thread. Binder control and dedicated-process destruction remain independent. Client cleanup ownership is retained until the exact worker death is observed. Disconnect, unbind, a close timeout or termination-request acceptance alone cannot release it. A process-wide consumption gate prevents service recreation from admitting another session while old work remains. Joined normal CLOSE retains an idempotent terminal acknowledgement/termination route if a reply is lost.

Pending worker/client bindings are owned before `bindService`, including the call's unsettled interval. Cancellation defers cleanup until that call settles; acknowledged unbind removes only that exact record. Exceptions remain retained. Static director state survives Activity instances and never silently starts a fresh run. Results require a new operator nonce; older results or boolean values masquerading as integer counts are refused.

Independent source review corrected service-recreation/unjoined-IO and lost-close-reply gaps, then an untracked pending-binding window. No further confirmed P1/P2 in the corrected protocol/director. Actual pending-bind cancellation, exceptional unbind and Activity recreation fault evidence remain open.

## Built and checked

Initial reviewed build `.local/verification/index-worker-build-20261111T220222694807Z-69297/report.json`: APK41357 bytes, SHA256 `d4c6abd3b2d8acf2e5070f68a93d6a384c280819ee2018f9977eaa4e4ee59a0c`. Source hashes match the current five probe files. Actual packaged manifest inspected: correct package, API24/35, private services/process names, Direct Boot and backup flags; no native libraries. Earlier build attempts compiled before later review corrections and are retained as historical artifacts, not current acceptance.

Javac retains the warning about system modules with `-source17` and deprecated `FLAG_SHOW_WHEN_LOCKED`; these do not establish API24 runtime compatibility. Seven disposable input/result guard tests pass; they do not run Android or validate the whole lifecycle. Subsequent attempts and the accepted scoped run are recorded below.

## Runtime acceptance and cleanup

The reviewed runner must hold the shared resource lease for the full owned API35 ARM64 emulator lifetime. It refuses an existing probe package, records cleanup ownership before installation and verifies exact installed APK bytes before uninstalling only this package. A fresh nonce, private public-only result, exact status/three groups, sufficient assertion count and no pending owner/binding are required. A terminal PASS additionally requires package/process absence, guest sync, restored awake setting and joined emulator shutdown. Failed or uncertain installs/cleanup must remain recorded.

Three planned groups:

| Group | Intent |
| --- | --- |
| Normal joined close | Confirm fresh worker refuses use, explicit BOOT/pattern transfer grants it, normal queued output is valid, retained output becomes stale after local revocation, an actual gated late DONE is rejected, and CLOSE can be retried before exact death. |
| Revocation during blocked work | Keep control reachable while IO ignores interrupts; reject duplicate/queued work, retain pending owner after close, refuse replacement and join exact worker death. |
| Client death | A separate client process registers and transfers the public pattern, then dies; the worker observes that client Binder death and terminates, while the director observes the exact worker death. Restart begins without authority. |

Unknown request validation is also exercised directly through the receiver validator; it is not an external malicious-app IPC test. Delayed real callbacks are dropped after revocation; no universal callback-channel quiescence is claimed.

Actual SQLite blocking/close, JNI/IPC secret copies, root-derived index keys, publication under failure, all lifecycle fault injections, crash artifacts, iOS equivalence and application admission remain separate gates. Amith's full application scale/performance/soak matrix remains pending actual workflows and supported capacity.

## Runtime attempts and current investigation

First owned run `.local/verification/index-worker-emulator-20261111T221005961246Z-69424/report.json` fails waiting for result transport: `run-as` cannot stat the CE directory before unlock. Activity launch succeeds; Binder groups are unobserved, not failed/passed. Exact package removal, awake restoration and emulator join complete. No unlock or root fallback was used.

A narrow generated-only transport replaces that CE-dependent read: the director emits fixed public status/counts/phase/failure-class/nonce, with no identity/session/source/key/document data, to a fixed tag. The host checks the installed package UID, filters to that UID/tag and a validated device-local launch interval, matches the fresh nonce and refuses duplicates. UID reuse is not an authentication boundary. Only similarly bounded AndroidRuntime diagnostics are collected on failure. This logging is test-only and must not be copied to the wallet. [Android logging contract](https://developer.android.com/tools/logcat).

Updated APK `.local/verification/index-worker-build-20261111T221540607929Z-69920/report.json`,41357 bytes SHA256 `6a7aac6f556bd3850141b63e3a413e380ef8c3a3cf6aafcb09941f8dc8a42071`, source bindings and nine build steps independently inspected. Eleven current temporary preflight/absence/UID/result guard tests pass, independently11PASS0.014s. Review also corrected an absence-check P2: failed commands with empty output can never establish absence. Preinstall/removal use successful exact package listings; process absence requires a valid successful list and normal PASS includes a probe-process positive control.

Second owned run `.local/verification/index-worker-emulator-20261111T221840420763Z-69992/report.json` receives a valid fresh generated result: `INCONCLUSIVE_OR_FAILED`, groups0/assertions12, phase normal, IllegalStateException. It fails before delayed-request acceptance. No Binder group is accepted. Source review finds no deterministic refusal caused by the preceding unknown-request check. Public step/RPC/pre-cleanup cancellation and source-origin diagnostics are being added before another bounded run; no checks weakened. Host verified removal/process absence, awake restoration and emulator join again complete. Component ownership remains deliberately retained in a failed director until external disposable-package cleanup; this is not application recovery admission.

## Accepted application-owned simulation

Diagnostic-only run `index-worker-emulator-20261111T222613339256Z-70276/report.json` shows Activity cancellation before any RPC (assertions2, activity_cancelled/failure_was_aborted true). That identifies an observer/director lifetime problem, not a Binder service defect. The public director is now application-owned: exact Activity detachment records diagnostics without granting/releasing authority; the same Run/nonce/bindings/lifetime Binder survive observers. Explicit revocation cases are unchanged. A once-per-Run45s Handler watchdog and host deadline/finite command timeouts remain; the Handler is scheduling-dependent. Expiry prevents PASS, and terminal success is atomic with watchdog exclusion. This is not production DocSafe foreground/background or forced-recreation evidence.

Current APK `.local/verification/index-worker-build-20261111T223222940344Z-70534/report.json`:45453 bytes, SHA256 `d2e64f9ef87c73e74ab23ee3630f3999154d7364da8b0a2e22774b95274e8adc`. Actual run `.local/verification/index-worker-emulator-20261111T223337052039Z-70581/report.json` is **PASS_BINDER_SIMULATION_ONLY**, three groups/56 assertions, phase complete, application-owned, deadline not expired, no pending owner/binding. Normal joined/idempotent close, actual gated late DONE rejection, blocked-work revocation/queued rejection/replacement refusal and exact worker/client death all execute. Observer destruction count0; no forced recreation claim.

Host logs verify installed exact APK/UID, fresh nonce/time/tag result, a live main-process positive control, uninstall Success, successful package absence/process listing with init and no probe, guest sync, awake1 restoration/readback and joined emulator shutdown. Package/awake pending flags are false. No main-app install/data, credentials or phone action occurred. Independent QA observes those saved logs, verifies APK and five source hashes/all nine build exits/compiled manifest, and replays11 mock tests (exit0,0.013s); it does not independently replay the emulator.

Next application slice: extract the bridge's exact cancellable metadata-query helper and test it against a separate generated provider, with valid/missing hints, projection rejection, honored cancellation and ignored-cancellation/late cursor closure. Keep native/Dart real-intake admission false. Keyed JNI/index and all wider lifecycle/physical/release gates remain open.
