# Design authorities

16 October 2026. Current scope is the native identity/travel wallet with private profile and reviewed bulk ID sharing. These are proposed contracts, not implemented protection.

| Concept | Single authority |
| --- | --- |
| Product boundary and platform sequence | [Product scope](../planning/product-scope.md), [platform scope](../planning/platform-scope.md) |
| Acceptance IDs and budgets | [Requirements](../planning/requirements.md) |
| Logical items, assets, fields, trips, profile and residency | [Data model](../planning/data-model.md) |
| Modules, workflows and ports | [HLD](hld.md), [LLD](lld.md) |
| Client/framework/dependency proof | [Technology](technology.md) |
| Keys, preferred algorithm, recovery and threat limits | [Security](security.md) |
| Concealment, source-bound redaction, reveal and copy | [Privacy actions](privacy-actions.md) |
| Profile, selection, email capability and external handoff | [Profile/sharing](profile-sharing.md) |
| Plaintext inventory, jobs and lifecycle | [Runtime](runtime-boundaries.md) |
| Causal cloud publication and policy projection | [Replication](storage-sync.md) |
| Complete archive and clean restore | [Backup](backup-format.md) |
| Minimal account/grant/purchase API | [Identity/API](identity-api.md) |
| Navigation, motion, access and studies | [UI](ui.md), [samples](samples/README.md) |
| Finite cases and symbolic fixtures | [Boundary registry](boundary-cases.md), [contracts](contracts/README.md) |

The format is not yet an exact interoperable byte schema. T02 freezes the suite, purpose registry, canonical codec, bounds and independent vectors; T05 freezes machine-readable account routes before handlers. Fixtures are bounded examples, not permission to invent unspecified policies. Preserve prior decision history and reconcile affected joins when changing an authority.
