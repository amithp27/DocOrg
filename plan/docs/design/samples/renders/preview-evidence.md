# Fictional preview browser evidence

2026-10-16 (Asia/Kolkata); recorded 2026-10-16T03:16:04Z. firefox 158.0, firefox 158.0. Fresh headless profiles, local file fixtures, loopback automation only.

**90 passed; 0 failed; 0 unrun named assertions.** Owned browser roots/process groups stopped and temporary profile removal verified: True. OS-spawned helpers outside the owned groups were not enumerated. Navigation settles 0.35s before screenshots; actual foreground-expiry check included.

Run: `python3 docs/tools/check_preview.py --browser /Applications/Firefox.app/Contents/MacOS/firefox` (existing Firefox required; no install).

No session UUID, process ID or temporary profile path is retained. See [JSON evidence](render-evidence.json) for sample hashes and methods. Browser render/DOM checks are not native acceptance, encryption, secure redaction, OS clipboard/mail behavior, accessibility conformance or a user study. Synthetic blur and iframe widths are explicitly bounded simulations. No screenshot pixel-diff/visual acceptance is claimed.

| Named assertion | Outcome | Method |
| --- | --- | --- |
| wallet settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| identity settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| trips settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| trip settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| review settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| share settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| settings settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| profile settled render is opaque and local | PASS | WebDriver DOM inspection after navigation settle |
| Gallery contains eight loaded opaque sample frames | PASS | WebDriver DOM inspection |
| Wallet search narrows fictional names | PASS | DOM input event + WebDriver DOM inspection |
| Wallet opens correct identity context | PASS | WebDriver findElement/click + DOM inspection |
| Aadhaar sharing preserves selected document | PASS | WebDriver DOM inspection |
| Favorites filter and focus stay on chosen control | PASS | WebDriver DOM inspection |
| Travel filter finds passport and preserves focus | PASS | WebDriver DOM inspection |
| Wallet: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Wallet: page resources remain local files | PASS | WebDriver DOM inspection |
| Identity starts with source and fields concealed | PASS | WebDriver DOM inspection |
| Concealed source caption layers above generic illustration | PASS | Computed CSS stacking levels; human render review remains separate |
| Reveal requires mock presence dialog | PASS | WebDriver DOM inspection |
| Modal Shift-Tab keeps focus inside dialog | PASS | WebDriver key actions + DOM inspection |
| Escape cancels reveal and restores invoking focus | PASS | WebDriver key actions + DOM inspection |
| Confirmed field reveal is scoped | PASS | WebDriver DOM inspection |
| Copy feedback is explicitly simulated without value echo | PASS | WebDriver DOM inspection |
| Identity copy: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Identity copy: page resources remain local files | PASS | WebDriver DOM inspection |
| Source reveal shows only intentionally invalid sample | PASS | WebDriver DOM inspection |
| Synthetic background blur immediately conceals source | PASS | Synthetic window blur + WebDriver DOM inspection |
| Actual 30-second foreground lease expires | PASS | Real elapsed time + WebDriver polling |
| Navigation removes revealed document context | PASS | WebDriver DOM inspection |
| Tax PAN options preserve Device & Drive meaning | PASS | WebDriver DOM inspection |
| Trip begins three of four offline on this device | PASS | WebDriver DOM inspection |
| Trip ticket opens correct copy context | PASS | WebDriver DOM inspection |
| Trip visa opens correct copy context | PASS | WebDriver DOM inspection |
| Trip booking opens correct copy context | PASS | WebDriver DOM inspection |
| Offline simulation preserves local-only passport | PASS | WebDriver DOM inspection |
| Trip: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Trip: page resources remain local files | PASS | WebDriver DOM inspection |
| Review save requires acknowledgment | PASS | WebDriver DOM inspection |
| Corrected fictional field is retained after save | PASS | WebDriver DOM inspection |
| Editing invalidates visible review and acknowledgment | PASS | WebDriver DOM inspection |
| Manual fallback has empty optional fields and correct origin | PASS | WebDriver DOM inspection |
| Optional blank manual fields can be saved in preview | PASS | WebDriver DOM inspection |
| Review: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Review: page resources remain local files | PASS | WebDriver DOM inspection |
| Bulk selection names the four IDs only | PASS | WebDriver DOM inspection |
| Original selection waits for confirmation | PASS | WebDriver DOM inspection |
| Original confirmation restores radio focus | PASS | WebDriver DOM inspection |
| Preparation remains explicitly simulated | PASS | WebDriver DOM inspection |
| Changing copy mode invalidates prepared state | PASS | WebDriver DOM inspection |
| Email review uses fixed invalid recipient and no server email | PASS | WebDriver DOM inspection |
| Email handoff reports no composer or send | PASS | WebDriver DOM inspection |
| Mock Share performs no real handoff | PASS | WebDriver DOM inspection |
| Mock Save creates no download | PASS | WebDriver DOM inspection |
| Bulk email/share/save: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Bulk email/share/save: page resources remain local files | PASS | WebDriver DOM inspection |
| Synthetic background resets full-copy preview/preparation | PASS | Synthetic window blur + WebDriver DOM inspection |
| Settings offers exactly Google and Apple plus no-login local use | PASS | WebDriver DOM inspection |
| Google login does not implicitly connect Drive | PASS | WebDriver DOM inspection |
| Apple login does not implicitly connect Drive | PASS | WebDriver DOM inspection |
| Drive has its own permission explanation | PASS | WebDriver DOM inspection |
| Drive consent remains simulated and preserves local items | PASS | WebDriver DOM inspection |
| Account and Drive: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Account and Drive: page resources remain local files | PASS | WebDriver DOM inspection |
| Profile email starts concealed and is distinct from provider | PASS | WebDriver DOM inspection |
| Profile email reveal is a fixed invalid sample | PASS | WebDriver DOM inspection |
| Profile copy is simulated and reconceals the email | PASS | WebDriver DOM inspection |
| Synthetic background immediately conceals profile email | PASS | Synthetic window blur + WebDriver DOM inspection |
| Fixed profile edit is separate from identity fields | PASS | WebDriver DOM inspection |
| Profile: no clipboard/mail/share/network API invocation | PASS | Blocked API spies plus WebDriver DOM inspection |
| Profile: page resources remain local files | PASS | WebDriver DOM inspection |
| wallet actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| identity actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| trips actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| trip actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| review actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| share actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| settings actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| profile actual 320px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| wallet actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| identity actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| trips actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| trip actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| review actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| share actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| settings actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| profile actual 390px iframe has no horizontal overflow | PASS | Actual iframe viewport + WebDriver DOM inspection |
| Wide desktop exposes sidebar without horizontal overflow | PASS | WebDriver DOM inspection |
| Reduced Motion media query and arrival animation disabled | PASS | Fresh Firefox reduced-motion preference + computed CSS |
| Reduced Motion removes toast transition | PASS | Computed CSS under real media preference |
| Every attempted browser root/group stopped and temporary profile removed | PASS | Owned process poll + killpg(0) + TemporaryDirectory cleanup |
