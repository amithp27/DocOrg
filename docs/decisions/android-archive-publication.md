# Android archive publication without hardlinks

13 November 2026. Requirement: verified encrypted backup, true no-overwrite publication, crash-safe preservation and no data loss. Repairs the approved storage foundation; archive bytes, layout, root keys and channel ABI stay unchanged.

## Finding and decision

Actual S24 backup reached verified readback, then Java Files.createLink failed with AccessDeniedException. Android [SELinux policy](https://android.googlesource.com/platform/system/sepolicy/+/fa3eb773ce45c9c1a38a579f31799ffc00b85952/private/app_neverallows.te) forbids app hardlinks. Switching to Os.link would not meet that platform rule.

Use a tiny debug-only JNI publisher calling bionic renameat2 with RENAME_NOREPLACE; [API30 declaration](https://android.googlesource.com/platform/bionic/+/720f68a30ce2b31b9530ff3789c1e08f337caa2b%5E1..720f68a30ce2b31b9530ff3789c1e08f337caa2b/) matches the existing archive bridge API30 gate. It atomically refuses existing targets, including directories/symlinks. Missing library/unsupported syscall/filesystem/error fails closed; no copy/link/overwrite fallback or retry. Existing NDK28.2 ndk-build compiles one debug module with one worker; no CMake/dependency download.

| Step | Ownership/result |
| --- | --- |
| Stage → seal → readback | Exact app-private root lease, inode, byte count/digest and native enrollment/generation remain required. |
| Publication intent | Mark before the fallible visibility call. |
| No-replace rename | Only native-derived absolute sibling paths with bounded hexadecimal names; no Flutter path/URI argument. |
| Consumed-stage state | Record immediately after successful primitive return, before any fallible check/checkpoint/sync. |
| Directory sync → identity/scope check | Complete durability work after rename even if cancellation arrives; verify original inode at output. |
| Failure/lost acknowledgement | Preserve exact stage/output, forbid abort after intent, report uncertainty and join release. No blind rewrite/deletion. |

Ordinary atomic move/Os.rename rejected because they can replace an existing destination; an existence precheck does not remove its race. Directory/commit-marker layout was an alternative with larger reader/compatibility changes. Host proofs retain an explicit link-based adapter; Android injects JNI. Pinned-directory-descriptor hardening is not added: existing canonical private-root/inode/lease checks and trusted native path derivation remain the boundary. Compromised same-UID/rooted code is outside ordinary other-app isolation.

## Evidence and limits

- Real S24 isolated generated UID: fixed backup/private publication/external handoff/full readback PASS; authenticated archive restore into a separate wallet PASS. Final selected-wallet Open/view identity remains unverified.
- Actual Android JNI seven groups PASS: inode/bytes, file/directory/dangling-symlink collisions, exactly-one concurrent winner, invalid arguments and250sequential8KiB rename-only cycles94ms, cleanup verified. This is not full-file crypto/flush/thermal/battery or power-loss performance acceptance.
- Java owner11groups include consumed-stage late faults/collision/releasable lease; compiled bridge10 and handoff17 host groups use explicit Android/primitive shims. Restore-channel shim retest is tracked separately.
- Bounded independent read-only design advice found no substantive issue; no independent test execution or production certification. User stopped that agent; no further delegation.

Raw receipts: .local/verification/physical-workflows-20261113/. Diagnostic logs contain only flags/error class/OS reason; removed from final source. Generated test apps/key/archive files later removed, original phone wake0 restored. Revisit before production admission, supported-device expansion, filesystem changes or replacing the private-root threat assumptions.
