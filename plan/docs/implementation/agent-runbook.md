# Bounded execution and handoff runbook

Revised 16 October 2026. Read [product scope](../planning/product-scope.md), [requirements](../planning/requirements.md), [data model](../planning/data-model.md), [privacy actions](../design/privacy-actions.md), [profile/sharing](../design/profile-sharing.md), security/LLD and the packet's authorities. Check branch/diff and preserve unrelated changes. Current authority is documentation, fictional samples and bounded models only; no installs/scaffold/app construction, account setup, purchase, deployment or submission follows from this runbook.

1. Claim one child packet in status: parent, owner, entry evidence, intended files, requirement/gate, timebox and exact exit artifacts. A small weekday packet may be 45–90 minutes; longer integration 2–4 hours if available, not an assumption about the user's schedule.
2. Confirm dependencies and environment. Documentation readiness cannot substitute for a compiled crypto bridge or a physical device. Unknowns become explicit issues, not hidden TODOs in generated code.
3. Perform the smallest authorized change with fictional inputs. Only after construction is authorized does a packet implement a product slice. Read source/docs where behavior is uncertain; no silent algorithm downgrade, proprietary OCR default, remote script/model fallback or unaudited native binary.
4. Validate appropriate behavior, adversarial cases and performance where touched. Compare actual output against requirements, not merely implementation snapshots. Record failures and unrun tests accurately.
5. Review security/data-loss impact and UI flow separately. Update specification/contracts, backlog/evidence, issues/reserve and resume; run metadata check on delivery changes.
6. Commit a meaningful checkpoint after inspecting staged files for secrets/unrelated content. A WIP checkpoint may preserve incomplete work while parent status remains active/planned. Do not claim accepted until every required platform/gate passes.

## Evidence packet template

```text
Packet / parent / requirement / acceptance gate:
Date and local timezone:
Owner; model/effort if known (never invented):
Start Git reference; tested reference; checkpoint subject:
Inputs/dependencies and observed environment:
Owned files; behavior changed; why:
Exact commands and observed outcomes:
Test boundaries; failed/unrun checks; sanitized evidence links:
Review findings and correction:
Issue/change IDs; active time; wait; reserve draw; forecast impact:
Backlog/status update and remaining blockers:
Unsaved/untracked/ignored work disposition:
Running process IDs, ports and cleanup:
Next exact command/action and expected outcome:
Off-device checkpoint destination and verification, or LOCAL ONLY:
```

On interruption record partial state before starting anything new. Save editor buffers; preserve nonsecret WIP on an explicit branch/commit. Never rely on the conversation, a stash, a running process or an unsaved editor buffer as the handoff. [Tracking](tracking.md) owns portable checkpoint procedure and issue/change registers.

## Scope and evidence checks for each packet

- Use the 17-parent backlog/R01–R22 mapping. T13 full browser and T15 full payment PAN/images remain deferred/unestimated. T14 needs a written OSS local extraction admission or tested manual fallback before T08; optional OCR is not permission to weaken a gate. T16 profile/bulk-email is current work.
- Preserve confirmed no-login local use and reference-only cards. Google/Apple account sign-in, optional Drive consent and local vault/action unlock are distinct. Tax PAN is an identity field, not a payment PAN. Never import genuine IDs/card images into tests.
- Source replacement invalidates dependent fields/masks; unreviewed OCR cannot enter fast copy. A trip link never changes an item's cloud policy. Profile changes never silently rewrite ID facts. Review exact source/selection/plan before preparing an original or flattened copy.
- Email is an app feature specification, not authorization to contact someone. Documentation samples use fixed `.invalid` recipients and no external action. Product T16 must prove native attachment capability/recipient review/lease cleanup; no server email, attachmentless mailto fallback or invented delivery result.
- Record sample HTML/Firefox checks separately from portable-core compilation, native builds, physical-device tests and external assessment. A mock reveal dialog is not Keychain/Keystore presence; a masked drawing is not verified redaction. Do not change parent task status to accepted because samples render.
- Preserve Mac-only development and exact-source admission. A sample uses existing browser/Python tools; installing all OCR/native/backend tools is not necessary to review it. Keep generated forecast/boundary blocks owned by the checker and record its actual output after scope changes.
