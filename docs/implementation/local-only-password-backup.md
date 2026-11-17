# Local-only password backup — approved17November2026

User approved removing provider sign-in and password-based local recovery, then requested optional password hints. Root sole writer; preserve inherited language/UI WIP. Requirements-intake applied; no additional approval needed for this scope.

| ID | Acceptance |
| --- | --- |
| LOCAL01 | Remove Google/Apple UI/adapters/dependencies/configuration; retain encrypted local profile/family/preferences and initial biometric entry. |
| BACKPASS01 | One encrypted backup file restores on another device using its password; no separate user-facing recovery key. Keep existing legacy files readable explicitly. |
| BACKPASS02 | Optional bounded hint appears before password entry. Explain it is readable to a file holder; reject literal password inclusion. No password storage, logging, reset or hint-based bypass. |
| BACKPASS03 | Bind public header/hint to authenticated encrypted recovery material. Reject unsupported profiles/lengths before KDF; fixed Argon2id profile, random salt/nonce, isolated derivation, no synchronous UI fallback. |
| BACKPASS04 | Show actual selected destination/name and verification time; never fabricate absolute paths from Android provider URIs. Local-only destinations require explicit native enforcement. |
| BACKPASS05 | Wrong password, changed header/archive, cancellation, IO failure and interrupted export/restore preserve existing vault and prior backups. Publish success only after full independent readback/authentication. |
| BACKPASS06 | Explain copy/retain backup, keep password safe, no online reset; test translated/narrow/RTL/large-text and native workflows. |

The integrated implementation uses a bounded authenticated password-recovery header, retaining current document encryption/archive verification. This header is NOT yet an admitted user backup until streaming native/UI integration, lifecycle/cancellation, readback and new-device restore pass. Never change the old159-byte kit parser to accept arbitrary data or disguise an incomplete backup as complete.

Primary KDF reference: https://doc.libsodium.org/password_hashing/default_phf (checked17November). Reuse existing experimental64MiB/3pass Argon2id worker; this remains a measured-device admission gate, with no claim of global cross-process KDF serialization.

## Integration decision / entry gate

Prefer storing the password-encrypted recovery header within authenticated recovery-registration metadata, with an explicit new registry/catalog version and older-reader refusal. This avoids an untracked sidecar whose absence would be ambiguous after a legacy restore. Existing registrations without password metadata retain their exact legacy encoding. Newer-format failure must never be treated as an empty wallet. Registry V2/catalog V10 now implement this design, with explicit active password identity. An exploratory auxiliary-object path was removed before integration; no sidecar is authoritative.

Password setup must prove encrypted configuration readback, not relabel a RAM roundtrip as a durable external key-file proof. A persisted password configuration is not itself a completed backup. Backup must prepend its encrypted recovery header and independently verify header plus existing archive; restore selects one stream first, shows a bounded untrusted hint, unlocks transient recovery material, then fully verifies the existing archive before publication. Reserve exact chooser/dialog/stream owners before asynchronous work; cancel dialogs, join KDF and IO and retain failed cleanup owners. Keep legacy restore separate and explicit.

Native local-destination enforcement/labels, nine-language UI and versioned registry publication are implemented. Full physical-device and process-death/low-space acceptance remain open. No production completion claim.

## Current evidence — 17 November

| Scope | Observed result | Receipt |
| --- | --- | --- |
| App/crypto analyzers, focused crypto and app checks | PASS;92crypto,101app | `.local/verification/password-feature-20261117T115826Z/` |
| Official Unicode17 NFC conformance | PASS;20,034rows,100,170checks | Same receipt |
| Native compilation/calendar bounds | PASS; actual Kotlin/resources,29checks | Same receipt; nested native report |
| Narrow320px/200% font layout, all9languages, setup/export/fresh restore | PASS;23checks, including exact original/restored ciphertext comparison | `.local/verification/password-final-20261117T121052Z/` |
| Code review | No confirmed findings in17Dart+4native production files; source hashes matched focused receipt | Read-only independent reviewer; tests NOT_RUN by reviewer |
| Web preview | Build/stagePASS;localhost8765index/mainJSHTTP200,no-store, exact file hashes |17November after focused gate |
| Physical new password workflow/KDF memory, process death and low storage | NOT_RUN | Final device/acceptance gate |

