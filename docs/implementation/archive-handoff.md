# Encrypted archive handoff

11 November2026. Continues the [private archive channel](archive-destination-channel.md), [session export](evidence/2026-11-11-session-export.md) and [recovery workflow](recovery-workflow.md). This page owns external ciphertext-copy semantics. User requires continuing through checkpoints; phone validation remains last.

## Contract

The private finalizer publishes an authenticated retained archive with an exact byte count/BLAKE2b digest. A separately owned `ExperimentalArchiveHandoff` copies that immutable ciphertext to a new user-selected file, verifies source EOF/count/digest, flushes/closes the writer, independently reopens the destination and compares exact count/digest again. Both owners must close successfully before a receipt is returned. No root/recovery key, document plaintext, new encryption, replacement, external deletion or automatic rewrite is involved.

External files can remain visible/partial after cancellation and can be changed later. A handoff receipt means readback matched at verification time; it is not a promise of ongoing immutability, exclusive access, provider/cloud durability, off-device storage or successful restore. This is deliberately a different port from `ExperimentalArchiveDestination`, whose private no-overwrite publication contract remains unchanged. A selected file alone is never proof of a valid complete backup. Keep the user-held key separately.

[Android SAF](https://developer.android.com/training/data-storage/shared/documents-files) supplies user-selected document access and describes create-file collision handling. [ContentResolver](https://developer.android.com/reference/android/content/ContentResolver#openFileDescriptor(android.net.Uri,%20java.lang.String,%20android.os.CancellationSignal)) documents provider-dependent modes, possibly streaming read/write descriptors and cancellation/descriptor ownership. These APIs do not themselves establish DocSafe's private immutable-publication contract. Initial adapter scope will require a local system provider and regular seekable non-truncating capability; physical behavior remains an admission gate.

## Ownership and failure

Source and destination capabilities are reserved before fallible allocation. All user selections must finish while the wallet is locked, before loading a kit or freshly unlocking. The handoff copies bounded64KiB chunks, accepts exact expected EOF, rejects empty/oversized/trailing/truncated/changed input and joins native interruption before stream cancellation. Failed destination close retains the source owner/pin; explicit cleanup retry never writes again. Errors preserve whether writing was attempted and whether readback already verified, so late lock or close failure cannot become an ordinary retryable save error. Neither close nor interruption deletes the private archive or older/partial external files. Root/pause/destroy revocation must join exact native owners before replacement.

`ExperimentalEncryptedArchiveFile.java` owns a trusted selected-file opener. It requires a new empty file, serialized bounded ciphertext append, sync/writer close, independent same-identity/size readback and exact EOF/reader close. Unknown raw close remains owned and is never repeated by numeric descriptor. The small handle interfaces are shared with the kit-file helper; kit encoding/secret handling and159-byte policy are not used here.

`ExperimentalPublishedArchiveInput.java` accepts a caller-retained directory lease, performs no constructor IO, then opens only a published private `.dsafe` object on its worker. It checks regular identity/size/live scope and emits bounded chunks/exact EOF, never modifies/deletes it, and retains the lease until close. Native adapter must reserve/retain that lease before construction and validate app-private root/store/authenticated generation. Missing, aliased, changed or unsupported state must fail without recreating/resetting it. Current helpers are compiled but **not connected to a user backup capability**.

## Cost

For an already prepared archive of B bytes, handoff performs about B source read +B destination write +B independent destination read. It adds one B-byte read over a normal unverified copy and hashes about2B bytes; it does not re-encrypt documents. Private preparation and source-history verification have additional passes. Keeping the private prepared archive and selected external copy requires up to2B additional storage if both are on the same volume, on top of the existing wallet/history. No automatic deletion/retention policy is admitted. Provider/filesystem caches, sync cost, total process RAM, thermal behavior and measured phone throughput remain unverified.

## Checks and next action

| Test name | Intent |
| --- | --- |
| Ciphertext handoff exactness | Match trusted private receipt and independent external readback/count/EOF. |
| Handoff corruption/bounds | Refuse changed/truncated/trailing/empty/oversized streams while retaining source/older backups. |
| Handoff cleanup ownership | Join held source/write, retain failed interrupt/close, reject late success and retry cleanup without rewriting. |
| Native external-file owner | Exercise actual Java helper with real generated files, independent readback, identity/size change, no-overwrite, late open/held write and one-attempt unknown close. |
| Native published-source owner | Exercise actual Java reader/private publisher/coordinator with real generated files, source retention, lease exclusion, missing/symlink/size/scope refusal. |

16 new portable cases PASS VM/Chrome; full crypto307VM/288Chrome PASS. App143 and Key/Check/native handler24 remain unchanged prior scoped results. Actual Java helper14 host groups PASS (`tools/probe_archive_handoff_files.py`); these use generated transport bytes and do not prove Android provider/auth/AEAD. Initial Java fixture lambda captures and noncanonical macOS temporary root were corrected; source coordinator's alias guard was kept. Clean crypto analysis/generated+normal ARM64 builds PASS. No phone, real source/key, account, cloud, quota or external user file was used. Helpers' review APK digest is in the ignored artifact manifest; normal output restored.

Next: shared trusted local-document capability, native opaque external-file/private published-source channels and Dart clients; bind actual root generation and joined lifecycle cleanup. Then own chooser/key/private export/handoff orchestration and UI, followed by native account-independent restore/local repair. Keep legacy-history refusal honest and leave Backup/Restore disabled until connected checks/admission pass. Continue after checkpoint; no user input needed for these offline steps.

## Native channel continuation

The [gated handoff ABI](archive-handoff-channel.md) and Flutter source/target clients are now implemented.25 client cases/full app168 and clean analysis pass;17 composed actual native handler host groups, recovery24 and private-publication10 pass. Shared local-document capability owns transferred streams/uncertain raw close. One-use publication continuation binds actual native generation without extending keys across picker work. Focused review fixed suppressed pre-lease acquisition cleanup retention and cleanup-only reader close after revocation. User export orchestration is next; Backup/Restore remain disabled, native admitted=false. No physical/provider admission follows from host shims.
