# Protected session archive orchestration — 11 November 2026

The key-owning enrolled session and portable UI controller now orchestrate retained archive export. This connects the existing authenticated writer and exact-readback finalizer to a trusted asynchronous destination factory. No root/content key getter, new cipher, schema change, account dependency, real source or user-facing backup action was added. Native destination creation is supplied as a port; physical integration remains last.

The session freezes the reviewed head/envelope identities and takes its own secure copy of the supplied kit secret before awaiting. It checks the current committed head before allocating a destination. The existing exclusive store lease stays held while export blocks other operations. Every retained snapshot and payload is verified by the existing writer; a complete producer EOF and independently matching destination readback precede publication. Successful cleanup releases the export pin and leaves the same wallet session usable.

Acquisition reserves the exact owner before external work. Cancellation interrupts that owner before joining creation and checks for late ownership afterward. A failed create still retains its registered owner for cleanup. Unregistered/duplicate results retain admission rather than inventing cleanup authority. An adapter that cannot join its creation remains pending; no timeout relabels it safe. The production adapter must obey this trusted factory contract.

Lock revokes the root, derived writer keys and owned kit-secret copy synchronously, including preflight/creation. Failed cleanup retains IO ownership, not an unlocking secret. Session close must join/retry the exact finalizer before releasing the underlying store/port. After a publication attempt, cleanup never aborts or automatically republishes. Late lock at receipt delivery or UI refresh preserves an explicit publication-reconciliation outcome; a late result cannot restore visible metadata.

## Tests

| Test name | Intent |
| --- | --- |
| Session retained export and isolated restore | Restore generated retained data after disposing original in-memory root material and deleting the source fixture. |
| Stale reviewed head | Refuse destination allocation when the wallet changed. |
| Frozen kit/context | Permit caller-owned kit disposal and buffer mutation immediately after starting without changing the selected archive. |
| Pending creation lock | Interrupt the registered owner before joining a late creation result, then abort/release exactly that incomplete object. |
| Failed create reply | Preserve original wallet bytes while cleaning the already registered destination. |
| Corrupt independent readback | Refuse publication, lock the session and preserve original head/payloads. |
| Failed destination close | Retain source admission until an explicit exact-owner close retry; never republish or erase a published candidate. |
| Cancellation after publication attempt | Join the operation and retain uncertain outcome without automatic abort/retry. |
| Controller old action and busy export | Reject stale actions; block edits and refresh the same wallet only after export finishes. |
| Reentrant revocation | Coalesce interruption before callbacks can synchronously reenter cancellation. |
| Receipt and UI-refresh lock | Report publication reconciliation and conceal metadata when lock wins at final delivery. |
| Acquisition identity and late ownership | Preserve exact identity, join pending creation, reject malformed owners and retry failed interruption. |

Full crypto regression:218 VM/199 Chrome PASS, nine previously executed opt-in heavy workloads remain separately scoped. Final acquisition/receipt follow-up:21 cases PASS on both VM and Chrome. App111 PASS; crypto/app analyzers clean. Generated and normal Android ARM64 debug builds PASS; normal output restored. Source checkpoint resolves Git HEAD/ignored verified manifest. Logs are ignored under `.local/verification/session-export-*`.

Two new receipt regressions first failed with generic `StateError: Vault session locked`; that lost publication context. The fixed session/controller now retain `ExperimentalExportFailure.publicationAttempted=true`. Those failed runs are not passes. A reentrant interruption hazard was corrected by installing the shared completer before invoking source/native cancellation callbacks.

This remains a generated-data component candidate. A local app-private archive is not an off-device backup. Immutable recovery-kit encoding/setup, encrypted registration, saved-kit reimport verification, external destination/readback, user recovery screens, native repair, legacy-history reconciliation and physical validation remain required. Existing bounds (128 retained revisions,128 current documents,512 current assets,8 GiB archive aggregate) are not a completed long-term capacity promise. No provider registration, phone/ADB/emulator interaction, real documents or usage tracking occurred.

Preserved generated APK `.local/verification/docsafe-session-export.apk` SHA256 `05344aada3b89442d5d515b308bf6e529c4cc17121c8fa31dc67c04ce127c0c9`. Not installed. Documentation98 Markdown/163 boundary checks, core import boundary20, sodium provenance195 and `git diff --check` PASS. Final logs include `session-export-final-focused-{vm,chrome}.log`, `session-export-full-{vm,chrome,app}.log`, `session-export-{generated,normal}-build.log`, `session-export-final-{crypto,app}-analyze.log` and `session-export-plan.log`.
