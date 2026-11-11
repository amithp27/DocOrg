# Retained cleanup after an unsuccessful wallet opening

11 November 2026. A wallet can fail before its normal session is returned: load/unwrap/store-open/initial catalog checks or lifecycle handoff may fail, and cleanup can fail independently. The previous `unlock` finally could unregister the remaining owner before the controller received that session. This packet preserves that owner instead of treating failed opening as fully released.

`ExperimentalWalletOpenCleanupRequired` retains the original cause, cleanup error and a sealed **cleanup-only** capability. It exposes revoke/close, with no key, metadata, normal operation, unlock, reset or publication access. Its close future reserves before callbacks/reentry, coalesces concurrent release and retains failed state for retry. Root revocation precedes asynchronous IO; ownership transfers to a constructed session once, and successful root/store/port/lifecycle releases are not repeated where tracked. Failed unregistration also retains its exact owner.

The controller retains failed opening capabilities even when that opening's own lock callback already advanced its generation. Its close barrier waits for opening completion before joining late owners. Failed owners block replacement ports/unlock; explicit retry joins the same owners. Initial cleanup failure is reported once, rather than silently showing success or requiring endless acknowledgement after the actual fault is fixed. Disposal also keeps the unresolved release state available to the caller. No original document/record/head is overwritten, erased or recreated.

Broader review traced both runtime unlock callsites. The generated-wallet controller uses this ownership path. The developer storage probe now retains opening and normal-session release callbacks, blocks other probes and offers joined release Retry; it does not discard a failed owner in its finally. The probe still uses generated data only and is not a production flow.

| Test name | Intent |
| --- | --- |
| Pre-session failure | Retain failed port release/original cause and provide stable explicit cleanup. |
| Root-transfer/store-open failure | Clear temporary transfer while retaining release retry. |
| Partial session store failure | Retain session/store, skip an already released port on retry. |
| Partial session port failure | Skip the already released store on retry. |
| Independent release failures | Attempt both store/port and retain only unresolved work. |
| Lifecycle unregister failure | Keep the exact cleanup owner without repeating successful port release. |
| Held cleanup | Join repeated callers to one future while preserving lifecycle ownership. |
| Late revoked load | Reject before creating a store and retain required cleanup. |
| Controller before/after session creation | Block replacement ports until failed opening release is explicitly joined. |
| Late barrier handoff | Retain a cleanup owner that arrives after controller locking begins. |
| Dispose during opening | Join late failed cleanup and forbid future unlock. |
| Cleanly released opening error | Preserve the original error when no cleanup remains. |
| Failed constructed-session handoff | Retain the exact session despite a registration callback error. |
| Wallet Retry UI | Keep access blocked, then release/reopen the same unchanged encrypted wallet. |
| Developer-probe Retry UI | Retain the direct caller's owner, disable replacement and join explicit retry. |

Fourteen direct fault cases and two app widgets pass. They use actual portable enrollment/session crypto with injected memory-port/transport release errors; they do not inject native allocator/Keystore/physical power-loss faults. Full crypto552VM/521Chrome/app255, clean core/app analyzers and generated/storage-probe/normal ARM64 builds pass. A restricted Flutter run could not bind localhost; the permitted local-server rerun passed. Earlier failed setup/harness runs remain dated failures, not acceptance passes.

Generated candidate `.local/verification/docsafe-opening-cleanup.apk`, SHA256 `5e73354c58a8e4c7f27672ee223a22f1d97fc815b75875d6e299dbb04ab3502c`; separate storage probe `.local/verification/docsafe-opening-cleanup-storage-probe.apk`, SHA256 `7ce0df85e257b9c6ea0e06f08eca48d3ced5fa5fb9bf0f9169c20375784c5046`. Both are local review artifacts; normal build output is restored. No cipher/schema/dependency change or new real-data/physical admission.

The scheduled [cross-layer review](evidence/2026-11-11-continuation-self-review.md) completed10:28:49UTC/15:58IST, next~13:28UTC active work. Its source coverage inventory and limitations are recorded separately. Isolated emulator entry/refusal E2E passes; uploads/camera/share/download, actual hardware/provider behavior and production migration/indexing remain open. Continue into controlled generated-data emulator provisioning and document-source workflows after the checkpoint; notify the user when physical phone validation is ready.
