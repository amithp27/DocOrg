# Owned local repair input

11 November2026. `ExperimentalLocalRepairArchiveInput` now adapts the tested [local proof](local-repair.md) to the existing owned `ExperimentalUserRestore` coordinator, avoiding a second restore state machine. The [gated native/Dart source](local-repair-channel.md) exists, but generated Repair UI wiring and native admission remain pending. No source/device/production admission follows from these core checks.

Both selected sources are owned while locked. An optional synchronous `prepareArchive` hook runs after kit decode, input-byte clearing and joined key-file close, before archive inspection. It receives the exact selected owner and borrowed secret/identity context; it performs no chooser/native IO. The local input defensively copies identities and owns a secure copy of the recovery secret. The retained writer's new optional key-consumed hook runs after exact wrapper/root proof, before asynchronous history verification; the local input clears its copy there. The retained writer never uses that borrowed key again. Guarded tests reject any post-disposal access before native memory can be touched. The restore coordinator retains its separate key only until its normal archive-bootstrap unwrap.

Complete local proof precedes the first archive byte. Every actual streamed object/history/completion/EOF still passes the existing isolated restore. At normal stream completion, the local input revokes temporary keys and **joins source close before exposing EOF**. Therefore final restored-head/enrollment publication and root-port cancellation cannot precede local source release. Release failure is a stream error, never successful EOF: the incomplete/uncertain separate destination is retained, originals remain unchanged, cleanup retry never repeats restore. Cancellation interrupts the source before joining a held iterator; key/source/root cleanup failures retain exact owners and coalesced retry futures.

| Test name | Intent |
| --- | --- |
| Owned repair input14 | Actual crypto with the existing restore coordinator after original-root loss; key-file close before preparation, source release before final root cancellation/publication, one-shot/copied ownership, wrong keys/history, preparation failure, held IO cancellation and retained release/interrupt faults. |
| Guarded key-consumed lifetime3 | Complete transport after disposing the borrowed key; callback failure/revocation blocks retained reads/output without dereferencing freed native memory. |
| Local repair proof27 | Existing24 adversarial/authenticated repair cases plus the3 key-consumed cases. |
| Focused combined79 | Owned input14, repair27, restore coordinator24 and retained transport14. |

Final full crypto434VM/415Chrome, app234 and clean crypto analysis PASS. Generated/normal ARM64 builds pass; candidate is local and not installed. Native broker17/source15 are unchanged prior packet evidence. One fixture assertion included setup reads in its measurement; reads are now cleared before the measured callback-failure path. That earlier run is not credited as a pass. No cipher/schema/version/dependency change, real docs/accounts/cloud/phone/emulator, quota checks or subagents.

Next: generated Repair action in account-independent recovery, exact selected enrollment context, real new-root authentication focus, cleanup/reconciliation and explicit Open of the verified separate wallet. Enable only the generated native gate after those checks. Preserve legacy unknown history, original bytes and uncertain destinations; phone validation last.
