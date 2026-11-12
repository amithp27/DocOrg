# Resume DocSafe

Updated 12 November 2026. This file is the compact recovery packet; README and the implementation checklist carry product status. Detailed history is in project-log.md.

## Authority and constraints

The user explicitly resumed DocSafe and requested optional login with Skip, indexing, stress/performance, and consistent UI/UX. The later request adds existing-types-only filters, flexible creation/app switching, strict document View locking, bottom unlock, right-aligned trip actions, centered document name/actions, and a README encryption diagram. Continue through checkpoints. Usage tracking and recurring security reviews remain OFF.

This authority is DocSafe-only. Do not alter other projects, global execution settings, accounts, billing or production services. The installed engineering-team managed EXECUTION.json remains STOPPED; no managed agents were dispatched. Root was the sole writer. The old security_review agent is completed and supplied historical Share-component QA only; it did not review this slice. Independent release review/QA remains outstanding. Never claim release admission from parent tests.

Heavy jobs must use tools/resource_job.py with the stable shared workspace lock, one worker/compiler, Gradle workers1/heap2GiB. Do not overlap TripMate, unlink the lock or kill unrelated processes. Normal sandbox escalation was needed for lock/process/memory/socket access and was granted. Several busy-lane deferrals were respected. No emulator or physical phone tests ran in this slice. Preserve the four untracked user color-reference PNGs; do not stage, delete or hash them. Keep legacy paths/package/signing identities for data preservation.

## Active UI follow-up — in progress


## 12 November — Latest UI install, documentation and stress queue

User refined the final layout: center home and trip filters; put Document in the SAME centered trip filter row; use a centered 3×2 grid of square document action cards instead of the earlier single-line arrangement. No schema or encryption-code changes. Updated APK compiled and was installed with adb install -r on S24 without clearing app data: source-pilot-app-20261112T111338727970Z, SHA2569aea756467874d9c9272f27a6754d97f1642f651a37ec45b20d975c307f97be9. User explicitly asked to install first and run the full suite afterward. Phone wake setting restored successfully. Earlier short Home-and-return checks passed for an empty new-trip form and saved trip; these do not cover every native lifecycle case. Intermediate UI layouts were compiled/tested at327PASS, but later square-card revision's post-install suite was326PASS/1FAIL/1opt-inSKIP:320-wide/200% text caption overflow. Root bounded captions to two lines and set1.15 line height; this source correction has NOT yet been validated or rebuilt. Do not reuse the installed APK as evidence of that correction.

README now foregrounds safety with a plain-language protection table and upload/view/download diagram, plus a separate source-traced technical key hierarchy,64KiB/DSSF framing breakdown, storage/publication/decryption/recovery flow and implementation boundaries. Revised docs preserve exact KDF contexts and distinguish encrypted file keys from Keystore keys. All4untracked color PNGs untouched.

User additionally requests performance/stress/corner tests. Prepared .local/verification/run_post_ui_stress.py: focused grid+trip controls, analyzer/full app,500-cycle encrypted RAM controller test, supported native Amith workloads, captures/web and pilot/normal builds. Two actual attempts were deferred by shared heavy-job lock; no lock bypass. No new stress results claimed. Exact next action: guarded run of that script once shared lane is available; fix any failures from actual diagnostics, then replace delivered APK (and install if still connected), refresh preview, report scopes, update handoff/checkpoint. Current source is dirty WIP overe088; active tests/builds owned by this root are terminal. Preview server retained.

## Source and artifacts

User-facing APK copy: `build/DocSafe-android-debug.apk`, with source/hash metadata in `build/DocSafe-android-debug.json`. Prepared from the verified matching pilot without recompilation; no phone installed or data changed. See project-log APK delivery entry.

- Code checkpoint: c1cdf3d5ef21f7462860a130b4898021c0a9fc06, main. Later changes are documentation and the opt-in capture fixture; inspect actual Git HEAD/status before resuming.
- Latest APK report: .local/verification/source-pilot-app-20261112T100005761121Z/report.json. Both compile successfully, with copied manifests, BuildConfig and actual compiled source-gate checks.
- Input pilot APK: same directory/docsafe-source-pilot-pilot.apk; SHA2568780811c0a8a47a9b54afaa10f3f0478891af8a20067f8ddf06e50d93add2255. Debug/enrolled target only; genuine hardware custody unchanged.
- Ordinary APK: same directory/docsafe-source-pilot-normal.apk; SHA2564165ced5f44c42feab3e003339b9fc0155623d78f158b3cdfcfdb37bb34cb593. Native input gate false; normal shared build output restored. Each APK150412694bytes DEBUG, not store-download size.
- Local server session43342 serves apps/docorg/build/web-ui-review at http://127.0.0.1:8765/. Latest build/runtime staging completed; HTTP200/no-store checked. Browser-control host was unavailable. Actual shared-widget renders, not a live-browser walkthrough, were inspected at390x844 and1280x900.
- Capture folders: .local/verification/docsafe-final-ux-layout and docsafe-document-ux-layout. Final document/edit/locked/login/trip states were visually inspected. Data/providers/downloads in this web review are explicitly fictional and RAM-only.
- Local checkpoint/bundle manifest is under docs/checkpoints; optional .local/verification/docsafe-latest-checkpoint.json records the final saved commit/bundle when created. Local Git/bundles are not off-device or runtime-wallet backups.

## Implemented and verified

