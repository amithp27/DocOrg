# Performance, indexing and long-lived collections

10 November 2026. Product requirement and implementation plan, not measured device acceptance. Extends R02/R04/R05/R07/R13 without expanding approved file types, adding cloud or weakening encryption.

## User requirement

Keep DocSafe light and responsive as documents accumulate over months and years. People may use it for long-term document storage. Search and organization must scale with the collection; the file count in a small prototype must not become a product limit. Report encryption's storage, I/O, CPU/elapsed-time and memory costs honestly relative to ordinary files.

## Architecture requirements

- Store immutable encrypted payloads separately from encrypted metadata. Searching by document/person/type/trip must not decrypt or parse original files. Trip/person links reuse document IDs and original ciphertext rather than duplicate file bytes.
- Use bounded metadata pages/queries and virtualized lists; load visible rows and limited previews. Do not load every widget, thumbnail or content key at unlock. Update affected index entries after edits rather than rebuild the entire collection on each keystroke.
- Protect any persisted search index at rest. Ordinary plaintext SQLite indexes/FTS tables or persisted plaintext names are unacceptable. A native encrypted-database/page design requires dependency/privacy review; encrypted rows do not automatically protect a plaintext index. For now, existing search experiments use unlocked in-memory metadata only. No database choice is admitted here.
- Index document identity/type/name, stable family references and creation/update time; trips are references. Family rename/reassignment updates search consistently without relinking same-named people. Keep custom types searchable and define multi-person matches without duplicates. Sorting needs deterministic ties and bounded pagination.
- Keep collection navigation/search independent of provider-login availability and payload byte size after local unlock. Large images/PDFs should not stall metadata-only queries. File decode/OCR/rendering are separate, bounded jobs.
- Treat thumbnails/previews as encrypted or otherwise reviewed private derivatives, with explicit bounded cache/eviction rules. Cache eviction must never remove an original, the only recovery copy or a pinned backup/read dependency. Optional OCR/language models are lazy and reported separately in app-size totals.
- Preserve original bytes; do not silently reduce image quality or recompress source documents to meet a size target. Encrypted content does not become smaller through encryption. Retained revisions, source copies, caches and backups consume additional space independent of cipher overhead.
- Check free-space needs for import/re-upload, backup and isolated restore. Preserve the previous committed state on disk-full/cancel/crash. A file that was committed before interruption must remain discoverable; unrelated or partial objects must never become visible by scanning filenames.
- Version formats/migrations and test old snapshots. Interrupted upgrades preserve the last readable state and recovery evidence. Test changed/corrupt/missing objects, not just ideal restarts. No unsupported format may be silently discarded or labelled complete.

## Prototype boundary and scale work

The document-catalog candidate is bounded to 128 records / 64 KiB plaintext per catalog and 512 assets, with bounded opened-key handles. It is an authentication/publication proof, **not a final single-file index or 128-document wallet cap**. Experimental family/trip/profile/recovery and retained-history schemas are now connected within those bounds; scalable metadata/history adoption remains open. Do not admit it as the production whole-wallet format without resolving paged metadata, dependency closure, incremental updates and complete backup semantics.

Before production format admission:

1. Compare reviewed encrypted native-index approaches with portable logical-record export; retain Android/iOS/web byte compatibility without forcing each platform to use the same physical database.
2. Freeze pagination/cursor, mutation and stable-sort rules. Define created-versus-updated/re-upload timestamps separately; never silently reset original creation dates during migration.
3. Benchmark metadata collections of 1,000, 10,000 and 50,000 synthetic records spanning at least five years. Include long/duplicate/non-Latin names, multiple owners, custom types, trips and missing references. These are test workloads, not promised capacity. Index fixtures need not materialize that many large payload files.
4. Measure unlock/index loading, first visible list, search p50/p95, scrolling frames, resident/peak memory, incremental edits and index rebuild/recovery. Retain existing 1,000-item targets; derive larger-device envelopes from evidence rather than claim them now.
5. Test 250 MiB intake with bounded source reads, device lifecycle and low space on both reference phones. Current successful 100 MiB synthetic streaming is not a device-memory/latency measurement.
6. Exercise accumulated changes, interrupted migrations, complete backup/restore and explicit integrity checking across versions. Keep verification resumable and bounded; OS background execution is not guaranteed.

## Cost accounting

Current framed payload bytes are `P + 37 + 21 × max(1, ceil(P / 65536))` after source normalization to 64 KiB blocks. The 37-byte fixed framing and 21-byte per-message cost are implementation-derived and checked against actual output lengths by the [synthetic cost probe](../../packages/vault_crypto/tool/measure_storage_crypto.dart). They are not a frozen production format or total on-disk footprint.

