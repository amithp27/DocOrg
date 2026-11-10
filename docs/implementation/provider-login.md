# Provider login implementation boundary

Updated 10 November 2026. Private profile/family UI and encrypted persistence are implemented in the generated-wallet target. Real provider authentication is not configured or verified. No external accounts/services were created and no tokens or secrets were added.

The existing portable account session accepts an authenticated adapter result, handles cancellation/supersession/provider mismatch and stays separate from vault unlock. The generated UI supplies **no adapters by default**. Both provider choices remain disabled; there is no fabricated sign-in fallback. Widget tests inject an explicitly fictional adapter only in test code. Signed-in profile data is still inaccessible until vault unlock. Provider sign-in may background the app: that must lock the vault, then require a fresh unlock on return. Provider identity never silently fills profile fields.

## Concrete external configuration still required

| Provider | Configuration and trusted adapter work remaining |
| --- | --- |
| Google | Owned OAuth project/client registrations, final Android application ID and signing SHA certificates, web/server client ID, iOS bundle/client/URL scheme and future browser origin. Integrate the provider SDK, test cancellation/account switching/revocation and restore its session through the SDK. |
| Apple | Owned App ID with capability/entitlements and provisioning. Android/web additionally need a registered Services ID, owned HTTPS return endpoint/domain and verified authorization-code/session service. Keep signing private key and client secret on that service, never in the app. |

No provider SDK dependency was installed simply to enable an unconfigured button. Candidates checked against primary package documentation: [google_sign_in 7.2.0](https://pub.dev/packages/google_sign_in), Android/iOS/macOS/web; [sign_in_with_apple 8.2.0](https://pub.dev/packages/sign_in_with_apple), with explicit server verification prerequisites; [flutter_appauth](https://pub.dev/packages/flutter_appauth) is a native OAuth/OIDC alternative, not a browser implementation. Recheck compatibility/provenance before pinning/installing the chosen adapter. Google/Apple platform authentication is an explicitly permitted exception to the project's OSS runtime rule; no unrelated hosted auth backend is implied.

[Google native-app guidance](https://developers.google.com/identity/protocols/oauth2/native-app) documents PKCE and Android custom-scheme limitations; a generic custom-scheme AppAuth shortcut is not assumed valid. [Apple token validation](https://developer.apple.com/documentation/SigninwithAppleRESTAPI/Generate-and-validate-tokens) and [private key setup](https://developer.apple.com/help/account/capabilities/create-a-sign-in-with-apple-private-key) establish the server-side signing/validation requirements. Do not decode a JWT and treat its claims as verified.

## Session and data policy

Long-lived account continuity must use provider-supported restoration/refresh/revocation checks and protected native credential storage. It is **not implemented** by the current in-memory account model; no days/weeks session promise yet. Vault keys, decrypted metadata and UI drafts still revoke on lock/background. Account clearing now notifies an open profile immediately, clears its fields and locks its active private vault scope; committed data is retained. Account logout must not delete local profile/family/documents; backup/recovery must remain reachable without provider login. Cloud save stays disabled. Sensitive profile/family values and provider credentials do not enter logs, URLs, analytics or plaintext preferences.
