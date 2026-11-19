# Pending wallet review hint — bounded candidate

Manual assignment `/root/import_projection`, branch `work/pending-selection`,
worktree `.local/worktrees/docsafe-pending-selection`, base `1f42d77`. No managed
execution or quota monitoring. Root owns independent review/integration and all
heavy execution. No SDK/build/emulator/test/formatter was run by the author.

The 152-byte DSWP v1 record is UNTRUSTED. It contains kind CREATE=1/RESTORE=2,
operation16@8, locator16@24, store16@40, enrollment SHA256@56, verified-head
SHA256@88, observed-selection SHA256@120. Header is DSWP/version1/kind/reserved0x2.
Absence is SHA256(empty), not zeros. Identities/digests are bounded and nonzero.
Unknown versions, kinds, reserved fields, lengths and zero fields refuse; copies
are defensive. No MAC, key, plaintext document, migration guard or authority exists.

Native metadata READ is cold/no-root; STAGE requires the exact currently
root-authenticated fresh UNPUBLISHED enrollment reservation/store and matching
223-byte encrypted enrollment wrapper plus SHA. Its asserted verified-head and
old-selection hashes remain untrusted until later authenticated review. Native
stage never publishes the enrollment. One fixed app-private hint pointer is
protected by the existing coordinator's path/exclusive-lease checks; no Coordinator
code is changed. Stage accepts absence only, forces the file, atomically renames,
forces the directory and checks exact readback. Exceptions after rename are unknown.
Any unresolved record, including the same operation, blocks replacement.

CLEAR requires the exact whole hint bytes (including operation), and unlinks ONLY
`pending-selection.bin` under its private exclusive lease, then directory-syncs and
checks absence. It never enumerates/deletes wallet, enrollment, unknown or orphan
files. Loss after atomic unlink is uncertain; read back instead of blindly retrying.
Read and clear reject/preserve unknown versions. This is cooperating private-writer
CAS, not an anti-rollback/hostile-filesystem guarantee.

Root Bridge registers the exact shared retained metadata owner before IO and
retains a failed pending-journal close across Activity replacement. Existing
`retryWalletSelectionCleanup` joins this exact metadata domain; it never cancels
Root authentication or store domains. Custody read/stage/clear enforce strict
copies, internally bounded six-second bodies and retained exact unknown mutation
intent. Cleanup plus same-port actual readback is required before further mutation.
No write is retried automatically.

Product/UX/UI: a later startup hint may force only bounded Review wallet / Keep
current interaction. Forged hints cannot authorize a switch. Actual Session root,
enrollment/full closure verification and explicit confirmation must precede a new
preference. No UI or startup/enrollment-publication hook is wired in this slice;
the process-death recovery gap remains OPEN until that next slice is integrated.
Existing defaults stay OFF; normal app, Controller, packed owner and Coordinator
remain unchanged.

Prepared acceptance (all runtime NOT_RUN): six VM/Chrome codec tests, five Flutter
custody tests, actual host filesystem stage/clear/CAS/version/symlink/fault proof,
actual JVM halt/restart at pre/post-rename/readback boundaries, and compiled
RootBridge host proof with explicitly shimmed Android/authentication/codec. Native
binding proof uses actual enrollment registry reservation files but injected trusted
Owned state; it is not Keystore or device authentication evidence. Generated source
and journal artifacts are retained.

After independent source review, root should serialize from PRIMARY:

```sh
python3 tools/resource_job.py -- python3 tools/check_pending_wallet_selection.py
```

Run `tools/dartw test --concurrency=1 test/experimental_pending_wallet_selection_test.dart`
then the same with `--platform chrome` in `packages/vault_crypto`, each under the
PRIMARY resource guard. Run `tools/flutterw test --concurrency=1
 test/android_pending_wallet_selection_test.dart` in `apps/docorg` under that guard.
Use absolute PRIMARY wrapper paths or the proper relative path from each cwd.

Integration note: existing `tools/check_selection_channel.py` enumerates Java inputs
explicitly. Root must add `ExperimentalPendingWalletSelection.java` to its source
list before rerunning that older SDK gate. The new dedicated runner already includes
it; the author did not edit that unassigned older runner. Cached BuildConfig/R.jar
prerequisites remain required and are recorded by the runner. No stale compiler
output is accepted as evidence of this candidate.

Author checks: Python AST parse and Git diff checks only. SDK compilation, all
runtime cases, actual Android, Root/physical authentication, startup routing and
before-enrollment-publication ordering are NOT_RUN/next-slice work. No processes,
locks, services or emulators were started by this assignment.
