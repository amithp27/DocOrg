# Primary-source research register

Access date for every source below: **15 October 2026**. Sources were opened/inspected during planning and the focused review passes. Observations are narrow; they are not runtime validation, vendor endorsement, legal approval, current lockfile audit or a complete security literature survey. Recheck mutable policy/version/fee information at implementation/release. Technical design decisions are our synthesis, not recommendations claimed verbatim from sources.

| ID | Primary source | Inspected point / limit |
| --- | --- | --- |
| S01 | [Expo repository](https://github.com/expo/expo) | MIT source; dependency licences differ; hosted EAS is separate. |
| S02 | [Native custom code](https://docs.expo.dev/workflow/customizing/) | Custom modules need a development build; Expo Go is insufficient. |
| S03 | [RN performance](https://reactnative.dev/docs/performance) | Profile release builds; UI and JS work have different frame constraints. |
| S04 | [Flutter web FAQ](https://docs.flutter.dev/platform-integration/web/faq) | App-focused web challenger; no measured ranking against Expo. |
| S05 | [Expo CLI](https://docs.expo.dev/more/expo-cli/) | Local commands/networking; actual pinned CLI flags remain a build gate. |
| S06 | [Router setup](https://docs.expo.dev/router/installation/) | Compatibility/default configuration source; exact peers not installed. |
| S07 | [Node support](https://nodejs.org/en/about/previous-releases) | Choose supported LTS at freeze, not an unverified latest patch. |
| S08 | [Xcode host support](https://developer.apple.com/xcode/system-requirements) | Host/Xcode/SDK matrix must match the existing Mac. |
| S09 | [Android setup](https://developer.android.com/studio/install) | Mac installation/emulator requirements; no installed SDK inferred. |
| S10 | [libsodium repository](https://github.com/jedisct1/libsodium) | ISC source; native/WASM wrappers still require separate admission. |
| S11 | [Secretstream](https://doc.libsodium.org/secret-key_cryptography/secretstream) | Streaming authenticated primitive; application must handle framing/final-file completion. |
| S12 | [XChaCha AEAD](https://doc.libsodium.org/secret-key_cryptography/aead/chacha20-poly1305/xchacha20-poly1305_construction) | AEAD primitive direction for envelopes; not a reviewed application format. |
| S13 | [Password hashing](https://doc.libsodium.org/password_hashing) | Argon2id direction; explicit parameter/runtime interoperability must be proven. |
| S14 | [SecureStore](https://docs.expo.dev/versions/latest/sdk/securestore/) | Auth-bound/invalidation/uninstall/backup semantics differ by platform. |
| S15 | [SQLite adapter](https://docs.expo.dev/versions/latest/sdk/sqlite/) | Native persistence candidate; browser has a separate IDB adapter. |
| S16 | [Drive scope policy](https://developers.google.com/workspace/drive/api/guides/api-specific-auth) | Prefer narrow file scope; actual publishing verification still required. |
| S17 | [Drive appData](https://developers.google.com/workspace/drive/api/guides/appdata) | Hidden app data alternative, distinct from a visible folder. |
| S18 | [Drive listing](https://developers.google.com/workspace/drive/api/reference/rest/v3/files/list) | Cursor handling, trashed results and incomplete search need explicit handling. |
| S19 | [Drive upload](https://developers.google.com/workspace/drive/api/guides/manage-uploads) | Provider upload mechanics; not our atomic multi-object commit. |
| S20 | [Google native OAuth](https://developers.google.com/identity/protocols/oauth2/native-app) | PKCE, redirect/client restrictions differ from backend web-client flows. |
| S21 | [Google web token model](https://developers.google.com/identity/oauth2/web/guides/use-token-model) | Browser tokens are short-lived; silent perpetual offline operation not assumed. |
| S22 | [Apple web sign-in](https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web/) | Services ID and app association configuration are explicit prerequisites. |
| S23 | [Web Share standard](https://www.w3.org/TR/web-share/) | Secure-context/user activation and data support govern actual sharing. |
| S24 | [Storage standard](https://storage.spec.whatwg.org/) | Persistence and quota handling; user clearing data remains possible. |
| S25 | [IndexedDB standard](https://w3c.github.io/IndexedDB/) | Transaction completion differs from individual request success. |
| S26 | [PDF.js](https://mozilla.github.io/pdf.js/) | Open-source PDF rendering candidate; exact release/advisories not audited. |
| S27 | [PDF.js API](https://mozilla.github.io/pdf.js/api/draft/module-pdfjsLib.html) | Renderer options need pin-specific validation; draft API is not frozen dependency. |
| S28 | [pdf-lib source](https://github.com/Hopding/pdf-lib) | MIT conversion candidate; maintenance/security admission remains open. |
| S29 | [Android PDF renderer](https://developer.android.com/reference/android/graphics/pdf/PdfRenderer) | Native PDF rendering boundary and untrusted-input isolation concerns. |
| S30 | [WCAG 2.2](https://www.w3.org/TR/WCAG22/) | Web accessibility target includes accessible authentication/focus behavior. |
| S31 | [Android accessibility](https://developer.android.com/guide/topics/ui/accessibility/apps) | Native touch/label/accessibility guidance; actual TalkBack test required. |
| S32 | [Apple review policy](https://developer.apple.com/app-store/review/guidelines/) | Login/payment/privacy/review rules; not approval of this product. |
| S33 | [Play billing](https://support.google.com/googleplay/android-developer/answer/9858738?hl=en) | Digital-feature billing rules and conditional regional exceptions. |
| S34 | [Play deletion](https://support.google.com/googleplay/android-developer/answer/13327111?hl=en) | Account deletion request pathways include an external web route. |
| S35 | [Apple deletion](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion) | Account deletion and active subscriptions need clear independent handling. |
| S36 | [Play beta gate](https://support.google.com/googleplay/android-developer/answer/14151465?hl=en) | Applicable new personal accounts have tester/time prerequisites; approval still needed. |
| S37 | [Apple SDK declarations](https://developer.apple.com/support/third-party-SDK-requirements/) | Privacy/signature requirements must be checked against actual shipped SDKs. |
| S38 | [Play target SDK](https://developer.android.com/google/play/requirements/target-sdk) | Recheck current target policy immediately before release. |
| S39 | [Apple membership](https://developer.apple.com/programs/whats-included/) | Published enrollment fee reference, not an approved budget. |
| S40 | [Play account setup](https://support.google.com/googleplay/android-developer/answer/6112435?hl=en) | Registration fee, account and device verification reference. |
| S41 | [OWASP MASVS](https://mas.owasp.org/MASVS/) | Security validation framework; citing it is not compliance or certification. |
| S42 | [Git bundle](https://git-scm.com/docs/git-bundle) | Committed-object portable checkpoint mechanics; source is not runtime recovery. |
| S43 | [PostgreSQL backups](https://www.postgresql.org/docs/current/backup.html) | Backup methods inform drills; actual isolated restore evidence required. |
| S44 | [Fastify licence](https://github.com/fastify/fastify/blob/main/LICENSE) | Source licence observation, exact future dependencies still audited. |
| S45 | [openid-client licence](https://github.com/panva/openid-client/blob/main/LICENSE.md) | OIDC library source licence; integration security not established. |
| S46 | [Web publish](https://docs.expo.dev/guides/publishing-websites/) | Static export/deployment direction; local preview requires tested CLI. |

| S47 | [Web Cryptography](https://www.w3.org/TR/webcrypto/) | AES-GCM challenger; application chunk framing/key lifecycle still requires review. |

## Retrieval limits and remaining research gates

The detailed libsodium `password_hashing/default_phf` URL returned a retrieval error twice; the accessible high-level password-hashing reference supports Argon2id direction only. Exact API/parameters/lane semantics and cross-runtime vectors remain T02 gates, not assumed source-verified. The Google OIDC guide URL returned an error in the focused pass; server issuer/audience/signature/nonce/expiry checks remain mandatory and T05 must inspect provider-specific current guidance. Expo's general create-expo-app page could not be retrieved in this session, so no exact scaffolder/template pin is invented. The dedicated Apple authorization-request page also returned a retrieval error; callback method/content type must be verified with provider-specific documentation at T05. Apple encryption-export and accessibility pages returned only thin JS-dependent content; actual detailed classifications/native accessibility advice remain release research gates. Source links in the design do not imply their full contents were available.

Source-level licences observed here apply to the inspected repositories. Installed packages, native bindings/binaries, system images, transitive dependencies, fonts/codecs/icons/templates and notices need an exact-artifact SBOM/licence/advisory review. No dependency was installed or security-audited. Native/WASM sodium and PDF/billing bridge selection is intentionally unfinished pending the bounded implementation feasibility proof.

T00 will compare maintained bridge choices and measured smallest safe artifacts; T02 freezes an expert-reviewed interoperable format; T05 proves real provider flows and narrow scopes; T10 obtains independent security/operations review; T11 rechecks policies and declarations. Additional providers, OCR, public sharing and AI have not been admitted to v1.

## Renewed research sources and superseding observations

The47-entry table above records the first baseline's inspected points/retrieval limits. New source and tag/API inspection is captured, with access2026-10-15 and provenance/limits, in [the thorough research revision](2026-10-15/README.md). It resolves the prior high-level-only Argon2/API and Google OIDC retrieval gaps, exposes concrete RN wrapper/API/threading/provenance gaps, adds Expo AES/Flutter/Capacitor/native-source comparisons, WebKit/SQLite/Drive retry/quota evidence, OAuth RFCs and commercial acknowledgement/reconciliation. Do not treat the initial retrieval-error statements as the current availability conclusion. Linked source/report counts do not establish complete dependency audit or security coverage.

## UI, Mac and market followups

[Mac software](../implementation/mac-software.md) links current official setup/SwiftPM/CocoaPods/JDK guidance and actual read-only host inventory. [UI](../design/ui.md) adds primary platform/accessibility guidance and original static concept evidence. [Market reports](market/README.md) link primary product/help/security/pricing sources for ten product families; published claims are not dependency admission, hands-on UX evidence or audits. Access date2026-10-15. One official Locker marketing image was viewed temporarily; competitor artwork is not included in the repository.

## SCOPE-03 source supplement,16 October2026

The[identity/travel/profile reports](2026-10-16/README.md) contain primary product/help/security/source/policy links and exact access limits for the refined use case. Prior general-document market reports remain dated history. New source checks include Folio/TripIt identity/travel,1Password/Bitwarden/Proton identity/payment field and recovery docs,Ente,DigiLocker,UIDAI/PCI/phased DPDP,Tesseract/native wrappers,capture/clipboard,MessageUI/Android intents,RFC6068/2045 and mail-cache packaging. Vendor pricing/security statements are qualified,not runtime/compliance evidence.

Root directly reopened[secretstream](https://doc.libsodium.org/secret-key_cryptography/secretstream),[XChaChaAEAD](https://doc.libsodium.org/secret-key_cryptography/aead/chacha20-poly1305/xchacha20-poly1305_construction),[Argon2 API](https://doc.libsodium.org/password_hashing/default_phf),[AppleKeychain](https://support.apple.com/guide/security/keychain-data-protection-secb0694df1a/web) and[AndroidKeystore](https://developer.android.com/privacy-and-security/keystore),accessed2026-10-16. The previously unavailable Argon2 URL now loads;parameters still require actual native/browser interoperability/phone benchmarks. [Mozilla Marionette protocol](https://firefox-source-docs.mozilla.org/remote/marionette/Protocol.html) and[introduction](https://firefox-source-docs.mozilla.org/remote/marionette/Intro.html) informed the isolated existing-Firefox documentation preview checker;this is not a browser product toolchain or native acceptance.

Original profile/email report's15MiB proposal is superseded by current6MiB hard app email cap;native provider acceptance remains uncertain. Folio security/privacy storage wording conflicts and Proton pricing/downgrade drift are retained,not silently resolved. Source counts and repeated checks never substitute for current exact dependency/source/nativebinary/advisory review.
