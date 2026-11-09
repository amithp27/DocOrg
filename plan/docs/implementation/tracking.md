# Implementation tracking and portable handoff

Established 15 October 2026, adapted from the family-tree project's requested tracking framework. Repository files work without a project-management SaaS or this chat. **Only saved, committed and verified data copied off-device protects against loss of this Mac.** No remote or off-device transfer is configured.

## One authority for each fact

| Question | Authority | Update point |
| --- | --- | --- |
| Parent task dependencies/effort/status/evidence | [backlog.json](backlog.json) | Every parent transition/scope change |
| Active child/owner/next exact action | [status.md](status.md) | Claim, interruption, checkpoint, session end |
| Actual work and validation | Dated notes in [evidence](evidence/2026-10-15-planning.md) | Every executed packet, including failures |
| Defects/readiness gaps/changes | Registers below | Discovery, correction, reopening |
| Why scope/architecture changed | [Decision log](../decisions/decision-log.md) and concept authority | Before material implementation change |
| Remaining forecast/reserve | Backlog + [roadmap](roadmap.md) | Estimate/scope/reserve draw |
| Durable context and recovery | [RESUME](../RESUME.md), Git, verified bundle | Every pause/end |

A WIP commit preserves unfinished work; it does not close acceptance. Evidence distinguishes the tested commit from the later commit containing its note. Use a unique checkpoint subject then record its resolved hash in the next note or an external manifest; never demand a commit contain its own hash.

## Issue register

| ID / kind | Affected work | State/owner/unblock evidence | Impact/history |
| --- | --- | --- | --- |
| ISS-001 / tooling | T00 | Open / implementer: exact chosen Flutter or Node/client SDK/JDK/Xcode/native binding installation and build evidence | Current read-only48 GiB RAM/CLT-only Xcode inventory in mac-software; no installation/build attempted |
| ISS-002 / continuity | All | Open / maintainer: choose private off-device destination, transfer verified checkpoint, restore-test | Local Git only; no Mac-loss protection claimed |
| ISS-003 / device access | T00/T08/T11 | Open / maintainer: physical Android+iOS beta access with permission and reference matrix | Mac simulators insufficient; no device purchase assumed |
| ISS-004 / crypto and PDF binding | T00/T02/T07 | Open / implementer: maintained OSS bridge licence/ABI/chosen-suite/render safety proof | Could change stack; bounded spike and fallback before full build |
| ISS-005 / launch resources | T10/T11 | Open / maintainer: audit/hosting/support/store budget and external lead times | No expense/account/release authorized |

Add new defects after the current highest ID; keep resolved/reopened history. Each must record expected/actual, smallest fictional reproduction, requirement/task/gate, baseline/environment, sanitized logs, hypotheses tried, fix/regression evidence, owner/unblock, active/wait time, reserve draw and forecast impact. Keep resolved/reopened history. Security/data-loss/core-flow defects block release; cosmetic issues receive explicit priority/disposition, not silent omission.

## Plan-change register

| ID | Change and basis | Disposition/authorities | Forecast/authorization |
| --- | --- | --- | --- |
| CHG-001 | User clarified Mac-only environment | Incorporated in technology/setup, no second development computer assumed | Hardware compatibility/device beta access gates; no purchase |
| CHG-002 | OSS clarified with explicit platform/login/user-cloud exceptions | Recorded in requirements/technology/decisions | No mandatory proprietary app builders/PDF/BaaS/CI |
| CHG-003 | User requested tracking/setup parity and pause-ready continuity | This framework, setup, evidence/resume/checkpoints | Documentation only; off-device destination still open |
| CHG-004 | User requested 10–15 post-draft research/review iterations | Twelve focused self-review passes in review ledger | Not independent audits or executed security tests |

New changes affecting scope/contracts/security/provider/deployment/dependencies/estimates require reason, alternatives, decision state, changed authorities, estimate/reserve impact and user approval only where outside existing authorization. Routine file names/token colors do not need ceremony. Rejected/deferred changes remain recorded. Apply reserve once.

## Pause/travel protocol

1. Stop new edits; save buffers. Inspect all active worktrees/writers and stop owned servers safely. Note current command/output; pending tool is not a pass.
2. Inspect tracked/untracked/ignored work; preserve nonsecret WIP on an explicit branch/commit. Never blanket-add vaults, kits, token logs, signing files, build caches or another person's changes. A stash is supplementary only.
3. Update status/resume/evidence/registers/forecast with exact next action, blockers, active processes and validation limits. Run applicable checks if possible; record failures/unrun checks honestly.
4. Inspect staged diff for private data and commit. Verify branch/HEAD/worktree status; note dirty other worktrees independently.
5. Create and verify local portable bundle; optional approved off-device copy and checksum verification are separate. Without that transfer report LOCAL CHECKPOINT ONLY.