Count metadata, key envelopes, index/database pages, file-allocation rounding, derivatives, retained versions, source-provider copies, staged operations and backup/restore destinations separately. Keeping both old and replacement documents until commit can temporarily require two payload copies. A whole-vault backup or isolated restore can need storage comparable to the retained vault again.

CPU/I/O: encrypted import reads/encrypts/writes the file; verification can add a full ciphertext read, decryption/authentication and digest pass. Full-file acceptance can delay large-file opening compared with direct plaintext access. Argon2id's deliberate memory/latency cost applies to passphrase operations under the final policy, not every search or document access. Stream buffers are bounded, but that is not a bound on the whole Dart/native process, PDF rasterizer or OCR engine.

Reproduce host elapsed-time comparisons from `packages/vault_crypto`:

```sh
../../tools/dartw run tool/measure_storage_crypto.dart
```

The probe uses public generated zero bytes, three serial timed rounds per size, explicit buffered copies and flushes, and an excluded warmup. It excludes startup, unlock/KDF, metadata publication and OCR. It uses isolated temporary files and removes them; never point it at real documents. Record host/OS/tool versions and do not generalize wall time to phone CPU, battery or production task latency.

## Completion execution order — 11 November

[Amith's acceptance specification](amiths_tests.md) remains authoritative, including **P25 ten-year history** as well as P24 five-year history. Do not substitute a metadata microbenchmark for encrypted document/application acceptance. Current128-record/history guards make several workloads unsupported; implement preservation and paging before claiming those workloads. Never remove safety limits merely to obtain a benchmark pass.

1. Finish/admit the applicable offline workflows, then freeze build/source/device/OS, resource budgets, permitted media and exact test-vault identity. Real provider login needs owned configuration; cloud cases remain not applicable until implemented.
2. Run S01–S10 with generated documents, an ordinary unprivileged app and explicit access/grant states. Keep privileged/root scenarios separate. Verify byte digests and family/trip/reference integrity before and after faults.
3. Run feasible P01–P22 serially, increasing capacity only through a reviewed storage design. Start with small files, then representative JPEG/PNG/PDF and mixed1KiB/1MiB/16MiB/100MiB/250MiB inputs within the respective intake/view limits. Exceed-limit rejection must preserve the source and prior committed head.
4. Run P23 mixed operations first for15 minutes, then two hours if the shorter run is stable; no continuous stress until memory/space behaviour is understood. Include cancel/background/restart, denial/revocation, overlapping-operation rejection, equal names/timestamps and failed cleanup. Inject low-space/IO/allocation faults in owned fixtures; do not exhaust this Mac or a phone to create a fault.
5. Run P24/P25 with10,000 distinct synthetic documents and five-/ten-year timestamps, plus the specified100k family workload when supported. Exercise oldest/random retrieval, stable sort ties, timezone/date boundaries, indexing restart/rebuild and complete backup/isolated restore. Synthetic ages do not prove old-schema compatibility.
6. Finally validate hardware custody/authentication, real picker/camera/exports and supported upgrade/restore paths on S24 Ultra and Pixel6a; iOS needs its own evidence. Keep the screen awake only for the test interval and restore settings. No fabricated provider or hardware pass.

Freeze provisional budgets for the tested profile before measuring. Initial release-build targets for supported1k/10k metadata collections: query p95≤100/150ms after unlock; first page≤500ms warm; post-authentication cold first usable page≤2s; no sustained memory growth across500 repeated open/close/search cycles. Measure actual peak RSS, growth slope, allocations, frame stalls and time-to-cancel, including native children. These are targets, not measured results. Derive100k and near-limit-file device envelopes from a bounded pilot rather than inventing an achievable speed/memory guarantee.

Report median/p95/max, cold/warm states, bytes/throughput, parent plus decoder/worker memory, file/allocation/temporary/retained-history growth and battery/thermal observations. Compare encryption-only costs separately from catalog verification, source/provider IO, decode/OCR, KDF and UI. Keep one heavy workspace job through `tools/resource_job.py`; a guard deferral is a deferred run, not a test pass. Save defect/retest evidence in the existing execution ledger.


Candidate next implementation: [persistent metadata projection decision](persistent-index-projection.md). SQLCipher Community is selected for a generated-only experiment after provenance/key/temporary-file gates; no database has been installed/admitted and authoritative catalog/history limits remain unchanged. Shared logical records/query semantics preserve platform portability.
