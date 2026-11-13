# Resume DocSafe — 13 November workflow slice validated locally

## Authority, ownership and state

User authorized listed profile/trip/intake/portrait fixes, thorough control/CRUD regressions, stress/performance, isolated invasive tests, then final verification. Root sole writer on `main`, starting `4edb60c`; source/docs/tests/tools are checkpointed by the commit containing this handoff. No managed team/agents, quota monitoring, paid service or new OAuth configuration. Existing user data/signing identity/four color PNGs preserved. Shared memory lock remains mandatory; one worker, no emulator/compiler/build overlap. Project policy is still local-only Android-first; portable Android/iOS/web core.

## Completed

- 36 dp traveller faces; separated profile/family/preferences; 700 ms name autosave, latest-edit/Back/invalid/uncertain-save handling and no-op normalization. Initial profile uses Continue after persisted name; later entries go home.
- Optional family Select/Capture photo staged before Save; encrypted internal portraits hidden from ordinary documents, same logical portrait replaced, immediate new decoded pixels/no extra unwrap. Portrait-only removal works; linked real data still protects member removal.
- Reproduced/fixed slow portrait-read intake closure and reserved internal custom-type invisibility. Wait-for-idle joins work without unlocking. Metadata Save remains head/generation-bound.
- New/saved trip Wallet(existing files) vs Select/Capture(device input); saved file/link/reopen/cancel. New family master IDs stay under Traveller IDs, old explicit nontraveller links retained.
- VISA optionally skips/links existing/creates trip; abandoning new trip preserves saved VISA. Lock icon + Tap to unlock and Save icons consistent. Requested entry-only policy unchanged; automatic workflow/background/view timeout locks remain disabled.

## Actual evidence (author checks, not independent QA)

Detailed criterion/control mapping: [workflow validation](implementation/workflow-validation-2026-11-13.md).

- Final `regression-20261113T123747Z`: analyzer clean, 372 app PASS / 2 opt-in SKIP.30 targeted journeys included; separate extra-negative first compile failure retained, corrected getter/selector retest30 PASS / 1 SKIP.
- `delivery-20261113T123151Z`: current-source UIstressPASS, responsive capturesPASS390/411/1280 (actual PNGs inspected), web/APKbuild0. All production hashes identical to final regression.
- `run-20261113T111848Z`:140 core PASS / 721 crypto PASS / 10 opt-in SKIP, seven supported Amith host workloadsPASS/two unsupported SKIP,500-cycle session stress and 10k five/ten-year metadata timings.All 83 shared-library hashes still match final source. Earlier interrupted UIstress report is explicitly incomplete, not PASS; successful fresh UIstress supersedes it only in that scope.
- Final UIstress500queries/100rapid name edits/15portraits,40originals preserved,one current portrait,zero extra auth; p9512.674ms/peak386.7MiB(test host). Session query p95 3.415 ms / 100 files; full phone/FPS/CPU/thermal/battery unmeasured.128-record/history guard unchanged; full P01–P25 capacity acceptance open.
- Four offline ciphertext tests:129 wrong keys, correct-key positive control, wrong context, 108 mutations, encrypted catalog markers/wrong-root refusal. Bounded tests,not cryptographic unbreakability proof.
- `emulator-20261113T120952Z`:14 ordinary separate-UID checks PASS, no permissions; known target canaries/hash invariance and own-IO control. Native source/view/camera capture/cancel/denial PASS. Probe/canaries removed; owned fresh 1 GiB API35 emulator joined and AVD removed; existing AVDs/phone untouched. Earlier memory/prerequisite failures retained, not counted as denial passes.

All raw logs/reports remain ignored under `.local/verification/workflow-validation-20261113/`. Preserve them; local checkpoint/evidence is not an off-device backup.

## Artifacts, processes and open gates

Final local/public APK `build/DocSafe-android-debug.apk`,150,412,771 bytes, SHA256 `4f15d57a98db905f2077d1011ad60a8f30c03e9473a365c23429a368f0df03d4`. Metadata beside it; build report `.local/verification/current-ux/phone-20261113T123329Z/report.json`. Manifest/Dex/libs/provider XML (22 entries) and native source unchanged from emulator APK 944cb6b8; native evidence reused only for those components. No phone connected, so prior installed/Downloads2dad3142 remains unchanged. No phone wake setting changed this turn. No heavy job or emulator remains; existing lightweight localhost server serves refreshed RAM UI review (HTTP 200/no-store). Preview resets on refresh, not persistent web storage.

User explicitly deferred phone checks until later. Do not request connection or poll for a phone until the user resumes this validation.

Pending physical checks: install-r preserving current wallet; genuine entry auth; actual device profile/family photo, trip Select/Capture/Wallet, VISA optional link/cancel, Download byte equality and legitimate-recipient read-through/grant isolation. Do not bypass prompts,inspect personal files,clear data,change signing keys or send shares to anyone. S24 serial RZCXA0ZBSNL; ADB `.toolchains/android-sdk/platform-tools/adb`.

Other open product/release gates: owned Google/Apple OAuth registrations,encrypted persistent paging/preservation migrations and history compaction,iOS custody/runtime,persistent browser vault,OCR/translations,new-device/provider/recovery matrix,larger Amith/device workloads,independent QA/release. No full release or exhaustive-security claim.

## Exact next action

Phone validation is deferred by the user's latest instruction. Preserve the prepared APK and existing evidence; do not install or request authentication now. For further implementation, select an independently ready item from the checklist and reconcile Git/process/memory state first. Once the user explicitly resumes phone testing, check ADB availability, verify final build/source hashes, and install in place without clearing data. Existing `.local/verification/current-ux/install_latest.py` expects an older validation schema and must not be run unchanged. Do not repeat completed stress/emulator checks without changed code or a concrete gap.