If power/network/token ends abruptly, resume from actual Git/filesystem state and last durable note. Do not claim work continued while paused. User pause stops research too after preserving progress.

## Portable local checkpoint recipe

Run only after a reviewed commit exists. The subshell aborts on failure and never uploads. The timestamp directory must be new; never overwrite prior checkpoints. Inspect all reachable refs for secrets before including history.

```sh
(
set -eu
umask 077
mkdir -p checkpoints
checkpoint_dir="checkpoints/$(date -u +%Y%m%dT%H%M%SZ)"
mkdir "$checkpoint_dir"
git rev-parse HEAD > "$checkpoint_dir/HEAD.txt"
if git symbolic-ref --quiet --short HEAD > "$checkpoint_dir/BRANCH.txt"; then
  :
else
  branch_status=$?
  if [ "$branch_status" -ne 1 ]; then exit "$branch_status"; fi
  printf 'DETACHED\n' > "$checkpoint_dir/BRANCH.txt"
fi
git for-each-ref --format='%(objectname) %(refname)' > "$checkpoint_dir/refs.txt"
git bundle create "$checkpoint_dir/project-docwallet.bundle" --all HEAD
git bundle verify "$checkpoint_dir/project-docwallet.bundle"
(
cd "$checkpoint_dir"
shasum -a 256 project-docwallet.bundle > SHA256SUMS
)
printf 'Local export: %s\n' "$checkpoint_dir"
)
```

Beside it save a manifest: UTC time, expected HEAD/branch/unique subject, clean/WIP state, tested reference, tool versions, check results/limits, next packet and transfer state. Bundle checksum proves transfer integrity, not encryption/authenticity. Keep destination private and protected. No automated external upload or remote creation is authorized.

Restore into a fresh directory: verify `shasum -a 256 -c SHA256SUMS`, clone the bundle, compare HEAD and all saved refs, run `git fsck --full`, read AGENTS/RESUME/status, then run documentation checks. Normal clone maps branches to remotes and may omit notes/stash/custom refs; retain bundle and explicitly fetch missing required refs after comparing object IDs. Do not overwrite divergent work. Clone origin initially points to the bundle, not a hosted remote.

