# Persistent encrypted metadata projection — candidate decision

12 November2026 IST. Research/design decision for the next generated-only scale experiment; no dependency, native database, production migration or capacity increase is admitted by this document.

Use a SQLCipher Community native adapter behind a portable logical-query/export contract for the next experiment. Keep original payload encryption/framing unchanged. The projection contains searchable metadata only, with a separately purpose-derived key under existing vault custody. Keep content keys, extracted sensitive numbers, raw OCR and unnecessary profile fields out of it. It remains rebuildable from an exact authenticated source head; it is not an authoritative wallet or backup.

| Candidate | Decision rationale |
| --- | --- |
| SQLCipher Community projection | Reuse an existing database pager/transactions/indexes, then test native key custody, temporary files, paging, corruption and lifecycle behaviour. Community licensing is BSD-style with user-accessible notices; exact artifact/crypto dependency/provenance admission still required. [License](https://www.zetetic.net/sqlcipher/license/), [Android upstream](https://github.com/sqlcipher/sqlcipher-android). |
| Per-page libsodium AEAD | Existing XChaCha primitives authenticate messages, but we would still have to design page/tree relationships, atomic roots, stale-page handling, retained history/recovery and compaction. That is a new storage protocol, so it is deferred rather than treated as solved by page encryption. [Primitive contract](https://doc.libsodium.org/secret-key_cryptography/aead/chacha20-poly1305/xchacha20-poly1305_construction). |

SQLCipher describes AES256-CBC with per-page HMAC-SHA512. Its journal/WAL pages are encrypted, while file-based temporary stores need explicit disabling. Treat this as implementation configuration to verify, including actual DB/journal/WAL/temporary files seeded with unique synthetic markers. [Security design](https://www.zetetic.net/sqlcipher/design/). Original document bytes continue using the existing XChaCha streaming format.

Before data/schema writes, prove the expected SQLCipher engine is loaded, key it and perform an actual authenticated read. Never fall back to ordinary SQLite when a PRAGMA/library/key fails. Review raw-key representation, JNI/codec copies, connection/cursor/statement cleanup and logging; setting a key alone does not validate it. [Key API](https://www.zetetic.net/sqlcipher/sqlcipher-api/).

## Exact next slices

The immutable portable `ExperimentalMetadataQuery`/reference-index delegation is now implemented in source, with bounds, Dart trim/lowercase normalization and literal percent/underscore/backslash semantics. Cursor ownership/revision/epoch/filter checks remain in the reference index, not in the request. The request is not SQL, authentication or a persistent snapshot token. Bounded independent source review found no confirmed P1/P2; all111 domain tests pass on VM/Chrome with clean analysis, including the new literal/bounded-continuation/stale-cursor cases. No database or application-scale result follows from this reference-index evidence. A future adapter must bind its normalization/build semantics and authenticated source head, use bound literal data rather than SQL wildcard interpretation, and separately validate cross-runtime text encoding/collation.

1. Freeze portable query semantics using the existing in-memory index as a reference: stable UTC/document-ID ordering, exact substring normalization, one stable person filter plus type/custom label, duplicate/shared-owner deduplication, bounded results/scans and snapshot/query/filter/epoch-bound continuation. Allow empty pages with continuation when a scan budget is exhausted. Exclude platform/database imports and content keys.
2. Pin/review a Community Android artifact and dependencies/ABI/16KiB-page support before adding a generated-only1000-record projection. Verify exact source-head binding, stale/missing/corrupt projection refusal or separate rebuild, key lifecycle and no plaintext spill. Keep database bytes out of the portable backup format; use versioned logical records.
3. Measure bounded first page/search, reopen and incremental transactional edits; test lock/cancellation/failed-close, corruption/interrupted rebuild and synthetic markers in all outputs. Freeze budgets before execution. No unsupported case becomes a pass.
4. Separately design authoritative paged records/history adoption with preservation, crash/space/version/backup/restore evidence. Existing128-record/64KiB/128-history guards remain unchanged; a generated projection is not a1000-file wallet or completed Amith scale workload.

The current upstream Swift package declares Swift tools6. Compatibility with the installed Xcode15.4 must be demonstrated via a maintainable compatible source/release route before iOS integration; no host OS/toolchain upgrade is assumed. [Package manifest](https://raw.githubusercontent.com/sqlcipher/SQLCipher.swift/master/Package.swift). Full browser-vault storage remains separate, with shared logical contracts/export bytes.

12 November update: pinned Community4.20.0 source/CommonCrypto route now passes host engine/key/reopen/wrong-key/tamper/integrity/strict-close checks and independently replayed host fixtures, and compiles an iOS arm64 object under Xcode15.4. It adds no app dependency and establishes no iOS link/runtime or Android admission. Exact pins, retained initial linker failure, warning, scope and next gates are in [the broader review](evidence/2026-11-12-source-media-index-review.md). This supersedes earlier NOT_RUN statements only for these exact source/host/object checks.

Revisit the candidate if provenance/notice/key cleanup cannot pass, the iOS route is unmaintainable, measured resource budgets fail, or authoritative preservation needs different page semantics. Initial research used current primary sources; subsequent exact host/Android reference execution is recorded below. Application benchmarks and index admission remain NOT_RUN. Root reviewed the independent research recommendation; this is not independent security or dependency admission.

## Pinned candidates and remaining compatibility gates

Independent follow-up research, with tagged integration/manifests checked by root, identified Android `net.zetetic:sqlcipher-android:4.20.0@aar` plus `androidx.sqlite:sqlite:2.7.0` as candidates. Upstream declares API23+ and four ABIs; tagged linker settings specify16KiB common/maximum page alignment. Actual artifact/POM/module hashes and four-ABI ELF alignment now pass inspection; complete transitive notices, APK ZIP alignment and runtime on a16KiB device remain open. No dependency is installed or admitted. [Tagged integration](https://raw.githubusercontent.com/sqlcipher/sqlcipher-android/v4.20.0/README.md), [tagged native build](https://raw.githubusercontent.com/sqlcipher/sqlcipher-android/v4.20.0/sqlcipher/src/main/jni/sqlcipher/Android.mk).

For this Mac, test the pinned Community4.20.0 C amalgamation/CommonCrypto source route instead of assuming the Swift6 package builds under Xcode15.4. The official source instructions avoid that Swift manifest requirement; they do not certify this exact toolchain. Host compile/link, engine-version readback, encrypted reopen/wrong-key/tamper/integrity and strict close pass; iOS arm64 object compilation passes. iOS linking/runtime, symbol separation in an app and complete key/temp-file lifecycle remain open. A binary package is not automatically commercial: the official Swift Community package and separately licensed Commercial/Enterprise products must be distinguished. [Community source route](https://www.zetetic.net/sqlcipher/sqlcipher-apple-community/#source-integration), [tagged Swift manifest](https://raw.githubusercontent.com/sqlcipher/SQLCipher.swift/4.20.0/Package.swift), [edition/license authority](https://www.zetetic.net/sqlcipher/license/).

### Raw-key boundary still unadmitted

Pinned core expects a67-byte mutable ASCII keyspec containing `x'` +64 hex digits + closing quote for a32-byte high-entropy key; passing arbitrary32 bytes instead enters passphrase derivation. Build the representation in owned mutable storage and pass an explicit length, without secret Strings. Raw-key mode avoids the expensive passphrase KDF while retaining the engine's HMAC-key derivation. [Pinned parsing/derivation](https://raw.githubusercontent.com/sqlcipher/sqlcipher/v4.20.0/src/sqlcipher.c).

The stock Android JNI key function borrows/copies a Java byte array with `GetByteArrayElements`, then releases it using `JNI_ABORT` without wiping that possible copy. Its Java configurations also retain the provided array for pooled opens. A Java-array wipe alone cannot establish cleanup of all copies. Stronger cleanup claims require a reviewed owned native-buffer boundary/patch and joined connection/statement/cursor teardown; stock AAR key cleanup is not admitted. [Pinned JNI](https://raw.githubusercontent.com/sqlcipher/sqlcipher-android/v4.20.0/sqlcipher/src/main/jni/sqlcipher/android_database_SQLiteConnection.cpp). No key string/PRAGMA logging, retained config or outstanding native handle may be overlooked.

Generated adoption checks must verify the expected engine/provider, an actual encrypted schema read, scalar `cipher_status=1`, HMAC enabled/plaintext header0, empty-error SQLCipher integrity results and SQLite integrity `ok`; also reject wrong keys/tampered pages and verify memory-only temporary storage in actual outputs. These exact standalone host/Android checks now pass as recorded in the Android evidence; generated app admission and comprehensive temp/journal spill checks remain open. [API authority](https://www.zetetic.net/sqlcipher/sqlcipher-api/). Root checked the pinned parsing/JNI/API after independent bounded research; no production encryption or root-custody policy changed.

## Key-lifetime boundary decision — generated implementation next

### Portable logical records — implemented, not a complete projection

`vault_core/experimental_metadata_projection_record.dart` defines canonical v1 person/document records without native/database imports. Fifteen explicit document-kind tokens are independent of enum/catalog ordinals; deferred payment cards are refused. Owner IDs serialize in stable order; duplicate/missing owners, unknown fields/versions, malformed UTF-8 and noncanonical JSON are refused. Names/type labels retain original supported Unicode text. UTC microseconds are limited to the exact JavaScript integer range so ordering survives native/browser transport. Bounded encodings are plaintext: callers own clearing/protection and must independently authenticate the complete source head, session, record counts and references before database admission. An individual valid record cannot establish these properties. These bytes are not the authoritative catalog, database format or portable wallet backup.

137 domain tests pass VM/Chrome; focused metadata/intake26 pass on each, analyzers clean. File-metadata decoder errors now suppress source snippets and owned UTF-8 scratch is cleared; valid existing JSON encoding is unchanged. Managed decoded Strings cannot be physically erased. Independent source review corrected a redundant plaintext byte copy and found no further confirmed P1/P2; no independent test replay was claimed.

### Native lifecycle direction

The C-only source/entropy route now passes a standalone owned-emulator reference and actual pre/post-initialization combined OS-source-denial tests. It excludes LTC's weak fallback source, uses the pinned sodium artifact, hides SQLite/LTC symbols and adds no app dependency. Nine stub contract groups,17 mock guards, six ordinary native groups and two actual OS-denial phases have distinct scopes. Details/pins/failures are in [owned-source evidence](evidence/2026-11-12-owned-index-source.md). This does not implement the worker/JNI boundary below or admit real keys/capacity.

Use a dedicated nonexported same-UID Android `:index` worker for the next keyed adapter prototype. The worker owns its C connection, key context, statements and queue; no Java-managed pointer injection. This contains a stuck engine without inventing a permissionless SQLite VFS. It is not protection from compromised same-UID code. Keep records/query/export portable; equivalent iOS key-lifetime behaviour remains an explicit unresolved platform gate. [Service process/isolation](https://developer.android.com/guide/topics/manifest/service-element).

Lock first revokes exact session/worker admission and cursor epochs, rejects queued/late work and clears owned transfer/result buffers. Keep `lockedCleanupPending` until exact statements/connections release or the owned worker's death is observed. Interruption is earliest-opportunity, not a proof that in-flight IO has ceased; strict close can return BUSY, and close_v2 can defer destruction. Replacement/rekeying stays blocked behind retained cleanup ownership. [Interrupt](https://www.sqlite.org/c3ref/interrupt.html), [close](https://www.sqlite.org/c3ref/close.html).

Register the exact remote Binder's death recipient and client-death ownership before transferring keys, bind generation/source/session, and use an independent control path that cannot wait behind SQL or its connection monitor. Prefer the worker's own termination request over a cached PID; a kill request alone is not release. Join observed death of that exact worker, not just unbind/onDestroy/disconnect/timeout. Automatic reconnection or a restarted worker grants no keys or IO. [Binder](https://developer.android.com/reference/android/os/IBinder), [connection callbacks](https://developer.android.com/reference/android/content/ServiceConnection).

Keep the isolated-process/custom-VFS alternative deferred: ordinary permissionless isolation cannot use app-private database paths directly, while a descriptor shim must preserve SQLite locking/journal/recovery semantics. Same-process C is suitable for current public fixtures, with explicit unresolved cleanup on blocked close; it cannot promise bounded key release. No new physical-erasure promise. API23-compatible control primitives exist; avoid relying on newer-only callbacks. Before real keys test blocked read/write/close, lock during transfer/open/commit, client/worker death, late replies, restart and retained owner exactness with generated data. Interrupted transactions remain uncertain until the rebuildable projection is reconciled. Independent architecture review plus primary contract checks informed this decision; no app service, private key, dependency or production admission follows.

Generated application-owned Binder simulation now passes three API35 groups/56 assertions; source/lifecycle/cleanup scopes and retained failed attempts are in [the worker evidence](evidence/2026-11-12-index-worker-binder.md). This establishes the simulated process/control boundary, not keyed JNI, actual SQLite blocking/close, real app UI lifecycle or iOS equivalence. Continue those gates before persistent-index admission.


## Actual session integration — 12 November

The wallet controller now builds the existing portable reference index once per authenticated listing, searches it without re-sorting document IDs on each keystroke, includes standard/custom type labels and rebuilds after metadata mutations. Lock invalidates the epoch and clears the index/map synchronously. It remains an unlocked RAM projection of the authenticated bounded catalog, with no plaintext or encrypted persistent database file. Reopening rebuilds it. This closes application integration of session search only; SQLCipher/JNI paging, authoritative storage/history scaling and production migrations remain open. Do not raise the128-record/history guards on the strength of100k metadata-only benchmarks. New friendly-name edits reuse the existing exact-head catalog rewrite and refresh the projection; their new tests are under validation.


## 18 November — bounded integration decision and acceptance gates

Product: fast universal search and retrieving years-old originals are required; a
metadata benchmark is not wallet acceptance. Engineering: retain SQLCipher 4.20.0
as the candidate encrypted, disposable projection; it never authorizes decryption
or replaces the authenticated wallet. UX: preserve literal document/type/member/trip
search and finite result pages. UI: load results progressively without blocking input.
This accepts implementation direction under the existing local-only scope; no new
platform capacity or release claim follows.

Implementation order:

1. Add an authenticated read directory and one record-page key lease. Keep complete
   snapshot/publication/backup proofs separate; partial reads cannot prove completeness.
2. Introduce a versioned projection/query contract: exact source head, session epoch,
   normalization/type-label revision and query-bound keyset cursors. Default page 50,
   maximum 200; no OFFSET and no synchronously draining all pages in the controller.
3. Measure encrypted persistent indexed substring search (candidate gram postings
   plus exact normalized field matching), including one/two-character queries. Keep
   member/trip/type aliases relational to avoid duplicating them per document.
   Index files contain no content keys, OCR or document bytes. Rebuild after source
   publication or schema mismatch; failed cache updates must not misreport a saved
   document as unsaved. Native packaging, lifecycle and keyed worker admission remain open.
4. Run P23 mixed operations and P24/P25 actual generated encrypted originals, including
   oldest/random/boundary hash retrieval after reopen, edits, supported upgrades and
   verified backup/restore. Capture cold/warm latency, memory, projection size and
   correctness against a reference oracle; retain failures and unsupported cases.

Proposed measurement targets, **not measured results**: warm first-page p95 <=200 ms,
matching-index cold first page <=1 s; 10k metadata projection rebuild <=30 s and
<=128 MiB incremental memory. Bound initial experiments to 1k then 10k records,
one worker, two iterations, <=60 s / 256 MiB incremental-memory abort thresholds.
Do not run with competing heavy jobs. The app's 128-record guard and 4096 eager-key
budget remain until integration and acceptance justify a supported capacity.


### First read-directory implementation

`ExperimentalPagedReadDirectory` authenticates root/branches without loading record
pages. A callback borrows one record page at a time; keys are disposed before another
page, failed disposal retains the session owner, and exact-head/liveness checks reject
stale results. Root/branch/record identities remain distinct. This capability explicitly
cannot authorize publication, backup, complete global uniqueness or metadata-link
validation. Source/session ownership remains with its caller.

Nine VM/nine Chrome focused cases pass, including129 records under128 open-key budget,
where eager snapshot opening refuses. Test-only fixtures do not establish app migration
or capacity. The next step is a key-free projection stream and versioned finite-query
contract, followed by the encrypted persistent adapter and controller paging. Current
RAM search and128-record app guard are unchanged.


## 19 November — streamed listing and finite UI pages

The user explicitly reauthorized completion of storage/search, recovery and acceptance
while away. Root continues manual implementation; managed dispatch remains STOPPED
and was not changed. The prepared index-engine worktree/contract is unstarted.

Product: retain fast universal search and years-old originals. Engineering: a streamed
metadata traversal releases each record-page key before awaiting the projection sink;
partial batches cannot mark a persistent cache complete. UX: first-page results and
progressive loading keep search responsive instead of draining every cursor in one
synchronous call. UI: retain current search/header hierarchy and append loading at the
end of results without page jumps. No changes to document encryption or cloud scope.

New code routes existing paged metadata listing through the key-free page traversal,
checks global record/payload/metadata identities and links and rechecks the exact head
before completion. This is metadata validation, not payload/history health or
publication permission. Native persistent index, selected-document lazy reads,
mutation/history scalability, compaction and full app admission remain separate work.
