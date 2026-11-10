# Reviewed document intake — 10 November 2026

This packet connects typed metadata to generated encrypted imports and compiles a gated Select/Capture flow. It does not admit real documents, a system picker or a camera. Phone validation is last by user instruction; no phone, ADB or device settings were used.

## Behavior and boundaries

- Shared metadata sheet: searchable supported-type dropdown (Custom last; payment images excluded), optional friendly name, Belongs to chips, one owner for IDs and multiple owners for shared documents. Unselected type queries cannot silently save as another type. A longer source filename requires a valid friendly name.
- The reviewed catalog head, action and owner registry are frozen. Import checks that head before consuming input or installing ciphertext; publication still uses compare-and-swap. Lock/revision changes clear the draft, and an old form cannot revive after unlock.
- Portable source coordinator locks before external selection, owns a late picker result, waits for foreground, requires a fresh vault unlock, reviews metadata and only then reads the source lazily. Cancellation joins selection, wallet revocation and exact source close. Failed close keeps admission busy until retry. Interrupted imports report potentially uncertain publication rather than encouraging blind retry.
- Android source adapter resolves the current enrollment/store binding only at lazy read. No key, arbitrary file path or caller-provided URI crosses this API. UI and native real-intake admission remain false. The generated target still saves a fixed fictional JPEG, not an image generated from its name.
- Source name/size hints are frozen before asynchronous review; actual bytes remain independently bounded by streaming encryption. The 250 MiB encrypted-storage cap and 16 MiB private-view/capture bounds are unchanged. Not every storable format is viewable.

## Checks

| Test name | Intent |
| --- | --- |
| Stale reviewed import | Refuse changed catalog heads before source consumption; retain existing data. |
| Typed metadata UI | Persist type/name/shared owners; require explicit single owner after changing to an ID; conceal stale drafts. |
| Owned source orchestration (nine cases) | Lock-before-picker/fresh unlock, late selection, foreground cancellation, late review, stale head, frozen metadata, failed cleanup retry, interrupted import reconciliation and invalid metadata/owners. |
| Connected Select/Capture UI | Save reviewed type/name, preserve locked state on camera cancellation, close source and remove form on background. |

Reproduction from `apps/docorg`: `../../tools/flutterw test --no-pub --reporter expanded` and `../../tools/flutterw analyze --no-pub`. From `packages/vault_crypto`: `../../tools/dartw test --reporter expanded`, then `../../tools/dartw test -p chrome --reporter expanded`. Ignored logs: `.local/verification/intake-final-*`; detailed targeted results: `intake-ui-integration-fixed.log`. Initial test compilation used `await` on a void lifecycle callback; corrected the harness and reran. Failed runs are not credited. Static review also caught an initial ready-only adapter guard: lazy import runs in the controller's working phase, so both authenticated phases are accepted.

Final build/check counts and APK digest are recorded in the project log after completion. The current browser preview uses normal `main.dart`; this developer packet does not turn it into an encrypted web wallet. Missing provider registrations still gate real login. No OAuth SDK, account, credential, real source or cloud service was introduced.

## Remaining admission

Physical picker/camera permissions, lifecycle and cache behavior; authenticated source/native cleanup integration; custom type creation/persistence beyond the supported dropdown; persisted original MIME/source metadata and re-upload revisions; real provider sessions; durable archive sink/readback and kit/recovery UI; scalable encrypted index/migrations. Existing prototype catalog limits remain. Local source checkpoints do not protect runtime documents or replace off-device backups.
