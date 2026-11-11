# Catalog-bound original-file replay

11 November 2026. Portable source preparation for Download; no external destination or user export permission is enabled.

The catalog session now binds a prepared replay to its exact authenticated catalog object, document and payload IDs, catalog ciphertext length/digest and a caller-supplied current-action check. It fully authenticates the first pass before returning a one-use source. A valid encrypted file with a different catalog digest is refused. Caller-owned IDs are copied before asynchronous work.

Only one preparing or retained replay is allowed per catalog session. The session registers the protected replay-key owner before the first await. Session close revokes it and independently attempts other key cleanup; failed releases remain owned and block replacement until exact cleanup succeeds. Closing a returned preparation revokes it before disposal and is retryable. No key, source or plaintext getter is exposed. Replay callers must still join outstanding IO and close the preparation after success or failure.

Fourteen new cases join the existing eleven catalog tests: exact one-use replay; wrong digest; unknown asset; foreign catalog/session/selection; stale checks before either pass; close during first read; close after preparation; close during append; changed first data frame; late framing corruption; overlapping preparation; mutable caller IDs; failed preparation-key disposal; failed returned-source disposal. Focused25 VM/Chrome pass. Full results/build hashes are recorded in the project log.

An initial test incorrectly expected no output after corruption in late framing. The observed authentic prefix is permitted by the replay contract; the test now separately proves zero output for an early changed data frame and failure after an authentic prefix for late corruption. Neither case reports success. Download must disclose uncertain/partial external copies and must not automatically delete, truncate or retry them.

No cipher, schema, dependency or capacity change. This adds the catalog binding missing from the [primitive](verified-stream-replay.md), but not current-head authority by itself: the owning application must supply and enforce that check, explicit original-data consent, fresh unlock and purpose-specific destination ownership/readback. Private viewing and encrypted archive contracts remain separate. Native target, UI, real-provider and physical-device validation are pending.
