# Native persistent index integration — v1

19 November. Root manual implementation under user's completion authorization;
managed dispatcher remains STOPPED. Reuse the existing nonexported same-UID :index
worker/death-join architecture from persistent-index-projection.md and the now tested
C metadata engine. No external service, cloud, phone reset, real files or root policy
change. Source/backend/DTO contracts stay portable.

## Ownership and boundaries

- Enrolled session owns one disposable index port, source-head/label semantics and
  cursor epoch. It derives purpose key with a separate eight-byte libsodium context;
  R0 never goes to the index worker. Register ownership before asynchronous open.
- On revoke: clear pending key transfer and visible/query buffers synchronously,
  reject queued/late replies; join native worker cleanup/death before replacement.
  Failed owners remain reachable. A timeout or unbind is not evidence of release.
- Bound same-UID Android Service, exported=false, separate :index process. Client
  Binder death registered before key acceptance; explicit client/session/source
  identity on every command. No arbitrary caller paths or native pointers.
- Dedicated serial worker owns C singleton/connection. Independent control path may
  interrupt it or request its own process termination; observe exact Binder death,
  never kill a cached/unrelated PID. No keys/IO on automatic reconnect.
- Cache lives in a fixed app-private no-backup index directory outside vault objects.
  Closed corrupt/incompatible disposable caches may be rebuilt; no authoritative
  file or enrollment may be removed. Index is excluded from backup/restore.

## Native C/JNI seam

Use tested docsafe_index C API; package no generated proof entry points. Native
methods take owned bounded binary metadata packets and return bounded packets.
Never GetStringUTFChars for user text (modified UTF-8 differs for emoji); use strict
standard UTF-8 bytes, validated and bounded. Native path is the only ASCII String,
constructed from private directory and validated enrollment/cache identifier.

For the32-byte derived key: copy from GetPrimitiveArrayCritical into owned C bytes,
wipe the Java primitive view, release/commit it before any IO, then open/key database
and wipe the C transfer. No secret Strings or raw-key SQL. Normal operations never
return key material. Root/Dart transfer is wiped in finally and on revoke; managed
runtime physical-copy erasure is not promised.

Metadata packets: magic/version/op, little-endian bounded lengths and integers,
complete EOF check. Batch<=128records/512KiB; payload<=12KiB, fields<=32 and4096UTF8
bytes each, links<=64. Queries<=200rows/512KiB, <=2seconds; partial callback rows are
not delivered unless C returns DI_OK. Preserve exact error/cancel/incomplete status.

## Portable source/query/controller seam

- Canonical key-free document/member/trip projection records; original names never
  translated. Dart trim/toLowerCase normalization with valid Unicode scalar values;
  native code performs literal per-field matching, not SQL LIKE wildcards.
- Persistent cookie binds exact129-byte authenticated source head, vault, schema,
  query semantics and sorted interface-label revision. It excludes ephemeral unlock
  epoch so reopen can reuse the cache. Cursor binds cookie +query/filter/sort +live
  owner; chronological tuple time/id has no OFFSET.
- Projection remains incomplete until the streamed full metadata receipt succeeds.
  Partial batches/failure cannot mark it complete. Publish authoritative source
  first, then update/rebuild disposable cache; cache failure must not misreport an
  already saved document as unsaved. Preserve RAM fallback for the browser preview.
- Controller retains finite50-row pages and discards obsolete async query results.
  Exact doc/asset read is still authenticated from the vault before viewing/export.
- Profile/trip/member changes and locale/type-label revision update related search
  fields/edges. Missing/removed relationships must disappear from query results.

## Required gates

1. Host real JNI Unicode/binary-boundary and key-transfer cleanup tests against the
   pinned encrypted engine; no Java pointer injection, malformed/trailing packets,
   short/long replies and late cancellation.
2. Android owned provider/entropy and16KiB ABI compile/link/export checks. Integrate
   fresh JNI build through existing debug native build with pinned inputs/notices.
3. Mocked Dart exact-owner/cookie/cursor tests; real bound service key lifecycle,
   client/worker death, blocked close/replacement and stale command tests on an owned
   emulator/device under the full shared resource lease.
4. App/controller search differential oracle and complete finite pagination;
   encrypted persisted reopen after process restart, cancellation and corrupted cache
   rebuild; measure all cold/warm samples, memory, disk and source integrity.
5. Only after those pass admit native cache into ordinary Android unlock/mutations.
   Root/key/publication and full history/compaction proof work remain separate gates.
