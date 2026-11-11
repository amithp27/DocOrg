# Original Download journey and UI

11 November 2026. Controlled adapter integration; normal/generated launchers still supply no original-target service. The real Download button remains disabled until native chooser/channel admission. No external file has been exported by these tests.

The document action keeps the existing small icon/caption design. Its warning says: “This saves a decrypted copy outside DocSafe. Other apps may be able to read it.” Declining leaves document details usable without a picker or new authentication. Accepting locks the vault before destination selection, waits for foreground, freshly unlocks, authorizes the selected target against native presence, then invokes the [revision-bound copy](original-document-copy.md). Completion joins cleanup, relocks and returns to home with “Downloaded.”

The portable one-shot journey freezes document/payload/reviewed-head bytes before asynchronous work. Target factories must register the exact owner before allocating/awaiting resources. Selection failure, cancellation, late replies, missing registration or a different or equal-valued distinct returned owner cannot displace cleanup ownership. Targets are retained/closed without automatically deleting, truncating or retrying output. A failed picker interruption returns retained retry admission instead of waiting forever for blocked selection.

Confirmation and unrelated background loss cancel safely. The owned picker/foreground transition stays locked and can finish after resume; genuine fresh authentication uses the existing focus-ownership rules. Cancellation before an original write can return ordinary cancellation. Once output may have been written, the flow reports explicit decrypted-copy uncertainty, even if cancellation or a relock wins late. A matching readback is not future protection or proof that no external copy remains after failure.

The home owns the journey outside document visibility, so deliberate vault locking does not destroy the in-progress flow. An unresolved journey also occupies a single static Dart slot across home/route disposal; it is never evicted to start another Download. A replacement home can retry the exact owner. Successful acknowledged cleanup releases the slot. This can retain an old controller/widget callback graph during failure; it is bounded to one journey and is not an erasure guarantee. Native engine/process ownership, descriptor/provider faults and restart behavior still need their own admission.

Retry closes resources; it never repeats the original write. The partial-output warning survives successful cleanup and background cancellation. Share has a separate future grant/recipient workflow and is not enabled by this feature.

## Evidence

Twenty portable journey cases pass on VM/Chrome, including exact fresh unlock, consent decline, locked selection, failed authorization/root, caller review mutation, unregistered/different/late targets, held confirmation/selection/authorization/output, failed interruption/close retry, foreground wait cancellation and reentrant completion cancellation. Eight new widgets pass: default disabled gate; consent decline; confirmed copy/relock; background consent close; owned picker transition; retained partial-output warning; failed cleanup across home disposal; home Retry. Related widget regression results and final analysis are recorded in the project log.

All targets/authentication are fictional test ports. Native destination chooser/channel, real hardware/provider/focus behavior, appropriate original MIME/filename handling and physical validation remain open. No cipher/schema/dependency change. The localhost normal fictional preview has no new visual changes from these gated Android components.
