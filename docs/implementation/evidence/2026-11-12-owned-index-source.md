# Owned native encrypted-index reference

12 November 2026 IST. Generated-only source/linkage and standalone evidence; no app dependency, JNI key boundary or production admission.

## Source and entropy decision

The vendor Java/JNI wrapper remains unadmitted for key-copy lifetime. A separate C-only route uses pinned SQLCipher Community 4.20.0 / SQLite 3.54.1 and the exact Android integration's LibTomCrypt gitlink. The latter's OS entropy helper can fall back to clock-based randomness. The owned build excludes that source completely and supplies an ABI-compatible adapter to the existing pinned libsodium default `sysrandom` implementation. The mutable LTC RNG hook was rejected because an unset/zero-return hook leaves the legacy fallback reachable. This is an entropy-source replacement, not a new cipher or stacked document encryption.

| Input | Observed pin |
| --- | --- |
| SQLCipher source commit | `355d4db92d3404e71faa8088d071a71d767807f4` |
| Android integration commit | `94bdf2589942b11a53b7d9a005d5c1e66920d4e8` |
| LibTomCrypt commit / version | `476a9579ae94f32b9ea9e2747bfb04b302370259` / 1.18.2 |
| LTC archive | 2,303,798 bytes; SHA256 `d4c18f3ad1acb4c13ebde0f0956e792465f0c9cbd5d4862a327e5f0926f523fb` |
| LTC inventory | 533 files / 7,473,910 expanded bytes; manifest SHA256 `b51a6c2dd9751f9a52d0baf93a71d32fa737b401b4cf20be7f6a7474344850c5` |
| Upstream Android source list | 16,115 bytes; SHA256 `ac530e26a3bff3cbdb717430159096651a75e105b375b29ff1ac91fc84cd86da` |
| Sodium stable source archive | SHA256 `5d829f95ea7be72eedf373b197f01df765171da80619b1291692d3f854e10e46` |
| Reused observed ARM64 sodium artifact | 417,240 bytes; SHA256 `62d06c4c5a202dc571688ad03f7d0c5104ba8038eeba1921053808ab3d36d6db` |

The exact LTC license offers public-domain/WTFPLv2 terms. Preserve its actual license and selected-file notices; do not substitute current upstream's different license. Complete distribution notices and independent sodium source-to-binary reproduction remain open. The sodium stable archive is bound by its observed digest, not assumed identical to a release tag. No signature verification claim. Sources: [pinned LTC helper](https://raw.githubusercontent.com/sqlcipher/libtomcrypt/476a9579ae94f32b9ea9e2747bfb04b302370259/src/prngs/rng_get_bytes.c), [pinned license](https://raw.githubusercontent.com/sqlcipher/libtomcrypt/476a9579ae94f32b9ea9e2747bfb04b302370259/LICENSE), [sodium API](https://doc.libsodium.org/generating_random_data).

## Adapter contract

`EntropyBridge.c` installs a minimal nonreturning worker-only misuse handler before sodium initialization, then verifies initialization and the expected default implementation name. The name is a configuration check, not authentication. No implementation setter is permitted. Initialization failure or overlapping initialization permanently refuses the process; a final compare/exchange prevents an in-flight initializer from undoing refusal. Requests above64 KiB, invalid pointers/zero lengths and missing initialization return zero without output access. The pinned SQLCipher provider requests32 bytes. Otherwise sodium supplies the full request or does not return normally.

The handler exits86 without logging, allocation, Java callbacks or attempted database cleanup. Pinned sodium can skip a custom handler after internal lock failure and fall through to abort; this is not a universal no-tombstone, instant-stop or physical-erasure guarantee. A dedicated worker and exact observed death remain necessary lifecycle gates.

Nine host stub/fork contract groups pass: missing initialization, failed handler setup, failed sodium setup, unexpected implementation, initialized-return1 success, misuse termination, blocked-child termination/join, initialization race and initialized-return0 success. Report `.local/verification/entropy-contract-20261111T212545229275Z-65568/report.json`. These are not kernel faults or Android/Binder evidence. First compile failed because the isolated environment lacked SDK headers; retained FAIL212530. Adding the explicit installed SDK path resolved it. Independent review found initialization-refusal and child-lifetime P2s, then a stale-PID signal window; all corrected/re-reviewed before execution. Signal masks now cover fork/publication and reap/reset; each child has its own bound.

## Actual C-only build and runtime

`build_sqlcipher_owned_reference.py` verifies the exact source inventory and compiles the upstream419-source list minus `rng_get_bytes.c`, one compiler at a time. The static archive contains no RNG definition. Final garbage collection and an explicit version script retain only `docsafe_generated_index_probe` as an exported function. No vendor Java/JNI/C++ wrapper or Kotlin/AndroidX dependency is added. This test function can exit its disposable process and must never be used as an application handle API.

