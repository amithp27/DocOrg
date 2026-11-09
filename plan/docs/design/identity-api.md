# Identity, token mediation and account API

Scope: [Android/iOS first with browser-compatible core](../planning/platform-scope.md). Full browser vault behavior below is deferred T13; portable core/codec browser proof and support/account website remain current.
Revised 16 October 2026 for confirmed Google/Apple-only accounts. Provisional implementation contract; no OAuth transaction, server or store integration has run. [Security](security.md) owns vault keys. This document owns identity/session/grant/API rules.

## Deliberate boundaries

Local vault functions require no app account/API. Only Google or Apple identity authenticates an account; explicit Drive consent authorizes cloud access; local passphrase/biometrics/recovery material unlocks document keys. Never merge these authorities. A paid entitlement never becomes a decryption key. Link identities using issuer+subject, not email; Apple relay addresses and account transfer do not justify automatic email-based linking. Linking/unlinking needs recent account reauthentication; prevent removing the last usable identity accidentally.

Baseline: a small OSS Node/Fastify/PostgreSQL relying party using an admitted maintained OIDC client, opaque database sessions and server-held encrypted provider refresh grants. `openid-client` is a protocol library, not a complete account/session implementation; our sessions, CSRF, grant ownership, deletion and audit remain explicit work. Do not implement JWT signature/issuer/discovery validation from scratch. An integrated OSS auth library is an alternative if its native/refresh/encryption/restore behavior reduces custom code after proof; no mandatory external IdP service.

