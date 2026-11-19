# Generated Java-wire index bridge probe

This is a separate test APK, not the normal app. It drives actual SDK
`MethodChannel` and `StandardMethodCodec` bytes through a local implementation of
`BinaryMessenger` on the actual Android main Looper. The production
`ExperimentalIndexBridge`, `IndexWorkerOwner`, Binder `DocSafeIndexService`, JNI
and SQLCipher cache execute unchanged. Authorization is a generated locator,
store and live-generation callback: **Keystore/Root authentication, Dart engine,
app UI and physical-device acceptance are NOT_RUN.** No network permission,
wallet, external document, root key, provider URI or normal app package enters.

The fixture asserts claim-only calls allocate no binding/worker; refuses unclaimed,
older-issued, consumed, authorization-revoked and generation-changed claims;
observes the exact decoded derived TEST key transfer wipe; builds 10,000 generated
documents plus member/trip metadata; verifies 200 chronological pages twice;
refuses a wrong cookie; and verifies stale close cannot revoke a fresh bridge's
worker. Three full successful bridge/worker cycles close with observed real Binder
death and exact local unbind before replacement. This is not 10,000 Android process
spawns, app performance, Dart channel integration or anti-rollback evidence.

`ObservedCodec` delegates all encoding/decoding to the cached real Flutter SDK codec
and only observes its decoded key reference. Local input codec buffers are wiped;
no claim is made that every framework/VM copy can be erased. The local messenger
never implements a fake MethodChannel/Result/codec. Probe orchestration runs on a
background thread; encoded handler dispatch and bridge control run on main.

The cached Flutter jar is about 181MB. The builder extracts only the transitive
common-channel/codec class closure, checks its scope and bounded size, and records
original class hashes and jar identity. Static inspection at preparation found
27 classes / 59,858 uncompressed bytes; this is not compilation/runtime evidence.
No Flutter engine library or new framework is added.

## Root execution after independent review

The author performed no builds, formatter, emulator, installation or runtime tests.
After integration, inspect other work and memory, then execute **serially from the
PRIMARY checkout**, using its resource guard. Every subprocess inherits that lease.

```sh
python3 tools/resource_job.py -- python3 tools/build_index_bridge_runtime_probe.py --native-report .local/verification/index-android-20261119T045724Z/report.json
```

Use that native report only if the existing source/artifact/ELF checks accept its
actual current hashes. A mismatch requires root's fresh native build; the probe
never substitutes a binary or weakens the exact 11-export, dependency, sodium and
16KiB LOAD-alignment gate. If the approved report's folder differs, pass its exact
existing path. The builder never installs/runs its APK.

Review the resulting build receipt, then pass its exact report path:

```sh
python3 tools/resource_job.py -- python3 tools/probe_index_bridge_runtime_owned_emulator.py .local/verification/index-bridge-runtime-build-<new>/report.json
```

Build-tools/D8 36.0.0 and cached Kotlin 2.4.0 are selected explicitly; actual tool
hashes are recorded and rechecked. Every build creates a unique `dev.docsafe.indexbridgeprobe.p<32hex>` application ID;
the manifest is generated from the checked-in template. An exclusive retained attempt marker permits only one execution per build/package,
including failure; retry requires a fresh build/package. Every execution creates a
fresh AVD under its own verification directory using only the approved API35
arm64 system image, 1536MiB and two cores. It never copies/resets an existing AVD,
changes credentials, touches a phone, restarts ADB or removes an unknown package.
Reserved emulator-5580 must be absent. A stale or uncertain serial blocks execution.

The driver bounds boot/install/probe together to 240 seconds, followed by a bounded
cleanup attempt. It refuses a preexisting exact package. Cleanup requires the exact
installed APK hash/UID, acknowledged uninstall, package/process absence, owned
Popen termination and reserved transport absence. Uncertain cleanup remains FAIL /
`cleanup_unknown`; a Popen exit alone does not establish full emulator shutdown.
Verification folders and failure logs are retained; no recursive deletion is used.

The production claim-scope remedy is a separate prerequisite commit `d64e296`, atop
`cb87ba9`. Pure generation-change refusal cannot be claimed for the older token-only
protocol. Root must independently review and run the actual Dart/host gates too.