First source build failed at link on Android logging symbols; retained report `owned-20261111T212928673692Z-65666/report.json`. Upstream `SQLCIPHER_OMIT_LOG_DEVICE` and `SQLCIPHER_OMIT_DEFAULT_LOGGING` flags removed that route. Successful report `owned-20261111T213037835552Z-66983/report.json` under the ignored LTC cache records429 steps, all exit0. NDK28.2 / API23 ARM64 compilation is not API23 runtime evidence. Actual dynamic dependencies are sodium, dl and libc; no system SQLite or C++ runtime dependency appears.

| Artifact | Bytes | SHA256 |
| --- | ---: | --- |
| Standalone launcher | 9,328 | `e2602d41519d6cc09590b669e8b2047d98b1e114a8f053fd859226f78f3827bd` |
| Owned reference library | 1,378,592 | `e8c008d8a652f10cfe4b102f2596cee7acbfa76af642f263e0d26b447a4892dd` |

Owned API35 ARM64 emulator runtime passes six groups using actual sodium-backed entropy: engine/provider/status, encrypted create/read/reopen, wrong public key, altered page, integrity and strict close. Report `.local/verification/sqlcipher-emulator-20261111T213356603975Z-68312/report.json`; profile `owned-source`. Healthy8192-byte output SHA256 `f49ee4dbc53b7215ea947066db7850aa8e9f4f390020a466915779d9f69413b5`; altered8192-byte output `0813e7058611467cd73d21f1a13ce8d6d8be2e30c686b854a18857209b9e7cc3`. Exact namespace removed/synced, awake restored/synced and emulator joined before terminal PASS. No app install, credentials, CE unlock or phone action.

Independent source review found no further confirmed P1/P2 in the builder/profile; independent evidence inspection confirms all artifact hashes,429 exit0 steps, absent archive RNG and exact export/dependency set. It was not an independent build or emulator replay. Seventeen mock/preflight/marker guard tests pass, including default lifecycle regression and exact owned-artifact/entropy-result refusal; independent17-test replay passes in0.086s, exit0.

## Actual combined OS-source-denial runtime

`build_sqlcipher_entropy_faults.py` compiles the separate ARM64 driver against the same adapter and sodium artifact, without rebuilding or altering the proven SQL library. Driver12536 bytes, SHA256 `40017885e75a574c80879f5ce8de1353c1abca5378824664091c394dce27227a`; build report under `owned-20261111T213037835552Z-66983/entropy-faults-20261111T213812483172Z-68603/` in the ignored LTC cache. Independent inspection verifies all four artifact sizes/hashes and source/profile review finds no further confirmed P1/P2.

Actual report `.local/verification/sqlcipher-emulator-20261111T214059174587Z-68656/report.json`: two entropy groups PASS followed by six ordinary encrypted SQL groups PASS. Each fresh, single-threaded child eagerly loads libraries, installs a process-local seccomp filter, checks ARM64 architecture and verifies exact raw syscall denial results. Before initialization the markers are `READY_ENTROPY_BEFORE_INITIALIZATION`, `VERIFIED_ENTROPY_OS_DENIALS`, `ENTER_ENTROPY_ADAPTER`; after successful initialization and a successful32-byte baseline they start with `READY_ENTROPY_AFTER_BASELINE`. Each exits86 through the actual adapter handler. Normal return, signals/timeouts or missing/reordered/extra markers would refuse; unsupported setup is NOT_RUN. No fixture output appears during either entropy-only phase. This establishes termination under combined OS-source denial in this exact binary, not attribution to one entropy branch. [Kernel contract](https://docs.kernel.org/userspace-api/seccomp_filter.html).

The following normal SQL fixture healthy8192-byte SHA256 is `c47b63a2a79bf448d110cbf1668cde2bce7fdb9e2452b55d0a4708065443e174`; altered8192-byte SHA256 `99a573b285c562fc9e1fb700fd145a5f3b785dba8c99ac786d8930ad805453ad`. All exact guest inputs/outputs removed and synced, awake restored/synced, emulator joined and shared lease released. No global OS settings or other process entropy policy was changed by the child filters. This is not an independent OS-fault/emulator replay.

## Remaining gates

No SQL-publication-under-entropy-fault, blocked entropy, Binder/client death, internal-lock failure or tombstone acceptance follows. Next implement and test the generated private-worker lifecycle, owned JNI connection/key/statement transfer and complete source-head/query binding. Keep authoritative paging/history/version/space/recovery and user stress/soak gates open. Existing file encryption, catalogs, capacity guards and default-off real-file controls are unchanged.

Independent host execution after the OS-denial run reuses the exact previously independent CommonCrypto reader (binary SHA256 `e7ca107dbae3785b47d941bb40d676db9cb618f5c5bb3a25229b6a84be7401c5`, source SHA256 `4927990d6461363ba3a4c31cebad7abc7bddf7dcd2417a55741c58a20a77a002`). Three groups PASS, exit0: latest healthy marker/integrities, wrong public key and altered page (both NOTADB26). Input hashes remain unchanged. Report `.local/verification/sqlcipher-owned-cross-provider-qa-20261111T214323977326Z/report.json`. Independent QA also observes the saved two-phase/six-group runtime and teardown evidence; it does not replay the Android/OS-denial experiment.
