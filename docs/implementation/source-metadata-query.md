# Selected-source metadata query

Debug Android candidate; real Select/Capture admission remains false in Dart and native code. Metadata is an untrusted hint, not content verification, decoder permission or provider trust. No cipher, catalog, backup or stored-file capacity change.

`ExperimentalDocumentSourceBridge` and the generated provider suite share the exact `ExperimentalAndroidSourceMetadata` adapter and `ExperimentalSourceMetadata` policy. The adapter makes one query with the display-name, size and MIME columns and the existing `CancellationSignal`. There is no uncancellable `getType` call or reduced-projection retry. Unsupported projections fail generically.

| Hint | Policy |
| --- | --- |
| Name | Keep valid nonblank Unicode within240 UTF-16 units/480 UTF-8 bytes, excluding controls; otherwise use `Document`. Malformed surrogate sequences also use the fallback. This is display text, never a path. |
| Size | Unknown/null is permitted. Known values must be0..250 MiB; actual stream bytes remain independently bounded and verified. |
| MIME | Only exact PDF/JPEG/PNG hints are retained. Missing, null or other values remain unknown. A hint does not validate file contents. |

Each source owns a one-query cleanup record before query execution. The row wrapper is registered before resolver IO can allocate or block. Early revocation retains the wrapper so a late cursor remains reachable. Failed close retains that exact row/cursor; a replacement query refuses. Only acknowledged close after query completion/IO joining permits source retirement. The input/descriptor and detached-source cleanup ledgers remain in force. Cursor-close acknowledgement is not a physical-erasure or universal remote-provider guarantee.

Ten host policy/fake-row groups pass, including Unicode/range/defaults, single-query rejection, early/late cancellation, failed-close retention/retry and late acquisition. Report `.local/verification/source-metadata-host-20261111T225113443030Z-70958/report.json`. Independent source review resolves the cursor-ownership P2; no independent host replay is claimed yet.

The generated Android provider suite is compiled into the separate no-permission API probe. It uses independent platform column constants, a different provider process (PID/UID positive checks), actual cancellation-aware query IPC, explicit listener-ready/cancellation-observed handshakes and cursor counters. Four actual API35 groups/138 assertions pass: hint defaults/range errors; projection rejection; honored cancellation; ignored cancellation/late cursor cleanup with replacement refusal. `getType`/`openFile` stay unused. A readiness/cancellation-observation race was corrected by source review before execution.

Actual report `.local/verification/index-worker-emulator-20261111T231411856459Z-71357/report.json`, status `PASS_SOURCE_METADATA_QUERY_ONLY`, no pending queries, expired watchdog or real-intake admission. APK65933 bytes, SHA256 `d93d562a80823ced238eeb26ffb09737c7e141600f5ac340adc7b58d6f1240b4`; nine exact source hashes include the two helpers used by the bridge. Package/provider process removal, sync, awake1 restoration and emulator join are verified. Independent QA observes the saved result/logs/hashes/compiled manifest; twelve mock guards pass independently. This is not an independent emulator replay or an all-provider guarantee. Native app compilation is tracked separately in the project log.

Full bridge epoch/Activity integration, cursor-close fault behavior, real system/third-party provider compatibility, picker/permission flows and physical encrypted intake remain separate gates. Never bypass the emulator's failed hardware-authentication policy or enable real intake from this component evidence.

Both main-app debug targets compile with the actual bridge integration: generated24.892s, normal14.302s; focused source-channel/intake widgets18PASS. Report `.local/verification/source-metadata-app-20261111T231806102608Z/report.json`. Generated APK SHA256 `602bd0011dc5023fc8deea672f7e7c5e27bc00542ab36110a723eeb6c6a1d501`; normal `e2d52cb2f2a75d19580924a1036a6857cab98a755499bf9fe63f1614a9165220`, each150412694 bytes **debug, not release-size evidence**. Immutable copies and source hashes saved; normal output restored. Independent QA verifies hashes/logs/18-test terminal result and both copied and APK-internal launcher manifests. This is artifact/compile evidence, not physical source admission. Existing nonfatal SDK XML warning retained.
