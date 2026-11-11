# Original-document Download destination

11 November 2026. Debug Java component only; no platform channel, chooser or user Download action is enabled by this packet.

Download deliberately creates a decrypted original that ordinary applications can read. The vault original remains encrypted. The completed workflow must require explicit original-data confirmation and fresh vault authentication, and explain that an exported copy is outside DocSafe's control. There is no automatic deletion, replacement or retry of an uncertain external copy.

`ExperimentalPlaintextDocumentFile` owns a trusted new-empty, nontruncating local destination, its exact identity and verified expected length (1 byte through250MiB). Writes and independent readback use at most64KiB buffers. Writes copy borrowed input and clear the owned copy after IO settles, including faults. Read scratch is cleared on success, EOF and failure; the returned bounded plaintext chunk belongs to the caller, which must clear it. These controls do not guarantee physical erasure from managed/OS memory or the external file.

Finish requires exact length, unchanged identity, sync and joined writer close. Readback requires a separate reader, exact identity/size, bounded progress, exact EOF and joined reader close. This is structural verification: a same-size modified file is returned as actually read, not silently matched to the input. The portable workflow must compare a digest of replayed bytes with the independently read destination and recheck action scope before reporting completion.

Interruption revokes first, signals pending provider work, closes owned handles and joins IO, including late open/read results and buffer clearing. Reentrant scope revocation is checked after the callback too. A raw close failure can be ambiguous; its owner and original failure are retained rather than blindly closing a potentially reused descriptor. An external/provider adapter must retain that reconciliation state across its own lifecycle. This component does not provide that adapter or durable crash recovery.

Twenty-one actual Java/real generated host-file cases pass with a64MiB JVM heap: exact bytes and clearing; old-file preservation; length/chunk bounds; incomplete output; replacement; actual changed readback; wrong size; stale scope; late writer/reader open; held write/read interruption; writer/reader close ambiguity; partial write; throwing/zero/oversized read; sync failure; reentrant scope revocation. The250MiB boundary test is a numeric admission check, not a250MiB throughput/memory run. No Android provider, hardware authentication, real file, release or physical-device acceptance follows.

Next: owned portable replay/copy/readback orchestration, catalog/current-revision composition and purpose-specific native channel/chooser, explicit confirmation/fresh unlock/UI. Sharing needs its own limited content grant and remains separate. Existing encrypted archive and private-view contracts are unchanged.
