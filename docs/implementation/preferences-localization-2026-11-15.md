# Preferences and language —15 November2026

Authorized by user on15 November2026 during phone validation. Root sole writer; preserve current verified APK/phone data while implementing. No quota tracking or sub-agents. Follow shared memory guard for builds/test suites.

## Accepted requirements

| ID | Requirement | Acceptance |
| --- | --- | --- |
| LANG01 | Searchable popup language picker in User → Preferences. User confirmed first delivery: English, Hindi, Malayalam, Tamil, Kannada, Assamese, Bengali, Gujarati, Urdu. | Search English/native names and codes; show selected language, switch immediately, retain choice across reopening. Cancel preserves existing choice. |
| LANG02 | Localize all app-owned text, controls, messages and workflows; Urdu RTL. | Catalog completeness checks across all nine; native prompts/status strings and Flutter built-ins included; representative workflow/large-text/RTL tests. OS/provider-owned text follows platform capabilities and must be distinguished. |
| LANG03 | Language change must not alter documents/photos or user-entered content. | File bytes, saved names, member/trip titles, custom document types and IDs remain unchanged. Do not translate arbitrary saved strings matching UI labels. No network translator or new paid/hosted service. |
| PREF02 | Backup reminders and last verified backup status; explicitly added by user. | Persist reminder choice; show verified status only after complete archive publication/readback, distinguish key-only checks and unverified exports. Private reminders must not expose names or IDs. |
| PREF03 | Storage usage and file sizes; explicitly added by user. | Show measured stored sizes with clear labels; distinguish active encrypted files from total on-device vault/history storage. Show original sizes only when actually known, without pretending an estimate is measured. Include hidden portrait/metadata overhead in vault totals; do not decrypt document bodies merely for sizes. |
| PREF04 | Default sorting; explicitly added by user. | Persist newest/oldest choice and use consistently in wallet and newly opened multi-file collections. Existing entries remain unchanged. |
| PREF05 | All preferences inside one collapsible Preferences section. | Discoverable heading/chevron, coherent spacing, accessible expanded state, language/availability/reminder/storage/sort controls grouped within it. |
| LANG04 | Portable shared domain/format and safe preference persistence. | Reuse validated profile languageTag. A nonsecret device locale hint may serve pre-unlock UI; it must not store profile/document data. No key/crypto/data-format change or wallet reset. |
| PREF01 | User-requested setting to prevent infrequent-use app archiving where platform permits. | Add Keep DocSafe available entry with truthful guidance and an explicit system-settings action. No fake boolean claiming OS exemption. Do not automate archiving, uninstall, device-management privileges or needless background jobs. |

## Platform evidence and UI decision

Android distinguishes unused-app hibernation (permission reset/cache clearing/background restrictions) from archiving (software removed but app data/icon retained). Android15+ supported devices expose Manage app if unused to block automatic archiving. Open the app's own settings; the user remains in control. Native availability/status must be capability-based; do not claim a hibernation result proves archive exemption. [Android hibernation](https://developer.android.com/topic/performance/app-hibernation), [archiving guidance](https://support.google.com/pixelphone/answer/15523443?hl=en), checked15 November2026.

Apple provides Offload Unused Apps in system/App Store settings. iOS support remains unimplemented; do not claim DocSafe can change that global setting or guarantee custody recovery after an offload/uninstall. An encrypted backup and separately saved recovery key remain important. [Apple storage settings](https://support.apple.com/en-lamr/guide/iphone/iph47c931112/27/ios/27), checked15 November2026.

User subsequently explicitly added backup reminders/status, storage usage/file sizes and default sorting. Document-expiry reminders remain a design discussion: manual confirmed dates can work without parsing; optional local-only OCR may later suggest dates with user confirmation. No remote OCR or automatic legal-validity assertion. Do not weaken existing security controls.

## Additional confirmed scope

User chose in-app reminders plus optional private system notifications, off until enabled/permission. User approved manual expiry dates initially, only for types that may expire; recurrence/advance notice choices are required. No dates for PAN/Aadhar. Proposed eligible set: passport, driving licence, visa, insurance, work/education IDs and vehicle RC; custom-type eligibility needs an explicit user choice rather than a blanket prompt. New bell beside User on home opens local reminder center. OS calendar/Apple Reminders integration is not implied. All new designs need responsive/RTL/large-text/keyboard/focus and boundary tests.

Further direction: the first enabled document reminder's Save must automatically request notification permission when needed. Do not prompt on app launch, merely opening the editor, or Cancel. Keep notification settings and actual permission status under Preferences. Denial preserves the encrypted date and in-app reminder, with an explicit blocked-delivery message; it must not masquerade as a scheduled phone notification. Subsequent settings can disable phone delivery without deleting dates. Android permission and inexact alarm behavior follow [notification permission](https://developer.android.com/develop/ui/compose/notifications/notification-permission) and [alarm scheduling](https://developer.android.com/develop/background-work/services/alarms), consulted15November2026. No exact-alarm privilege, exemption request or background service is required; OS delays/force-stop/hibernation remain delivery limitations.

## Current status

Requirements accepted; implementation starting after the ongoing generated-only S24 phone checks. Existing experimental_language_options.dart already enumerates these nine, but only English is enabled and Preferences currently shows translations in progress. No completed translation or new APK claimed yet.

### Initial implementation evidence

SDK localization dependency resolved offline (intl0.20.3).264 English ARB messages/generated dispatch and app-scoped locale host added;87 static interface Text widgets/common action captions/tooltips wired without translating saved text. Analyzer clean on initial foundation;4 focused localization privacy/fallback/SDK tests and8 existing profile tests passed. New root smoke/final analysis batch deferred because another workspace job holds the resource lock. Non-English catalogs, dynamic/native messages and preference UI/persistence are not complete or enabled. New portable preference/calendar/expiry values and tests are being written independently; no wallet format change has been made yet.
