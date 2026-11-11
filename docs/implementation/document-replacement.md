# Reviewed document file replacement

11 November 2026. Generated-data candidate. Real Select/Capture remain gated; this does not admit real documents or physical-device behavior.

## Behavior and ownership

Re-upload replaces one exact file within a reviewed document. Document identity, name/type, owner links, original entry timestamp, other files, profile/family and trip references are preserved. A new payload ID/content key and new authenticated catalog/snapshot are allocated; originals are never overwritten or deleted. Previous versions remain in authenticated retained history, with the existing bounds. There is no version-history browsing UI or new last-replacement timestamp field in this packet.

The portable controller/session APIs freeze caller-owned document/file/head bytes and use the existing exclusive operation, root-revocation, source-cancellation and expected-head publication controls. An unknown document/file, stale reviewed head or previously replaced payload refuses before consuming new input. Complete candidate payload authentication/readback precedes the normal head switch; lost publication acknowledgement remains uncertain and is never automatically retried as another import.

The shared intake locks before Select/Capture, owns the late source, returns to the foreground and unlocks freshly. It checks the original reviewed head/asset, then asks “Replace file?” without editing document metadata. Both routes use the shared header preflight. Declining or cancelling reads no replacement bytes; later confirmation cannot authorize a cancelled operation. A head change during the picker or confirmation refuses. Failed source cleanup keeps admission blocked until exact cleanup succeeds; a replacement may already have committed, so the UI asks the user to reopen rather than duplicate it.

The detail action keeps the Re-upload icon/tiny caption. It is connected only when source intake is available and the detail has one file; lower-level replacement supports an explicitly selected asset in a multi-file document. UI multi-file selection remains pending. A successful replacement returns home. Background/revision loss hides and closes the confirmation, locks the wallet and preserves the current file. The normal/generated app's real-source gate stays false; widget/component adapters do not enable it.

## Capacity and cost

Replacement preserves live document/asset counts and can operate at the128-document catalog bound if retained history has room. It still adds a new payload and snapshot to the retained128-snapshot/8GiB/1,024-entry budget; it cannot bypass capacity by repeatedly replacing one document. Historical old payload bytes remain counted. The same250MiB per-file streaming/crypto limit applies. Metadata preflight/full candidate verification and temporary encrypted evidence have the same costs as import; there is no whole-file plaintext allocation or extra cipher layer. No new phone/battery/latency benchmark is claimed.

## Tests and limitations

| Test | Intent/result |
| --- | --- |
| Backend10 VM/Chrome | Verify selected-file replacement, unaffected assets, multi-person ownership/trip/profile/date preservation, decryptable historical original, unknown/stale/invalid contexts, failed source/revocation, uncertain publication, live128-document bound and retained128-snapshot refusal. PASS. |
| Shared intake18 VM/Chrome | Existing import checks plus fresh replacement confirmation, decline, picker/confirmation head changes, late cancellation, unsupported media and failed-cleanup reconciliation. PASS. |
| Controller17 VM/Chrome | Existing session checks plus caller-array snapshots/reopen and revoked-action refusal. PASS. |
| Intake widgets6 | Existing intake cases plus confirmation/navigation and valid foreground→inactive→hidden→paused privacy/cancellation transitions. PASS. Tests use explicit header fixtures, not decoded user documents. |

Full crypto573VM/542Chrome, app258 and clean analyzers PASS. The initial nullable generic inference error and lifecycle-fixture failures were fixed before the final passes; direct resumed→paused synthetic events are invalid for Flutter's lifecycle listener, so tests now model the real transition sequence. Interrupted full runners produced no accepted result and were rerun. Native/core media/camera evidence from the preceding checkpoint retains its separate scope. No cipher/schema/dependency change, hardware bypass, source admission or physical replacement acceptance.

Next: explicit verified plaintext Download/Share, source MIME/custom-type metadata persistence and the remaining real-provider/device tests; physical validation last.
