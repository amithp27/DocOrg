# Enrolled-session cleanup ownership

11 November 2026. The outer wallet session no longer drops a child revoker unconditionally when an operation fails. `ExperimentalSessionCleanup` retains failed callbacks separately from the current registration, checks admission, and retries exact failed callbacks on close. Root disposal is independently attempted and retried; a successfully released root is never disposed again by this owner. It exposes no keys or key getters and changes no stored format/cipher.

An operation failure first joins its transient child. Failed cleanup locks the wallet and remains reachable through the session; the original operation or uncertain-publication error is retained. Unregistering a current callback cannot clear failed callbacks. External lifecycle registration remains while key cleanup is unresolved. Late/reentrant registrations remain owned; overlapping active ownership revokes/releases both rather than silently replacing one. Successful operations may detach a child only when its persistent owner already exists.

Full regression testing found an important distinction: uncertain recovery-envelope writes must keep their same kit for readback reconciliation. That kit is already owned by the session's persistent candidate set and is no longer incorrectly registered as a transient operation child. It still closes on wallet lock. No uncertain object is overwritten or automatically recreated.

| Test name | Intent |
| --- | --- |
| Successful ownership transfer | Preserve a persistent recovery candidate after a normal operation. |
| Failed operation with clean child | Release transient keys while leaving an otherwise usable root intact. |
| Failed child survives unregister | Block admission and retain the exact failed callback through cleanup retry. |
| Root retry | Retry failed root disposal without repeating successful child cleanup. |
| Independent failures | Attempt and retain both root/child failures; retry only unresolved releases. |
| Late child | Dispose a newly returned child synchronously after revocation. |
| Multiple late failures | Keep every failed callback instead of overwriting an earlier owner. |
| Reentrant late registration | Retain a callback added during cleanup for a subsequent joined pass. |
| Reentrant revoke | Avoid recursive/double disposal. |
| Overlapping registrations | Revoke/release both owners rather than lose a handle. |
| False successful completion | Prevent completion/unregister from discarding a prior failed release. |

Eleven direct callback-owner fault tests and 40 focused owner/recovery-retry/export cases pass. These fault tests exercise callback lifetime, not injected native memory faults. Existing actual session/recovery/crypto tests separately cover integration. Initial full runs caught two recovery readback regressions; they were corrected and are not credited as passes.

Final full crypto 485 VM / 466 Chrome, app 247, clean crypto/app analyzers and generated/normal ARM64 builds pass. Candidate `.local/verification/docsafe-session-cleanup.apk`, SHA256 `0c1d99c94821cdd5d447d6f74509ae06a15ff76b36121c23f455fe6fdc9a918b`, remains local and uninstalled. Normal output restored; browser unchanged. Core20 and pinned195 checks pass. Native/physical evidence and real-data admission remain unchanged and separately scoped. No platform/dependency/account/configuration change.

Next: bounded preservation of legacy/unreferenced objects into an isolated destination, with exact readback and no invented history/complete-backup claim; then preservation migrations and scalable encrypted paging. Continue after the source checkpoint; phone last.
