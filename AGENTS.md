# DocSafe continuation instructions

Read `docs/project-log.md`, `docs/AGENTS.md`, `docs/RESUME.md` and the relevant concept authority before work. The latest user directions recorded in PROJECT_LOG supersede historical plan assumptions: local-only first, no macOS upgrade, older phones on updated OS versions, shared Android/iOS/web core and charcoal/champagne-gold visual reference with a white lock. Keep PROJECT_LOG updated with actual changes, checks, blockers and next action. Preserve inherited working-tree changes; the plan was imported untracked. Use fictional documents only. Never commit vaults, plaintext exports, keys or credentials.

## Continuous implementation and review

Follow the shared workspace AGENTS memory-safety rule. Serialize heavy jobs through `python3 tools/resource_job.py -- <command>`, check existing TripMate/DocSafe processes and memory pressure, use one test worker and limited Gradle workers. Never overlap emulator/browser/full-suite/build workloads. Keep lightweight work moving when capacity is unavailable. This guard is advisory, not a memory guarantee.

The user explicitly requires continuing through tasks, milestones and source checkpoints without waiting for another prompt. Keep working on independent pending implementation when another item needs external configuration or later physical validation; do not invent configuration or report blocked work as complete. Phone validation stays last. Usage tracking remains off.

During active work, perform and document a broader self-review roughly every three hours: trace new requirements through UI, domain/storage/native boundaries; inspect encryption/key/secret ownership, cancellation and cleanup, format compatibility, backup/restore and data-loss cases, UI clarity/accessibility, capacity/performance limits and unresolved gaps. Record actual review time, findings, fixes and relevant checks in the project log; this is self-review, not an independent security audit. Continue implementation after the review and checkpoint. Concise progress updates remain required about once a minute.
