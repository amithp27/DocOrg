# Market and competitor baseline

15 October 2026. Requested by the user to inform features, design and positioning. This is primary-source desk research of **ten product families**, with two separately authored agent reports plus root's adjacent-product/visual review. It is not a market-share study, installed-app benchmark, price quote, code audit or validated demand. All linked sources were accessed on that date. Missing public detail is unknown, not a missing feature.

Read [privacy competitors](privacy-competitors.md), [document organizers](document-competitors.md) and [adjacent products](adjacent-competitors.md). Reports retain source links, claims, specific workflow evidence, limitations and pricing qualifications. One Ente official marketing image was visually inspected by root; no competitor artwork is copied into the repository or DocWallet concepts.

## What changes our view

**Encryption, offline files and attractive document organization already have close competitors.** Ente Locker directly overlaps the important-document wallet; Docutain already markets accountless local processing/encrypted storage and optional own cloud. BYO cloud is also Cryptomator's established proposition. DocWallet cannot claim a unique product merely by combining the words private, encrypted and document wallet. [Locker](https://ente.com/help/locker/), [Docutain security](https://www.docutain.de/Sicherheit), [Cryptomator](https://cryptomator.org/).

| Product family | Published proposition / how it delivers it | Design/product lesson for DocWallet |
| --- | --- | --- |
| Ente Locker | Encrypted important documents, collections, mobile offline files, scanning, web and emergency access | Closest wallet benchmark; test import/name/find/offline/share/recovery against it. No need to add Legacy/public links to v1 |
| Docutain | On-device scanner/OCR/indexed archive, encrypted local database, optional own-cloud sync without account | Closest native local/BYO-cloud benchmark; already-digital PDF import, recovery and export are useful comparison tasks |
| Cryptomator | Encryption layer over existing local/cloud folders; explicit unlock, file-manager/mobile access and recovery key | User-owned storage is an existing category. Make DocWallet's document-specific flow clear and measure adapter maintenance |
| Proton Drive | Hosted encrypted cloud files, offline pins, sharing and a wider document workspace | Separate offline availability, export and share permissions; avoid competing as a complete office/storage suite |
| Standard Notes Files | Private notes with linked encrypted files and a dedicated file view | Context/tags are useful; explicit file export and subscription-lapse rights matter |
| fileee | Automated intake, extracted metadata, reminders and a physical-original locator | Tags and physical location can solve real paperwork problems; server analysis is a different privacy/product model |
| Paperless-ngx / Mobile | OSS self-hosted OCR archive, rich metadata, filtered views and review inbox | A scalable list/filter approach is useful. Self-hosting alone is not client-side encryption; don't require the home Mac as a production server |
| Genius Scan | Scan -> rename -> export, with reachable naming controls and optional cloud/AI features | Make the repeated task excellent and one-handed; optional AI naming is a separate external-processing path |
| Trustworthy | Household organization, AI answers/actions, collaboration and legacy support | Calm categories/context can help; household administration and concierge operations exceed our single-owner scope |
| 1Password documents | Document items/attachments in a mature private vault, favorites/tags/search and Emergency Kit | Familiar unlocking and stable result/detail navigation help; document-specific preparation must earn its place beside a general password vault |

