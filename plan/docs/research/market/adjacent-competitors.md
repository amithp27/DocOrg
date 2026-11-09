# Adjacent product research: Trustworthy and 1Password

Desk research by root, 15 October 2026. Official product/help pages inspected; no accounts, installs, purchases or hands-on timed workflows. These products are comparison references, not implementation dependencies or endorsed services. Feature/price pages change. Source claims do not establish source availability or provider-blind encryption.

## Trustworthy

Its proposition is household administration: organize family information and turn it into answers/actions, with collaboration and legacy access. Current public plans combine a free tier, annual household subscriptions and optional concierge support. Mobile apps/offline mode are listed across plans. This is a broader household product than a single-owner document wallet. [Product](https://www.trustworthy.com/), [plans](https://www.trustworthy.com/pricing), [plan guide](https://help.trustworthy.com/en/articles/11104129), accessed 2026-10-15.

The documented flow includes category-based organization, scanning/import, document analysis, collaborator permissions and expiring access links. Its FAQ distinguishes account export, sharing with outsiders and legacy access; it also says a lapsed subscriber must resubscribe for account access. Treat that as the published policy, not an account experiment or universal regional promise. [FAQ](https://www.trustworthy.com/faq), accessed 2026-10-15.

Its security page describes encryption, biometrics, MFA, visible redaction and AI use without training on customer data. It also discusses third-party models in its private cloud. That does not establish DocWallet's intended client-only key boundary. The page's high-level cryptographic wording is insufficient to classify the complete current key custody/recovery model; record it as unverified rather than declaring it secure or insecure. “No training” and “no document processing” are different statements. [Security](https://www.trustworthy.com/security), accessed 2026-10-15.

Design lesson (our inference): contextual categories and an obvious export path can be valuable, but household collaboration, inbox automation, AI answers and concierge operations would greatly expand DocWallet's surface. Keep these outside v1. DocWallet's proposed promise of continued existing-file access/export after lapse is a meaningful policy hypothesis to test, not a claim no competitor offers it.

## 1Password documents

This is an adjacent password manager that already stores Document items and attachments. Its official file guide documents add, preview, native sharing and download across platforms, with shared-vault access for families/teams. It uses its own account/storage model rather than documenting a BYO Drive folder in that workflow. Do not assume every password-manager item share link supports every file workflow or the same offline policy. [File guide](https://support.1password.com/files/), [item sharing](https://support.1password.com/share-items/), accessed 2026-10-15.

Favorites, tags and search provide scalable retrieval rather than relying only on thumbnails. The guide documents home favorites on mobile and platform-specific tag navigation. This is published interaction evidence, not proof a novice completes the task quickly. [Favorites and tags](https://support.1password.com/favorites-tags/), accessed 2026-10-15.

Its Secret Key guidance describes a device-generated secret combined with an account password, an Emergency Kit, new-device setup and particular device-backup/keychain protections. This is not DocWallet's identical random-kit/envelope scheme. Study its recovery explanations; do not transplant its account-recovery/OS-backup guarantees into a different key hierarchy. [Secret Key](https://support.1password.com/secret-key-security/), accessed 2026-10-15.

Design lesson (our inference): familiar biometric unlocking, short favorite lists and a stable search/result/detail path can make a private tool feel routine. DocWallet still needs to demonstrate a better document-specific preview/conversion/share journey; “stores encrypted documents” is not distinctive by itself. No recommendation is made to adopt 1Password's proprietary product SDK or make it a dependency.

## Direct visual observation with limits

Root downloaded and viewed one current Ente Locker official landing-page image: [official marketing image](https://ente.com/assets/locker-phone-demo-1200.DQ73J1JX.jpg), accessed 2026-10-15. It depicts a blue header, visible search, filter/tag chips, file rows, sharing avatars/status icons and a floating add button. This is an observation of a marketing image, not verification of current app behavior, timing, accessibility or security. The image stays in temporary research storage and is not copied into the repository or reused in DocWallet artwork.

Root's original DocWallet SVG concepts instead compare a small tactile favorites shelf with a compact search/list composition. They are provisional design artifacts using fictional filenames, not derivative competitor screenshots or a running application.
