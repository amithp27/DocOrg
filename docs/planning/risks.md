# Risks and unresolved decisions

15 October 2026. These are open uncertainties, not reasons to stop documentation or silently change requirements.

| Risk | Effect | Mitigation / gate |
| --- | --- | --- |
| Unsupported/unmaintained native crypto/PDF bridge | Preferred stack fails security/performance | T00 bounded proof; compare Flutter/native before broad build |
| Lost recovery kit/all devices | Permanent document loss | Verified kit setup, cloud gate, clean restore test, clear support limits |
| Compromised browser code delivery | Keys/plaintext can be stolen at unlock | Small trusted script surface, CSP/provenance/release review; residual explicitly disclosed |
| Concurrent/offline cloud edits | Silent loss without revision protocol | Immutable DAG/RevisionRecord publication/conflict UI; T06 interleaving tests |
| Provider rollback/withholding/deletion | Missing/stale documents; new-device freshness uncertainty | Local checkpoint warnings, portable backup; no universal guarantee |
| Browser eviction/storage full | Sole local copy loss | Persistence request/clear state/backup education, bounded writes; never claim durable permanent browser storage |
| Plaintext preview/export residue | Sensitive data outside vault | No-backup private temp lifecycle/artifact inspection; recipients outside control |
| Hardware/phone absence | Native release not validated | Mac simulator/emulator development; physical-device beta gate and access plan |
| Attractive UI loses clarity/a11y | Selling point fails | Novice tasks, contrasts, keyboard/screen readers, light motion budgets |
| Store/provider policy and approval waits | Launch slips | Early OAuth/store checklist, recheck at release, track wait separate from hours |
| Solo schedule/audit/operating budget unknown | Forecast unreliable | Scenario ranges/reserve, calibrate actuals; no deadline or spend assumed |
| OSS transitive/native/asset licence surprises | Distribution noncompliant | Exact SBOM/licence notices and native binary audit, no blanket MIT assumptions |
| Source checkpoint only on Mac | Travel/device loss interrupts work | Git plus verified portable bundle; off-device destination still unchosen |

## Questions, with provisional defaults where safe

Q01 product source licence/business ownership: unresolved; default private planning repo, dependency notices preserved. “Use OSS” does not itself authorize publishing source.

Q02 host capacity partly resolved: successful read-only probe reports48 GiB RAM/Apple Silicon and about760 GiB free. Full Xcode/Flutter/Android tooling remains to be configured; a path is not a build. Physical Android/iPhone access is still unconfirmed; release waits for device evidence.

Q03 target users/launch countries/legal entity/age policy: provisional adult personal-use audience; no India-only assumption imported from family-tree. Jurisdiction/legal review before launch.

Q04 pricing/budget and weekly capacity: unknown; roadmap uses scenarios, no fixed date. External security audit/support budget must be resolved before production.

Q05 first cloud: Drive proposed based on Gmail request; other providers later, no account created. Local-only is always supported.

Q06 file limits/types: bounded PDF/JPEG/PNG baseline;manual fields work now in the plan. T14 closes optional local OSS OCR/capture admission with manual fallback;HEIC/protected PDF remain exact adapter gates. Validate demand and unsupported-input friction in the UI study.

Q07 recovery friction and trust model: no escrow baseline; strong device passphrase plus random kit for new device. User comprehension must pass study before commitment to marketing.

Q08 commercial web purchase mechanism/cross-platform entitlements: unresolved; no mandatory proprietary web payment SDK or SaaS. Native store billing protocol is proposed within allowed platform integration; exact OSS bridge must pass admission.

Q09 off-device project backup destination: unknown; no remote/upload configured. Local bundle alone cannot protect against Mac loss.

Q10 minimum OS/browser and budget exceptions: freeze from supported SDK and actual reference devices; no optional proprietary application dependency is approved by the platform exception.

Questions do not prevent a complete proposed plan. Changes requiring new spend, accounts, exposure or material privacy trade-offs need concrete review at the relevant gate.

## Renewed research risk dispositions

The inspected obvious RN crypto wrapper's missing native APIs/thread/AAD/provenance is now a known admission failure, not a generic unknown (ISS-006). Client/suite preference is reopened. Flutter sodium/pdfx and Expo AES offer concrete alternatives, each with unproven browser/native/memory constraints; choose by bounded proof before features.