Earlier failures and narrower results remain in the project log and ignored receipts. Focused checks are not full application acceptance. InstalledAPK still predates this feature.

## Password encoding decision — profile2 (unreleased)

A password can look identical yet contain canonical Unicode variants from different keyboards. First public password-backup profile will use Unicode17NFC thenUTF8, preserving case/spaces and keeping names, document bytes and hints unchanged. Pin `unorm_dart0.3.2` (MIT, no runtime dependencies) and its published archiveSHA2560c69186b…58e7; preserve notices. A later table upgrade must prove identical outputs for existing passwords or introduce a supported new profile; never silently change existing derivation. Unreleased byte-exactDSPBprofile1 is refused, not an admitted user format; legacy raw key/DSBA files stay readable via Older backups.

Creation floor15normalized code points,1024normalizedUTF8bytes; no character-composition rules. Restore does not impose a new minimum on an authenticated external file. Password hashing remains fixed Argon2id13/64MiB/3passes using the existing isolated worker; no document cipher change. Header225–465bytes includes public optional hint(max240UTF8bytes), random16bytesalt/24bytenonce and authenticated encrypted159byte recovery material. UI confirmation uses the same normalization. Legacy experimentalDSPE worker/envelope remains byte-exact. Normalization is scoped to passwords, never app data.

Primary evidence: [NIST password guidance](https://pages.nist.gov/800-63-4/sp800-63b/authenticators/) supports canonical composition and long Unicode passphrases; its online-verifier requirements are not a certification of this offline encryption design. [Pinned package](https://pub.dev/packages/unorm_dart/versions/0.3.2) actual archive describesUnicode17; latest mutable docs hadUnicode18, so exact version/source rather than latest-page inference is authoritative. The archive is48,661bytes with ten pureDart library files and no network/native imports; generated table175,129bytes. Compiled size/runtime cost unmeasured.

Official [Unicode17conformance data](https://www.unicode.org/Public/17.0.0/ucd/NormalizationTest.txt),2,827,429bytes,SHA2565019ffd530751a741900c849c0e010332f142a3612234639bd200b82138a87db, is ignored under`.local/verification/unicode-password-20261117/`. `tools/check_unicode_normalization.dart` checks all five NFC relations per row. Focused Latin/Indic/Arabic/Hangul vectors and one actual-KDF composed/decomposed roundtrip added. Normalization/conformance now passes the official corpus as recorded above. MIT/UnicodeV3 notices retained underthird_party/unorm_dart; Unicode notice bundled/registered in the app.


## Integrated source checkpoint — 17 November

Password setup, export and archive-first restore are now wired through owned, cancellable UI/stream operations. Password configuration is in authenticated registry V2/catalog V10; the active registration is explicit, so clock rollback cannot select an obsolete password. Legacy V1–V9 encodings stay unchanged without password metadata, and older separate-key restore remains available. Native archive-only selection and local destination labels are implemented; an opaque Android location identifier is not represented as a guessed absolute path. Focused integration checks passed; physical and broader acceptance remain separate gates.

The optional public hint is an explicit usability trade-off requested by the user. NIST's online-verifier guidance prohibits unauthenticated password hints; this offline encrypted-backup feature does not claim conformance to that verifier requirement. The hint is not a reset mechanism and its integrity is authenticated only after password unlock. It can assist an attacker guessing the password; UI warns against secrets and rejects literal password disclosure.

Latest user sequencing: finish pending implementation first; then run full UI/UX, fictional-data end-to-end, boundary, stress and performance tests. Continue focused checks while implementing. No broad acceptance or new APK/preview claim until observed.
