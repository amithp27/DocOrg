# Generated-wallet backup workflow

11 November 2026. Continues [ciphertext handoff](archive-handoff.md) and its [native ABI](archive-handoff-channel.md). The generated Android wallet offers **User → Backup & recovery → Backup**, without provider login. This is developer functionality using fictional data, not production admission. Physical provider/authentication validation stays last. Restore and local enrollment repair remain pending.

## Sequence and ownership

The portable `ExperimentalUserBackup` locks first, selects both the new local backup destination and the existing recovery-key file, then waits for foreground and requests a fresh wallet unlock. No key is read across a picker. The target binds the actual authenticated native store/generation before a potentially long export. The saved key must prove the current registry, wrapper and wallet head. Its file closes before private export; owned bytes and opaque key copies are cleared as soon as the protected session takes its copy.

The session prepares and independently verifies an immutable app-private archive of retained history. `ExperimentalAcquiredPublishedSource` reserves the exact source owner before asynchronous acquisition, signals cancellation before joining late opens, and retains failed cleanup. The native source uses the exact prepared archive ID and verified length. Handoff copies ciphertext to a newly empty, non-truncated selected file, synchronizes/closes the writer, independently reads back the exact bytes/digest/EOF, and joins both owners before UI success. No plaintext documents or root keys cross this handoff; it does not add another document cipher.

The private copy is not an off-device backup. A selected local destination might also be on the same phone. The user must keep a verified backup and its matching recovery key safely separated, with a usable copy outside the phone for phone-loss recovery. External files can change after readback. No automatic archive deletion, retention policy, legacy-history reset or cloud transfer is introduced.

## Failure behavior

Both picker cancellations finish without preparing a private archive. Wrong keys, stale authentication and key-close failures reject before export. Backgrounding an owned picker is allowed only while locked; backgrounding key/export/copy work revokes the action and joins cleanup. Failed owner close blocks another action and exposes **Retry cleanup**, which never rewrites the selected file. Uncertain private publication or attempted external writes retain reconciliation status rather than claiming cancellation or offering a blind retry. A verified file whose close failed is reported separately from success. Original wallet/history and older backups remain intact. Legacy untracked ancestry still refuses a complete-history export.

## Tests

| Test group | Intent |
| --- | --- |
| Published-source acquisition | Reserve exact owners before IO, join early/late cancellation, reject duplicate/unregistered owners and retain failed cleanup. |
| Owned user backup | Verify both selections precede key reads, fresh authentication, actual cryptographic export/readback and isolated restore after original-wallet removal. |
| Backup failures and races | Reject wrong keys/corrupt readback/legacy ancestry, preserve old files and retain publication/close uncertainty through late cancellation. |
| Recovery UI | Exercise actual generated crypto, tiny-label Backup action, cleanup retry, secret-free messages and picker/read lifecycle boundaries. |

Focused source/workflow checks pass30 cases on both VM and Chrome; recovery widgets pass14, including four new backup cases. Full regression, build and native host results are recorded in the project log and latest checkpoint. Host shims and mocks do not establish physical Android provider, biometric or filesystem durability. No real documents/accounts/phone calls were used.

## Next

Implement separately owned read-only archive selection, bounded public-header inspection, account-independent restore into a new isolated enrollment, and local repair without requiring the old device key. Authenticate the complete archive and restored objects before publication; preserve source and uncertain destinations. Do not weaken history or overwrite an existing wallet to make recovery appear successful.