Table evidence: [Locker docs](https://ente.com/help/locker/), [Docutain](https://www.docutain.de/en/default), [Cryptomator docs](https://docs.cryptomator.org/desktop/), [Proton help](https://proton.me/support/drive), [Standard Notes Files](https://standardnotes.com/help/36/how-do-i-attach-encrypted-files-to-my-notes), [fileee features](https://en.fileee.com/features-private), [Paperless](https://github.com/paperless-ngx/paperless-ngx), [Genius Scan workflow](https://blog.thegrizzlylabs.com/2025/05/genius-scan-8-genius-renaming.html), [Trustworthy](https://www.trustworthy.com/), [1Password files](https://support.1password.com/files/). Detailed reports qualify the platforms, optional paths and evidence behind each row.

## Positioning hypothesis, not a proven USP

**A beautifully simple wallet for the documents you need to find and share, with local encryption, optional storage in your own cloud, and a recovery/export path you control.** Each component has comparators. We must demonstrate the combination with actual task outcomes and an implemented, reviewed security boundary. Avoid “first,” “only,” “strongest,” “AI-proof” and “unhackable.”

Provisional audience: individual owners who keep a bounded collection of useful PDFs/images and repeatedly need copies from their phone. This is a discovery hypothesis, not measured market segmentation. A wallet may be used occasionally; success is having the right document at the right moment, not daily screen time.

The measurable claim to pursue is a short, understandable **unlock -> find -> verified preview -> prepared share** path, including offline and failure cases. Account-free local mode, a dedicated user-cloud folder, honest per-file state and retained existing-file recovery/export after lapse are coherent choices. Research has not established that no competing product offers their exact combination.

## Adopt, evaluate, defer

| Disposition | Features / reason |
| --- | --- |
| Current scope | Useful default filenames, editable names/tags, favorites, scalable list, clear local/pending/remote status, explicit offline pin, native original/PDF/image preparation, accessible recovery and whole-vault backup. These are already in requirements, not newly implemented |
| Evaluate in P1 discovery | Optional grid versus list, a very small favorites shelf, thumb-reachable naming/export controls, common local tag suggestions, accessible generic-icon/privacy mode and an optional physical-original location field. Don't silently turn these into approved product requirements |
| Competitive pressure, later unless separately admitted | Camera scanning, HEIC/inbound share, on-device OCR/full-text search, intake review inbox, saved filters, reminders. Scanning/OCR has clear existing demand signals in product offerings; this study does not measure user demand or permit unsafe scope expansion |
| Defer | AI analysis/naming, public encrypted links, family/team permissions, Legacy/emergency access, email ingestion, concierge, physical box hardware and office collaboration. Each changes data flow, key/access/support or operating cost |

Do not confuse filename suggestions from the selected file's existing name with OCR/AI content analysis. Encryption is not weakened to make a convenient classifier work. The [UI authority](../../design/ui.md) and [original concept board](../../design/concepts/ui-directions.svg) translate these lessons into a focused design study.

## Privacy and commercial implications

Compare actual paths: local processing, app access lock, database encryption, client-side provider-blind encryption, transport/server encryption, AI inference, AI training and self-hosting are different. fileee's analysis access and Genius Scan's optional AI naming demonstrate why “no training” cannot mean “no processing.” Public high-level claims don't establish complete key custody, metadata protection or recovery details; none of this desk research ranks competitors' implemented security.

Price is unresolved. Free/paid cloud, one-time mobile purchase, annual subscriptions and self-hosted software all exist. Docutain's published free own-cloud sync is a particular challenge to assuming Drive convenience alone will sell. Standard Notes' documented file-access lapse restrictions show that exit rights can matter; charging for stronger encryption or trapping existing files is still rejected. [Docutain plans](https://www.docutain.de/Preise), [Standard Notes expiry](https://standardnotes.com/help/20/what-happens-to-my-data-when-my-subscription-expires).

Standard Notes' historical FileSafe deprecation cites fragile third-party API changes. This is evidence that BYO-provider maintenance deserves budget, not proof our Drive architecture is impossible. [Deprecation](https://standardnotes.com/blog/deprecation-notice-filesafe).

## Next validation, before claiming a market advantage

1. P1 discovery: interview prospective users about recent actual document-retrieval/sharing problems, current tools, recovery knowledge and willingness to pay; avoid hypothetical enthusiasm as sales evidence. Keep interview notes consented and sanitized, outside public fictional fixtures.
2. Compare Locker, Docutain and a generic file manager with the same fictional tasks when hands-on trials are authorized. Record exact version/platform, steps, errors, correct-document choice, offline result, share preparation and recovery explanation; do not rank speed from screenshots.
3. Test both DocWallet concepts with the same tasks and a delayed repeat session. Ask what users believe is local/cloud, what a kit recovers, and what leaves the vault on Share. Repair misunderstandings before expanding features.
4. Choose a bounded pricing/scope hypothesis from evidence. Revisit launch cost/device/audit/hosting constraints and measure provider traffic; no subscriber/revenue/TAM estimate is invented.

This baseline does not change confirmed native-first/browser-compatible sequencing or authorize application construction, installations, competitor purchases/accounts, user outreach or deployment. Provisional recommendations remain distinct from confirmed direction.

16 October refinement: this ten-family general-document baseline is historical. The[current identity/travel/profile supplement](../2026-10-16/README.md) adds Folio,TripIt,ID-field/payment handling,issuer-wallet distinctions and bulk mail privacy. Current scope/navigation/decisions live in the planning/design authorities;old deferred-OCR/no-folder statements are not current scope.
