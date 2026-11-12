# Account authentication and profile

Updated 12 November 2026. Implemented behavior and remaining provider configuration are maintained in [provider-login.md](provider-login.md).

The User screen offers Google/Apple choices and **Skip login**. Skip is an explicit local mode with no provider identity, token, login claim or cloud authorization. It allows the profile/family flow only when the encrypted wallet is unlocked. This latest user requirement supersedes the former provider-only profile restriction. Leaving local mode for sign-in choices revokes transient profile access and relocks the wallet; committed information is kept.

Account identity, device-authenticated vault unlock and future cloud authorization are independent. Google has a configuration-gated Android SDK adapter; Apple integration and owned provider registrations remain unfinished. The UI-review host alone uses labelled fictional adapters. Real builds must never substitute simulated authentication for missing configuration.

Private preferred/official name, birth date, address and family information live in encrypted wallet metadata. Provider subject metadata does not prefill these fields or derive a vault key. Background locking, stale-result rejection, cancellation and provider sign-out cleanup remain required. Recovery stays reachable without account login and cloud remains disabled. No private signing key, client secret or document data belongs in app configuration or logs.