New specified risks include E2 replacement-kit/E1 archive mismatch, forged-ID poisoning before auth/schema, authenticated collision rollback, late scan generation callbacks, backup inventory versus actual bytes, copied provider locators, framework-created plaintext caches and decoded-image memory. Authorities/boundary catalogue/model/readbacks now define outcomes; runtime evidence remains open. Drive developer quotas/egress wording/future billing and browser eviction are explicit. Model success cannot certify crypto/provider/byte parser correctness.

Q11 resolved: user explicitly confirmed native-first launch and browser-compatible shared foundation. C12/C13/R13 and platform-scope own the revised acceptance. T13 full browser vault is visible/deferred/unestimated; support/privacy/account-deletion website stays current. Native-only imports/format dependencies in shared core are a portability regression, checked early. Exact stack still needs native+browser-core proofs; Flutter is first candidate, Expo challenger.

## Market and experience findings

[Market baseline](../research/market/README.md) identifies ten product families. Ente Locker and Docutain already overlap encrypted mobile documents/local/own-cloud choices; proposed paid Drive convenience faces free comparators. Differentiation and willingness to pay are open evidence gates, not solved by adding features. Test a focused find/open/share/recovery experience against direct comparators. Two original rendered design studies exist; interactive usability/native motion/a11y still untested.

Current Flutter SwiftPM default/CocoaPods fallback and the published forthcoming registry transition add packaging-maintenance risk. Resolve exact admitted PDF/key/storage plugin support during T00; do not adopt an unmaintainable fallback silently.

## Identity/travel/profile revision16 October

Q06 is superseded in part: manual fields are current and optional on-device OSS OCR now has a bounded T14 admission/decision with manual fallback. Photo capture,HEIC and protected PDFs require exact adapter proof;unsupported protected e-Aadhaar PDFs are a real first-use friction risk,not silently promised. Reference cards only and account-free local creation are confirmed,not open questions.

| New risk | Decision / evidence owner |
| --- | --- |
| QR/MRZ/hidden PDF content survives a cosmetic mask | Generic conceal until source-bound reviewed fresh raster;T07/T10 output inspection and stale-plan races |
| Wrong OCR/field used as identity fact | User review,provenance,leading-zero/date precision,manual fallback;T03/T14;no issuer validation |
| Local passport leaks through synced trip metadata | Explicit cloud projection/device overlay excludes all membership derivatives;T06/T10 |
| Offline badge outlives source/membership change | Version/asset-bound completeness,stale callback rejection;T03/T06/T08 |
| Payment photo/full-PAN scope creeps into general item | Strict reference schema/noassets/manualallowlist;T03/T10;T15 later decision;no perfect generic-secret detector |
| Profile leaks to account service or edits IDs | Separate encrypted aggregate/explicit suggestions;T05/T16/T10 |
| Bulk email silently drops or exposes IDs | Frozen unique selection,current plans,6MiB and aggregate limits,one scoped action gate;T07/T16;no automatic send/delivery claim |
| Mail adapter retains plaintext for days | Reject inspected default3-day Android cache;admit owned/exact adapter with alias/deferred-read evidence;T00/T07/T16 |
| Market already covers ID/travel + encryption | Folio,TripIt,Ente/Docutain and password managers overlap;task advantage/willingness-to-pay unproven;T01 study |
| AI marketing overpromises | No cloud inference/training by our service;endpoint/phishing/supply-chain risk remains;T10/release claims review |

Research and models reduce design ambiguity,not these runtime risks. Exact suite/source pins/codec/native security,qualified privacy/payment review and physical devices remain admission/release gates.

## 9 November 2026 readiness changes

Local-only first defers account/cloud/commercial execution without deleting the roadmap. Current macOS 14.5 is fixed by user instruction. Xcode15.4 is installed; modern iOS store upload tooling cannot run on this host OS. Exact dependency builds, old-device plugin floors, browser-core interoperability and physical memory/KDF tests remain open. Support goal concerns old hardware on updated OS, not unsupported original 2015 operating systems. See [readiness report](../implementation/readiness-2026-11-09.md) for gaps and source-backed versions; old host observations above are historical. No new purchase/hosted builder/macOS upgrade assumed.
