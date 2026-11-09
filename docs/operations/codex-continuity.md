# Codex usage and continuity

Installed 9 November 2026 on this Mac: `~/.codex/AGENTS.md` provides personal instructions across local Codex projects; `~/.codex/tools/check-usage.py` reads quota windows using the documented authenticated `account/rateLimits/read` endpoint. Neither is a product dependency or committed account credential. The helper sends no model inference requests, prints only window usage/reset data, and does not read authentication files directly. It starts/stops a local Codex app-server and may need sandbox/network access.

```sh
python3 ~/.codex/tools/check-usage.py
```

Check at session start, before long packets and about every ten active minutes. Report both actual 300-minute and 10080-minute windows with observation/reset timestamps. At 20% remaining in either relevant window, warn and checkpoint before substantial work; at 10%, finish the small safe operation and save a full handoff before another substantial packet. Save progress at milestones even without quota access. Unknown means unknown; elapsed time and token counts cannot establish remaining allowance.

The user requested progress at least every two minutes; this project uses about one minute. Handoffs record changed files, checks, failures, blockers and exact next action in [project log](../project-log.md). Respect inherited user changes. Never spend/reset credits, modify billing or email others automatically. Local commits/bundles are not off-device backups.

These are session-based checks, not a background service or guaranteed pre-exhaustion warning. Defaults load on new local Codex sessions and can be overridden by higher-priority/project instructions. They do not configure ordinary ChatGPT, other machines, cloud Codex sessions or account-wide preferences. No account-settings write tool was available. For another installation, copy/review the instructions and helper deliberately; do not copy credentials.

Suggested text for manually configured ChatGPT custom instructions: “When usage limits are visible, track both my five-hour and weekly allowances. Warn at 20% remaining; at 10%, save a concise handoff with completed work, blockers and the next action. If limits are not visible, say they are unknown and save progress regularly. Never estimate quota from elapsed time or token counts.” This text cannot itself grant ChatGPT access to unavailable quota data.

Sources: [App-server rate limits](https://learn.chatgpt.com/docs/app-server), [global AGENTS.md instructions](https://learn.chatgpt.com/docs/agent-configuration/agents-md). Local defaults were installed and byte-compared; live quota retrieval succeeded. User quotas are transient and are not stored in project Git.
