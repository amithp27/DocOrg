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

1. Freeze portable query semantics using the existing in-memory index as a reference: stable UTC/document-ID ordering, exact substring normalization, one stable person filter plus type/custom label, duplicate/shared-owner deduplication, bounded results/scans and snapshot/query/filter/epoch-bound continuation. Allow empty pages with continuation when a scan budget is exhausted. Exclude platform/database imports and content keys.
2. Pin/review a Community Android artifact and dependencies/ABI/16KiB-page support before adding a generated-only1000-record projection. Verify exact source-head binding, stale/missing/corrupt projection refusal or separate rebuild, key lifecycle and no plaintext spill. Keep database bytes out of the portable backup format; use versioned logical records.
3. Measure bounded first page/search, reopen and incremental transactional edits; test lock/cancellation/failed-close, corruption/interrupted rebuild and synthetic markers in all outputs. Freeze budgets before execution. No unsupported case becomes a pass.
4. Separately design authoritative paged records/history adoption with preservation, crash/space/version/backup/restore evidence. Existing128-record/64KiB/128-history guards remain unchanged; a generated projection is not a1000-file wallet or completed Amith scale workload.

The current upstream Swift package declares Swift tools6. Compatibility with the installed Xcode15.4 must be demonstrated via a maintainable compatible source/release route before iOS integration; no host OS/toolchain upgrade is assumed. [Package manifest](https://raw.githubusercontent.com/sqlcipher/SQLCipher.swift/master/Package.swift). Full browser-vault storage remains separate, with shared logical contracts/export bytes.

Revisit the candidate if provenance/notice/key cleanup cannot pass, the iOS route is unmaintainable, measured resource budgets fail, or authoritative preservation needs different page semantics. Research used current primary sources; builds/benchmarks/database experiments were NOT_RUN. Root reviewed the independent research recommendation; this is not independent security or dependency admission.