Provider redirects/system user agents are preferred. No Google GIS/Picker/analytics code executes on the vault origin throughout its lifecycle. If a provider needs a hosted picker/library, isolate it on a distinct auth origin/security principal that holds no vault keys and define a narrow challenge-bound return. Login/cloud exceptions do not weaken that execution boundary silently. [RFC 9700](https://www.rfc-editor.org/rfc/rfc9700.html), [RFC 8252](https://www.rfc-editor.org/rfc/rfc8252.html), [Google server flow](https://developers.google.com/identity/protocols/oauth2/web-server), accessed 2026-10-15. Our timeouts below are provisional product choices, not values mandated by these sources.

## Transaction and session rules

An authorization transaction has random ID/state/nonce, fixed provider/client/redirect, intended action (login/link/cloud-connect), account/session binding if present, native challenge if present, creation/expiry, single-use state and an allowlisted post-action target. Start -> pending -> callback-validated -> redeemed or rejected/expired. Consumption and identity/grant/session updates are transactional. Callback retry cannot produce two sessions or relink a grant. Use PKCE S256 where the exact provider/client supports it, and never silently downgrade a flow that requires it. Verify issuer/audience/signature/nonce/expiry and provider-specific authorized-party claims; discovery/JWKS addresses are allowlisted, timeouts bounded and stale keys handled through reviewed library behavior.

Native callback returns a short-lived one-use code bound to a device-generated verifier/challenge and verified app/universal link. Never return reusable account/provider tokens in a URL. The native exchange atomically consumes the code, validates the verifier and issues a native app session. A stolen callback without the originating verifier must fail. Do not use an unsupported Google Android custom scheme or mobile loopback redirect by copying a web sample.

Web session cookie: Secure, HttpOnly, Path=/, host-only `__Host-` prefix, SameSite=Lax if compatible with the proved flow. Mutations require explicit origin/CSRF validation and supported content type; native bearer endpoints verify the opaque session, not an invented Origin requirement. Apple provider form-post callback is separately allowlisted and validates its server transaction binding without assuming a normal SameSite cookie arrives. This exception does not exempt ordinary API mutations. No session fixation: renew session ID after login/reauth; hash tokens at rest and never log raw values.

Proposed limits: OAuth transaction 10 minutes; native exchange code 60 seconds; web/native account session absolute 30 days and idle 7 days; sensitive account/link/destination/erase actions require account reauth within 5 minutes. These are account-session limits, independent of the vault's short idle/background lock. Server verifies time and revocation on every authenticated request. Logout revokes that session and locks local UI by default; provider disconnect and local erase are separate. Give a recent-reauth list/revoke-other-sessions control. Concurrent personal-device sessions are permitted. Provider auth outage must not block local document open/export.

Google identity uses validated stable subject, not email or tokeninfo as a production verifier. [Google OIDC](https://developers.google.com/identity/openid-connect/openid-connect) was successfully read in this round, resolving the initial retrieval gap. Source: [openid-client security policy](https://github.com/panva/openid-client/security/policy), accessed 2026-10-15, supports version/lifecycle review but is not admission of a future package. Apple Services ID/bundle grouping, client-assertion renewal, private relay sender configuration and team-transfer user migration are operational gates if those capabilities apply; account/vault recovery must not depend on an unverified email channel.

## Cloud grant lifecycle

Store owner, provider subject, production application/client identity, exact consented scopes, destination/account, encrypted refresh token with key version, status and concurrency version. Keep token-encryption secrets outside SQL and its backup; test their separate recovery. They are service secrets, never vault keys. Browser/native clients obtain only short-lived provider access tokens in memory; client JavaScript and compromised endpoints can steal those tokens. HttpOnly app cookies do not protect a token deliberately returned to the client. Direct client<->Drive file transfer avoids application-server file egress but still consumes device/provider bandwidth and project quotas.

Refresh under per-grant row lock/CAS with a bounded timeout; preserve the old refresh token when a successful response omits a replacement. Do not clear a valid grant on a transient timeout. Handle invalid_grant/revocation as reconnect-needed; exponential jitter/backoff for retryable failures, no endless relogin loop. Cross-account grant lookup always fails ownership checks. Recheck actual provider scopes after consent, including partial consent. Separate dev/staging/production application projects and prove access to files created by the intended production app. Google testing-mode Drive grants can expire after seven days; production consent/verification is a separate gate. [Google OAuth lifecycle](https://developers.google.com/identity/protocols/oauth2), [OAuth policies](https://developers.google.com/identity/protocols/oauth2/policies), accessed 2026-10-15.

Existing-file retrieval/recovery/export must still work after paid-plan lapse, including remote-only content. Do not gate the grant refresh endpoint merely on premium status. `drive.file` access tokens can authorize writes as well as reads; returning them is not a tamper-proof server enforcement mechanism for paid upload restrictions. Client-side premium UX and verified entitlements are a commercial control, not a vault confidentiality boundary. A stricter anti-piracy scheme is not justification for proxying plaintext or withholding recovery.

## Proposed operations

| Operation | Required behavior |
| --- | --- |
| GET /v1/session | Minimal user/session/entitlement state, no document index; no-store |
| GET /v1/auth/:provider/start | Fixed registered flow and intended action; transaction binding, not arbitrary return/provider URL |
| GET or provider-required POST /v1/auth/:provider/callback | Bounded provider fields; exact transaction validation and one-time redemption |
| POST /v1/auth/native/exchange | One-use code + original verifier; account session only |
| POST /v1/session/logout | Current-session revoke; idempotent; local lock is client behavior |
| GET /v1/sessions and POST /v1/sessions/revoke-others | Own minimal device/session list and recent-reauth revocation |
| POST /v1/cloud/google/connect | Separate destination/Drive consent and owned grant transaction |
| POST /v1/cloud/:grantId/access-token | Ownership/status/scope checks, serialized refresh, no token logs/cache; paid lapse does not deny recovery |
| DELETE /v1/cloud/:grantId | Revoke/disconnect; not a cloud-file erase promise |
| POST /v1/purchases/verify | Server-verified proof + store identity/account mapping; idempotent; not client boolean |
| POST /v1/store-events/:store | Authenticate provider event, persist deduplicated receipt before acknowledgement, reconcile current authoritative state |
| POST /v1/account/deletion | Recent account reauth, durable deletion job/status receipt; no vault key required |
| GET /v1/account/deletion/:requestId | Minimal owned/scoped deletion receipt; external web request path also supported |
| GET /health/live and /health/ready | Minimal health; private detailed diagnostics |

Per-route JSON/form/body/response caps and timeouts are frozen in the machine-readable API at T05, before implementation of those handlers. Candidate ceilings: ordinary command 16 KiB, callback 16 KiB, purchase/notification proof 256 KiB; exceed ->413 without logging body. Rate-limit starts at per-session/grant/IP budgets with shared-NAT handling; tune from abuse/load evidence. Global blanket account lockouts, arbitrary provider URLs and unbounded webhook bodies are excluded. Cookie mutations need CSRF/origin defenses; store/provider callbacks use their own authentication, content validation and replay protection.

Persistence: unique provider identity; unique hash(session token); unique provider purchase identity (Google purchaseToken, appropriate Apple transaction lineage/event identifiers); unique webhook event; owned grant IDs; durable SQL jobs for purchase acknowledgement/reconciliation and account deletion. No extra queue service. Delete status and token/session revocation must commit before reporting completion. Restore quarantines stale sessions/grants and reconciles deletion records before reopening public account flows.

[Session guidance](https://cheatsheetseries.owasp.org/cheatsheets/Session_Management_Cheat_Sheet.html) and [logging guidance](https://cheatsheetseries.owasp.org/cheatsheets/Logging_Cheat_Sheet.html), accessed 2026-10-15, inform controls. Logs use a strict allowlist of request ID/route template/result/latency and minimal security correlations. No raw URLs/query/callback bodies/authorization/cookies/provider tokens/kit/file names. Logging every possible value then applying string replacement is not the policy. Full OpenAPI/conformance, concurrency and authentication tests remain unrun gates.

Auth-origin clarification: another path such as /auth on the vault origin, or loading foreign code while the vault happens to be locked, is not isolation. The baseline uses redirects with no provider executable script on the vault origin at any lifecycle state. Any optional remote picker/library uses a distinct origin, no vault storage/keys, explicit allowlisted return and narrowly validated messages. Foreign script persisted through a service worker or same-origin storage before unlock remains a threat. A distinct origin is not automatically safe without the handoff contract.

## Current account/profile restrictions

First-use local operation without login is confirmed. App account creation/login accepts only google/apple,with fixed provider/config allowlists before redirects/callback parsing;unsupported values fail closed. No email/password/magic-link/phone-OTP account handler. A vault passphrase is local cryptographic unlock,not an alternative app-account provider. Account recovery remains provider/account handling;it never recovers missing vault keys.

PrivateProfile contact/name/address/birth-date fields are encrypted client data and are not a server profile endpoint. Minimal provider identity/email/session/entitlement remains disclosed account metadata. No document,ID/card number,trip field,OCR/mask,recipient address or prepared email attachment enters any account route. Linking and cloud connection never overwrite PrivateProfile or document fields. Google login grants no Drive access automatically;Apple login doesn't add iCloud. An Apple-authenticated account may explicitly connect a separate Google Drive grant after review.

Bulk email uses native client handoff,not this API. No SMTP/document-email job,attachment upload,recipient history or plaintext public-share service is introduced. Store/account deletion requests remain separate from user-requested local/cloud file removal. Exact account/logout/grant protocols and current per-route caps above remain T05 gates.
