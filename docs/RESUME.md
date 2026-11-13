# Resume DocSafe —13 November 2026 UX delivery

## Authority and safety

Root sole writer. No new sub-agents, no quota tracking. User explicitly stopped timestamp_compatibility; do not restart it or recurring security reviews. Keep concise progress updates at least every minute while active. Preserve user data/assets/signing/package identity. Heavy work must inspect processes/memory and use `tools/resource_job.py`; serialize one worker/build/emulator, hold its lease through emulator shutdown. Never stop TripMate tools. Local checkpoints are not off-device backups.

## Delivered now

Latest UX requests reviewed heuristically and implemented: automatic permission on camera entry only when missing/no second shutter tap; family Remove trash icon; self portrait/full-name responsive row without repeated self-name caption; tap saved self/family portrait to enlarge privately, separate Photo control to change; smaller26px plus inside64dp target; clickable logo/name performs read-only refresh/reset home query/member/scope without reauthentication, preserves sort/data/session. Family/tagging names and selection behavior retained. Profile preview uses saved bounded thumbnail, not original full-resolution photo.

Public APK **replaced atomically** at `build/DocSafe-android-debug.apk`, **69,980,663bytes**, SHA256 **20104212e974de243755f31518c32339d9faf91970d14ee4125ea2454a98bf32**. Normal package/auth bypassfalse; signing certificate matches previous public APK. Source/manifest/build flags verified, five ARM64 libraries ELF/ZIP16KiB alignment checked. Development pilot, not production release. Fresh packaging removed incremental ZIP holes/unused Vulkan development layer. Source artifact `.local/verification/current-ux/phone-20261113T180339Z/`; receipt `current-ux/final-delivery.json` under `.local/verification/`.

**Phone not updated to this new APK:** no device connected. Preceding S24 install/Downloads is eb5c2f4e… (85,227,383bytes), normal auth retained, data preserved. Its phone window ended17:14:36UTC; USB wake0 restored/read back, generated test apps/keys/archives/canaries cleaned. No foreground phone automation without renewed availability. Final eb5 UI bounds was NOT_VERIFIED because phone locked.

## Verification

- Full unchanged Dart source:388appPASS/2opt-inSKIP, analyzer clean;33 targeted current UX/account/workflow checks.30 responsive renders; inspected390px profile and411px add menu. New preview revocation/close/no-extra-unwrap,320/390/1280 widths/200% text, brand refresh and action-semantics coverage.
- Final APK camera on fresh owned API35 AVD: first-use permission/capture, existing grant capture, cancel, deny all PASS; original permission/user flags restored, emulator joined and AVD removed. Report `.local/verification/workflow-validation-20261113/emulator-20261113T180402Z/report.json` matches final SHA.
- Earlier camera failures retained: missing fresh override needed explicit service permission query;420dpi template overrode CLI, clipping dialog at183dp width. Fresh config now explicitly240dpi/320dp and verified. Corrected permission passed; one run deferred later cases on memory pressure, shutdown confirmed. After recovery final four-case run passed. Runner now returns nonzero for deferral to avoid treating incomplete gates as successes. Python in-memory syntax PASS; initial py_compile cache write was sandbox-denied, no product failure.
- Compiled host archive10/handoff17/restore-file20PASS. Restore-file stubs corrected to Activity inheritance; host publisher shims are not Android JNI acceptance. Earlier140core/732cryptoPASS/10SKIP and scope-bound stress evidence remain for unchanged library source. Full P01–P25/device/capacity matrix not complete;128-record/history guard remains.
- Broad pipeline `.local/verification/physical-workflows-20261113/ux-delivery-20261113T174448Z/report.json` preserves earlier camera FAIL. Its successful Dart/render/web/host checks are reused only for unchanged source. Final source comparison found only Gradle packaging changed, separately built/installed/camera-tested. No all-tests/flawless/production acceptance claim.

## Native publication repair included in checkpoint

S24 backup failed at Java hardlinks (Android SELinux forbids app hardlinks). Debug-only NDK28/API30 JNI `renameat2(RENAME_NOREPLACE)` replaces Android hardlink publication, no overwrite/copy fallback. Strict native-derived sibling names; lazy-load errors become IOException; consumed-stage state recorded before fallible checkpoints/sync. Legacy host link path remains explicit; archive bytes/layout/channel ABI unchanged. [ADR](decisions/android-archive-publication.md).

Actual S24 native proof seven groups PASS: bytes/inode, file/dir/dangling-link collision refusal, exactly-one concurrent winner, invalid paths and250×8KiB rename-only cycles94ms/cleanuptrue. Not full IO/crypto/power-loss throughput. Isolated S24 M17–M20 key export/Check/full backup handoff-readback/authenticated separate restore PASS. Final selected restored-wallet Open/View identity M21–M22 NOT_VERIFIED; do not infer identity from same names. All owned generated test resources cleaned before window ended.

## Requested policy milestone delivered for review

[17 prioritized platform/store gaps](research/2026-11-13/store-compliance-gap-review.md): current primary Android/GooglePlay/AppleAppStore/MASVS/privacy/export/legal guidance compared against actual source/artifacts. Target API36 meets published floor; final release AAB/16KiB runtime still open. macOS 14.5 cannot support current Xcode upload toolchain; no upgrade/purchase/account setup authorized. iOS usage descriptions/manifests/adapters missing; privacy policy/store disclosures/deletion/release composition/signing and final independent evidence open. Optional accounts await owned registrations. Conditional India/card/cloud/payment scope distinguished from current local functionality. No compliance certification or publication.

## Outstanding and exact next action

User saw trip lock immediately after Save once, retried successfully, explicitly deferred. No cause/fix claimed. Automatic workflow/background/view locking remains disabled; genuine entry auth and key/error invalidation retained.

On renewed phone availability: inspect `adb devices`, record wake setting, install verified public APK with `-r` preserving data; copy exact APK to Downloads if requested, verify hashes; ask user only for genuine Android authentication. Use generated fixtures, verify latest portrait/name/home/camera UI, then restore wake setting. Do not reuse the expired phone window.

Next product review: resolve COMP local-name/session/support/market decisions and prioritize release composition versus production paged storage/migrations/compaction. Independent release QA remains open; no further agent dispatch under current instructions. Other roadmap: owned OAuth, iOS adapters/toolchain/runtime, persistent browser vault, OCR/translations; cloud/government/full-card images deferred. Follow [checklist](implementation/checklist.md), [latest UX evidence](implementation/ux-followup-2026-11-13.md), [physical results](implementation/physical-workflows-2026-11-13.md). README/test catalog are updated; simple and technical SVG encryption diagrams remain linked near the top.
