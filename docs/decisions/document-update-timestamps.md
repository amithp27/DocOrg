# Document Updated timestamps — catalog V7

Decision: 13 November 2026. Requirement: persist Created/Updated and display them quietly at the bottom of documents; preserve user data through upgrades and unsupported downgrades. Root implements; a bounded read-only architectural review checked the codec, retained ancestry, replacement preflight and compatibility consequences. That advice is not executed QA.

## Decision and alternatives

Add optional encrypted `updatedAtUtc` to catalog documents and the authenticated listing. Record it only for actual name/owner changes and file replacement. New imports and older records have no invented edit time. Creation time, file keys/ciphertext, IDs, ownership links and source import facts remain unchanged except for the explicitly selected edit.

| Option | Decision |
| --- | --- |
| Reuse `fileMetadata.importedAtUtc` | Rejected: it records source import, not rename/owner edits. |
| Keep a UI-only timestamp | Rejected: loses accuracy on restart, backup or another platform. |
| Add an optional authenticated catalog field | Chosen: same atomic head/publication and recovery boundaries; no cipher/key changes or side database. |

## Wire and invariants

Catalogs with no Updated values keep the existing V1–V6 layouts. If any record has Updated, V7 uses the complete V6 wrapper (base layout byte 1–5, custom-type and source-fact slots), with one addition after each document's creation u64:

```text
creation u64 | updated marker u8 | [updated milliseconds u64 if marker=1]
            | kind, name, custom type, owners, assets and source facts...
```

Marker is exactly0 or1. Dates are UTC milliseconds, bounded to0…253402300799999, and Updated cannot precede Created. Mutations use `max(current UTC clock, Created, prior Updated)` so clock rollback cannot move the recorded time backwards. Unchanged name/owner submissions retain the prior date. Replacement captures one date before serialization preflight and reuses it in the final candidate: schema and exact catalog length cannot change after source consumption/staging.

Both full catalog opening and authenticated ancestry inspection understand the V6/V7 wrapper. Ancestry inspection still proves only its documented ancestry boundary; full opening validates every timestamp/record. Unknown versions above7 retain refusal-only guidance after existing head/digest checks. Header version and fields remain AEAD authenticated. Payload format, encryption algorithms, KDF contexts and enrollment/head formats do not change.

## Compatibility and preservation

The new reader accepts V1–V6 without rewriting them during reads. Existing records with unknown edit time remain unknown. Normal mutation adds a fresh encrypted catalog/head; existing payloads and historical catalogs remain immutable.

An older reader capped atV6 **refuses V7 and preserves data**. This is not a usable downgrade conversion. Even if a later head is V6, retained V7 ancestry can prevent older mutation/backup. Do not strip timestamps/history, erase the wallet, recreate a missing key or claim older builds can use the new format. Complete physical upgrade/downgrade/restore acceptance remains a separate gate.

## Verification and revisit

Required: all five base wrappers, mixed null/present timestamps, source-fact preservation, authenticated bad markers/bounds/truncation/trailing/downgrade inputs, unknown V8 refusal, restart/backup/restore, replacement preflight/fault preservation, monotonic clock rollback and footer wiring. Actual results are recorded in [physical-workflow validation](../implementation/physical-workflows-2026-11-13.md) and the project log. Revisit for a production format freeze, preservation migrations, audit/history design or additional metadata fields.
