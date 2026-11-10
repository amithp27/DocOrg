# Candidate private staging and recovery

Status: design under evaluation, not an implemented or reviewed storage contract. No real documents may use the experimental spool. Device tests, independent review and a frozen encrypted format remain open.

10 November candidate update: the debug-only coordinator now evaluates exclusively creating immutable object names, flushing their bytes/directory, and switching a bounded opaque head atomically only after dependency verification. Separate `installObject`/`commitHead` calls permit a multi-object restore or metadata-only changes. Partial/unreferenced `.enc` objects stay invisible and are retained; this candidate does not reclaim them. This is an alternative to the earlier file/database-journal proposal, not admission of its metadata/key contract. Android rejected the first hard-link variant with `AccessDeniedException`; the current path requires no hard links. See [implementation/evidence boundary](storage-foundation-checkpoint.md).

## Goals and boundaries

Import a selected file or camera image in bounded chunks, authenticate-encrypt it before writing application-owned staging, and admit the result only after final authentication and an atomic metadata/index transition. A custom document follows the same flow; its user-entered name is encrypted metadata. Source providers, camera apps, share/export targets and the operating system may create their own plaintext copies outside the vault's control.

The shared Dart layer owns encrypted format, identity, validation and state transitions. Narrow native adapters own private directories, durable I/O, transaction/locking semantics and lifecycle signals. Android comes first; iOS and any web implementation need their own reviewed persistence and concurrency guarantees. A debug-only host or phone proof is not an adapter.

## Candidate lifecycle

1. An unlocked session supplies a fresh operation ID, payload ID and content key. A native admission mechanism reserves a unique app-owned staging location and records its ownership. Validate identifiers and storage bounds before writing.
2. Stream source chunks through the admitted authenticated encryption pipeline to ciphertext staging. Do not persist application-owned plaintext, keys, document names, extracted fields or source paths in an unencrypted journal. Invalidate the operation on lock/background as required by the platform policy.
3. Finish the authenticated stream, close and durably flush the ciphertext as supported by the platform. Verify the staged object and its expected identity before publishing. A truncated or failed stream is never indexed as a complete document.
4. Publish the immutable ciphertext under a unique identity and durably establish its directory entry as supported. In a short database transaction, authenticate the metadata and commit the new reference only if the operation and session remain current. Coordinate lock/invalidation and final commit so they cannot race. Preserve the previously committed reference until the replacement succeeds.
5. Remove obsolete staging only when it is known to be unreferenced and not owned by an active operation. A failure to delete is reported and remains eligible for later recovery; it is not reported as securely erased.

The journal/index encryption and integrity scheme, directory and database durability ordering, authenticated metadata format, quotas, file naming, operation lease and native transaction APIs are **not yet chosen**. Device lock and user authentication are not substitutes for checking operation identity and completion. Database and file updates are not automatically one transaction.

### Native locking warning

On the macOS host, a synthetic Dart `RandomAccessFile.lock` test confirmed that two descriptors in the same process can both acquire an exclusive advisory lock and closing either descriptor releases the process's locks on that file. Dart's bundled SDK documents these POSIX semantics. Therefore a file lock alone cannot provide same-process/isolate mutual exclusion, and an unrelated close can undermine it. The earlier Python probe uses `flock`; its result must not be generalized to Dart's lock implementation. A candidate design needs explicit process-wide admission, carefully owned native lock handles, cross-process tests, and Android/iOS-specific evidence. Noncooperating processes and lock-file replacement are separate risks. No production lock adapter is admitted.

A separate macOS synthetic test also renamed a locked file and created a new file at the old path: another process could lock the replacement while the original inode remained locked. A real adapter must protect and validate the lock-file identity and directory against replacement; the existence of a lock at a path alone is not sufficient. This test does not establish mobile filesystem behavior or a complete mitigation.

## Recovery invariants

| Condition after restart | Required outcome |
| --- | --- |
| Staging exists but no committed reference | Never present it as a document; reclaim it only after ownership and writer exclusion are established. |
| New ciphertext exists but metadata commit did not complete | Retain the previous committed document; treat the new object as an orphan subject to safe reclamation. |
| Metadata references a missing or incomplete object | Detect and report corruption; do not silently publish an empty/partial document or delete the only recovery evidence. |
| A writer may still be active | Do not remove its staging. Process-local flags or timestamps alone are insufficient across processes. |
| Lock/cancellation races with publication | Either a complete authorized commit occurs before lock takes effect, or no new document becomes visible; reject stale results. |
| Deletion or recovery fails | Surface an actionable failure and keep enough nonsecret state for retry; never claim cleanup succeeded. |

Recovery must validate paths and file types, avoid following untrusted links, distinguish authenticated references from untrusted names, bound directory and journal work, and coordinate all writers and cleaners. It must remain safe when an app process dies at each transition, storage fills, operations overlap, a database is corrupt, or an old phone is restored. A test harness may use an isolated known fixture; that is not authority to scan or delete general user directories.

## Evidence and next tests

Host proofs cover bounded synthetic spool I/O, session interruption, a process-exit orphan, selected file/index crash points, two competing writers, and one cooperating writer/cleaner exclusion. S24 Ultra synthetic checks cover 100 MiB encrypted temporary-file read/write and manual partial-file checks after a forced process stop. See the [test catalog](test-catalog.md) and [project log](../project-log.md) for exact scope.

Next, define and review a bounded operation journal and explicit ownership/exclusion protocol; test committed versus orphaned objects at each transition, cleanup failure, concurrent and noncooperating access, lock races, disk-full errors, and restart with corrupt or missing references. Then implement a debug-only Android adapter and test actual lifecycle, process death, memory and 100 MiB files on both reference phones. OS/power-loss and hardware durability claims require separate evidence.
