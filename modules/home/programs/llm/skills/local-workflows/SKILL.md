---
name: local-workflows
description: Review or hand off agent conversations, follow PR state, inspect checkpoint patches, plan a remote shell or WezTerm attach, and route durable tasks.
---

# Local workflows

A task, checkout, execution attempt, and terminal are separate identities.
Reuse the selected checkout. A bounded delegate returns evidence to its
coordinator without taking over the task or creating a duplicate task.

| Need | Owning command or skill |
| --- | --- |
| Durable work and acceptance evidence | `taskwarrior` |
| Workspace/worktree lifecycle | `sy`; load `workspace-manage` |
| Explicit queued attempt | `task-queue`; read Taskwarrior's queue reference |
| Owner-requested visible pane operation | `ty` or `worker`; load `terminal-wezterm` |
| PR head, CI, and unresolved conversations | `gh-pr-state URL`; to follow closure or merge, use `gh-pr-state watch URL --until closed` |
| Select a PR for review in WezTerm | The PR picker in `generative-tui` |
| Gather review evidence from a PR URL or checkout | `pr-review TARGET --json`; load `pr-walkthrough` for findings and orientation |
| Changes since a review checkpoint | `review-checkpoint diff`; pipe to `hunk patch` for an interactive patch reader |
| Preview a normal remote shell | `tsh --dry-run HOST` |
| Preview a native WezTerm mux attach | `tether attach --dry-run HOST` |
| Find or review an agent conversation | `agents sessions --repo . --json`, then `agents review SESSION --json` |
| Continue on another host or harness | `agents handoff SESSION --to HOST --harness HARNESS --preview --json`; read the execution and terminal reference for apply |
| Prior shell command recovery | Atuin history search |

Load `orc-operate` for an Orc run, `scaffold-author` to define durable steps, and `scaffold-operate` to inspect or recover a run. Use Orc for agent assignments, child leases, reports and human approval. Use Scaffold for workflows that retain named step results across worker restarts. Give each graph one owner for dependencies, retry and cancellation. Run a single command directly when it already does the job. Ere owns the sandbox, and `agents` opens the native conversation.

Read the [Orc artifact handoff](references/orc-scaffold.md) when an approved Orc result starts a separate Scaffold workflow. Read [verify a session on a runner](references/verify-session.md) to run a check in Ere against the revision reported by `agents review`. For a task-linked run, use `task-queue submit --task UUID --cwd CHECKOUT -- scaffold start WORKFLOW` so the queue observes completion. With `--detach`, the queue observes submission.

Keep short work in the current session. Native helpers or separate queued
harnesses require the current task's delegation authorization; selecting a
mechanism does not grant it. Use separate checkouts for concurrent writers,
through the workspace owner's lifecycle, and verify integrated results.

Queue a command for durable PR observation. Use an agent when its independent
judgment or execution adds something to the result.

When GitHub confirms a PR in the active task has just merged, run a
`progress` check-in before closing the task or moving to the next PR. Name
what landed, what is verified, and the next remaining action. Include a
short `pr-walkthrough` of the change if this head has not been covered.
For a stack, account for each merged PR and the work that still depends on it.

For harness-specific work, verify the current session's tools and
permissions. Use a native helper for authorized independent reading when
that keeps unrelated context out of the main session. Use a direct
command for deterministic checks or observations. A fresh context still
shares the checkout unless the workspace owner creates a separate one.

Read [review and PR details](references/pull-requests.md) for PR queries,
watch outcomes, and review surfaces. Read the
[remote access route](references/execution-and-terminals.md#remote-access)
before connecting.

Read [execution and terminal details](references/execution-and-terminals.md)
only for queue composition, cross-harness execution, session recovery, visible
terminal work, or shared Codex service diagnosis. It owns command contracts,
context handoff, and terminal boundaries. Do not restart a shared service merely
to resolve uncertainty; preserve active sessions and inspect evidence first.