Git bundles cover committed objects/refs, not unsaved/index/working-tree changes, ignored files, local config/hooks, credentials, signing material, LFS payloads or submodule repos. Future vault/data/key/production recovery is distinct from source-code recovery. Reinstall dependencies from audited lockfile, not copied node_modules. [Official Git bundle documentation](https://git-scm.com/docs/git-bundle), accessed 2026-10-15.

## RESEARCH-02 register additions

| ID | State / disposition | Owner / exit evidence |
| --- | --- | --- |
| ISS-006 / confirmed source contract mismatch | Open at implementation admission: inspected RN sodium lacks native secretstream, sync KDF/binary-AAD/provenance issues; unchanged package rejected as drop-in | Implementer T00/T02: choose admitted AES/narrow bridge/Flutter route with actual artifacts/vectors/memory |
| ISS-007 / resolved documentation semantics, runtime open | Recovery-envelope replacement/pairing, payload origins, causal pending/repair, scan generation and full backup closure specified | Implementer T02/T04/T06: actual codec/recovery/provider tests; doc model is bounded evidence only |
| ISS-008 / source-backed resource/UI mismatch | Revised palette/math, picker/aliases/multi-share/renderer/worker bounds recorded; no rendered/physical proof | Implementer T00/T07/T08 actual cleanup/containment/a11y/memory/cold-transfer evidence |
| ISS-009 / resolved platform sequencing | Confirmed native-first with browser-compatible core; full browser T13 deferred/unestimated | Implementer: enforce R13 core portability and explicit later-browser gates |

| Change ID | Change / history | Impact |
| --- | --- | --- |
| CHG-005 | Thorough renewed research requested; original paper choices challenged by current source/API evidence | New dated reports/authorities/boundary model; no app task accepted |
| CHG-006 | Owned adapter, recovery/backup, causal/scan, lifecycle and commercial boundaries made explicit | Current native/portable-core estimates revised in backlog; full browser removed from current forecast, old forecast preserved in Git, reserve applied once |
| CHG-007 | Mobile-first/browser-deferral recommendation in response to latest question | Historical pending recommendation, subsequently resolved by CHG-008 below |

CHG-008: user confirmed Android+iOS first/browser vault later and browser-compatible code. C12/C13/R13 + platform-scope now own it. Current native estimates reforecast; T13 unestimated/deferred/excluded; portable core/browser smoke and support website retained. No application status changes or construction authorization inferred.

## Mac, UI and market followups

CHG-009: user requested an explicit Mac software/install plan. Added mac-software.md and refreshed actual host observations:48 GiB RAM, CLT selected, missing usual Xcode/Android locations, Firefox present. No installations; package versions remain T00 evidence. SwiftPM/CocoaPods conditionality is now explicit.

CHG-010: user emphasized exceptional UI and requested competitor USP/design/feature research. Added original rendered SVG/PNG concepts and concrete interaction/acceptance guidance, plus ten-product-family primary-source market reports. Findings challenge encryption/local/BYO-cloud uniqueness; no feature flood, pricing promise, product test or new application authorization. Existing R06/T01/R10/T00 own these requirements; forecasts remain unmeasured.

ISS-010 / dependency packaging: current Flutter SwiftPM default versus CocoaPods fallback and upcoming registry transition needs exact plugin/build ownership at T00; not a reason to install duplicate tools blindly.

ISS-011 / market differentiation: Ente Locker and Docutain are direct comparators; Docutain advertises free own-cloud sync. Validate workflow advantage/willingness to pay before selecting a paid convenience model. No claim of uniqueness or market fit.

## SCOPE-03 registers,16 October 2026

CHG-011: user clarified identity/travel primary use,structured details,masked images,per-item storage cues and Google/Apple-only login. Updated R14–R20/product/data/HLD/LLD/UI,source-bound action and trip projection contracts,market/security/platform research. Manual entry mandatory;T14 optional local OCR admission/current estimate,T15 full payment extension deferred. Existing causal/backup/key rules preserved.

CHG-012: explicit replies confirm no-login local creation and reference-only payment cards. These close scope questions;don't reopen them by retaining stale 'pending' current prose. Full payment capture requires future separate scope decision.

CHG-013: user added private profile and bulk ID email. R21/R22/T16 included with encryption/account separation,frozen unique selection,scope-bound authentication,6MiB email/aggregate render limits,native recipient/finalSend review and cache/lifecycle/capability gates. No actual message/contact/SMTP service authorized. Current15-package base720–1248,+one35% reserve972–1685 human-equivalent hours;unmeasured,not personal/agent runtime. T13/T15 excluded/unestimated.

CHG-014: user asked concrete algorithm/layering. D32 preferred XChaCha20-Poly1305/Argon2id proof target recorded with exact-suite/library/format admission still open;no 'unhackable'/stackedciphers claim. Eight fictional screen studies and bounded domain model are documentation artifacts,not application progress.

| Issue | State / owner / exit |
| --- | --- |
| ISS-012 / local OCR/provenance | Open T00/T14: common OSS wrappers use proprietary Apple Vision/archived native binary paths;admit exact local OSS engine/model or ship manual fallback |
| ISS-013 / redaction/source binding | Open T07/T10: real fresh output/hidden-object/codes/page geometry verification + capture/late callbacks;drawings/model assume evidence |
| ISS-014 / trip privacy/readiness | Open T03/T06/T08: actual encrypted overlay/projection/versioned local bytes/pins/restored uncertainty;bounded model only |
| ISS-015 / mail plaintext retention | Open T00/T07/T16: inspected3-day plugin cache rejected as-is;exact composer/grant/alias/deferred-read/cancel/capability evidence required |
| ISS-016 / focused documentation findings | Corrected specification: confirmed scope,reference schema,aggregate page caps,redacted action proof and permitted-network wording;focused readback in dated review. Runtime gates remain open |

Model and source authoring metadata:[model workflow](model-workflow.md). Frozen baseline coverage:[scope impact ledger](../reviews/2026-10-16-scope-impact.json). Actual result/limitations:[SCOPE-03 evidence](evidence/2026-10-16-scope.md). Existing pause/checkpoint recipe remains mandatory;no off-device protection configured.

## READINESS-04 registers — 9 November 2026

CHG-015: local-only first, fixed macOS 14.5, older phones on updated OS, maximum Android/iOS/web code portability and purple/dark reference; C22–C27/D34 and readiness report own details. Full backlog is retained as programme history/roadmap; smaller local milestone must be estimated separately after proof. No parent accepted.

ISS-017 / host mismatch: corrected current entrypoints/software/technology. Old 48 GiB/macOS 26.7/path evidence is historical. Exact pins and native builds remain open T00.

ISS-018 / iOS distribution conflict: open. Current store upload tools require a newer macOS than allowed. Local prototype can be investigated; no upgrade/alternate build service authorized. Resolve before distribution, not by silently changing host.

ISS-019 / device matrix: open T00/T08. User clarified updated OS on older phones; Flutter candidate Android 7/API24 and iOS15 floors do not guarantee all 2015 hardware. Actual phones/plugin intersections/performance required.

ISS-020 / imported source continuity: open. Root HEAD 973c4eb, pre-existing README deletion and untracked plan differ from historical bundled repo. Current notes saved, no broad import commit made; off-device protection unresolved. PROJECT_LOG is the active session journal.
