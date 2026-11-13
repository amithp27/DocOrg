# UX follow-up — 13 November 2026

Root heuristic review and implementation checks; not participant research or independent QA. Scope: the latest camera, portrait, family action, home add and brand refresh requests. Existing product decisions and encryption format are preserved.

| Request | UX decision and implemented behavior | Evidence |
| --- | --- | --- |
| Automatic camera permission | Keep, at camera entry after choosing Capture. Request only when missing, once per entry; already-granted permission opens preview. Avoid a surprise permission request on general app startup. Denial keeps Select/Cancel available. | Native build; fresh API35 emulator automatic permission → allow → generated capture PASS. Final same-APK first-use/granted/cancel/deny cases all PASS after memory recovered. |
| Family Remove | Keep trash-can with small Remove caption; final user choice supersedes minus. | Account/workflow regression and responsive renders PASS. |
| Enlarge profile portrait | Keep tap-to-view; separate Photo control adds/changes it. Saved private thumbnail enlarges without an export or another authentication prompt. Family profile portraits follow the same rule; member-selection faces still select members. | Self/family expand/close, no extra key unwrap, revocation and disposal regressions PASS. Saved portrait is bounded to 128px; enlargement cannot restore original photo detail. |
| Portrait and full name together | Keep one responsive row and remove the redundant name below the self avatar. Family/tagging faces retain names. | 320/390/1280 width and 200% text tests PASS; inspected390px profile render. |
| Smaller home plus | Keep26px glyph/4px strokes inside existing64dp touch target. Document/Trip icon choices and captions remain. | Menu/action semantics regression PASS; responsive renders. |
| Clickable logo/name | Keep one accessible Refresh wallet action. It performs a read-only refresh, clears search/member/scope, preserves sorting/session/data and prevents concurrent refresh. | Enrolled-wallet test verifies refreshed list, preserved head/documents and no extra unwrap. |
| Trip locked after Save once | Defer as explicitly requested after successful user retry. No cause or fix claimed. | Not reproduced; automatic workflow/background/view locks remain disabled. Key/error invalidation still fails safely. |

## Checks and boundaries

- Analyzer: clean. Full app suite: **388 PASS /2 opt-in SKIP**; targeted latest UX/account/workflow run:33 PASS.
- Responsive capture suite:30 renders at 390/411/1280px; profile inspected at 390px. Layout tests are separate from native hardware acceptance.
- Compiled host native-adapter checks: archive10, handoff17, restore-file20 PASS. Android JNI has separate S24 evidence in the [physical report](physical-workflows-2026-11-13.md).
- Normal Android pilot build: PASS; genuine entry authentication retained, isolated-test bypassfalse, private provider/non-backup manifest assertions PASS. Final APK replaced at `build/DocSafe-android-debug.apk`:69,980,663bytes, SHA256 `20104212e974de243755f31518c32339d9faf91970d14ee4125ea2454a98bf32`. Signing certificate matches the preceding APK. Phone disconnected; this newer artifact is not installed there.
- Earlier camera test failures were harness failures: fresh permission state needed an explicit package-service query; device template420dpi overrode the intended240dpi, leaving183dp width and clipping system permission buttons. Corrected fresh AVD verifies240dpi/320dp before input. Automatic permission/capture then passed in 12.7s. That run deferred further cases at a non-normal memory-pressure signal; owned emulator joined and disposable AVD removed. After recovery, the fresh final-APK run passed all four cases (13.4/8.7/11.7/12.3s), restored permission flags and removed its AVD.
- Scope-bound prior core/crypto/stress evidence remains valid for unchanged source. Complete capacity/device matrix, independent release gates and production admission remain open.

Ignored detailed evidence: `.local/verification/physical-workflows-20261113/ux-delivery-20261113T174448Z/`, .local source checks in `ux-followup-corners.log`, `.local/verification/workflow-validation-20261113/emulator-20261113T175844Z/`. Final camera evidence: `.local/verification/workflow-validation-20261113/emulator-20261113T180402Z/`. Delivery/signature/source-identity receipt: `.local/verification/current-ux/final-delivery.json`.

The broad pipeline ends FAIL at its earlier camera attempt; it is not relabelled PASS. Later criterion results supersede only the named failing criteria.

Packaging note: unused Vulkan development layer is excluded. A fresh Gradle package-task output removed incremental ZIP holes, reducing the candidate from 101,659,183 to 69,980,663bytes; this is not a prediction of final release download size. The tiny archive JNI and all required native libraries remain; final ARM64 ELF/ZIP alignment checks passed. No source-format/encryption change was made for this cleanup.