| Criterion | Result and scope |
| --- | --- |
| Optional login | Skip creates explicit local profile access without provider identity/token/cloud authorization. Vault unlock remains separate. Configured Google adapter exists; owned Google/Apple registrations are not set up. No fake provider fallback in real builds. |
| Session indexing | Controller rebuilds the portable metadata index from an authenticated listing, searches without repeatedly sorting IDs, updates after mutations and clears on lock. Standard/custom labels and family names are searchable. No persistent/plaintext database. |
| Filter/layout consistency | Folder filters contain actual saved types, including distinct custom types and selected-family scope. New-document type chooser remains full/addable. Shared search has clear/reset, explicit family/type/sort and keyboard focus. Trip controls align right; document title/actions center; appbar alignment is explicit. |
| Editing and creation | Document-name Edit uses the existing exact-head encrypted rewrite; IDs, payloads, keys, ownership, type, links and creation dates are preserved. Index refresh and stale-head refusal tested. First-run empty-wallet creation retains failed cleanup and preserves uncertain publication. |
| Background policy | Two-minute idle metadata/form grace; no initial picker re-lock. Private View conceals/locks immediately. Active work, device screen-off, logout/manual Lock and deadline expire access. Late work while backgrounded is revoked before reading input. Android independently denies background vault IO, binds a monotonic deadline to the exact idle owner and checks expiry/device lock on resume. Failed source cleanup remains owned. Real-device behavior is still pending. |
| Documentation | README status cleaned up, simple upload-to-decrypted-download Mermaid workflow added, costs/test names/intents retained. Checklist, account design/provider boundary, index authority and Amith ledger updated. |

## Actual checks and evidence

- Full Flutter:321 PASS /1 explicit opt-in capture SKIP, final-ux-full-app.log. Full crypto:716 PASS /10 explicit opt-in SKIP, final-ux-full-crypto.log. Focused crypto on Chrome:60 PASS, final-ux-crypto-chrome.log. Earlier domain139 VM/Chrome remains valid for unchanged production domain code.
- Focused new policy/rename/source checks:60 crypto and36 Flutter PASS. Native exact-owner/clock/deadline proof:14 assertions PASS, ux-grace-native-proof.log. Android pilot compile and clean app/crypto analysis pass; these are not native Activity/runtime or hardware acceptance.
- Final captured document/edit flow passes; final-document-capture.log. Web rebuild/local vendor-runtime staging and actual pilot/normal compilation pass; final-ux-* and final-android-artifacts.log. Only extra capture-fixture formatting check was later resource-deferred; its code compiled and executed successfully.
- 100k metadata-only/ten-year/100-person workload: build276ms, first-page p950.067ms, no-hit89.787ms. 10k no-hit p956.608ms. This does not increase encrypted-wallet capacity.
- Supported Amith native-filesystem run: six cases P01/P02/P05/P06/P09/P17 plus127-import/128-history boundary PASS;462 generated imports overall. P18/P19 each require150 records and were explicitly SKIPPED. Actual phone/UI/large-file/scale/migration acceptance is not implied. Report amith-host-20261112-login-index.json.
- Encrypted RAM-session trial500 cycles PASS. Fifteen-minute soak PASS:900.076s,8575 cycles,343 unlocks,172 verified views, saved head/names preserved. Query/filter/sort plus oracle p953.019ms, unlock16.290ms, view22.147ms; sampled post-setup RSS~210MiB, parent peak241.2MiB. Reports wallet-session-stress-500.json / wallet-session-soak-15min.json. It compiled before later lifecycle/rename additions and had no complete source freeze; development observation only. Later new-policy regression is the separate321/716/60 evidence above.
- Documentation validator:143 Markdown files /163 boundary IDs PASS; no external-link/Mermaid/browser/security conformance claim.

Failures were diagnosed before retry: obsolete extra-unlock expectation and invalid paused→resumed test sequence were corrected; a text-tap warning was corrected to the actual menu item. The screenshot fixture first stalled on filesystem IO in the fake clock; only owned Flutter process11767 was interrupted. Its exit0 was NOT credited as a pass. The corrected real-async/synchronous-file fixture passed. Earlier keyboard diagnostics remain in local logs. No recurring review loop or duplicate agent launch occurred.

## Remaining work and exact next action

The app is experimental. Persistent encrypted projection/JNI ownership, authoritative paging/history adoption, scalable preservation/migrations and complete recovery remain unfinished. Keep128documents/512assets/64KiB catalog/128history guards; do not raise them because an in-memory100k benchmark passes. Full retained verification makes mutations increasingly costly; native100-file import p95 was roughly306–352ms. Do not weaken verification to claim speed.

Next INTERNAL action: reconcile Git/guard and the persistent-index-projection authority, then implement the next bounded source-bound persistent metadata/worker slice with preservation and query tests. Continue independent work without waiting for a phone. Phone validation stays LAST: genuine S24/Pixel prompts, new grace/expiry/screen-off, private View, real Select/Capture/export/recovery. Do not bypass emulator hardware rejection or automate genuine user presence. Google/Apple live configuration remains externally blocked; do not re-ask or invent registrations. Full S01–S10/P01–P25 app acceptance, two-hour soak, large mixed files/low-space/version tests and iOS/full-browser/OCR/localization remain open.

No active owned heavy job after artifact completion; all listed test/build sessions returned terminal results. Keep the lightweight preview server. Check actual liveness/other project ownership before new execution. Model/effort/token/cost telemetry was not available; no usage polling or savings claims. Efficiency corrections: reuse unchanged scoped evidence, use precise widget finders/valid lifecycle sequences, isolate real async fixture IO, and serialize every heavy operation.
