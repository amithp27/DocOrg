# Persistent encrypted metadata engine — 19 November

Status: implemented and host-tested, **not linked into the Android wallet**. Root
owns manual implementation; the prepared managed writer was never launched.
This does not close the persistent application-index or full acceptance milestone.

| Boundary | Implemented / observed |
| --- | --- |
| Data | Key-free document/member/trip metadata only; no originals, OCR, content keys or recovery keys. Caller supplies normalized UTF-8 fields and protected source identity. |
| Protection | Pinned SQLCipher4.20.0, raw32-byte key through a wiped mutable keyspec; HMAC enabled, encrypted header, memory-only temporary storage. Host provider is CommonCrypto; existing owned Android provider/entropy/JNI admission remains separate. |
| Source admission | Complete marker, schema, exact source cookie and entity counts; incomplete/replaced-source caches refuse queries. It never authorizes vault publication or decryption. |
| Query | Literal field matching and relational member/trip joins; rarest trigram candidates plus exact substring check; one/two-character queries scan metadata fields. Actual EXPLAIN proves gram PK lookup and direct chronological keyset range seek. No OFFSET. |
| Bounds |128record batches,200rows /512KiB reply,2second query deadline, one worker. Callback results remain provisional until DI_OK. |
| Cleanup | Independent interrupt; deadline checked after final callback/finalize. BUSY close retains handle; no close_v2 pretend-release. Android worker process-death ownership is not yet implemented. |
| Recovery | Generated wrong-key/tampered-header refusal, incomplete-build abrupt exit79 and fresh-process reopen refusal; simulated SQLITE_FULL via test-only page budget. Originals are not involved or changed by this disposable cache. |

Root receipt `.local/verification/index-engine-20261119T012143Z`: compile/linkPASS,
1k and10k generated metadata runs PASS, each with1,000 updates and delete. Expected
process79 and subsequent reopen0 observed. Earlier deadline mapping and last-callback
liveness defects and a non-seeking query plan were diagnosed, fixed and retained in
prior receipts. Scoped independent review resolved its P2; independent QA reran the
compiled1k proof and process-exit/reopen cases with stable source/object/binary hashes.
It did not rebuild or validate the Android ABI/app. Evidence:
`.local/worktrees/s24-workflow-qa-20261117/.local/verification/index-engine-independent-20261119/`.

| Host workload | Build | Connection reopen | First warm sample | Peak RSS | Final encrypted DB |
| --- | ---: | ---: | ---: | ---: | ---: |
|1,000metadata |102.7ms |0.36ms |4.78ms |6.6MiB |1.01MiB |
|10,000metadata |1,059.8ms |0.99ms |20.89ms |10.2MiB |8.91MiB |

These are single controlled host runs, not mobile or full-app performance acceptance.
The raw `cold_open_ms` field means a new connection after close while the OS file cache
can remain warm. It is not cold storage or app launch. Forty warm samples execute, but
only the first is currently persisted; no p95 claim follows. Full performance reporting
must retain all samples and device measurements before accepting the proposed SLOs.

Next: derive the separate index key inside the enrolled session, admit a nonexported
same-UID Android index worker with native-owned key/connection/statement lifetime,
portable DTO/query codec and bounded asynchronous controller adapter. Keep cache files
outside the authoritative object store and backups. Never package the old proof entry
point or expose native pointers to Java/client callers. No dependency, manifest or
Keystore-policy change is included in this engine checkpoint.

## JNI and worker seam

Actual host JNI gate `index-jni-20261119T021250Z` passed key transfer/rejection wiping,
Unicode/literal/relations, malformed framing and all text-role scalar UTF-8 rejection,
encrypted reopen/admission and partial-build refusal. Artifacts hashed before execution.
`index-service-20261119T021502Z` compiled actual worker against SDK36 and ran five host
ownership/revocation cases. Result registration, deadline revocation and reply
serialization share ownership; STOP acknowledgement is never a death receipt.
Scoped reviewer resolved two P2 findings. Independent QA reran both gates on exact
isolated source copies: `index-seam-independent-20261119-attempt2` under the existing
QA worktree.19inputs matched,25service and8JNI artifacts stable before/after.
Setup-only first attempt retained; all heavy children terminal. Host control stubs do
not certify Binder, private-process death, root-generation admission or app integration.

New source-built arm64 candidate `index-android-20261119T021923Z` compiles418 pinned
LTC sources excluding RNG fallback, SQLCipher, owned sodium entropy, engine and JNI;
exports ten JNI methods plus JNI_OnLoad,16KiB LOAD alignment checked. Runtime not
admitted and no application packaging/configuration changed. The initializer sets up
owned entropy before SQL calls; all plaintext document authority stays outside index.
