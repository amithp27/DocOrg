# Experimental recovery kit and setup

11 November 2026. [Security](../design/security.md) owns recovery policy; this page owns the **generated-data candidate encoding/setup API**, not production admission. No kit screen, native saving, durable registration or backup-ready state is enabled.

## Candidate encoding

Exactly159 ASCII bytes: `DOCSAFE-RECOVERY-1:` followed by140 characters of canonical padded base64url. The decoded103 bytes are:

| Offset | Bytes | Meaning |
| --- | --- | --- |
| 0 | 4 | ASCII DSRK |
| 4 | 1 | Candidate format version1 |
| 5 | 1 | Candidate suite1, matching the existing XChaCha recovery envelope |
| 6 | 1 | Recovery-kit purpose1 |
| 7 | 16 | Exact nonzero vault identity |
| 23 | 16 | Exact nonzero immutable envelope identity |
| 39 | 32 | Independent random recovery secret |
| 71 | 32 | Unkeyed BLAKE2b-256 checksum of bytes0–70 |

The checksum detects copying errors; it is not authentication or extra entropy. The secret authenticates the exact envelope; inventory/catalog/payload authentication then proves recovery before restore publication. The kit contains neither the wallet root nor the envelope. A replacement kit cannot decrypt an archive containing only its predecessor's envelope. No root-derived old-secret reprint or automatic revocation claim.

The implementation uses the [Dart SDK Base64Codec](https://api.dart.dev/dart-convert/Base64Codec-class.html) and [libsodium generic hashing](https://doc.libsodium.org/hashing/generic_hashing), not a custom base64/hash primitive. [RFC4648](https://www.rfc-editor.org/rfc/rfc4648.html) defines alphabet/padding/canonical encoding. Inputs are bounded before copying, ASCII-only and exactly re-encoded to reject aliases, percent escapes, ordinary base64 alphabet, noncanonical unused bits, whitespace and altered padding. Unknown headers and zero identifiers fail even with a recomputed checksum. This application-level format is still unreviewed.

All malformed-input FormatExceptions omit source/input and nested decoder errors. Parsed secret ownership transfers exactly once to trusted core code; otherwise disposal clears its secure handle. No root getter is added. Text encoding is **plaintext secret output**, explicitly owned by its caller. Managed strings/temporary copies, OS handling, swap and erasure cannot be universally guaranteed; [libsodium secure-memory guidance](https://doc.libsodium.org/memory_management) does not turn Dart strings into secure memory. Never log, cache, include in an archive or silently upload a kit. Future UI saving needs a separately admitted protected handoff and plain-language separation instructions.

## Ephemeral setup

The key-owning session/controller creates a candidate only for the exact current reviewed head/action. It generates a fresh random32-byte secret and random16-byte envelope ID, then wraps the existing root without retaining/exposing the root. At most two active candidates are held, allowing replacement checks without silently destroying the previous candidate. Disposal permits another allocation. This is not a persistent historical-kit capacity limit.

Exact envelope readback and saved-kit reimport both must match the candidate. A mismatched/failed check clears its corresponding transient flag. `mayRegister` means these input checks passed; **it is not durable registration or backup readiness**. The caller cannot infer disk durability from feeding an in-memory copy to a check. Native independent saved-file readback/reimport and fresh OS presence before sensitive kit display/save remain admission requirements. Lock and document/profile/trip mutation synchronously dispose setup secrets and invalidate old revision checks. Caller-exported plaintext kit copies remain that caller's responsibility.

Next: choose/review authenticated registration placement, persist only exact public envelope bytes/digest inside root-encrypted metadata with copy-on-write history/CAS, preserve registration through every mutation and V1–V4 migration, independently read back before publication confirmation, and bind registration to these verified setup checks. Persist no plaintext recovery secret. Handle uncertain publication without retry/delete, retain old valid wrappers and refuse newer unknown schemas. Then add account-independent local recovery UI and user-selected external encrypted export/readback/native repair. Complete export still refuses unavailable legacy ancestry.

## Evidence

| Test name | Intent |
| --- | --- |
| Public kit interoperability vector | Compare Dart encoding to independently fixed Python hashlib/base64 and native libsodium C bytes. |
| Kit parser corruption/bounds | Reject every single-character mutation, oversized/invalid input, unsupported headers and canonical aliases without echoing a secret. |
| Kit secret ownership | Freeze caller inputs, transfer one secure owner and prevent repeated access after disposal. |
| Kit checksum vs authentication | Accept a structurally valid replacement kit but reject it against the previous authenticated envelope. |
| Saved kit protected export | Decode a synthetic saved kit after disposing setup handles and use it in the protected-session archive path. |
| Setup readback/reimport | Require exact envelope and saved-kit identity/secret checks; do not alter committed wallet state. |
| Replacement-kit pairing | Generate independent pairs and verify the older pair remains usable; reject mismatched/counterfeit saved copies. |
| Setup lifecycle and revision | Bound active candidates; dispose on lock and before mutation reads input; reject stale heads/actions. |

Full crypto234 VM/215 Chrome and app111 PASS, analyzers clean. Python/native-C vector proof PASS. Nine prior opt-in heavy workloads remain separately scoped. No new dependency, phone/ADB/emulator, provider account, external file, real document or usage check. Source checkpoints/artifact/build details are in the latest project-log entry; local source bundles are not off-device/runtime recovery.

Final Android generated/normal ARM64 debug builds PASS; normal output restored. Generated artifact `.local/verification/docsafe-recovery-kit.apk` SHA256 `2f320f6b0619521d16009c8d20500c87cfeedb681d327039abab6ada22266b03`, not installed. Logs `.local/verification/recovery-kit-full-{vm,chrome,app}.log`, `recovery-kit-final-{analyze,app-analyze}.log`, `recovery-kit-{generated,normal}-build.log` and `recovery-kit-plan.log`. Documentation99 Markdown/163 boundaries, core imports20, sodium source provenance195 and whitespace checks PASS. Current source checkpoint is the Git HEAD plus verified ignored bundle manifest; no runtime data or off-device protection.
