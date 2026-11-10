# Account authentication and profile — candidate design

Status: provider sign-in, a reachable profile, profile storage and cloud save are not implemented. The current UI shows disabled Google/Apple options. The synthetic account-session model uses fake providers and cannot authenticate a person.

## Product behavior

- The User icon opens Google or Apple sign-in. Only a successfully authenticated account session may enter the profile flow. The profile contains preferred name, official name, birth date and address; cloud save remains disabled for now.
- Using the local wallet does not require an account. Account sign-in, device-authenticated vault unlock, and future cloud authorization are distinct states: none silently grants either of the others.
- Store profile data only after the vault's encrypted metadata, key custody, lifecycle locking and recovery gates are complete. Profile edits do not change document fields. Do not log provider tokens, profile values, document data or keys.
- Cancellation, errors, provider mismatch, account-session clearing and stale asynchronous results must leave profile access closed. A real adapter must validate the provider response; the synthetic model trusts its caller and is not a security boundary. Define session expiry, offline access, logout, account changes and provider revocation before production.

## Integration constraints researched 10 November 2026

- The Flutter team's [google_sign_in package](https://pub.dev/packages/google_sign_in) supports Android, iOS and web; its Android integration requires configured OAuth client identifiers as described in [google_sign_in_android](https://pub.dev/packages/google_sign_in_android). The current application ID is a development placeholder and must not be treated as the final registration identity. Package/version selection, dependency admission, redirects, client IDs and real-device testing remain open.
- Apple's [Sign in with Apple setup](https://developer.apple.com/documentation/signinwithapple/configuring-your-environment-for-sign-in-with-apple) describes additional Services ID, private-key and redirect configuration for web or other platforms. Its [web setup](https://developer.apple.com/help/account/capabilities/configure-sign-in-with-apple-for-the-web) associates the service with a primary Apple app. Android support may therefore need a separately reviewed provider flow and server-side component; local-only vault storage does not imply that external sign-in works offline or without provider infrastructure. Do not embed private signing keys in the app.
- Neither provider should receive vault keys or document plaintext. No provider accounts, cloud projects, Apple registrations, paid services or backend have been created. Confirm approved identifiers and platform-specific setup only when a concrete implementation is ready.

## Evidence and next actions

`ExperimentalAccountSession` tests fake success, cancellation, provider mismatch, failure, concurrent attempts and a late result after session clearing on Dart and Chrome. The UI tests assert that provider options are disabled and profile fields are not reachable through the current User flow. These do not verify provider tokens or actual authentication.

Next: review provider package versions, OSS/transitive dependencies and iOS/Android support; design token/session validation, lifecycle, sign-out and Android Apple-sign-in requirements; then implement narrow adapters and test with configured test accounts. Keep the profile gated and cloud save disabled until those checks pass.
