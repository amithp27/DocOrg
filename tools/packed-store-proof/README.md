# Packed Android transport prerequisite

Status: source candidate, default OFF. This does not activate Session, main routes,
Root custody, initial packing, compaction publication or retirement. Native receives
ciphertext only and never authenticates a MAC or receives Root/plaintext.

Future Core Session hook:

1. Allocate `ExperimentalPackedStoreOpening` through `ExperimentalPackedStorePort`
   and retain that exact cleanup owner BEFORE `await opening.openControls()`.
2. Authenticate actual DSER2 and the returned layout through Core
   `ExperimentalPackedLayout.open` with the expected vault/store/layout generation.
   Its private receipt now copies and binds the exact authenticated encoded bytes.
   The transport's 64 KiB ceiling is an untrusted read bound; codec schema and
   native admission retain their existing strict limits.
3. Authenticate actual head and layout-base ancestry/guards under Core's private
   enrolled-root path. `admit(authenticated:, exactLayout:, exactHead:)` checks the
   exact receipt/raw tuple and native rechecks actual controls and the full pack
   inventory. A metadata receipt is not full-wallet closure verification.
4. Use the admitted ciphertext store to perform Core mandatory retained dependency
   verification before exposing wallet actions/writes. It also implements
   `ExperimentalAppendLeaseStore`, checking exact local lease identity and freshly
   reading the native authoritative logical head on every append admission.
5. Retain/close the exact opening on every failure, cancellation or lost ACK.
   Cleanup does not cancel unrelated Root authentication. Unknown CAS outcomes
   require reopen and Core reconciliation, never blind retry or deletion.

Normal control opens require a published Root authorization. Explicit
`freshUnpublishedTarget:true` requires that exact authenticated unpublished Root
reservation and opens an EXISTING target directory only. Future Core MUST join the
old migration/creation target lease first. No lease transfer or second-lease bypass
exists. This slice has no initial pack/publication RPC.

One globally retained native opening bounds ownership. A native instance nonce and
monotonic serial identify an opening before its first file IO. An exact cleanup ACK
retires local waits for lost codec replies; close-before-open consumes that issuer's
serial. A foreign unissued cleanup refuses instead of claiming to fence another
live issuer. A matching live retained opening can be cleaned from a replacement
bridge; stale cleanup cannot touch a replacement opening.
Failed channel/session/lease closes retain exact objects for retry, including across
Activity replacement. Unknown acquisition cleanup remains explicitly retained and
blocks replacement rather than claiming successful join.

Installs split arbitrary borrowed upstream ciphertext chunks into owned at-most
64 KiB transfer copies. Full secretstream ciphertext frames can be 65,553 bytes;
their concatenation is preserved independently of transport boundaries. Transfer
copies clear after their native ACK, or remain retained until exact cleanup ACK;
borrowed source bytes are never wiped by this adapter. Native receives the bounded
packets into a private cache spool, then
consume the closed spool synchronously on native IO. The worker never awaits Dart
chunks. Only explicit ACK of a successful exact install removes its input. Lost or
failed installs and lifecycle cleanup retain ciphertext spool files for later
explicit repair; no source object, old pack or history is deleted. One read and one
spool owner are mutually exclusive. Read pins survive packet pauses until exact
close; partial/failed closes block mutation and lease release.

Primary-owned validation (NOT run by the implementation worker):

- `python3 tools/resource_job.py -- python3 tools/check_packed_store_bridge.py`
  uses cached JDK 21/SDK 36/Kotlin 2.4.0/Flutter jars, fresh source hashes, bounded
  JVM memory and one IO lane. Artifacts:
  `.local/verification/packed-store-bridge-*/report.json` and step logs/classes.
  Actual native files, Root authorization implementation and packed owner execute;
  Android/codec/authentication are explicit host shims. Generated layout body is
  opaque fixture syntax, not AEAD authentication evidence.
- `cd apps/docorg && flutter test --concurrency=1 test/android_packed_store_test.dart`
  (through primary resource lock), plus
  `cd packages/vault_crypto && dart test --concurrency=1 test/experimental_packed_layout_test.dart`.
  Dart adapter uses fake channel packets and real codec receipts. A production
  StreamPipeline two-full-frame encrypt/install/read/decrypt fixture checks exact
  plaintext and SHA256 (existing crypto3.0.8, app test-only dependency). This is not
  Android codec or physical Keystore acceptance.
- Analyzer and actual Activity/SDK gate including the newly registered bridge;
  existing `tools/check_migration_activity.py` compile inputs must include
  `ExperimentalPackedStoreBridge.kt` before claiming the registration compiled.

Functional/recovery/compatibility/security cases include exact tuple/foreign receipt,
existing-only fresh admission, actual pack and appended loose bytes across reopen,
stale controls/head/epoch, packet bounds/EOF, read pin close, Root revocation, lost
open/install ACK, no overwrite, exact failed-close retry, and source retention.
UI/UX/accessibility is not exercised because default-OFF transport adds no user flow.
No throughput, scale, physical-device, deployment or release claim is made.

Rollback: keep pilot OFF and remove the new Activity registration/port selection.
No format migration or production publication occurs. Preserve ciphertext spool and
original wallet bytes; no automatic cleanup is part of rollback.
